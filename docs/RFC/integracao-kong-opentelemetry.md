# RFC — Integração de métricas do Kong com OpenTelemetry e New Relic

**Data:** 18/12/2026

**Status:** Rascunho

**Responsável:** Helena Miranda

**Revisores:** A definir pela equipe.

**Decisões relacionadas:** [ADR-002 — Kong](../adrs/ADR-002-kong-como-api-gateway.md) e
[ADR-003 — New Relic](../adrs/ADR-003-new-relic-para-observabilidade.md).

## Resumo

Coletar métricas do Kong com o plugin Prometheus e enviá-las ao New Relic pelo OpenTelemetry Collector.
A proposta mantém a edição gratuita do gateway e define as tarefas para implementar e validar a integração.

## Problema

As ADRs definem o Kong como entrada das APIs e o New Relic como plataforma de observabilidade.
Falta detalhar como medir o tráfego que chega ao gateway, as respostas com erro e o tempo gasto
no Kong e nos serviços de destino. Sem esses dados, uma falha percebida pelo cliente pode ser
confundida com lentidão da API ou do gateway.

O Kong OSS, gratuito, não oferece exportação nativa de métricas pelo plugin OpenTelemetry.
Esse recurso está disponível na linha Enterprise a partir da versão 3.13, sujeita a condições
de licença comercial. Precisamos coletar as métricas sem depender da contratação dessa edição.
[Referência do recurso](https://developer.konghq.com/plugins/opentelemetry/) e
[edição Enterprise 3.13](https://konghq.com/blog/product-releases/kong-gateway-3-13).

## Proposta técnica

### 1. Escopo, componentes e responsabilidades

Coletar métricas HTTP do Kong, criar um dashboard e configurar alertas por e-mail.

| Componente | Finalidade nesta proposta |
| --- | --- |
| Plugin Prometheus do Kong | Expõe métricas de volume, erros e latência no endpoint `/metrics`. |
| OpenTelemetry Collector | Componente do OpenTelemetry que coleta essas métricas e as envia ao New Relic em formato OTLP. |
| New Relic | Armazena as métricas e permite consultá-las, criar dashboards e configurar alertas. |

Usaremos o plugin do Kong, sem instalar um servidor Prometheus. O OpenTelemetry fornece
ferramentas e padrões de telemetria; o Collector será o componente usado nesta integração.

**Responsabilidades propostas:**

- **Equipe da API** (`pos-fiap-oficina-mecanica`): RFC, nomes de rotas e serviços e cenários de validação.
- **Equipe de infraestrutura** (`infra-oficina-k8s`): plugin, endpoint interno, Collector, permissões e Secrets.
- **Pessoa ou equipe a definir:** configuração da conta, dashboard e alertas no New Relic; repositório da configuração também a definir.

A divisão será alinhada às RFCs de gateway e observabilidade geral, ainda em revisão.
Logs, traces, CPU/memória, Lambda, banco e indicadores de OS pertencem à integração geral.

### 2. Fluxo das métricas

O fluxo acontece em duas etapas: **o Collector busca as métricas no Kong e depois as envia ao New Relic.**

```mermaid
flowchart LR
    C["OpenTelemetry Collector"] -->|"Consulta /metrics"| K["Kong — plugin Prometheus"]
    K -->|"Retorna as métricas"| C
    C -->|"Envia por OTLP/HTTP com TLS"| NR["New Relic"]
    NR --> D["Dashboard"]
    NR --> A["Alertas"]
    A --> E["E-mail"]
```

1. **As requisições passam pelo Kong.** O plugin Prometheus registra informações como quantidade de chamadas, status das respostas e tempo de atendimento.
2. **O plugin disponibiliza essas medições no endpoint `/metrics`.** Esse endereço fica dentro da rede do cluster. O plugin não envia as métricas por conta própria.
3. **O OpenTelemetry Collector consulta esse endpoint periodicamente.** Na proposta, a cada **30 segundos**, ele busca as métricas de cada pod do Kong. Essa consulta é chamada de *scrape*.
4. **O Collector envia as métricas ao New Relic.** Ele usa **OTLP (OpenTelemetry Protocol)**,
   um protocolo que padroniza como métricas, logs e traces são organizados e enviados entre ferramentas.
   Assim, o Collector e o New Relic conseguem trocar os dados no mesmo padrão. Nesta proposta,
   o envio usa **HTTPS** para proteger a conexão e **Protobuf**, um formato binário para representar os dados,
   além da chave de ingestão para autenticar o envio. É esse envio que a seta **OTLP/HTTP com TLS** representa no diagrama.
5. **O New Relic recebe os dados.** Eles ficam disponíveis para consultas, dashboards e avaliação das condições de alerta.

A coleta acontece em paralelo ao atendimento: o cliente recebe a resposta da API sem esperar
o envio das métricas. Uma falha na coleta ou no envio não deverá impedir o Kong de atender às requisições.

### 3. Configuração do Kong

Habilitar o plugin globalmente, incluindo contagem por status e histogramas de latência.
Coletar também respostas geradas pelo próprio Kong, como 401, 403 e 429.

Usar o `/metrics` da Status API na rede interna. Esse endpoint e a Admin API não serão públicos.
Validar os parâmetros na versão escolhida e fixar imagens e charts.

### 4. Coleta no Kubernetes

Usar o **Collector Contrib**, com receiver Prometheus, e validar sua configuração na pipeline.

- Descobrir todos os pods do Kong por namespace, labels e porta, com permissões mínimas.
- Coletar cada pod diretamente, sem usar um endereço balanceado como alvo único.
- Identificar cada origem por pod, como `service.instance.id`, inclusive após rollout e escala.
- Começar com intervalo de **30 segundos** e restringir o acesso ao endpoint à coleta.
- Usar **um Collector de coleta por ambiente** inicialmente. Mais réplicas exigem distribuir os alvos para evitar duplicação.

Antes de implantá-lo, confirmar se a integração geral já fará essa coleta.

### 5. Exportação ao New Relic

- Usar OTLP/HTTP com Protobuf e HTTPS, no endpoint da região da conta.
- Disponibilizar a chave ao Collector por Secret, no cabeçalho `api-key`.
- Configurar lotes, limite de memória, timeout, fila e retentativas limitadas.
- Registrar falhas de coleta, autenticação, exportação e descarte.
- Validar DNS e saída HTTPS do EKS/AWS Academy.

Uma falha de telemetria não deverá interromper o gateway. Filas cheias e reinícios podem causar lacunas.

### 6. Métricas e dimensões

Validar os nomes abaixo na versão instalada e registrar o nome recebido no New Relic, tipo, unidade e dimensões.

| Indicador | Referência na origem |
| --- | --- |
| Volume e respostas por status | `kong_http_requests_total` |
| Latência total | `kong_request_latency_ms` |
| Latência do gateway | `kong_kong_latency_ms` |
| Latência do destino | `kong_upstream_latency_ms` |
| Saúde da coleta | Resultado do scrape e métricas internas do Collector |

Identificar serviço, versão, pod e ambiente. Usar nomes estáveis de rotas e serviços.
Não incluir CPF, tokens, IPs, IDs de OS/requisição/trace, URLs completas ou query strings nas dimensões.

Regras dos painéis:

- **Volume:** incremento dos contadores no período, tratando reinícios.
- **Erros:** `100 × respostas 5xx / total de respostas`. Exibir 401, 403 e 429 separadamente.
- **Latência:** percentis dos histogramas agregados, sem calcular a média dos percentis dos pods.
  Conferir unidades, buckets e conversão no New Relic com carga conhecida.
- **Coleta:** distinguir ausência de tráfego de falha de coleta. Disponibilidade externa será validada pela integração geral.

### 7. Relação com traces e logs

**Traces** mostram o caminho de uma requisição e o tempo gasto em cada etapa.
**Logs** são mensagens que registram eventos e erros dos componentes.

O plugin OpenTelemetry será usado para o rastreamento. Kong e API deverão compartilhar os dados
da mesma chamada para relacionar seus registros. A integração com a Lambda será definida na RFC
de autenticação; o login e as consultas posteriores terão rastreamentos separados.

Esta RFC trata das métricas. Logs e traces serão detalhados na integração geral.
As métricas não dependerão dos traces, pois o rastreamento pode registrar apenas parte das chamadas.

### 8. Dashboard e alertas

O dashboard terá filtros por ambiente, serviço e rota e mostrará volume, status, taxa de 5xx,
latências e saúde da coleta, com unidades e janelas explícitas.

| Alerta | Proposta inicial |
| --- | --- |
| Erros | Mais de 5% de 5xx por 5 minutos, com pelo menos 20 respostas na janela. |
| Lentidão | p95 total acima de 2 segundos por 5 minutos, com pelo menos 20 respostas na janela. |
| Falha de coleta | Ausência de coleta esperada por mais de 3 minutos, considerando rollout e ambientes desligados. |

Aprovar limites, janelas e volume mínimo após medir o tráfego e validar sua configuração no New Relic.
Definir severidade e responsável; testar e-mails de abertura e recuperação, sem duplicar alertas da integração geral.

## Impacto esperado

**Benefícios:** identificar erros e lentidão no gateway e nos destinos, com visão de todas as réplicas por ambiente.

**Custos:** recursos do Collector, ingestão no New Relic e possível saída de rede.
Medir o consumo e o impacto na aplicação antes da promoção; o plano gratuito tem limites.

| Risco | Tratamento |
| --- | --- |
| Incompatibilidade de versão ou licença | Validar imagens, plugins e condições de uso. |
| Coleta incompleta ou duplicada | Descobrir todos os pods e atribuir cada alvo a uma única coleta. |
| Excesso de séries | Limitar famílias e dimensões, sem detalhamento por consumidor. |
| Collector ou destino indisponível | Limitar recursos e retentativas, alertar sobre ausência e aceitar lacunas iniciais. |
| Credenciais expostas | Secret só para o Collector, sem valores em Git ou logs; documentar rotação. |

## Alternativas consideradas

| Alternativa | Avaliação |
| --- | --- |
| Métricas nativas pelo plugin OpenTelemetry | Disponíveis na linha Enterprise a partir do 3.13. Exigem validar licença e custo antes de substituir o caminho proposto. |
| OTLP direto do Kong ao New Relic | Remove o Collector, mas exige métricas nativas compatíveis e chave de ingestão no gateway. |
| Métricas derivadas de traces (`spanmetrics`) | Dependem dos spans coletados e da amostragem; não serão a fonte de volume e erros. |
| Prometheus e Grafana próprios | Acrescentam operação e armazenamento sem necessidade para o destino escolhido. |
| Coleta pela integração Kubernetes do New Relic | Reaproveitar se já estiver prevista, evitando um segundo coletor para os mesmos alvos. |

## Plano de implementação

Todas as tarefas estão **pendentes**. A equipe definirá responsáveis individuais na revisão.
A implementação depende da aprovação desta RFC e da implantação do Kong.

| ID | Tarefa | Responsável proposto | Dependência | Critério de aceite |
| --- | --- | --- | --- | --- |
| KOT-01 | Confirmar versões, edição e caminho de coleta | Gateway e plataforma | Revisão desta RFC | Imagens/charts fixados; licença e plugins verificados; definido um único caminho por indicador, sem duplicar coleta já prevista. |
| KOT-02 | Habilitar métricas do Kong e proteger o endpoint | `infra-oficina-k8s` | KOT-01 e implantação do Kong | Cada pod expõe os contadores e histogramas necessários; `/metrics` e Admin API não ficam públicos. |
| KOT-03 | Implantar Collector e descoberta de pods | `infra-oficina-k8s` | KOT-02 | Configuração validada na versão fixada; RBAC e limites definidos; todos os pods coletados uma vez, inclusive após rollout. |
| KOT-04 | Configurar exportação OTLP e Secrets | `infra-oficina-k8s` e plataforma | KOT-03 e conta New Relic | HTTPS e autenticação funcionam; dados chegam ao ambiente correto; credencial ausente do Git e dos logs; falha de autenticação é identificável. |
| KOT-05 | Validar catálogo, dimensões e unidades | Gateway e API | KOT-04 | Mapeamento origem/destino documentado; contadores, histogramas, identidades dos pods e ausência de dados sensíveis conferidos. |
| KOT-06 | Criar dashboard do gateway | Plataforma | KOT-05 | Painéis da seção 8 publicados; consultas tratam reinícios, agregação de histogramas e ausência de tráfego. |
| KOT-07 | Configurar alertas e e-mail | Plataforma e responsável operacional | KOT-06 | Janelas, volume mínimo, severidade e destinatários aprovados; falha e recuperação notificadas em teste controlado. |
| KOT-08 | Validar múltiplas réplicas, carga e interrupções | Gateway e API | KOT-06 e KOT-07 | Cenários da seção de validação registrados, com comparação antes/depois e limites de impacto aprovados. |
| KOT-09 | Documentar operação, pipeline e reversão | `infra-oficina-k8s` e API | KOT-07 e KOT-08 | Configuração promovida por PR/CI/CD; guia reproduzível com diagnóstico, rotação e rollback; evidências sem segredos vinculadas à entrega. |

Começar em homologação. Promover a produção após revisão das evidências e aprovação da equipe.

## Validação e evidências

- [ ] Comparar chamadas conhecidas de sucesso, rejeição de autenticação, limite de chamadas e falha do destino com os incrementos por status, separando healthchecks.
- [ ] Validar pelo menos dois pods, sem duplicação, durante rollout e escala.
- [ ] Introduzir atraso no destino e conferir histogramas, unidades e percentis. Respostas do próprio Kong não exigem métrica de upstream.
- [ ] Interromper acesso ao New Relic e ao Collector; confirmar continuidade do gateway, limites de recursos e retorno da coleta.
- [ ] Distinguir ausência de tráfego de falha de coleta e testar e-mails de abertura e recuperação.
- [ ] Comparar latência, CPU, memória e ingestão antes/depois, aprovando limites de impacto e orçamento.
- [ ] Confirmar ausência de dados pessoais e credenciais na telemetria e de exposição pública dos endpoints administrativos.

Registrar ambiente, período, versões, configuração, resultados e links das evidências.
Os testes serão executados na implementação.

## Operação e reversão

Se as métricas não chegarem, verificar a coleta de cada pod, as permissões e o acesso ao New Relic.

Se a integração causar problemas, restaurar a configuração anterior e desativar somente a coleta afetada,
preservando o atendimento da API e do Kong. Avisar a equipe e suspender os alertas afetados durante a manutenção.

## Pontos em aberto

1. Versões, edição, licença e charts do Kong e do Collector.
2. Reutilização da coleta geral ou Collector próprio; namespaces, labels e portas por ambiente.
3. Conta/região New Relic, responsável pela chave e orçamento.
4. Limites de recursos, impacto aceitável, janelas, severidades e destinatários dos alertas.
5. Responsáveis pelas tarefas e repositório de dashboards e alertas.
6. Alinhamento entre `docs/RFC` e `docs/rfcs`, usada nos rascunhos de outras branches.

Após a discussão, atualizar o status e as tarefas e registrar em ADR as decisões permanentes.

## Referências

Consultadas em **18/12/2026**. Validar parâmetros na versão adotada.

- [OpenTelemetry no Kong](https://developer.konghq.com/plugins/opentelemetry/) e [Gateway Enterprise 3.13](https://konghq.com/blog/product-releases/kong-gateway-3-13).
- [Plugin Prometheus do Kong](https://developer.konghq.com/plugins/prometheus/).
- [Receiver Prometheus do Collector](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/main/receiver/prometheusreceiver/README.md).
- [Configuração do Collector](https://opentelemetry.io/docs/collector/configuration/).
- [Ingestão OTLP](https://docs.newrelic.com/docs/opentelemetry/best-practices/opentelemetry-otlp/) e [mapeamento de métricas no New Relic](https://docs.newrelic.com/docs/opentelemetry/best-practices/opentelemetry-best-practices-metrics/).
- [Notificações no New Relic](https://docs.newrelic.com/docs/alerts/get-notified/intro-notifications/).

Rascunhos relacionados, ainda sujeitos à aprovação:

- `origin/docs/rfc-kong-gateway`: `docs/rfcs/RFC-001-estrategia-kong-gateway.md`.
- `origin/docs/rfc-new-relic`: `docs/rfcs/integracao-new-relic.md` e `docs/rfcs/tarefas-integracao-new-relic.md`.
