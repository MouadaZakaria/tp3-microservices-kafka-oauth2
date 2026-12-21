# Compte rendu — TP 3 : Microservices, Kafka et sécurité OAuth2 / JWT

## 1. Architecture réalisée

Adaptation de la partie A pour **Ubuntu Linux** : MySQL 8.0 et Apache Kafka 3.9.1 (mode KRaft mono-nœud, sans ZooKeeper) s'exécutent via `docker-compose.yml`. Les trois microservices Spring Boot 3.5.16 (Java 21) s'exécutent directement sur l'hôte avec Maven/Java 21.

```mermaid
flowchart LR
    auth["auth-service :9000\nLogin / Refresh / JWKS (RS256)"]
    filiere["filiere-service :8081\nCRUD Filiere\nDB: filiere_db"]
    kafka["Apache Kafka :9092\nKRaft - Topic: faculte.filieres.v1"]
    etudiant["etudiant-service :8082\nCRUD Etudiant + projection\nDB: etudiant_db (filieres_snapshot)"]

    auth -->|"JWKS (clé publique)"| filiere
    auth -->|"JWKS (clé publique)"| etudiant
    filiere -->|"CREATED / UPDATED / DELETED"| kafka
    kafka -->|"@KafkaListener"| etudiant
```

| Service | Port | Responsabilité | Stockage |
| --- | --- | --- | --- |
| `auth-service` | `9000` | Login, refresh, signature JWT RS256, exposition JWKS | Utilisateurs BCrypt en mémoire (TP) |
| `filiere-service` | `8081` | CRUD Filière, publication Kafka après commit SQL | `filiere_db` (`filieres`) |
| `etudiant-service` | `8082` | CRUD Étudiant, écoute Kafka, enrichissement via projection | `etudiant_db` (`etudiants`, `filieres_snapshot`) |
| `kafka` | `9092` | Journal d'événements asynchrones (KRaft) | Topic `faculte.filieres.v1` |

Aucun appel REST synchrone n'existe entre `etudiant-service` et `filiere-service`, et aucune relation JPA `@ManyToOne` interbase n'est définie.

---

## 2. Réponses aux questions d'analyse (page 27)

1. **Pourquoi une relation `@ManyToOne` avec une clé étrangère interbase n'est-elle pas retenue ?**  
   En architecture microservices, chaque service possède sa propre base de données indépendante (`filiere_db` et `etudiant_db`). Une clé étrangère ou une jointure JPA interbase créerait un couplage fort entre les deux schémas, empêcherait le déploiement, la montée en charge et l'évolution autonomes des services, et ne fonctionne plus lorsque les bases sont sur des serveurs distincts.

2. **Quelle différence entre une communication REST synchrone et l'événement Kafka utilisé ici ?**  
   En REST synchrone, `etudiant-service` bloquerait dans l'attente d'une réponse de `filiere-service` et tomberait en erreur si ce dernier est indisponible (couplage temporel). Avec Kafka (asynchrone, découplé), `filiere-service` publie les changements sur un topic et `etudiant-service` met à jour sa projection locale `filieres_snapshot` indépendamment, ce qui permet des lectures locales rapides et une meilleure résilience au prix d'une cohérence éventuelle.

3. **Pourquoi le topic utilise-t-il l'identifiant de filière comme clé de message ?**  
   Kafka garantit l'ordre des messages au sein d'une même partition et route les messages ayant la même clé vers la même partition. Utiliser `filiere.id` comme clé garantit que la séquence `CREATED` → `UPDATED` → `DELETED` d'une même filière est consommée dans l'ordre chronologique.

4. **Quelle est la fonction de `@TransactionalEventListener(phase = AFTER_COMMIT)` et quelle garantie manque-t-il ?**  
   Cette annotation diffère la publication Kafka jusqu'après la validation effective (`COMMIT`) de la transaction SQL, afin d'éviter de publier un événement pour une écriture finalement annulée (`ROLLBACK`). En revanche, elle n'offre pas d'atomicité entre la base SQL et Kafka (*dual-write*) : si l'application plante ou si Kafka est indisponible juste après le commit SQL, l'événement peut être perdu.

5. **Pourquoi un refresh token ne doit-il pas être autorisé sur les API métier ?**  
   Le refresh token a une durée de vie longue (7 jours ici) et sert uniquement à obtenir une nouvelle paire de jetons sur `/api/auth/refresh`. L'accepter sur les API métier augmenterait fortement la surface d'exposition et l'impact d'un vol de jeton. Le claim `type` (`"access"` vs `"refresh"`) permet aux Resource Servers de rejeter systématiquement les refresh tokens (`401`).

6. **Que vérifient les claims `iss`, `aud`, `exp` et `type` ? Quel est le rôle de JWKS ?**  
   - `iss` (*issuer*) : identifie l'émetteur de confiance (`http://localhost:9000`).  
   - `aud` (*audience*) : vérifie que le jeton est destiné à l'API concernée (`faculte-api`).  
   - `exp` (*expiration*) : refuse les jetons expirés (15 min pour access, 7 jours pour refresh).  
   - `type` : distingue un `access` token d'un `refresh` token.  
   - **JWKS** (`/.well-known/jwks.json`) publie uniquement la clé publique RSA (`n`, `e`, `kid`, `kty`) pour que chaque microservice vérifie la signature RS256 sans jamais détenir la clé privée.

7. **Quelle stratégie utiliser pour éviter la perte d'un événement en cas de panne Kafka ?**  
   Le patron **Transactional Outbox** : enregistrer l'événement métier dans une table `outbox` au sein de la même transaction SQL que l'entité `Filiere`, puis un processus relais indépendant lit cette table et publie vers Kafka avec réessais jusqu'à acquittement avant de marquer l'événement comme envoyé. On le complète côté consommateur par l'idempotence et une **DLT** (*dead-letter topic*) pour les messages en échec.

---

## 3. Différence entre HTTP `401 Unauthorized` et `403 Forbidden`

| Code | Signification | Exemples dans le TP |
| --- | --- | --- |
| **`401 Unauthorized`** | Authentification **absente ou invalide** : identité non établie ou jeton rejeté. | Login erroné (T02), absence d'en-tête `Authorization` (T03), refresh token envoyé sur une API métier (T14), access token envoyé sur `/api/auth/refresh`, access token altéré / signature invalide (T16). |
| **`403 Forbidden`** | Utilisateur **bien authentifié**, mais **rôle insuffisant** pour l'action demandée. | Utilisateur `USER` appelant `GET /api/filieres` (T05) ou `POST /api/filieres` (T06), réservés au rôle `ADMIN`. |

Politique d'autorisation appliquée sur `filiere-service` et `etudiant-service` :
- `GET /swagger-ui/**`, `/swagger-ui.html`, `/v3/api-docs/**` : public.
- `GET /api/filieres/{id}`, `GET /api/etudiants/{id}` : tout utilisateur authentifié (`USER` ou `ADMIN`).
- `GET /api/filieres`, `GET /api/etudiants`, `POST`, `PUT`, `DELETE` : `ROLE_ADMIN` uniquement.

---

## 4. Limites connues du TP

- **Kafka en `PLAINTEXT`** : aucune sécurité de transport ni d'authentification (pas de TLS, SASL ni ACL), broker mono-nœud (1 partition, facteur de réplication 1 — non tolérant aux pannes).
- **Refresh tokens sans rotation ni révocation** : les jetons ne sont pas persistés, ne peuvent pas être révoqués individuellement avant expiration, et un refresh token reste réutilisable tant qu'il n'a pas expiré.
- **Utilisateurs en mémoire** : comptes `admin/admin123` et `user/user123` codés en dur dans `SecurityConfig` (hachés avec BCrypt, à remplacer par un annuaire/IdP en production).
- **Absence de Transactional Outbox, DLT et déduplication** : risque de perte d'événement entre le commit SQL et l'envoi Kafka, et absence de gestion dédiée des messages invalides (*poison pills*).

---

## 5. Captures d'écran (à insérer)

### 5.1 Trois services démarrés (`auth-service:9000`, `filiere-service:8081`, `etudiant-service:8082`)
> `TODO: Insérer ici la capture d'écran des trois terminaux / journaux de démarrage.`

### 5.2 Événements du topic Kafka `faculte.filieres.v1` (`CREATED`, `UPDATED`, `DELETED`)
> `TODO: Insérer ici la capture d'écran de kafka-console-consumer.sh affichant les 3 événements JSON.`

### 5.3 Table `filieres_snapshot` dans `etudiant_db` (avec `active = 0` après suppression)
> `TODO: Insérer ici la capture d'écran de SELECT * FROM filieres_snapshot; montrant libelle='Cloud & DevOps' et active=0.`

### 5.4 Réponse JSON `Etudiant` enrichie (`GET /api/etudiants/{id}`)
> `TODO: Insérer ici la capture d'écran montrant l'objet filiere imbriqué (id, code, libelle, active).`

### 5.5 Tests `401` / `403` et matrice `T01`–`T16`
> `TODO: Insérer ici la capture d'écran de l'exécution de ./test-matrix.sh (et/ou Postman).`

### 5.6 Flux refresh token (`POST /api/auth/refresh`, rejet sur API métier et rejet d'un access token sur `/refresh`)
> `TODO: Insérer ici la capture d'écran de la démonstration du refresh token.`
