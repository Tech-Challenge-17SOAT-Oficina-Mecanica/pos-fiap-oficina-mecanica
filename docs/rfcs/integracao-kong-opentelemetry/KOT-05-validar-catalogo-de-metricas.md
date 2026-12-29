# KOT-05 — Validar catálogo, dimensões e unidades

**RFC:** [Integração de métricas do Kong com OpenTelemetry e New Relic](README.md)

**Status:** Pendente

**Responsável proposto:** Gateway e API

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-04](KOT-04-configurar-exportacao-otlp.md)

## Objetivo

Confirmar que os dados recebidos pelo New Relic representam corretamente as medições do Kong e podem ser usados em consultas confiáveis.

## Implementação técnica

1. Comparar amostras do `/metrics` com os dados recebidos no New Relic. Registrar um catálogo com nome na origem, nome no destino, tipo, unidade e dimensões disponíveis.
2. Validar os contadores de requisições e os histogramas de latência total, do Kong e do destino. Confirmar a conversão das distribuições antes de usar percentis nos painéis.
3. Conferir serviço, versão, ambiente e identidade de cada pod. Usar nomes estáveis de rotas e serviços e evitar misturar contadores de pods distintos.
4. Inspecionar as dimensões para excluir dados pessoais, credenciais, URLs completas e identificadores de cada requisição. Manter apenas o detalhamento necessário aos indicadores.

## Como validar

Enviar uma quantidade conhecida de chamadas e comparar seus incrementos por status, separando o tráfego de healthchecks. Reiniciar um pod para verificar o tratamento do reinício dos contadores. Entregar o catálogo e amostras sem dados sensíveis.

## Critérios de aceite

- [ ] Mapeamento origem/destino documentado
- [ ] contadores, histogramas, identidades dos pods e ausência de dados sensíveis conferidos.

## Referência técnica

[Mapeamento de métricas OTLP no New Relic](https://docs.newrelic.com/docs/opentelemetry/best-practices/opentelemetry-best-practices-metrics/).
