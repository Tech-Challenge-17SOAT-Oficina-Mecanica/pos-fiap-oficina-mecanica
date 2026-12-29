# KOT-06 — Criar dashboard do gateway

**RFC:** [Integração de métricas do Kong com OpenTelemetry e New Relic](README.md)

**Status:** Pendente

**Responsável proposto:** Plataforma

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-05](KOT-05-validar-catalogo-de-metricas.md)

## Objetivo

Criar uma visão do tráfego e da saúde do gateway que ajude a distinguir falhas e lentidão do Kong das falhas e lentidão dos destinos.

## Implementação técnica

1. Usar o catálogo validado na KOT-05 para escrever as consultas, sem assumir que os nomes e tipos recebidos são iguais aos expostos no Kong.
2. Criar os painéis do tópico 8 da proposta: volume, status, taxa de 5xx, latências total/do gateway/do destino e saúde da coleta.
3. Adicionar filtros por ambiente, serviço e rota, com unidade e período explícitos. Calcular volume pelos incrementos dos contadores e separar 401, 403 e 429 dos erros 5xx.
4. Calcular percentis a partir dos histogramas agregados, sem tirar a média dos percentis dos pods. Distinguir falta de tráfego de falta de coleta.
5. Salvar o link e uma definição ou procedimento que permita recriar o dashboard no repositório acordado pela equipe.

## Como validar

Gerar sucesso, erros e atraso controlado no destino e verificar os painéis correspondentes. Confirmar a separação entre ambientes, o total de múltiplos pods e o comportamento das consultas após reinício e em períodos sem tráfego.

## Critérios de aceite

- [ ] Painéis da seção 8 publicados
- [ ] consultas tratam reinícios, agregação de histogramas e ausência de tráfego.

## Referência técnica

[Tipos e conversão de métricas no New Relic](https://docs.newrelic.com/docs/opentelemetry/best-practices/opentelemetry-best-practices-metrics/).
