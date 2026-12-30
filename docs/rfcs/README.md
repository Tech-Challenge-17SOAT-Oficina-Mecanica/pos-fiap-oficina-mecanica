# RFCs

Todas as propostas ficam em `docs/rfcs/`, com uma pasta por assunto.

| Proposta | Documento de entrada |
| --- | --- |
| Implementação do Kong Gateway — RFC-001 | [Proposta e tarefas](implementacao-kong-gateway/README.md) |
| Implementação da AWS Lambda — RFC-003 | [Proposta e tarefas](implementacao-aws-lambda/README.md) |
| Integração Kong/Lambda — referência à RFC-004 | [Materiais disponíveis e pendência](integracao-kong-lambda/README.md) |
| Integração de observabilidade com New Relic | [Proposta e tarefas](integracao-new-relic/README.md) |
| Métricas do Kong com OpenTelemetry | [Proposta e tarefas](integracao-kong-opentelemetry/README.md) |

## Organização

- Cada proposta tem um `README.md` como documento de entrada.
- As tarefas ficam em `tarefas.md`, na mesma pasta da proposta, preservando seus IDs e critérios.
- Nomes de pastas usam letras minúsculas e palavras separadas por hífen.
- Links entre propostas e ADRs são relativos e devem ser ajustados quando um arquivo mudar de lugar.

O documento da RFC-004 é citado pelo plano de integração Kong/Lambda, mas ainda não está disponível neste repositório. A pasta dessa integração registra a pendência e reúne os materiais existentes.
