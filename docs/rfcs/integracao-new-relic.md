# RFC — Integração de observabilidade com New Relic

| Campo | Definição |
|---|---|
| Status | Proposta para discussão |
| Data | 14/12/2026 |
| Última revisão | 18/12/2026 |
| Projeto | Oficina Mecânica — Tech Challenge |
| Responsável | A definir |
| Revisores | Responsáveis pelos serviços e pela infraestrutura |

## 1. Contexto

A oficina possui uma API de negócio, um serviço de autenticação em AWS Lambda e repositórios dedicados à infraestrutura de Kubernetes e banco de dados.

Precisamos acompanhar a disponibilidade desses componentes, investigar falhas e identificar em qual etapa uma requisição apresenta lentidão. Também precisamos acompanhar indicadores do atendimento, como volume de Ordens de Serviço e tempo de permanência por status.

A proposta de observabilidade apresentada inclui aplicação no Kubernetes, Kong Gateway, Lambda e banco gerenciado, com centralização no New Relic e notificações por e-mail.

## 2. Objetivo

Implementar a integração dos componentes da oficina com o New Relic para disponibilizar:

- Métricas de aplicação e infraestrutura.
- Logs estruturados e pesquisáveis.
- Traces distribuídos das requisições.
- Dashboards técnicos e de negócio.
- Alertas com responsáveis e canais definidos.

## 3. Repositórios envolvidos

| Repositório | Responsabilidade |
|---|---|
| `pos-fiap-oficina-mecanica` | Instrumentação da API Go, logs estruturados, propagação de contexto e indicadores de negócio. |
| `app-lambda-oficina-auth` | Instrumentação da autenticação e coleta de duração, erros e traces das execuções. |
| `infra-oficina-k8s` | Configuração da coleta no cluster, instalação dos componentes necessários e referências aos Secrets. Instalação e configuração de coleta do Kong. As rotas e regras de acesso pertencem ao repositório da API, conforme a PR #90. |
| `infra-oficina-db` | Configuração da observabilidade do RDS e permissões necessárias à integração com a AWS, conforme a divisão de infraestrutura aprovada. |

A instalação do Kong pertence a `infra-oficina-k8s`, conforme a PR #90. O responsável pela integração compartilhada entre AWS e New Relic deverá ser confirmado antes da implementação.

## 4. Escopo

A implementação deverá abranger:

- API da oficina no Kubernetes.
- Kong Gateway como entrada da API, conforme a ADR-002.
- Lambda de autenticação.
- Nós, Pods e containers do cluster.
- Amazon RDS com PostgreSQL 16, conforme a ADR-001.
- Dashboards e alertas iniciais.
- Documentação de configuração, validação e desativação.

Domínio, certificados, mudanças nos fluxos de atendimento e migração de infraestrutura serão tratados em propostas próprias.

## 5. Arquitetura proposta

A coleta será definida por componente. A proposta inicial combina instrumentação das aplicações, integração Kubernetes e integração AWS.

```mermaid
flowchart LR
    API["API Go"] -->|OTLP| NR["New Relic"]
    KONG["Kong — plugin Prometheus"]
    COL["OpenTelemetry Collector"] -->|Consulta /metrics de cada pod| KONG
    KONG -->|Retorna métricas| COL
    COL -->|OTLP/HTTP com TLS| NR
    KONG -.->|Tracing OpenTelemetry, configuração própria| NR
    LAMBDA["Lambda Go"] --> EXT["Extensão New Relic"]
    EXT -->|HTTPS| NR
    K8S["Nós, Pods e containers"] --> KI["Integração Kubernetes"]
    KI --> NR
    DB["Amazon RDS PostgreSQL 16"] --> CW["CloudWatch"]
    CW --> AWSI["Integração AWS"]
    AWSI --> NR
    NR --> DASH["Dashboards técnicos e de negócio"]
    NR --> ALERT["Condições e workflows de alerta"]
    ALERT --> EMAIL["E-mail"]
    ALERT -. Opcional .-> SLACK["Slack"]
```

A existência de um trace único dependerá da propagação de contexto entre os componentes que efetivamente participarem da requisição.

O login Kong → Lambda → RDS e a consulta Kong → API → RDS são requisições distintas, com traces próprios. A emissão de um JWT não transfere o trace do login para consultas posteriores.

## 6. Estratégia de coleta

| Componente | Estratégia proposta | Dados esperados |
|---|---|---|
| API Go | OpenTelemetry com exportação OTLP | Requisições, erros, duração, chamadas externas e operações de banco. |
| Kong — métricas | Plugin Prometheus expõe `/metrics`, coletado pelo receiver Prometheus do OpenTelemetry Collector e exportado por OTLP/HTTP com TLS | Volume, erros e histogramas de latência, conforme catálogo da PR #94. |
| Kong — tracing | Plugin OpenTelemetry compatível com a versão instalada, com destino de exportação a validar | Spans do gateway e propagação de contexto. Logs seguem a configuração de coleta de workloads. |
| Lambda Go (`provided.al2023`) | Extensão New Relic compatível com o runtime, com envio direto HTTPS | Logs, resultado, duração e traces instrumentados. Validar separadamente a cobertura de métricas da plataforma, como throttling. |
| Kubernetes | Integração Kubernetes do New Relic | CPU, memória, estado dos workloads, reinícios, eventos e logs selecionados. |
| Amazon RDS PostgreSQL 16 | Integração AWS com métricas do CloudWatch no namespace `AWS/RDS` | CPU, memória disponível, conexões, armazenamento livre, latência e IOPS da instância, conforme disponibilidade da integração. |
| Indicadores de negócio | Instrumentação explícita na aplicação | OS criadas, transições de status e falhas dos fluxos selecionados. |

O New Relic oferece integração AWS por CloudWatch Metric Streams e por consulta periódica às APIs. A escolha será validada conforme permissões, custo e disponibilidade no AWS Academy. A documentação recomenda Metric Streams para as métricas compatíveis. [Integração AWS](https://docs.newrelic.com/docs/infrastructure/amazon-integrations/get-started/introduction-aws-integrations/).

A integração Kubernetes disponibiliza componentes para coleta de infraestrutura, eventos, logs e métricas Prometheus. A instalação deverá selecionar os componentes necessários para o escopo aprovado. [Integração Kubernetes](https://docs.newrelic.com/install/kubernetes/).

### Métricas do Kong — alinhamento com a PR #94

Adotar o fluxo plugin Prometheus → OpenTelemetry Collector → New Relic da [PR #94](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/pos-fiap-oficina-mecanica/pull/94). O Collector consulta `/metrics` de cada pod e envia as métricas ao New Relic por OTLP/HTTP com TLS e credencial de ingestão armazenada em Secret.

Descobrir todas as réplicas e atribuir cada alvo a uma única coleta, inclusive durante rollout e escala. Manter `/metrics` e a Admin API em acesso interno. Escolher entre reaproveitar a coleta existente e um Collector dedicado antes da instalação. Definir limites de recursos, retentativas, dimensões e volume de ingestão.

As tarefas KOT-01 a KOT-09 da PR #94 detalham a entrega das métricas, dashboard e alertas do gateway. O plano OBS referencia essas tarefas para coordenar a implementação. A validação de tracing verificará separadamente spans, contexto W3C e correlação de logs.

### 6.1 Aplicação e correlação

A API deverá propagar o contexto W3C Trace Context nas chamadas suportadas entre serviços.

O `X-Correlation-ID` proposto na PR #90 deverá ser propagado e registrado como `correlationId`, junto com `trace_id` e `span_id` quando disponíveis. A correlação de logs e o relacionamento entre spans precisam de validações separadas. Na invocação pelo plugin `aws-lambda`, validar o transporte de `traceparent` e `tracestate` no evento e sua extração pela função.

A Lambda enviará logs e traces diretamente ao New Relic por extensão compatível com Go e provided.al2023. A implementação deverá validar compatibilidade, filtragem, falhas de exportação, saída HTTPS da rede privada e seus custos. Esse caminho altera a proposta da PR #91 e exige alinhamento conjunto. CloudWatch permanece como fonte das métricas do RDS. A cobertura de métricas da plataforma Lambda, como throttling, deverá ser validada separadamente. [Extensão New Relic](https://github.com/newrelic/newrelic-lambda-extension).

Os spans deverão representar operações relevantes, como recebimento de requisição, execução de caso de uso, acesso ao banco e chamada externa. As rotas serão identificadas por seu padrão, como `/ordens-servico/{osId}`, evitando criar uma dimensão diferente para cada identificador.

Os logs deverão usar formato JSON e incluir, quando disponíveis:

| Campo | Finalidade |
|---|---|
| `timestamp` | Momento da ocorrência. |
| `level` | Severidade do registro. |
| `message` | Descrição do evento. |
| `service.name` | Identificação do serviço. |
| `service.version` | Versão da aplicação. |
| Ambiente | Identificação do ambiente de execução. |
| `trace_id` e `span_id` | Correlação com o trace. |

Os nomes finais dos atributos deverão seguir as convenções da instrumentação escolhida.

### 6.2 Banco de dados

A observabilidade do banco terá duas perspectivas:

- A instrumentação da API medirá a duração e os erros das operações realizadas pela aplicação.
- A integração AWS acompanhará a instância Amazon RDS PostgreSQL 16 de cada ambiente, conforme a configuração aprovada na ADR-001.

O monitoramento de consultas internas e estatísticas detalhadas do PostgreSQL será avaliado separadamente caso as métricas iniciais sejam insuficientes.

Identificar as métricas pela dimensão `DBInstanceIdentifier`, associando a instância ao ambiente. Acompanhar `CPUUtilization`, `FreeableMemory`, `DatabaseConnections`, `FreeStorageSpace`, `ReadLatency`, `WriteLatency`, `ReadIOPS` e `WriteIOPS`, conforme disponibilidade na integração. Definir alertas em relação à capacidade provisionada da instância. [Métricas do Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-metrics.html).

Separar o ambiente pela associação explícita entre serviço e instância de banco. A ADR-001 define capacidade fixa e Single-AZ. A coleta deverá confirmar a disponibilidade das métricas na classe e versão utilizadas.

## 7. Indicadores técnicos

| Indicador | Utilização |
|---|---|
| Volume de requisições | Acompanhar demanda por serviço e rota. |
| Taxa de respostas 5xx | Identificar falhas no atendimento das requisições. |
| Latência p50, p95 e p99 | Acompanhar distribuição e degradação do tempo de resposta. |
| Erros de dependências | Identificar falhas em banco e chamadas externas. |
| CPU e memória | Acompanhar consumo e saturação dos workloads. |
| Reinícios e réplicas indisponíveis | Identificar instabilidade da aplicação. |
| Duração, erros e throttling da Lambda | Acompanhar a execução da autenticação. |
| Conexões e armazenamento do RDS | Identificar pressão de recursos no banco. |

Erros de autenticação esperados, como credenciais inválidas, deverão ser diferenciados de falhas técnicas.

## 8. Indicadores de negócio

| Indicador | Definição proposta | Fonte |
|---|---|---|
| Volume diário de OS | Quantidade de criações concluídas com sucesso por dia. | Evento emitido após a persistência da OS. |
| Tempo de permanência por status | Intervalo entre a entrada em um status e a próxima transição. | Histórico de transições da OS. |
| Tempo total de atendimento | Intervalo entre criação e conclusão, conforme o marco de encerramento aprovado. | Histórico da OS. |
| Taxa de falha por operação | Execuções com falha técnica divididas pelo total de execuções da operação. | Instrumentação dos fluxos selecionados. |

O dia de negócio será calculado no fuso `America/Sao_Paulo`. Os registros de tempo deverão permitir conversão consistente entre ambientes.

Para tempo por status, a primeira versão considerará permanências encerradas. O tempo das OS ainda no status poderá ser exibido em indicador próprio.

Eventos de negócio deverão ser emitidos após a confirmação da operação. O desenho deverá considerar retries e duplicidade. Esses indicadores terão finalidade operacional, enquanto os dados persistidos continuarão sendo a referência para reconciliação.

## 9. Dashboards

### Dashboard técnico

Deverá apresentar:

- Saúde dos serviços e dependências.
- Volume, erros e latência por rota.
- Traces de requisições com falha ou lentidão.
- Consumo e estado dos workloads.
- Indicadores da Lambda e do RDS.

### Dashboard da oficina

Deverá apresentar:

- Volume diário de OS.
- Tempo médio por status.
- Tempo total de atendimento.
- Taxa de falhas dos fluxos selecionados.

Cada painel deverá indicar ambiente, período, unidade e definição do indicador.

## 10. Alertas e notificações

| Condição | Tratamento esperado |
|---|---|
| Indisponibilidade da API | Notificar o responsável operacional. |
| Aumento sustentado de respostas 5xx | Notificar com serviço, ambiente e acesso ao dashboard. |
| Degradação sustentada de latência | Notificar após comparação com o limite aprovado. |
| Réplicas indisponíveis ou reinícios recorrentes | Notificar com identificação do workload. |
| Falhas ou throttling da Lambda | Notificar o responsável pela autenticação. |
| Pressão de conexões ou armazenamento do RDS | Notificar o responsável pelo banco. |
| Ausência inesperada de telemetria | Investigar interrupção de coleta ou do serviço. |

E-mail será o canal inicial. Slack ficará como integração opcional.

Limiares, janelas de avaliação, severidade e responsáveis deverão ser definidos após uma coleta inicial de referência. Os alertas deverão evitar notificações repetidas para a mesma condição.

A configuração inicial deverá permitir validar o recebimento de pelo menos uma notificação controlada.

## 11. Segurança e tratamento de dados

Credenciais de ingestão deverão ser armazenadas em Secrets e disponibilizadas somente aos componentes que precisam delas. Credenciais usadas pelo Terraform deverão seguir o mecanismo de Secrets da pipeline.

A coleta deverá excluir:

- Senhas e hashes.
- Tokens JWT e cabeçalhos de autorização.
- Cookies de sessão.
- CPF/CNPJ e outros dados pessoais.
- Payloads completos de requisições e respostas.
- Valores de parâmetros SQL.

A revisão deverá incluir mensagens de erro, atributos dos spans e parâmetros de URL, pois eles também podem conter dados sensíveis.

A PR #91 exemplifica um campo `cpf` com os dois últimos dígitos. Para atender à política desta RFC, omitir esse campo da telemetria e revisar o exemplo em conjunto antes da implementação. Contabilizar resultados de autenticação por categoria, sem documento do cliente.

Identificadores individuais, como OS, cliente ou requisição, deverão ter uso controlado em logs e traces. Métricas deverão priorizar dimensões limitadas, como serviço, ambiente, rota e status.

## 12. Disponibilidade e desempenho

A exportação de telemetria deverá usar envio assíncrono, timeouts e filas limitadas.

Uma indisponibilidade do New Relic deverá permitir que a aplicação continue processando suas operações. A instrumentação deverá liberar recursos e tentar descarregar os dados pendentes durante o encerramento, respeitando o prazo de desligamento do serviço.

A validação comparará a mesma carga antes e depois da instrumentação, observando latência, CPU e memória. O limite aceitável de impacto será aprovado antes da ativação no ambiente compartilhado.

Amostragem de traces, frequência de coleta e volume de logs serão configuráveis.

## 13. Implantação

| Etapa | Entrega |
|---|---|
| 1. Preparação | Confirmar conta New Relic, região, permissões, ambientes e orçamento. |
| 2. API | Instrumentar uma rota e validar logs, métricas e traces. |
| 3. Kubernetes | Instalar e validar a coleta de workloads e logs selecionados. |
| 4. Autenticação e gateway | Instrumentar a Lambda e o Kong, conforme a arquitetura adotada, e validar propagação de contexto. |
| 5. Banco | Habilitar a coleta de métricas do RDS pela integração AWS escolhida. |
| 6. Negócio | Implementar e reconciliar os indicadores de OS. |
| 7. Operação | Publicar dashboards, testar alertas e documentar procedimentos. |

Cada etapa deverá possuir evidências de validação antes de avançar para a seguinte.

## 14. Critérios de aceite

- [ ] Os serviços aparecem identificados por nome, versão e ambiente.
- [ ] A API apresenta volume, latência e erros por rota.
- [ ] Uma requisição entre componentes apresenta contexto de tracing consistente.
- [ ] Logs de uma requisição podem ser localizados pelo identificador do trace.
- [ ] Os workloads do Kubernetes apresentam métricas e estado operacional.
- [ ] As métricas selecionadas da Lambda e do RDS chegam ao New Relic.
- [ ] As métricas RDS identificam a instância e o ambiente, incluindo capacidade provisionada e armazenamento livre.
- [ ] Os logs de Kong, API e Lambda permitem busca por `correlationId`, com validação separada dos traces distribuídos.
- [ ] Uma verificação externa pelo Kong detecta indisponibilidade da entrada pública, complementando `/health` e `/ready` internos.
- [ ] Os indicadores de negócio possuem definição e resultado reconciliado com uma amostra do banco.
- [ ] Uma falha controlada aparece com contexto suficiente para investigação.
- [ ] Uma condição controlada gera notificação no canal configurado.
- [ ] A revisão de telemetria confirma a exclusão dos dados sensíveis definidos.
- [ ] A interrupção da exportação permite a continuidade das operações da aplicação.
- [ ] O impacto de desempenho é medido e aprovado.
- [ ] Configuração, diagnóstico e desativação estão documentados.

## 15. Custos e limites

Antes da ativação, deverão ser estimados:

- Volume diário de logs, métricas, eventos e spans.
- Retenção e limites contratados no New Relic.
- Recursos consumidos pelos componentes de coleta no cluster.
- Custos AWS associados à integração escolhida.
- Permissões e restrições do AWS Academy.

A configuração deverá permitir reduzir volume por ambiente, filtrar fontes e ajustar amostragem. A mesma telemetria deverá ter uma fonte de coleta definida para evitar duplicação.

## 16. Alternativas consideradas

| Alternativa | Benefício | Limitação |
|---|---|---|
| OpenTelemetry na API | Padroniza a instrumentação e permite trocar o destino de exportação. | Exige instrumentação e configuração explícitas. |
| Agente APM nativo do New Relic | Oferece integração específica com a plataforma. | Introduz dependência do SDK e de suas convenções. |
| Exportação OTLP direta | Reduz os componentes necessários à implantação inicial. | Distribui configuração de exportação entre os serviços. |
| OpenTelemetry Collector | Centraliza processamento, filtros e exportação. | Acrescenta um componente operacional. |
| CloudWatch por Metric Streams | Envia métricas AWS para a plataforma de observabilidade. | Exige permissões, recursos AWS e avaliação de custo. |
| Consulta periódica às APIs AWS | Oferece outra forma de integrar métricas compatíveis. | Possui intervalo de coleta e consumo de chamadas de API. |
| Prometheus/OpenMetrics | Permite coletar métricas expostas pelos componentes. | Requer configuração dos endpoints e coleta complementar para logs e traces. |

A proposta inicial usa OpenTelemetry na API e integrações específicas para Kubernetes e AWS. A escolha entre exportação direta e Collector será concluída após a validação inicial.

## 17. Rollback

A instrumentação deverá permitir desabilitar a exportação por configuração. Caso haja impacto no serviço, a versão anterior poderá ser restaurada pela pipeline.

Os componentes de coleta instalados no cluster e as integrações AWS poderão ser desativados pelos respectivos mecanismos de infraestrutura. Alertas relacionados deverão ser ajustados durante a desativação.

## 18. Pontos em aberto

| Decisão | Responsável sugerido |
|---|---|
| Conta, região e plano New Relic | Responsável pela plataforma. |
| Compatibilidade da extensão New Relic, saída HTTPS e cobertura de métricas da Lambda Go | Responsável pela autenticação. |
| Versão do Kong e compatibilidade de sua instrumentação | Responsável pela arquitetura e Kubernetes. |
| Exportação direta ou OpenTelemetry Collector | Responsáveis pela aplicação e plataforma. |
| Metric Streams ou consulta periódica AWS | Responsável pela infraestrutura AWS. |
| Ambientes habilitados | Equipe do projeto. |
| Amostragem, retenção e orçamento | Responsáveis pela plataforma e operação. |
| Limiares e destinatários dos alertas | Responsáveis pelos serviços. |
| Marco final do tempo de atendimento e fluxos medidos | Responsável pelo produto. |
| Limite aceitável de impacto no desempenho | Responsáveis pela aplicação e arquitetura. |

Esta RFC consolida a proposta discutida. A implementação depende da confirmação das decisões em aberto e da verificação das versões e recursos efetivamente adotados nos quatro repositórios.

## 19. Compatibilidade com decisões e PRs relacionadas

O plano de execução está em [Tarefas de implementação](tarefas-integracao-new-relic.md).

### Ajustes adicionais para revisão conjunta

- **Contrato de autenticação:** adotar como proposta `400` para corpo ou CPF com formato inválido e `401` genérico para CPF válido inexistente ou cliente inativo, conforme a PR #91. A PR #90 precisa refletir essa distinção. A aprovação do contrato compete às duas propostas.
- **Validade do JWT:** propor uma hora, conforme a PR #91, encerrando a alternativa de 24 horas nos pontos em aberto da PR #90 após aprovação conjunta.
- **Dados sensíveis:** omitir o campo CPF dos logs, inclusive mascarado. Usar `correlationId`, identificadores de trace, resultado e duração para investigação. Revisar o exemplo da PR #91 antes da implementação.
- **Disponibilidade externa:** configurar um monitor HTTP no New Relic para `GET /health` pela entrada HTTPS do Kong. Propor frequência de um minuto, sujeita à disponibilidade e ao custo do plano. Definir localização, timeout e janela de alerta antes de ativar. Validar tanto falha externa quanto recuperação. As probes internas e o monitor externo precisam de evidências próprias.

Revisão realizada em 18/12/2026. As ADR-001, ADR-002 e ADR-003 da `main` definem AWS, Kong e New Relic. Esta RFC detalha a observabilidade dessas decisões e adota Amazon RDS PostgreSQL 16 conforme a ADR-001.

| Referência | Alinhamento e pendência |
|---|---|
| PR #90 — Kong | Instalação no repositório de Kubernetes, configuração de rotas no repositório da API e envio por OpenTelemetry. Usar `correlationId` junto aos identificadores de trace. Confirmar versão e transporte do contexto na invocação da Lambda. |
| PR #91 — Lambda | Sua proposta de logs via CloudWatch diverge do envio direto desta RFC. Alinhar extensão, saída HTTPS e cobertura das métricas de plataforma. Remover o CPF parcialmente mascarado do exemplo. CloudWatch permanece na coleta do RDS. |
| PRs #93, #96 e #98 — Deploy | A ADR-004 e a pipeline atuais usam `homolog` para homologação e `main` para produção, com aprovação da PR de promoção. Identificar telemetria por ambiente e versão. Alinhar a nomenclatura `homologacao` ainda usada na proposta da Lambda. |
| PR #85 — CI reutilizável | Build, testes e Terraform reutilizáveis são compatíveis com a proposta. PostgreSQL de teste não comprova compatibilidade operacional com RDS PostgreSQL 16. A Lambda terá de validar seu artefato e sua arquitetura na própria pipeline. |

O status atual do SonarQube deve ser conferido ao implementar a PR #93. A tabela dessa proposta o apresenta junto das verificações de PR, enquanto a documentação atual registra o workflow como desativado. Essa verificação não substitui o aceite de observabilidade.

As pendências acima devem ser resolvidas na revisão conjunta das propostas. A observabilidade registrará ambiente e versão independentemente do gatilho final de deploy escolhido.

### Atualização das referências de banco e infraestrutura

A PR #95, integrada à main, estabelece PostgreSQL 16 no Amazon RDS com capacidade fixa e Single-AZ. Métricas e alertas desta RFC seguem esse modelo, com CloudWatch para o banco e envio direto para a Lambda.

A PR #99 propõe a separação dos repositórios já iniciada pela PR #97. Coleta de infraestrutura pertence a infra-oficina-k8s, configuração do banco a infra-oficina-db e instrumentação da API ao repositório principal.

A PR #94 detalha métricas do Kong por plugin Prometheus e OpenTelemetry Collector. Na implementação, alinhar esse caminho com a coleta geral para evitar métricas duplicadas. O tracing do Kong precisa de validação própria.
