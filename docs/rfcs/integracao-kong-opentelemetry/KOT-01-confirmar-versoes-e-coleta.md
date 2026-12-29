# KOT-01 — Confirmar versões, edição e caminho de coleta

**RFC:** [Integração de métricas do Kong com OpenTelemetry e New Relic](README.md)

**Status:** Pendente

**Responsável proposto:** Gateway e plataforma

**Responsável individual:** A definir pela equipe.

**Dependências:** Revisão desta RFC

## Objetivo

Definir versões e configurações compatíveis para implementar a coleta uma única vez, aproveitando a infraestrutura prevista pela equipe.

## Implementação técnica

1. Levantar a edição, a imagem e o modo de instalação do Kong, além das versões do chart e do Collector Contrib. Confirmar o plugin Prometheus e os componentes de coleta e envio necessários.
2. Verificar as condições de licença e fixar versões das imagens e charts na configuração versionada, sem usar `latest`.
3. Alinhar com a integração geral quem coleta as métricas do Kong. Se já houver coleta pela integração Kubernetes do New Relic, definir o reaproveitamento antes de instalar outro Collector.
4. Registrar namespaces, labels dos pods, porta de métricas e identificação de homologação e produção. Esses dados serão usados nas tarefas seguintes.

## Como validar

Conferir se as versões escolhidas contêm os plugins e componentes previstos e se a configuração é aceita pelas ferramentas dessas versões. Entregar um registro das versões, condições de uso e responsável por cada alvo de coleta.

## Critérios de aceite

- [ ] Imagens/charts fixados
- [ ] licença e plugins verificados
- [ ] definido um único caminho por indicador, sem duplicar coleta já prevista.

## Referência técnica

[Configuração do Collector](https://opentelemetry.io/docs/collector/configuration/) e [plugin Prometheus do Kong](https://developer.konghq.com/plugins/prometheus/).
