package ma.uae.faculte.etudiant.dto;

public record ResponseEtudiantDto(Long id, String nom, String prenom,
                                  String cne, FiliereDto filiere) {
    public record FiliereDto(Long id, String code, String libelle,
                             boolean active) { }
}
