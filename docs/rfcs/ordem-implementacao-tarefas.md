# Ordem de implementação das tarefas

**Data:** 29/12/2026

Este documento junta, em uma ordem só, as tarefas dos cinco planos já mergeados na `main`: Kong, Lambda, integração do
Kong com a Lambda, observabilidade e métricas do Kong. São 73 tarefas desses planos, mais 9 tarefas novas (GER) que
cobrem o que o enunciado pede e nenhum plano tinha, e 7 decisões do grupo (DEC). Os responsáveis serão definidos pela
equipe.

## Como ler

- Cada tarefa pode começar assim que as tarefas da coluna **Depende de** terminarem. Uma etapa não precisa acabar
  inteira para a próxima começar.
- Tarefas da mesma etapa podem ser feitas ao mesmo tempo, por pessoas diferentes.
- A coluna **Libera** mostra quais tarefas ficam destravadas quando aquela termina.
- **DEC** são decisões do grupo. **GER** são tarefas novas, descritas mais abaixo.

## Resumo das etapas

| Etapa | O que acontece | Principais tarefas |
| --- | --- | --- |
| 0 | Decisões e preparação | DEC-05 a DEC-07, KOT-01, OBS-03, GER-01 |
| 1 | Bases que não dependem umas das outras | KONG-02, KONG-03, KONG-07, KONG-08, LAMBDA-01 a 04, GER-03, OBS-04 |
| 2 | Kong no ar, função publicada e primeira coleta | KONG-04, KONG-09, INT-02, LAMBDA-05 a 09, OBS-06 a 10 |
| 3 | Regras do Kong e caminho das métricas | KONG-10 a 14, KONG-18, KOT-03 a 05, OBS-11, OBS-14 |
| 4 | Ligar o Kong à Lambda | INT-04 a INT-10, monitoramento da Lambda, KONG-05 |
| 5 | Painéis e alertas | KOT-06, OBS-16 a 18 |
| 6 | Testes e validação | INT-11, INT-12, OBS-19, teste de carga, KONG-20 |
| 7 | Documentação e entrega | KONG-21, INT-13, KOT-09, OBS-21, GER-05 a GER-09 |

## Visão geral

```mermaid
flowchart LR
    DEC["Etapa 0<br/>Decisões do grupo"]
    K1["KONG-01 + KOT-01<br/>versão do Kong"]
    O3["OBS-03<br/>arquitetura de coleta"]
    K3["KONG-03<br/>Kong instalado"]
    K9["KONG-09<br/>rotas no Kong"]
    KR["KONG-10 a 14 e 18<br/>regras do Kong"]
    L1["LAMBDA-01 a 07<br/>código da função"]
    G3["GER-03<br/>banco pronto para a Lambda"]
    L9["LAMBDA-08 e 09<br/>função publicada"]
    I2["INT-02<br/>o Kong aciona a função?"]
    I5["INT-04 e 05<br/>login por CPF pelo Kong"]
    I10["INT-06 a 10<br/>ajustes da integração"]
    I11["INT-11<br/>teste ponta a ponta"]
    O4["OBS-04<br/>conta do New Relic"]
    OC["OBS-06 a 15 e KOT-02 a 05<br/>coleta dos dados"]
    OD["OBS-16 a 18 e KOT-06<br/>painéis e alertas"]
    T["Teste de carga<br/>KOT-08, KONG-19 e OBS-20"]
    K20["KONG-20<br/>lista de validação"]
    ENT["GER-05 a 09<br/>documentação, vídeo e PDF"]

    DEC --> K3
    K1 --> K3
    K3 --> K9
    K9 --> KR
    K3 --> I2
    I2 --> I5
    L1 --> L9
    G3 --> L9
    L9 --> I5
    K9 --> I5
    I5 --> I10
    KR --> I10
    I10 --> I11
    O3 --> O4
    O4 --> OC
    K3 --> OC
    OC --> OD
    OD --> T
    I11 --> K20
    T --> K20
    K20 --> ENT
```

## Decisões do grupo (Etapa 0)

Estas decisões travam tarefas. As DEC-01 a DEC-04 já estão decididas. As DEC-05 a DEC-07 ainda precisam ser
resolvidas pelo grupo, de preferência numa reunião, antes de começar.

| ID | Decisão | Situação | Libera |
| --- | --- | --- | --- |
| DEC-01 | Um Kong para cada ambiente ou um só para homologação e produção | **Decidida:** um Kong por ambiente. Produção com pelo menos duas cópias e o endereço público. Homologação com uma cópia e sem endereço público, como a API de homologação hoje | KONG-03, INT-04 |
| DEC-02 | Formato das mensagens de erro do Kong | **Decidida:** os erros gerados pelo Kong mantêm o formato padrão dele (`{"message": "..."}`). A API e a Lambda continuam em Problem Details (D-03) | KONG-14, INT-06 |
| DEC-03 | Sites que podem chamar a API pelo navegador (CORS) e como fica o ambiente local, que não usa o Kong | **Decidida:** o Kong libera só o endereço do Swagger, se o grupo publicar o Swagger online. Sem Swagger publicado, nenhum site. O CORS da API fica ligado só no ambiente local, por configuração | KONG-12 |
| DEC-04 | Código de rastreio: só o `X-Correlation-ID` ou também o padrão W3C dos traces | **Decidida** na RFC de observabilidade: os dois, o `X-Correlation-ID` nos logs e o W3C nos traces | KONG-18, INT-10, OBS-08, OBS-11, LAMBDA-07 |
| DEC-05 | Como a Lambda envia dados ao New Relic: pelo CloudWatch (LAMBDA-10) ou direto da função (OBS-12). A LAMBDA-08 deixa a função numa rede que só alcança o banco | Proposta: pelo CloudWatch, que funciona sem abrir a rede da função | LAMBDA-08, LAMBDA-10, OBS-12 |
| DEC-06 | Notificações serverless: o desafio cita, mas os requisitos obrigatórios não pedem | Proposta: registrar que ficam fora do escopo | — |
| DEC-07 | Responsáveis por cada tarefa | Proposta: ver a sugestão por trilha abaixo | Todas |

### Sugestão de dono por trilha

A sugestão segue quem escreveu cada plano. A equipe confirma.

| Trilha | Tarefas | Sugestão |
| --- | --- | --- |
| Kong | KONG | Lazaro |
| Lambda | LAMBDA | João |
| Integração | INT | João e Lazaro |
| Observabilidade | OBS | Carlos |
| Métricas do Kong | KOT | Helena |
| Banco, documentação e entrega | GER | A definir |

## Tarefas repetidas: como tratar

Alguns planos têm tarefas para a mesma coisa. Para não fazer o trabalho duas vezes:

| Assunto | Como fazer | Tarefas envolvidas |
| --- | --- | --- |
| Versão do Kong | A KONG-01 já escolheu a 3.9.5. A KOT-01 parte dessa versão para fixar o pacote de instalação e o Collector | KONG-01 e KOT-01 |
| Métricas do Kong no New Relic | Seguir a KOT-02 a KOT-05. Ao terminar, marcar também a KONG-17 e a OBS-11M. Os traces do Kong ficam com a OBS-11 | KONG-17, OBS-11M, KOT-02 a KOT-05 |
| Teste de carga | Uma rodada só, registrada na KOT-08, cumprindo também as listas da KONG-19 e da OBS-20 | KONG-19, KOT-08, OBS-20 |
| Alertas | Todos configurados na OBS-18, incluindo os da KOT-07 e os da LAMBDA-10 | OBS-18, KOT-07, LAMBDA-10 |
| Contratos do Kong e da Lambda | Uma conversa só. A maior parte já foi alinhada nas RFCs | INT-01 e OBS-01 |
| Código de rastreio | Nesta ordem: KONG-18, INT-10 e OBS-11 | KONG-18, INT-10, OBS-11, LAMBDA-07 |
| Monitoramento da Lambda | Fazer só a forma escolhida na DEC-05 | LAMBDA-10 e OBS-12 |

## Ordem detalhada

### Etapa 0 – Decisões e preparação

| ID | Tarefa | Trilha | Depende de | Libera |
| --- | --- | --- | --- | --- |
| DEC-05 a DEC-07 | Decisões do grupo que ainda faltam | Equipe | — | Ver a tabela de decisões |
| KONG-01 | Escolher a versão do Kong (feita: 3.9.5) | Kong | — | KONG-03 |
| KOT-01 | Confirmar as versões e o caminho de coleta das métricas | Métricas | KONG-01 | KOT-02 |
| INT-01 + OBS-01 | Alinhar os contratos do Kong e da Lambda | Integração e Observabilidade | — | OBS-12 |
| OBS-02 | Alinhar a promoção entre ambientes | Observabilidade | — | — |
| OBS-03 | Aprovar a arquitetura de coleta | Observabilidade | — | OBS-04, OBS-06, OBS-11, OBS-12, OBS-13 |
| OBS-05 | Definir os atributos e a política de dados | Observabilidade | — | OBS-06, OBS-08, OBS-10, OBS-11, OBS-12, OBS-15 |
| GER-01 | Adicionar o usuário `soat-architecture` aos 4 repositórios | Entrega | — | GER-09 |
| GER-02 | Corrigir os documentos de tarefas | Integração e Lambda | — | — |

A KONG-01 escolheu o Kong Gateway 3.9.5, na edição gratuita. É a última linha sem licença paga e tem todos os plugins
que os planos usam. As métricas vão pelo plugin Prometheus com o Collector, como na KOT, e os traces vão pelo plugin
OpenTelemetry.

### Etapa 1 – Bases

Nada aqui depende de outra tarefa da mesma etapa, exceto a LAMBDA-02 a 04, que esperam a LAMBDA-01.

| ID | Tarefa | Trilha | Depende de | Libera |
| --- | --- | --- | --- | --- |
| KONG-02 | Gerar o certificado do HTTPS | Kong | — | KONG-04 |
| KONG-03 | Instalar o Kong no cluster | Kong | KONG-01, DEC-01 | KONG-04, KONG-09, INT-02, KOT-02, OBS-11 |
| KONG-07 | Informar o emissor nos tokens da equipe | Kong (API) | — | KONG-10 |
| KONG-08 | Aceitar o token do cliente sem uma OS fixa | Kong (API) | — | INT-11 |
| LAMBDA-01 | Terminar o repositório `app-lambda-oficina-auth` (já começou) | Lambda | — | LAMBDA-02, LAMBDA-03, LAMBDA-04, LAMBDA-08 |
| LAMBDA-02 | Validação e normalização do CPF | Lambda | LAMBDA-01 | LAMBDA-05 |
| LAMBDA-03 | Consulta do cliente no banco | Lambda | LAMBDA-01 | LAMBDA-05 |
| LAMBDA-04 | Geração do JWT | Lambda | LAMBDA-01 | LAMBDA-05 |
| GER-03 | Preparar o banco para a Lambda | Banco | — | LAMBDA-08 |
| GER-04 | Revisar a justificativa do banco e o modelo de dados | Banco | — | GER-09 |
| OBS-04 | Preparar a conta e os Secrets do New Relic | Observabilidade | OBS-03 | OBS-06, OBS-09, OBS-13, OBS-14, KOT-04 |

### Etapa 2 – Kong no ar, função publicada e primeira coleta

| ID | Tarefa | Trilha | Depende de | Libera |
| --- | --- | --- | --- | --- |
| KONG-04 | Ativar o HTTPS | Kong | KONG-02, KONG-03 | KONG-05, OBS-14 |
| KONG-09 | Cadastrar as rotas da API no Kong | Kong | KONG-03 | KONG-05, KONG-10, KONG-12, KONG-13, KONG-14, KONG-18, INT-05 |
| INT-02 | Testar se o Kong consegue acionar a função | Integração | KONG-03 | INT-03, INT-04 |
| INT-03 | Adotar o plano B (só se a INT-02 falhar) | Integração | INT-02 | INT-04 |
| KOT-02 | Habilitar as métricas do Kong e proteger o endereço delas | Métricas | KOT-01, KONG-03 | KOT-03 |
| LAMBDA-05 | Caso de uso "autenticar cliente" | Lambda | LAMBDA-02, LAMBDA-03, LAMBDA-04 | LAMBDA-06 |
| LAMBDA-06 | Contrato HTTP e tratamento de erros | Lambda | LAMBDA-05 | LAMBDA-07 |
| LAMBDA-07 | Logs estruturados | Lambda | LAMBDA-06, DEC-04 | LAMBDA-10 ou OBS-12 |
| LAMBDA-08 | Infraestrutura da função com Terraform | Lambda | LAMBDA-01, GER-03, DEC-05 | LAMBDA-09 |
| LAMBDA-09 | Pipeline de CI/CD com deploy automático | Lambda | LAMBDA-08 | LAMBDA-10, LAMBDA-11, INT-04, OBS-12 |
| OBS-06 | Instrumentar o HTTP da API | Observabilidade | OBS-03, OBS-04, OBS-05 | OBS-07, OBS-08, OBS-11, OBS-15, OBS-16 |
| OBS-07 | Instrumentar o banco e as chamadas externas | Observabilidade | OBS-06 | OBS-16 |
| OBS-08 | Estruturar e correlacionar os logs | Observabilidade | OBS-05, OBS-06, DEC-04 | OBS-16 |
| OBS-09 | Configurar a coleta do Kubernetes | Observabilidade | OBS-04 | OBS-10, OBS-16 |
| OBS-10 | Encaminhar os logs dos serviços do cluster | Observabilidade | OBS-05, OBS-09 | OBS-16 |
| OBS-13 | Integrar as métricas do RDS | Observabilidade | OBS-03, OBS-04 | OBS-16 |

### Etapa 3 – Regras do Kong e caminho das métricas

| ID | Tarefa | Trilha | Depende de | Libera |
| --- | --- | --- | --- | --- |
| KONG-10 | Conferir os tokens no Kong | Kong | KONG-07, KONG-09 | KONG-11, INT-08 |
| KONG-11 | Limitar o token do cliente às rotas de cliente | Kong | KONG-10 | INT-08 |
| KONG-12 | Passar o CORS da API para o Kong | Kong | KONG-09, DEC-03 | KONG-20 |
| KONG-13 | Configurar os limites de chamadas | Kong | KONG-09 | INT-07, teste de carga |
| KONG-14 | Configurar os erros do Kong | Kong | KONG-09, DEC-02 | INT-06 |
| KONG-18 | Gerar o código de rastreio no Kong | Kong | KONG-09, DEC-04 | INT-10, OBS-11 |
| KOT-03 | Implantar o Collector e encontrar os pods do Kong | Métricas | KOT-02 | KOT-04 |
| KOT-04 | Configurar o envio ao New Relic e os Secrets | Métricas | KOT-03, OBS-04 | KOT-05 |
| KOT-05 | Validar as métricas recebidas. Ao terminar, marcar também a KONG-17 e a OBS-11M | Métricas | KOT-04 | KOT-06, teste de carga |
| OBS-11 | Instrumentar o Kong e a propagação do rastreio | Observabilidade | OBS-03 a OBS-06, KONG-03, KONG-18 | OBS-12, OBS-16 |
| OBS-14 | Configurar o monitor externo | Observabilidade | OBS-04, KONG-04 | OBS-16, OBS-18 |
| OBS-15 | Emitir os indicadores de OS | Observabilidade | OBS-05, OBS-06 | OBS-17 |

### Etapa 4 – Ligar o Kong à Lambda

| ID | Tarefa | Trilha | Depende de | Libera |
| --- | --- | --- | --- | --- |
| INT-04 | Ligar cada ambiente à sua função | Integração | INT-02 ou INT-03, LAMBDA-09, DEC-01 | INT-05 |
| INT-05 | Criar a rota de login por CPF ligada à função | Integração | INT-04, KONG-09 | INT-06, INT-07, INT-08, INT-10, INT-11 |
| INT-06 | Configurar o tempo de espera e as falhas da chamada | Integração | INT-05, KONG-14 | INT-11 |
| INT-07 | Aplicar o limite de tentativas antes de acionar a função | Integração | INT-05, KONG-13 | INT-11 |
| INT-08 | Aceitar no Kong o token gerado pela função | Integração | INT-05, KONG-10, KONG-11 | INT-09, INT-11 |
| INT-09 | Alinhar a chave secreta dos tokens nos três lados | Integração | INT-08 | INT-11 |
| INT-10 | Levar o código de rastreio até a função | Integração | INT-05, KONG-18 | INT-11 |
| LAMBDA-10 ou OBS-12 | Monitoramento da Lambda, na forma escolhida na DEC-05 | Lambda ou Observabilidade | LAMBDA-07, LAMBDA-09. Para a OBS-12, também OBS-01, OBS-03 a OBS-05 e OBS-11 | OBS-16 |
| LAMBDA-11 | README e coleção Postman | Lambda | LAMBDA-09 | GER-09 |
| KONG-05 | Tirar o endereço público da API | Kong | KONG-04, KONG-09 | KONG-20 |

A KONG-05 pode começar logo depois da KONG-04 e da KONG-09. A sugestão é esperar a KONG-10, a KONG-11 e a INT-05, para
ninguém perder o acesso à API no meio do trabalho.

### Etapa 5 – Painéis e alertas

| ID | Tarefa | Trilha | Depende de | Libera |
| --- | --- | --- | --- | --- |
| KOT-06 | Criar o painel do Kong | Métricas | KOT-05 | OBS-16, OBS-18, teste de carga |
| OBS-16 | Criar o painel técnico | Observabilidade | OBS-06 a OBS-14, monitoramento da Lambda, KOT-06 | OBS-18 |
| OBS-17 | Criar o painel da oficina | Observabilidade | OBS-15 | GER-08 |
| OBS-18 + KOT-07 | Configurar os alertas e o e-mail, incluindo os da KOT-07 e os da LAMBDA-10 | Observabilidade e Métricas | OBS-14, OBS-16, KOT-06 | Teste de carga, KOT-09, OBS-21 |

### Etapa 6 – Testes e validação

| ID | Tarefa | Trilha | Depende de | Libera |
| --- | --- | --- | --- | --- |
| INT-11 | Rodar o teste ponta a ponta | Integração | INT-05 a INT-10, KONG-08 | INT-12, INT-13, KONG-20 |
| INT-12 | Testar o login pelo Kong após cada deploy | Integração | INT-11 | KONG-20 |
| OBS-19 | Validar a segurança e a resiliência | Observabilidade | OBS-06 a OBS-14 e monitoramento da Lambda | Teste de carga |
| KOT-08 + KONG-19 + OBS-20 | Rodar o teste de carga, uma rodada só para os três | Todos | KONG-13, KOT-05, KOT-06, OBS-18, OBS-19 | KONG-20, KOT-09, OBS-21 |
| KONG-20 | Conferir a lista de validação | Equipe | KONG-04 a KONG-19, tarefas INT | KONG-21, GER-08 |

### Etapa 7 – Documentação e entrega

| ID | Tarefa | Trilha | Depende de | Libera |
| --- | --- | --- | --- | --- |
| KONG-21 | Registrar as decisões finais | Kong | KONG-20 | GER-07 |
| INT-13 | Documentar a integração | Integração | INT-11 | GER-07 |
| KOT-09 | Documentar a operação e a reversão das métricas | Métricas | OBS-18 + KOT-07, teste de carga | GER-07 |
| OBS-21 | Documentar a operação e a reversão da observabilidade | Observabilidade | OBS-18, OBS-19, teste de carga | GER-07 |
| GER-05 | Diagramas de sequência | Documentação | INT-11 (pode começar antes) | GER-09 |
| GER-06 | Diagrama de componentes | Documentação | KONG-20, OBS-18 (pode começar antes) | GER-07, GER-09 |
| GER-07 | Conferir o README de cada repositório | Documentação | KONG-21, INT-13, KOT-09, OBS-21, GER-06 | GER-09 |
| GER-08 | Gravar o vídeo de demonstração | Equipe | KONG-20, INT-11, OBS-17, OBS-18 | GER-09 |
| GER-09 | Montar o PDF de entrega | Equipe | GER-01, GER-04 a GER-08, LAMBDA-11 | — |

## Tarefas novas

Estas tarefas não estão em nenhum plano. Elas cobrem o que o enunciado pede e ainda não tinha dono.

### GER-01 – Adicionar o usuário `soat-architecture` aos repositórios

**Onde:** os 4 repositórios · **Depende de:** nada

Hoje o usuário não está em nenhum dos 4 repositórios. A LAMBDA-01 cobre só o da Lambda.

- [ ] Adicionar o usuário em `pos-fiap-oficina-mecanica`, `infra-oficina-k8s`, `infra-oficina-db` e
  `app-lambda-oficina-auth`.
- [ ] Guardar a confirmação de cada um para o PDF de entrega.

**Critério de conclusão:** o usuário aparece como colaborador nos 4 repositórios.

### GER-02 – Corrigir os documentos de tarefas

**Onde:** `pos-fiap-oficina-mecanica` · **Depende de:** nada

- [ ] Resolver a pendência da RFC-004: a pasta `integracao-kong-lambda` cita um documento que foi apagado. Trazer o texto
  de volta ou tirar as referências que sobraram, na INT-03 e no critério da INT-11.
- [ ] Trocar a branch `homologacao` por `homolog` nas tarefas da Lambda (LAMBDA-01 e LAMBDA-09), como nos repositórios.
- [ ] Tirar da INT-04 o item que trata de um Kong único, já que cada ambiente terá o seu (DEC-01).
- [ ] Registrar nas tarefas repetidas qual é a oficial, conforme a seção "Tarefas repetidas".

**Critério de conclusão:** nenhum link quebrado, e os nomes batem com os repositórios.

### GER-03 – Preparar o banco para a Lambda

**Onde:** `infra-oficina-db` · **Depende de:** nada

A LAMBDA-03 e a LAMBDA-08 contam com isso, mas nenhuma tarefa fazia.

- [ ] Criar um usuário só de leitura para a Lambda, com acesso apenas ao que o login por CPF consulta.
- [ ] Liberar a conexão da Lambda com o banco, nos dois ambientes.
- [ ] Guardar a senha desse usuário fora do Git.
- [ ] Conferir se a busca do cliente pelo documento é rápida.

**Critério de conclusão:** a Lambda de cada ambiente conecta no banco com esse usuário e não consegue alterar dados.

### GER-04 – Revisar a justificativa do banco e o modelo de dados

**Onde:** `pos-fiap-oficina-mecanica` ou `infra-oficina-db` · **Depende de:** nada

Já existem o "Por que PostgreSQL", no README, e o diagrama ER, em [04-modelo-entidade-relacionamento.md](../04-modelo-entidade-relacionamento.md).

- [ ] Atualizar a justificativa da escolha para o PostgreSQL 16 no RDS.
- [ ] Atualizar o diagrama ER com as mudanças do modelo e explicar cada relacionamento.
- [ ] Registrar os ajustes feitos para garantir consistência e desempenho.

**Critério de conclusão:** o documento explica por que o banco foi escolhido e como as tabelas se relacionam, com o
diagrama atualizado.

### GER-05 – Diagramas de sequência

**Onde:** documentação · **Depende de:** INT-11 (pode começar antes, com base nas RFCs)

- [ ] Diagrama do login por CPF: cliente, Kong, Lambda, banco e o token de volta. A RFC-001 e a RFC-003 já têm uma
  versão.
- [ ] Diagrama da abertura de uma OS, do login da equipe até a OS criada.
- [ ] Conferir se os diagramas batem com o que foi implementado.

**Critério de conclusão:** os dois fluxos estão desenhados e iguais ao sistema rodando.

### GER-06 – Diagrama de componentes

**Onde:** documentação · **Depende de:** KONG-20 e OBS-18 (pode começar antes)

- [ ] Desenhar a visão geral: nuvem, Kong, API no cluster, Lambda, banco e New Relic.
- [ ] Mostrar os dois ambientes, homologação e produção.

**Critério de conclusão:** o diagrama mostra todos os componentes e como eles se ligam.

### GER-07 – Conferir o README de cada repositório

**Onde:** `pos-fiap-oficina-mecanica`, `infra-oficina-k8s` e `infra-oficina-db` · **Depende de:** KONG-21, INT-13,
KOT-09, OBS-21 e GER-06

O README da Lambda é a LAMBDA-11.

- [ ] Cada README tem propósito, tecnologias, como rodar e fazer deploy, diagrama do próprio repositório e link do
  Swagger ou da coleção.
- [ ] Incluir os links dos deploys ativos, quando houver.

**Critério de conclusão:** os 4 READMEs têm todos os itens.

### GER-08 – Gravar o vídeo de demonstração

**Onde:** equipe · **Depende de:** KONG-20, INT-11, OBS-17 e OBS-18

- [ ] Montar um roteiro de até 15 minutos.
- [ ] Mostrar o login por CPF, a pipeline rodando, o deploy automático, o uso das APIs protegidas, o painel do New Relic
  ao vivo e os logs e traces.
- [ ] Publicar no YouTube ou no Vimeo, como público ou não listado.

**Critério de conclusão:** o vídeo está publicado, mostra tudo da lista e tem até 15 minutos.

### GER-09 – Montar o PDF de entrega

**Onde:** equipe · **Depende de:** GER-01, GER-04 a GER-08 e LAMBDA-11

- [ ] Incluir os links dos 4 repositórios, do vídeo e das documentações.
- [ ] Incluir a confirmação do `soat-architecture` nos 4 repositórios.

**Critério de conclusão:** o PDF está enviado no portal.

## Pontos de atenção

- **Gargalo 1, KONG-03 (Kong instalado):** libera tarefas de quatro trilhas (Kong, Integração, Métricas e
  Observabilidade). A DEC-01 e a KONG-01 já foram decididas, então a KONG-03 já pode começar.
- **Gargalo 2, KONG-09 (rotas no Kong):** sozinha, libera sete tarefas.
- **OBS-03 e OBS-04:** abrem toda a observabilidade. Sem a conta do New Relic, nenhum dado chega lá.
- **INT-02:** é o maior risco técnico. Se o Kong não conseguir acionar a função, entra o plano B (INT-03), com mais
  trabalho. Vale fazer logo que o Kong estiver instalado.
- **LAMBDA-09 (função publicada):** sem ela, não há integração. A GER-03 vem antes, porque mudar o banco passa por PR e
  pipeline.
- **Caminho mais longo:** passa pelo Kong e termina na observabilidade. É KONG-01 → KONG-03 → KONG-09 → KONG-18 →
  OBS-11 → OBS-16 → OBS-18 → teste de carga → OBS-21 → GER-07 → GER-09. Qualquer atraso nessas tarefas atrasa a
  entrega.

## O que já está feito

Estes itens não precisam de tarefa:

- Os 4 repositórios existem, com `homolog` e `main` protegidas.
- O cluster e o banco no RDS são criados por Terraform, com pipeline.
- A API tem deploy automático em homologação e produção.
- A separação dos repositórios está feita. A ADR-005, que registra essa decisão, está em revisão na PR #99.
- O repositório da Lambda tem a estrutura inicial e a CI, que são parte da LAMBDA-01.

## Documentos de origem

| Plano | Arquivo |
| --- | --- |
| Kong | [implementacao-kong-gateway/tarefas.md](implementacao-kong-gateway/tarefas.md) |
| Lambda | [implementacao-aws-lambda/tarefas.md](implementacao-aws-lambda/tarefas.md) |
| Integração | [integracao-kong-lambda/tarefas.md](integracao-kong-lambda/tarefas.md) |
| Observabilidade | [integracao-new-relic/tarefas.md](integracao-new-relic/tarefas.md) |
| Métricas do Kong | [integracao-kong-opentelemetry/tarefas.md](integracao-kong-opentelemetry/tarefas.md) |
