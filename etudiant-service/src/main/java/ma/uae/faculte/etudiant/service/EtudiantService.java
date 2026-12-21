package ma.uae.faculte.etudiant.service;

import ma.uae.faculte.etudiant.dto.*;
import ma.uae.faculte.etudiant.entity.*;
import ma.uae.faculte.etudiant.mapper.EtudiantMapper;
import ma.uae.faculte.etudiant.repository.*;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.util.List;

@Service
public class EtudiantService {
    private final EtudiantRepository etudiants;
    private final FiliereSnapshotRepository filieres;
    private final EtudiantMapper mapper;

    public EtudiantService(EtudiantRepository etudiants,
                           FiliereSnapshotRepository filieres,
                           EtudiantMapper mapper) {
        this.etudiants = etudiants;
        this.filieres = filieres;
        this.mapper = mapper;
    }

    @Transactional(readOnly = true)
    public List<ResponseEtudiantDto> all() {
        return etudiants.findAll().stream().map(this::toDto).toList();
    }

    @Transactional(readOnly = true)
    public ResponseEtudiantDto byId(Long id) {
        return toDto(find(id));
    }

    @Transactional
    public ResponseEtudiantDto create(RequestEtudiantDto dto) {
        if (etudiants.existsByCne(dto.cne())) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "CNE deja utilise");
        }
        checkActiveFiliere(dto.filiereId());
        return toDto(etudiants.save(mapper.toEntity(dto)));
    }

    @Transactional
    public ResponseEtudiantDto update(Long id, RequestEtudiantDto dto) {
        Etudiant entity = find(id);
        if (etudiants.existsByCneAndIdNot(dto.cne(), id)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "CNE deja utilise");
        }
        checkActiveFiliere(dto.filiereId());
        mapper.updateEntity(entity, dto);
        return toDto(etudiants.save(entity));
    }

    @Transactional
    public void delete(Long id) {
        etudiants.delete(find(id));
    }

    private Etudiant find(Long id) {
        return etudiants.findById(id).orElseThrow(() ->
                new ResponseStatusException(HttpStatus.NOT_FOUND, "Etudiant absent"));
    }

    private FiliereSnapshot findFiliere(Long id) {
        return filieres.findById(id).orElseThrow(() ->
                new ResponseStatusException(HttpStatus.CONFLICT,
                        "Filiere non synchronisee : verifier Kafka"));
    }

    private void checkActiveFiliere(Long id) {
        if (!findFiliere(id).isActive()) {
            throw new ResponseStatusException(HttpStatus.CONFLICT,
                    "Filiere inactive : inscription interdite");
        }
    }

    private ResponseEtudiantDto toDto(Etudiant student) {
        return mapper.toDto(student, findFiliere(student.getFiliereId()));
    }
}
