package ma.uae.faculte.etudiant.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;

public record RequestEtudiantDto(@NotBlank String nom,
                                 @NotBlank String prenom,
                                 @NotBlank String cne,
                                 @NotNull Long filiereId) { }
