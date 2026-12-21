package ma.uae.faculte.etudiant.event;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import ma.uae.faculte.etudiant.entity.FiliereSnapshot;
import ma.uae.faculte.etudiant.repository.FiliereSnapshotRepository;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.kafka.annotation.KafkaListener;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

@Component
public class FiliereEventConsumer {
    private static final Logger log = LoggerFactory.getLogger(FiliereEventConsumer.class);

    private final FiliereSnapshotRepository repository;
    private final ObjectMapper json;

    public FiliereEventConsumer(FiliereSnapshotRepository repository,
                                ObjectMapper json) {
        this.repository = repository;
        this.json = json;
    }

    @KafkaListener(topics = "faculte.filieres.v1",
            groupId = "etudiant-filiere-projection")
    @Transactional
    public void consume(String message) throws JsonProcessingException {
        FiliereEvent event = json.readValue(message, FiliereEvent.class);
        if (event.id() == null) {
            throw new IllegalArgumentException("Identifiant de filiere absent");
        }
        switch (event.type()) {
            case "CREATED", "UPDATED" -> {
                FiliereSnapshot snapshot = repository.findById(event.id())
                        .orElseGet(FiliereSnapshot::new);
                snapshot.setId(event.id());
                snapshot.setCode(event.code());
                snapshot.setLibelle(event.libelle());
                snapshot.setActive(true);
                repository.save(snapshot);
            }
            case "DELETED" -> repository.findById(event.id()).ifPresent(f -> {
                f.setActive(false); // conserver la filiere des anciens etudiants
                repository.save(f);
            });
            case null, default -> throw new IllegalArgumentException(
                    "Evenement inconnu : " + event.type());
        }
        log.info("Projection filiere actualisee : {} / {}", event.type(), event.id());
    }
}
