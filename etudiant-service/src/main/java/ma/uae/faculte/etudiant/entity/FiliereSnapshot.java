package ma.uae.faculte.etudiant.entity;

import jakarta.persistence.*;
import lombok.Getter;
import lombok.NoArgsConstructor;
import lombok.Setter;

@Entity
@Table(name = "filieres_snapshot")
@Getter
@Setter
@NoArgsConstructor
public class FiliereSnapshot {
    @Id
    private Long id;

    private String code;
    private String libelle;
    private boolean active;
}
