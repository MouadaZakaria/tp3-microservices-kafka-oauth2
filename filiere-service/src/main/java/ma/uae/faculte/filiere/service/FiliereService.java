package ma.uae.faculte.filiere.service;

import ma.uae.faculte.filiere.dto.*;
import ma.uae.faculte.filiere.entity.Filiere;
import ma.uae.faculte.filiere.event.FiliereEvent;
import ma.uae.faculte.filiere.mapper.FiliereMapper;
import ma.uae.faculte.filiere.repository.FiliereRepository;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.Instant;
import java.util.List;

@Service
public class FiliereService {
    private final FiliereRepository repository;
    private final FiliereMapper mapper;
    private final ApplicationEventPublisher events;

    public FiliereService(FiliereRepository repository, FiliereMapper mapper,
                          ApplicationEventPublisher events) {
        this.repository = repository;
        this.mapper = mapper;
        this.events = events;
    }

    @Transactional(readOnly = true)
    public List<ResponseFiliereDto> all() {
        return repository.findAll().stream().map(mapper::toDto).toList();
    }

    @Transactional(readOnly = true)
    public ResponseFiliereDto byId(Long id) {
        return mapper.toDto(find(id));
    }

    @Transactional
    public ResponseFiliereDto create(RequestFiliereDto dto) {
        if (repository.existsByCode(dto.code())) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Code deja utilise");
        }
        Filiere entity = repository.save(mapper.toEntity(dto));
        events.publishEvent(event("CREATED", entity));
        return mapper.toDto(entity);
    }

    @Transactional
    public ResponseFiliereDto update(Long id, RequestFiliereDto dto) {
        Filiere entity = find(id);
        if (repository.existsByCodeAndIdNot(dto.code(), id)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Code deja utilise");
        }
        mapper.updateEntity(entity, dto);
        repository.save(entity);
        events.publishEvent(event("UPDATED", entity));
        return mapper.toDto(entity);
    }

    @Transactional
    public void delete(Long id) {
        Filiere entity = find(id);
        repository.delete(entity);
        events.publishEvent(event("DELETED", entity));
    }

    private Filiere find(Long id) {
        return repository.findById(id).orElseThrow(() ->
                new ResponseStatusException(HttpStatus.NOT_FOUND, "Filiere absente"));
    }

    private FiliereEvent event(String type, Filiere entity) {
        return new FiliereEvent(type, entity.getId(), entity.getCode(),
                entity.getLibelle(), Instant.now());
    }
}
