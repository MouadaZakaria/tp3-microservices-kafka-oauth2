package ma.uae.faculte.etudiant.controller;

import jakarta.validation.Valid;
import ma.uae.faculte.etudiant.dto.*;
import ma.uae.faculte.etudiant.service.EtudiantService;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/etudiants")
public class EtudiantController {
    private final EtudiantService service;

    public EtudiantController(EtudiantService service) {
        this.service = service;
    }

    @GetMapping
    public List<ResponseEtudiantDto> all() {
        return service.all();
    }

    @GetMapping("/{id}")
    public ResponseEtudiantDto byId(@PathVariable Long id) {
        return service.byId(id);
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public ResponseEtudiantDto create(@Valid @RequestBody RequestEtudiantDto dto) {
        return service.create(dto);
    }

    @PutMapping("/{id}")
    public ResponseEtudiantDto update(@PathVariable Long id,
                                      @Valid @RequestBody RequestEtudiantDto dto) {
        return service.update(id, dto);
    }

    @DeleteMapping("/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void delete(@PathVariable Long id) {
        service.delete(id);
    }
}
