package ma.uae.faculte.etudiant.event;

import java.time.Instant;

// Contrat JSON identique a celui du service Filiere, sans dependance Java partagee.
public record FiliereEvent(String type, Long id, String code,
                           String libelle, Instant occurredAt) { }
