# Tarefas da integração do Kong com OpenTelemetry

Plano vinculado à [RFC de integração de métricas do Kong com OpenTelemetry e New Relic](README.md).
Todas as tarefas estão pendentes. Os responsáveis individuais serão definidos pela equipe.

## Visão geral

| ID | Tarefa | Responsável proposto | Dependência |
| --- | --- | --- | --- |
| [KOT-01](#kot-01) | Confirmar versões, edição e caminho de coleta | Gateway e plataforma | Revisão desta RFC |
| [KOT-02](#kot-02) | Habilitar métricas do Kong e proteger o endpoint | `infra-oficina-k8s` | [KOT-01](#kot-01) e implantação do Kong |
| [KOT-03](#kot-03) | Implantar Collector e descoberta de pods | `infra-oficina-k8s` | [KOT-02](#kot-02) |
| [KOT-04](#kot-04) | Configurar exportação OTLP e Secrets | `infra-oficina-k8s` e plataforma | [KOT-03](#kot-03) e conta New Relic |
| [KOT-05](#kot-05) | Validar catálogo, dimensões e unidades | Gateway e API | [KOT-04](#kot-04) |
| [KOT-06](#kot-06) | Criar dashboard do gateway | Plataforma | [KOT-05](#kot-05) |
| [KOT-07](#kot-07) | Configurar alertas e e-mail | Plataforma e responsável operacional | [KOT-06](#kot-06) |
| [KOT-08](#kot-08) | Validar múltiplas réplicas, carga e interrupções | Gateway e API | [KOT-06](#kot-06) e [KOT-07](#kot-07) |
| [KOT-09](#kot-09) | Documentar operação, pipeline e reversão | `infra-oficina-k8s` e API | [KOT-07](#kot-07) e [KOT-08](#kot-08) |

<a id="kot-01"></a>

## KOT-01 — Confirmar versões, edição e caminho de coleta

**Status:** Pendente

**Responsável proposto:** Gateway e plataforma

**Responsável individual:** A definir pela equipe.

**Dependências:** Revisão desta RFC

### Objetivo

Definir versões e configurações compatíveis para implementar a coleta uma única vez, aproveitando a infraestrutura prevista pela equipe.

### Implementação técnica

1. Levantar a edição, a imagem e o modo de instalação do Kong, além das versões do chart e do Collector Contrib. Confirmar o plugin Prometheus e os componentes de coleta e envio necessários.
2. Verificar as condições de licença e fixar versões das imagens e charts na configuração versionada, sem usar `latest`.
3. Alinhar com a integração geral quem coleta as métricas do Kong. Se já houver coleta pela integração Kubernetes do New Relic, definir o reaproveitamento antes de instalar outro Collector.
4. Registrar namespaces, labels dos pods, porta de métricas e identificação de homologação e produção. Esses dados serão usados nas tarefas seguintes.

### Como validar

Conferir se as versões escolhidas contêm os plugins e componentes previstos e se a configuração é aceita pelas ferramentas dessas versões. Entregar um registro das versões, condições de uso e responsável por cada alvo de coleta.

### Critérios de aceite

- [ ] Imagens/charts fixados
- [ ] licença e plugins verificados
- [ ] definido um único caminho por indicador, sem duplicar coleta já prevista.

### Referência técnica

[Configuração do Collector](https://opentelemetry.io/docs/collector/configuration/) e [plugin Prometheus do Kong](https://developer.konghq.com/plugins/prometheus/).

<a id="kot-02"></a>

## KOT-02 — Habilitar métricas do Kong e proteger o endpoint

**Status:** Pendente

**Responsável proposto:** `infra-oficina-k8s`

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-01](#kot-01) e implantação do Kong

### Objetivo

Disponibilizar as medições de tráfego de cada pod do Kong para a coleta interna, incluindo respostas geradas pelo gateway.

### Implementação técnica

1. Habilitar o plugin Prometheus globalmente na configuração versionada do Kong, conforme a forma de instalação definida na KOT-01.
2. Ativar contagem por status e histogramas de latência. Na versão adotada, conferir parâmetros como `status_code_metrics` e `latency_metrics`; manter detalhamento por consumidor desabilitado.
3. Habilitar a Status API na porta interna acordada e disponibilizar seu `/metrics`. Não criar uma rota pública para esse endpoint nem expor a Admin API no balanceador.
4. Identificar os pods com os labels usados pela descoberta do Collector. Restringir o acesso à porta de métricas com os controles de rede suportados pelo cluster.

### Como validar

Gerar chamadas de sucesso, rejeição por autenticação e limite de chamadas em homologação. Consultar o `/metrics` de cada pod pela rede autorizada e conferir os contadores e histogramas. Verificar que os endpoints administrativos não são acessíveis pela entrada pública.

### Critérios de aceite

- [ ] Cada pod expõe os contadores e histogramas necessários
- [ ] `/metrics` e Admin API não ficam públicos.

### Referência técnica

[Configuração e métricas do plugin Prometheus](https://developer.konghq.com/plugins/prometheus/).

<a id="kot-03"></a>

## KOT-03 — Implantar Collector e descoberta de pods

**Status:** Pendente

**Responsável proposto:** `infra-oficina-k8s`

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-02](#kot-02)

### Objetivo

Instalar o Collector para encontrar todos os pods do Kong e buscar suas métricas periodicamente, sem coletar o mesmo alvo duas vezes.

### Implementação técnica

1. Versionar a configuração e os recursos Kubernetes do Collector: implantação, configurações, conta de serviço e permissões necessárias à descoberta dos pods.
2. Configurar o receiver Prometheus, componente que consulta o `/metrics`, com intervalo de 30 segundos e seleção por namespace, labels e porta definidos na KOT-01.
3. Usar os endereços dos pods como alvos, preservando a identidade de cada origem. Não usar somente o endereço balanceado de um Service.
4. Definir permissões mínimas de leitura e limites de CPU e memória. Conectar a coleta à sequência de processamento de métricas, com controle de memória e envio em lotes.
5. Começar com uma instância de coleta por ambiente e evitar sobreposição de alvos durante atualizações. O envio ao New Relic será configurado na KOT-04.

### Como validar

Validar o arquivo com o binário da versão fixada e conferir os alvos descobertos. Usar pelo menos dois pods do Kong, realizar um rollout e confirmar que novos pods entram na coleta e os removidos deixam de ser consultados, sem duplicação.

### Critérios de aceite

- [ ] Configuração validada na versão fixada
- [ ] RBAC e limites definidos
- [ ] todos os pods coletados uma vez, inclusive após rollout.

### Referência técnica

[Receiver Prometheus](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/main/receiver/prometheusreceiver/README.md) e [estrutura da configuração do Collector](https://opentelemetry.io/docs/collector/configuration/).

<a id="kot-04"></a>

## KOT-04 — Configurar exportação OTLP e Secrets

**Status:** Pendente

**Responsável proposto:** `infra-oficina-k8s` e plataforma

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-03](#kot-03) e conta New Relic

### Objetivo

Configurar o envio das métricas do Collector para a conta e o ambiente corretos no New Relic, protegendo a credencial de ingestão.

### Implementação técnica

1. Definir o endpoint OTLP da região da conta. Usar OTLP/HTTP com Protobuf e HTTPS, conferindo se o exporter da versão fixada espera uma URL base ou o caminho específico `/v1/metrics`.
2. Disponibilizar a chave de ingestão por Secret e referenciá-la na configuração do Collector para preencher o cabeçalho `api-key`. Não gravar seu valor em arquivos versionados.
3. Conectar o exporter, componente que envia os dados, ao processamento de métricas. Definir lotes, timeout, fila e retentativas limitadas, compatíveis com os limites do destino.
4. Validar DNS e saída HTTPS do ambiente. Registrar falhas de envio e autenticação sem imprimir a chave e sem tornar o atendimento da API dependente da exportação.

### Como validar

Gerar tráfego no Kong e localizar as métricas na conta correta, com o ambiente identificado. Em homologação, testar uma credencial inválida e uma interrupção de rede; confirmar diagnóstico visível, continuidade do gateway e retorno do envio após restaurar a configuração.

### Critérios de aceite

- [ ] HTTPS e autenticação funcionam
- [ ] dados chegam ao ambiente correto
- [ ] credencial ausente do Git e dos logs
- [ ] falha de autenticação é identificável.

### Referência técnica

[Requisitos de ingestão OTLP do New Relic](https://docs.newrelic.com/docs/opentelemetry/best-practices/opentelemetry-otlp/).

<a id="kot-05"></a>

## KOT-05 — Validar catálogo, dimensões e unidades

**Status:** Pendente

**Responsável proposto:** Gateway e API

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-04](#kot-04)

### Objetivo

Confirmar que os dados recebidos pelo New Relic representam corretamente as medições do Kong e podem ser usados em consultas confiáveis.

### Implementação técnica

1. Comparar amostras do `/metrics` com os dados recebidos no New Relic. Registrar um catálogo com nome na origem, nome no destino, tipo, unidade e dimensões disponíveis.
2. Validar os contadores de requisições e os histogramas de latência total, do Kong e do destino. Confirmar a conversão das distribuições antes de usar percentis nos painéis.
3. Conferir serviço, versão, ambiente e identidade de cada pod. Usar nomes estáveis de rotas e serviços e evitar misturar contadores de pods distintos.
4. Inspecionar as dimensões para excluir dados pessoais, credenciais, URLs completas e identificadores de cada requisição. Manter apenas o detalhamento necessário aos indicadores.

### Como validar

Enviar uma quantidade conhecida de chamadas e comparar seus incrementos por status, separando o tráfego de healthchecks. Reiniciar um pod para verificar o tratamento do reinício dos contadores. Entregar o catálogo e amostras sem dados sensíveis.

### Critérios de aceite

- [ ] Mapeamento origem/destino documentado
- [ ] contadores, histogramas, identidades dos pods e ausência de dados sensíveis conferidos.

### Referência técnica

[Mapeamento de métricas OTLP no New Relic](https://docs.newrelic.com/docs/opentelemetry/best-practices/opentelemetry-best-practices-metrics/).

<a id="kot-06"></a>

## KOT-06 — Criar dashboard do gateway

**Status:** Pendente

**Responsável proposto:** Plataforma

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-05](#kot-05)

### Objetivo

Criar uma visão do tráfego e da saúde do gateway que ajude a distinguir falhas e lentidão do Kong das falhas e lentidão dos destinos.

### Implementação técnica

1. Usar o catálogo validado na KOT-05 para escrever as consultas, sem assumir que os nomes e tipos recebidos são iguais aos expostos no Kong.
2. Criar os painéis do tópico 8 da proposta: volume, status, taxa de 5xx, latências total/do gateway/do destino e saúde da coleta.
3. Adicionar filtros por ambiente, serviço e rota, com unidade e período explícitos. Calcular volume pelos incrementos dos contadores e separar 401, 403 e 429 dos erros 5xx.
4. Calcular percentis a partir dos histogramas agregados, sem tirar a média dos percentis dos pods. Distinguir falta de tráfego de falta de coleta.
5. Salvar o link e uma definição ou procedimento que permita recriar o dashboard no repositório acordado pela equipe.

### Como validar

Gerar sucesso, erros e atraso controlado no destino e verificar os painéis correspondentes. Confirmar a separação entre ambientes, o total de múltiplos pods e o comportamento das consultas após reinício e em períodos sem tráfego.

### Critérios de aceite

- [ ] Painéis da seção 8 publicados
- [ ] consultas tratam reinícios, agregação de histogramas e ausência de tráfego.

### Referência técnica

[Tipos e conversão de métricas no New Relic](https://docs.newrelic.com/docs/opentelemetry/best-practices/opentelemetry-best-practices-metrics/).

<a id="kot-07"></a>

## KOT-07 — Configurar alertas e e-mail

**Status:** Pendente

**Responsável proposto:** Plataforma e responsável operacional

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-06](#kot-06)

### Objetivo

Notificar o responsável operacional quando houver aumento de erros, lentidão ou interrupção da coleta do gateway.

### Implementação técnica

1. Criar as condições de alerta para taxa de 5xx, p95 de latência e ausência de coleta, usando os indicadores já validados no dashboard.
2. Usar os valores do tópico 8 como referência inicial e aprovar limites, janelas, volume mínimo e severidades. Validar como o New Relic representará todas essas regras antes de ativá-las.
3. Configurar o workflow, fluxo que define quando e para quem notificar, e o destino de e-mail. Incluir serviço, ambiente e link para investigação na mensagem.
4. Configurar abertura e recuperação e distinguir perda de telemetria de ausência de requisições. Considerar manutenção e ambientes desligados para evitar alertas indevidos.
5. Conferir as condições da integração geral para não notificar duas vezes pelo mesmo problema.

### Como validar

Provocar as condições em homologação, aguardar as janelas configuradas e confirmar o recebimento dos e-mails. Restaurar o cenário e conferir a recuperação. Registrar destinatários, limites aprovados e evidências sem dados sensíveis.

### Critérios de aceite

- [ ] Janelas, volume mínimo, severidade e destinatários aprovados
- [ ] falha e recuperação notificadas em teste controlado.

### Referência técnica

[Workflows, destinos e notificações do New Relic](https://docs.newrelic.com/docs/alerts/get-notified/intro-notifications/).

<a id="kot-08"></a>

## KOT-08 — Validar múltiplas réplicas, carga e interrupções

**Status:** Pendente

**Responsável proposto:** Gateway e API

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-06](#kot-06) e [KOT-07](#kot-07)

### Objetivo

Comprovar que a coleta funciona com múltiplas réplicas e falhas e medir seu impacto antes de promover a configuração.

### Implementação técnica

1. Executar em homologação os cenários da seção “Validação e evidências” da proposta, usando os testes de carga da API como base para chamadas pela entrada do Kong.
2. Comparar a mesma carga antes e depois de habilitar a coleta, mantendo versões, recursos e duração equivalentes. Registrar latência, CPU, memória e volume ingerido.
3. Usar pelo menos dois pods do Kong e testar rollout e escala. Conferir contagem agregada, identificação das origens e ausência de duplicação.
4. Interromper o Collector e o acesso ao New Relic separadamente. Confirmar continuidade do atendimento, recursos limitados, diagnóstico da falha e retorno da coleta.
5. Conferir os alertas e a recuperação da KOT-07. Registrar lacunas observadas e aprovar limites de impacto e orçamento com a equipe.

### Como validar

Entregar um relatório curto com configuração, versões, ambiente, carga utilizada, resultados antes/depois e links das evidências. Indicar o resultado de cada cenário e os ajustes necessários; restaurar o ambiente após os testes.

### Critérios de aceite

- [ ] Cenários da seção de validação registrados, com comparação antes/depois e limites de impacto aprovados.

<a id="kot-09"></a>

## KOT-09 — Documentar operação, pipeline e reversão

**Status:** Pendente

**Responsável proposto:** `infra-oficina-k8s` e API

**Responsável individual:** A definir pela equipe.

**Dependências:** [KOT-07](#kot-07) e [KOT-08](#kot-08)

### Objetivo

Permitir que a equipe publique, investigue e desfaça a integração de forma reproduzível, sem depender do conhecimento de uma única pessoa.

### Implementação técnica

1. Versionar a configuração do Kong, do Collector e dos recursos de infraestrutura nos repositórios responsáveis. Documentar pré-requisitos e referências aos Secrets, sem seus valores.
2. Incluir na pipeline correspondente a validação dos arquivos e da configuração do Collector usando as versões fixadas. Aplicar mudanças por PR e promover a configuração validada em homologação.
3. Documentar a investigação do fluxo: `/metrics` de cada pod, descoberta dos alvos, processamento, envio, rede/autenticação e chegada ao New Relic. Incluir os links do dashboard e dos alertas.
4. Descrever como trocar a chave de ingestão e verificar o retorno do envio, sem expor a credencial em logs ou evidências.
5. Documentar como restaurar a configuração anterior ou desativar somente a coleta afetada. Preservar rotas, autenticação e componentes compartilhados e orientar o tratamento dos alertas durante a manutenção.

### Como validar

Conferir o guia com outra pessoa da equipe e exercitar a reversão em homologação. Vincular a PR de implementação, o resultado da pipeline e as evidências das KOT-07 e KOT-08, sem segredos.

### Critérios de aceite

- [ ] Configuração promovida por PR/CI/CD
- [ ] guia reproduzível com diagnóstico, rotação e rollback
- [ ] evidências sem segredos vinculadas à entrega.
