# KOT-02 — Habilitar métricas do Kong e proteger o endpoint

**RFC:** [Integração de métricas do Kong com OpenTelemetry e New Relic](README.md)

**Status:** Pendente

**Responsável proposto:** `infra-oficina-k8s`

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-01](KOT-01-confirmar-versoes-e-coleta.md) e implantação do Kong

## Critérios de aceite

- [ ] Cada pod expõe os contadores e histogramas necessários
- [ ] `/metrics` e Admin API não ficam públicos.
