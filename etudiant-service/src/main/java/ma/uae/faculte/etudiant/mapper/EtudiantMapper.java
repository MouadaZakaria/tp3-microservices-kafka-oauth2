package ma.uae.faculte.etudiant.mapper;

import ma.uae.faculte.etudiant.dto.*;
import ma.uae.faculte.etudiant.entity.*;
import org.springframework.stereotype.Component;

@Component
public class EtudiantMapper {
    public Etudiant toEntity(RequestEtudiantDto dto) {
        Etudiant etudiant = new Etudiant();
        updateEntity(etudiant, dto);
        return etudiant;
    }

    public void updateEntity(Etudiant entity, RequestEtudiantDto dto) {
        entity.setNom(dto.nom());
        entity.setPrenom(dto.prenom());
        entity.setCne(dto.cne());
        entity.setFiliereId(dto.filiereId());
    }

    public ResponseEtudiantDto toDto(Etudiant entity, FiliereSnapshot f) {
        return new ResponseEtudiantDto(entity.getId(), entity.getNom(),
                entity.getPrenom(), entity.getCne(),
                new ResponseEtudiantDto.FiliereDto(
                        f.getId(), f.getCode(), f.getLibelle(), f.isActive()));
    }
}
