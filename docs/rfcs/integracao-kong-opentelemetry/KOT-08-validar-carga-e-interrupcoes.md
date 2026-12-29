# KOT-08 — Validar múltiplas réplicas, carga e interrupções

**RFC:** [Integração de métricas do Kong com OpenTelemetry e New Relic](README.md)

**Status:** Pendente

**Responsável proposto:** Gateway e API

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-06](KOT-06-criar-dashboard.md) e [KOT-07](KOT-07-configurar-alertas.md)

## Objetivo

Comprovar que a coleta funciona com múltiplas réplicas e falhas e medir seu impacto antes de promover a configuração.

## Implementação técnica

1. Executar em homologação os cenários da seção “Validação e evidências” da proposta, usando os testes de carga da API como base para chamadas pela entrada do Kong.
2. Comparar a mesma carga antes e depois de habilitar a coleta, mantendo versões, recursos e duração equivalentes. Registrar latência, CPU, memória e volume ingerido.
3. Usar pelo menos dois pods do Kong e testar rollout e escala. Conferir contagem agregada, identificação das origens e ausência de duplicação.
4. Interromper o Collector e o acesso ao New Relic separadamente. Confirmar continuidade do atendimento, recursos limitados, diagnóstico da falha e retorno da coleta.
5. Conferir os alertas e a recuperação da KOT-07. Registrar lacunas observadas e aprovar limites de impacto e orçamento com a equipe.

## Como validar

Entregar um relatório curto com configuração, versões, ambiente, carga utilizada, resultados antes/depois e links das evidências. Indicar o resultado de cada cenário e os ajustes necessários; restaurar o ambiente após os testes.

## Critérios de aceite

- [ ] Cenários da seção de validação registrados, com comparação antes/depois e limites de impacto aprovados.
