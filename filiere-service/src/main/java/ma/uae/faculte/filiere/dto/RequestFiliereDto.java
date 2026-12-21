package ma.uae.faculte.filiere.dto;

import jakarta.validation.constraints.NotBlank;

public record RequestFiliereDto(@NotBlank String code,
                                @NotBlank String libelle) { }
