# KOT-07 — Configurar alertas e e-mail

**RFC:** [Integração de métricas do Kong com OpenTelemetry e New Relic](README.md)

**Status:** Pendente

**Responsável proposto:** Plataforma e responsável operacional

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-06](KOT-06-criar-dashboard.md)

## Objetivo

Notificar o responsável operacional quando houver aumento de erros, lentidão ou interrupção da coleta do gateway.

## Implementação técnica

1. Criar as condições de alerta para taxa de 5xx, p95 de latência e ausência de coleta, usando os indicadores já validados no dashboard.
2. Usar os valores do tópico 8 como referência inicial e aprovar limites, janelas, volume mínimo e severidades. Validar como o New Relic representará todas essas regras antes de ativá-las.
3. Configurar o workflow, fluxo que define quando e para quem notificar, e o destino de e-mail. Incluir serviço, ambiente e link para investigação na mensagem.
4. Configurar abertura e recuperação e distinguir perda de telemetria de ausência de requisições. Considerar manutenção e ambientes desligados para evitar alertas indevidos.
5. Conferir as condições da integração geral para não notificar duas vezes pelo mesmo problema.

## Como validar

Provocar as condições em homologação, aguardar as janelas configuradas e confirmar o recebimento dos e-mails. Restaurar o cenário e conferir a recuperação. Registrar destinatários, limites aprovados e evidências sem dados sensíveis.

## Critérios de aceite

- [ ] Janelas, volume mínimo, severidade e destinatários aprovados
- [ ] falha e recuperação notificadas em teste controlado.

## Referência técnica

[Workflows, destinos e notificações do New Relic](https://docs.newrelic.com/docs/alerts/get-notified/intro-notifications/).
