# KOT-03 — Implantar Collector e descoberta de pods

**RFC:** [Integração de métricas do Kong com OpenTelemetry e New Relic](README.md)

**Status:** Pendente

**Responsável proposto:** `infra-oficina-k8s`

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-02](KOT-02-habilitar-metricas-do-kong.md)

## Objetivo

Instalar o Collector para encontrar todos os pods do Kong e buscar suas métricas periodicamente, sem coletar o mesmo alvo duas vezes.

## Implementação técnica

1. Versionar a configuração e os recursos Kubernetes do Collector: implantação, configurações, conta de serviço e permissões necessárias à descoberta dos pods.
2. Configurar o receiver Prometheus, componente que consulta o `/metrics`, com intervalo de 30 segundos e seleção por namespace, labels e porta definidos na KOT-01.
3. Usar os endereços dos pods como alvos, preservando a identidade de cada origem. Não usar somente o endereço balanceado de um Service.
4. Definir permissões mínimas de leitura e limites de CPU e memória. Conectar a coleta à sequência de processamento de métricas, com controle de memória e envio em lotes.
5. Começar com uma instância de coleta por ambiente e evitar sobreposição de alvos durante atualizações. O envio ao New Relic será configurado na KOT-04.

## Como validar

Validar o arquivo com o binário da versão fixada e conferir os alvos descobertos. Usar pelo menos dois pods do Kong, realizar um rollout e confirmar que novos pods entram na coleta e os removidos deixam de ser consultados, sem duplicação.

## Critérios de aceite

- [ ] Configuração validada na versão fixada
- [ ] RBAC e limites definidos
- [ ] todos os pods coletados uma vez, inclusive após rollout.

## Referência técnica

[Receiver Prometheus](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/main/receiver/prometheusreceiver/README.md) e [estrutura da configuração do Collector](https://opentelemetry.io/docs/collector/configuration/).
