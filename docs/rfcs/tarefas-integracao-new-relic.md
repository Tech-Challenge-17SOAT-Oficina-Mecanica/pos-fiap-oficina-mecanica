# Tarefas de implementação da observabilidade

Plano vinculado à [RFC de integração New Relic](integracao-new-relic.md). Todas as tarefas estão pendentes. Responsáveis individuais serão definidos pela equipe. As decisões propostas dependem de aprovação conjunta das RFCs relacionadas.

## Preparação

| ID | Tarefa | Repositório ou responsável | Dependência | Critério de conclusão |
|---|---|---|---|---|
| OBS-01 | Aprovar os contratos entre Kong e Lambda | Principal e autenticação | Revisão das PRs #90 e #91 | Contrato documenta 400 para entrada inválida, 401 genérico para inexistente/inativo e validade proposta de uma hora. |
| OBS-02 | Alinhar promoção entre ambientes | Equipe, PRs #91 e #93 | Revisão conjunta | Ciclos da API e Lambda aprovados e documentados. |
| OBS-03 | Aprovar arquitetura de coleta | Principal e infraestrutura | RFC | Exportação direta ou Collector, integração CloudWatch para RDS, extensão de envio direto para Lambda e sua saída HTTPS definidos. |
| OBS-04 | Preparar conta e Secrets | Plataforma | OBS-03 | Conta, região, ambientes, acessos e credenciais de ingestão configurados. |
| OBS-05 | Definir atributos e política de dados | Principal | RFC | Serviço, versão, ambiente e correlação padronizados. CPF mesmo mascarado, tokens, senhas e payloads excluídos. |

## Instrumentação e coleta

| ID | Tarefa | Repositório | Dependência | Critério de conclusão |
|---|---|---|---|---|
| OBS-06 | Instrumentar HTTP da API | pos-fiap-oficina-mecanica | OBS-03 a OBS-05 | Rotas, duração, erros e spans disponíveis no New Relic. |
| OBS-07 | Instrumentar banco e chamadas externas | pos-fiap-oficina-mecanica | OBS-06 | Spans associados à requisição, sem parâmetros SQL ou dados sensíveis. |
| OBS-08 | Estruturar e correlacionar logs | pos-fiap-oficina-mecanica | OBS-05 e OBS-06 | Logs JSON pesquisáveis por correlationId e trace_id quando disponível. |
| OBS-09 | Configurar coleta Kubernetes | infra-oficina-k8s | OBS-04 | CPU, memória, estado, reinícios e eventos coletados com limites de recursos. |
| OBS-10 | Encaminhar logs de workloads | infra-oficina-k8s | OBS-05 e OBS-09 | Fontes selecionadas, filtros e identificação de ambiente validados. |
| OBS-11 | Instrumentar Kong e propagação | infra-oficina-k8s e principal | OBS-03 a OBS-06 | Versão compatível, logs correlacionados e contexto W3C propagado à API e ao evento Lambda. |
| OBS-11M | Integrar métricas do Kong conforme PR #94 | infra-oficina-k8s e plataforma | OBS-03, OBS-04 e implantação do Kong | KOT-01 a KOT-05 validadas. Plugin Prometheus consultado pelo Collector por pod, uma coleta por alvo, `/metrics` interno e envio OTLP/HTTP com TLS ao New Relic. |
| OBS-12 | Integrar observabilidade da Lambda | app-lambda-oficina-auth | OBS-01, OBS-03 a OBS-05 e OBS-11 | Logs e traces enviados diretamente ao New Relic por extensão compatível, com saída HTTPS validada e cobertura de métricas de plataforma documentada. Campo CPF ausente. |
| OBS-13 | Integrar métricas do RDS PostgreSQL 16 | infra-oficina-db e plataforma | OBS-03 e OBS-04 | Instância e ambiente identificados, com CPU, memória disponível, conexões, armazenamento livre, latência e IOPS coletados via CloudWatch conforme suporte. |
| OBS-14 | Configurar monitor externo | Plataforma e infra-oficina-k8s | OBS-04 e entrada HTTPS do Kong | Monitor GET /health com frequência, localização, timeout e alerta aprovados. Falha e recuperação demonstradas. |

## Dashboards e operação

| ID | Tarefa | Responsável | Dependência | Critério de conclusão |
|---|---|---|---|---|
| OBS-15 | Emitir indicadores de OS | Principal e produto | OBS-05 e OBS-06 | Volume diário, permanência por status, tempo total e falhas definidos e reconciliados com amostra do banco. |
| OBS-16 | Criar dashboard técnico | Plataforma | OBS-06 a OBS-14 | Visão por serviço, ambiente e versão com erros, latência, recursos e disponibilidade. |
| OBS-17 | Criar dashboard da oficina | Principal e produto | OBS-15 | Fórmulas, unidades, períodos e fuso explicitados nos painéis. |
| OBS-18 | Configurar alertas e e-mail | Plataforma e responsáveis pelos serviços | OBS-14 e OBS-16 | Severidade, janelas e destinatários definidos, com notificação controlada recebida. Slack opcional. |
| OBS-19 | Validar segurança e resiliência | Todos | Instrumentação concluída | Inspeção confirma ausência de dados sensíveis. Falha de exportação permite continuidade da aplicação. |
| OBS-20 | Medir desempenho e ingestão | Principal e plataforma | OBS-19 | Comparação antes/depois aprovada e orçamento, amostragem e retenção definidos. |
| OBS-21 | Documentar operação e rollback | Cada repositório | OBS-18 a OBS-20 | Configuração, diagnóstico, rotação de credenciais e desativação reproduzíveis. Evidências anexadas. |

## Sequência de entrega

### Coordenação com as tarefas da PR #94

| Plano geral | Tarefas da PR #94 | Coordenação |
|---|---|---|
| OBS-03 e OBS-11M | KOT-01 a KOT-05 | Definir um caminho de coleta, habilitar o plugin, descobrir os pods e validar exportação, dimensões e unidades. |
| OBS-16 | KOT-06 | Incorporar o dashboard do gateway à visão técnica. |
| OBS-18 | KOT-07 | Compartilhar regras e destinatários dos alertas do gateway. |
| OBS-19 e OBS-20 | KOT-08 | Reaproveitar evidências de múltiplas réplicas, carga, interrupções e impacto. |
| OBS-21 | KOT-09 | Integrar documentação, promoção e rollback da coleta. |

A OBS-11 cobre tracing e propagação. A OBS-11M coordena a entrega de métricas descrita pela PR #94. As evidências de uma coleta são compartilhadas entre os planos.

1. Resolver decisões e preparar o acesso, OBS-01 a OBS-05.
2. Validar uma rota da API até o New Relic, OBS-06, e expandir a coleta.
3. Concluir correlação, infraestrutura e monitor externo, OBS-07 a OBS-14.
4. Entregar indicadores, dashboards e alertas, OBS-15 a OBS-18.
5. Validar a operação e registrar evidências, OBS-19 a OBS-21.

Se aprovado, o Collector será incluído na OBS-03 e instalado pela OBS-09. A evidência dos traces deverá distinguir login e consultas posteriores, que são requisições diferentes. Testes em PostgreSQL temporário serão complementados por validação no RDS.
