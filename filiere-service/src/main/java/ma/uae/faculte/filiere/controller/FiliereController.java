package ma.uae.faculte.filiere.controller;

import jakarta.validation.Valid;
import ma.uae.faculte.filiere.dto.*;
import ma.uae.faculte.filiere.service.FiliereService;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/filieres")
public class FiliereController {
    private final FiliereService service;

    public FiliereController(FiliereService service) {
        this.service = service;
    }

    @GetMapping
    public List<ResponseFiliereDto> all() {
        return service.all();
    }

    @GetMapping("/{id}")
    public ResponseFiliereDto byId(@PathVariable Long id) {
        return service.byId(id);
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public ResponseFiliereDto create(@Valid @RequestBody RequestFiliereDto dto) {
        return service.create(dto);
    }

    @PutMapping("/{id}")
    public ResponseFiliereDto update(@PathVariable Long id,
                                     @Valid @RequestBody RequestFiliereDto dto) {
        return service.update(id, dto);
    }

    @DeleteMapping("/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void delete(@PathVariable Long id) {
        service.delete(id);
    }
}
