# RFC-001 – Estratégia de implementação do Kong Gateway

**Data:** 08/12/2026

**Status:** Aberta para comentários

**Decisão relacionada:** [ADR-002 – Utilizar o Kong como API Gateway](../adrs/ADR-002-kong-como-api-gateway.md)

## Resumo

Definir como o Kong vai funcionar como porta de entrada única da API na AWS. Ele confere os
tokens, protege as rotas do cliente com o login por CPF, limita o excesso de chamadas e envia
dados de monitoramento ao New Relic.

## Problema

Hoje a API fica exposta direto na internet, sem nenhum intermediário. Toda a segurança está no
código da API, não há limite para o número de chamadas e não dá para seguir uma mesma
requisição nos logs.

A Fase 3 pede três coisas que esse cenário não atende:

- um API Gateway como ponto de controle das chamadas;
- login do cliente por CPF, feito por uma função serverless que devolve um token;
- monitoramento de tempo de resposta, disponibilidade e erros, com logs que permitam seguir cada
  requisição.

A escolha da AWS ([ADR-001](../adrs/ADR-001-aws-como-provedora-de-nuvem.md)), do Kong
([ADR-002](../adrs/ADR-002-kong-como-api-gateway.md)) e do New Relic
([ADR-003](../adrs/ADR-003-new-relic-para-observabilidade.md)) já está registrada. Esta RFC detalha
o que a ADR-002 deixou para depois: quais tokens o Kong confere e como ele se organiza.

Ao preparar o login por CPF, encontramos quatro pontos no código atual que precisam de ajuste:

1. **O cliente veria dados de outros clientes.** A permissão que o token de cliente recebe para
   consultar a própria OS também libera a listagem de todas as OS, com nome e documento de todos
   os clientes.
2. **O token do CPF seria recusado na consulta.** Hoje a consulta espera um token ligado a uma OS
   específica, e o login por CPF identifica o cliente, não uma OS.
3. **O Kong recusaria os tokens da equipe.** Eles não dizem quem os emitiu (o campo `iss`), e o
   Kong precisa dessa informação para conferi-los.
4. **O navegador não consegue enviar um cabeçalho que a API exige.** A regra de CORS da API não
   inclui o `Idempotency-Key`, usado nas operações que movimentam estoque.

## Proposta técnica

### Escopo

Esta RFC cobre a instalação do Kong, as rotas, a conferência dos tokens, as proteções e o
monitoramento. Ficam para outros documentos os detalhes da integração com a Lambda, a construção
da Lambda e a preparação da API para o New Relic.

### Caminho de uma requisição

```mermaid
flowchart LR
    cliente["Cliente"] -->|HTTPS| nlb["Load balancer da AWS"]
    nlb --> kong["Kong"]
    kong -->|"login por CPF"| lambda["Lambda"]
    kong -->|"demais chamadas"| api["API da oficina"]
    lambda --> db[("Banco de dados")]
    api --> db
    kong -.->|monitoramento| nr["New Relic"]
    api -.->|monitoramento| nr
```

O load balancer da AWS continua recebendo o tráfego da internet, mas passa a entregar tudo ao
Kong. A API deixa de ter endereço público: só o Kong fala com ela.

Exemplo de um cliente que faz login por CPF e consulta a própria OS:

```mermaid
sequenceDiagram
    autonumber
    participant C as Cliente
    participant K as Kong
    participant L as Lambda
    participant DB as Banco de dados
    participant A as API
    C->>K: faz login com o CPF
    K->>L: repassa o pedido
    L->>DB: o cliente existe e está ativo?
    DB-->>L: sim
    L-->>K: token do cliente
    K-->>C: token do cliente
    C->>K: consulta a OS com o token
    K->>K: o token é válido e é de cliente?
    K->>A: repassa a consulta
    A->>A: a OS é deste cliente?
    A-->>K: dados da OS
    K-->>C: dados da OS
```

### Onde o Kong roda

O Kong roda no mesmo cluster Kubernetes (EKS) da API, instalado pelo pacote oficial, e a
configuração dele fica guardada no Git. Cada repositório cuida de uma parte:

| Repositório | Responsabilidade |
|---|---|
| `infra-oficina-k8s` | Instalar o Kong, o certificado do HTTPS e a escala automática |
| `pos-fiap-oficina-mecanica` | Definir as rotas e as regras de acesso da API |
| `app-lambda-oficina-auth` | A função de login por CPF |

Para não virar um ponto único de falha, o Kong roda com pelo menos duas cópias e escala sozinho
com o movimento, como a API. Homologação e produção ficam separadas no mesmo cluster, e se cada
uma terá o próprio Kong ainda está em aberto.

### Quem acessa o quê

| Rotas | Exemplos | Quem acessa |
|---|---|---|
| Públicas | Verificação de saúde, login da equipe e login por CPF | Qualquer pessoa, com limite de tentativas |
| Do cliente | Consultar a própria OS e o orçamento, aprovar ou recusar o orçamento | Cliente logado por CPF ou equipe |
| Da equipe | Todas as demais | Só a equipe |

O login por CPF ganha uma rota nova, `POST /autenticacao/cpf`, que responde no mesmo formato do
login atual.

### Como o token é conferido

Existem dois tipos de token: o da equipe, gerado pela API no login com e-mail e senha, e o do
cliente, gerado pela Lambda no login por CPF. A conferência acontece em duas etapas:

1. **No Kong:** o token precisa ser verdadeiro e estar dentro da validade. O Kong também identifica
   quem o emitiu e, com isso, sabe se ele é de cliente ou da equipe.
2. **Na API:** a API continua conferindo o que cada pessoa pode fazer e se a OS é do cliente.

Para isso, os tokens passam a informar quem os emitiu (ponto 3 do problema), e a consulta passa a
aceitar o token do cliente sem uma OS específica (ponto 2). O token do cliente vale por 1 hora e
só permite consultar as próprias OS e decidir sobre os orçamentos.

### Proteções

- **HTTPS:** as chamadas chegam criptografadas ao Kong, protegendo o CPF e o token no caminho,
  como define a ADR-002.
- **Rotas do cliente travadas no Kong:** o token do cliente só passa nas rotas de cliente. Isso
  resolve o ponto 1 do problema.
- **CPF protegido (LGPD):** o login responde a mesma mensagem para CPF inválido, inexistente ou de
  cliente inativo, para ninguém descobrir quais CPFs são clientes. CPF e token nunca aparecem nos
  logs.
- **CORS no Kong:** a regra que diz quais sites podem chamar a API pelo navegador passa da API
  para o Kong, já com o cabeçalho que faltava (ponto 4).
- **Limite de chamadas por endereço (IP):** quem passa do limite recebe um aviso para tentar mais
  tarde. Os valores iniciais serão ajustados no teste de carga:

| Rota | Limite inicial |
|---|---|
| Login por CPF | 5 por minuto |
| Login da equipe | 10 por minuto |
| Demais rotas | 300 por minuto |

### Integração com a Lambda

Como define a ADR-002, o Kong chama a Lambda diretamente pela AWS, sem que ela precise de endereço
público. O primeiro passo é testar se o AWS Academy dá essa permissão ao Kong. Os detalhes ficam
no documento próprio da integração.

### Erros

- Os erros da API continuam no formato combinado pelo grupo (decisão D-03).
- Os erros gerados pelo próprio Kong, como token inválido, acesso negado, excesso de chamadas ou
  API fora do ar, terão uma mensagem simples. O formato exato está em aberto.
- O Kong não repete pedidos que gravam dados, para não duplicar operações, e espera no máximo
  alguns segundos pela resposta da API.

### Monitoramento com o New Relic

Como define a ADR-003, o Kong envia os dados ao New Relic por OpenTelemetry. Cada requisição
recebe um código de rastreio (`X-Correlation-ID`), que acompanha a chamada até a API e aparece nos
logs. Com ele, dá para seguir o caminho completo de uma requisição.

| O PDF pede | Como atendemos |
|---|---|
| Tempo de resposta das APIs | Medido pelo Kong em cada rota |
| Disponibilidade | Verificação periódica da rota de saúde pelo New Relic |
| Erros nas integrações | Contagem de falhas por rota, incluindo o login por CPF |
| Logs com correlação | Código de rastreio nos logs do Kong e da API |
| Alertas | Muitas falhas, lentidão ou Kong fora do ar |

### Passos de implementação

1. Aprovar esta RFC.
2. Instalar o Kong no cluster, com HTTPS e escala automática.
3. Ajustar a API (pontos 2, 3 e 4) e configurar as rotas e as regras de acesso.
4. Ligar o login por CPF ao Kong.
5. Configurar o envio de dados, os painéis e os alertas no New Relic.
6. Registrar as decisões finais em ADRs.

### Como vamos validar

- [ ] A API só responde pelo Kong, e por HTTPS.
- [ ] Um token falso, vencido ou ausente é recusado, e um token válido passa.
- [ ] O login por CPF funciona para cliente ativo e dá a mesma resposta de erro nos outros casos.
- [ ] Com o token do CPF, o cliente vê a própria OS, mas não a de outro cliente nem a listagem
  geral.
- [ ] A 6ª tentativa de login por CPF no mesmo minuto é bloqueada.
- [ ] O navegador consegue chamar a API a partir dos sites permitidos.
- [ ] Uma mesma requisição aparece no New Relic, do Kong até a API.
- [ ] O teste de carga passa pelo Kong, e o Kong e a API escalam sozinhos.

## Impacto esperado

**Ganhos:**

- Uma porta de entrada única e protegida por HTTPS. A API e a Lambda deixam de ficar expostas.
- Chamadas sem token válido são barradas antes de chegar à API.
- Proteção contra excesso de chamadas e contra tentativas de adivinhar CPFs.
- O monitoramento pedido no PDF, com cada requisição rastreável do início ao fim.

**Custos e esforço:**

- Mais um componente para o time manter: atualizações, certificado e configuração.
- Três ajustes pequenos na API (pontos 2, 3 e 4).
- O Kong divide a capacidade das máquinas do cluster com a API.
- Os logs do Kong contam no limite gratuito do New Relic, de 100 GB por mês.
- O teste de carga sai de um único endereço, então precisa de um limite de chamadas mais alto.

**Riscos:**

| Risco | Como lidamos |
|---|---|
| Sem domínio próprio, o certificado do HTTPS não é reconhecido pelos navegadores | Decidir a forma do certificado (ponto em aberto) |
| O AWS Academy pode não permitir que o Kong chame a Lambda | Testar primeiro; há um plano B |
| A API, o Kong e a Lambda usam o mesmo segredo nos tokens: se vazar em um, vale nos três | Guardar o segredo só em locais protegidos e, no futuro, trocar por um modelo de chave pública |
| Se o Kong cair, ninguém acessa o sistema | Duas cópias, escala automática e alerta |

## Alternativas consideradas

**Gateway:** a escolha do Kong e a comparação com as alternativas estão na
[ADR-002](../adrs/ADR-002-kong-como-api-gateway.md).

**Onde conferir o token:**

| Alternativa | Por que foi descartada |
|---|---|
| Só no Kong | A API passaria a confiar em qualquer chamada vinda de dentro do cluster |
| Só na API | O gateway não protegeria nada, e o controle pedido no PDF ficaria só no código |

## Pontos em aberto

1. **Versão do Kong:** qual versão e edição usar, já que as mais novas podem exigir licença. A
   escolha também define como as métricas chegam ao New Relic.
2. **Certificado do HTTPS:** como emitir o certificado sem um domínio próprio.
3. **Kong por ambiente:** um para homologação e outro para produção, ou um só para os dois.
4. **Plano B para a Lambda:** se o Academy bloquear a chamada direta, usar um endereço da própria
   Lambda, protegido por uma senha que só o Kong conhece.
5. **Segredo dos tokens na Lambda:** nas configurações da função, criptografado, ou no Secrets
   Manager da AWS.
6. **Validade do token do cliente:** 1 hora ou 24 horas.
7. **Formato dos erros do Kong:** aproximar do padrão do grupo (D-03) ou registrar a diferença.
8. **Sites que podem chamar a API pelo navegador** (CORS).
9. **Limites finais de chamadas,** depois do teste de carga.

## Tarefas de implementação

Todas as tarefas estão pendentes, e os responsáveis serão definidos pela equipe. Elas seguem a
ordem dos passos de implementação. As tarefas do lado da Lambda e dos painéis do New Relic ficam
nas RFCs próprias e aparecem aqui só como dependência.

### Aprovação e decisões

| ID | Tarefa | Repositório ou responsável | Dependência | Critério de conclusão |
|---|---|---|---|---|
| KONG-01 | Aprovar esta RFC | Equipe | Revisão da PR #90 | RFC aprovada pelo grupo. |
| KONG-02 | Escolher a versão do Kong | infra-oficina-k8s | KONG-01 | Versão e edição definidas, sem custo de licença, junto com a forma de envio das métricas ao New Relic (ponto em aberto 1). |
| KONG-03 | Escolher o certificado do HTTPS | infra-oficina-k8s | KONG-01 | Forma de emissão definida e testada (ponto em aberto 2). |

### Instalação

| ID | Tarefa | Repositório ou responsável | Dependência | Critério de conclusão |
|---|---|---|---|---|
| KONG-04 | Instalar o Kong no cluster | infra-oficina-k8s | KONG-02 e ponto em aberto 3 | Kong instalado pelo pacote oficial, com a configuração no Git, pelo menos duas cópias e escala automática. |
| KONG-05 | Ativar o HTTPS na entrada | infra-oficina-k8s | KONG-03 e KONG-04 | O load balancer da AWS entrega o tráfego ao Kong, que responde por HTTPS com o certificado escolhido. |
| KONG-06 | Tirar o endereço público da API | pos-fiap-oficina-mecanica | KONG-05 | A API não responde mais direto pela internet, só pelo Kong. |
| KONG-07 | Testar se o Kong consegue chamar a Lambda no AWS Academy | infra-oficina-k8s | KONG-04 | O Kong aciona uma função de teste, ou o plano B é adotado (ponto em aberto 4). É o mesmo teste previsto na RFC da Lambda. |

### Ajustes na API e regras de acesso

| ID | Tarefa | Repositório ou responsável | Dependência | Critério de conclusão |
|---|---|---|---|---|
| KONG-08 | Informar o emissor nos tokens da equipe | pos-fiap-oficina-mecanica | KONG-01 | O token do login da equipe traz o campo `iss`, com testes (ponto 3 do problema). |
| KONG-09 | Aceitar o token do cliente na consulta da OS | pos-fiap-oficina-mecanica | KONG-01 | Com o token do CPF, o cliente consulta a própria OS e recebe acesso negado na OS de outro cliente, com testes (ponto 2). |
| KONG-10 | Cadastrar as rotas da API no Kong | pos-fiap-oficina-mecanica | KONG-04 | Rotas públicas, do cliente e da equipe configuradas como na tabela "Quem acessa o quê". |
| KONG-11 | Conferir os tokens no Kong | pos-fiap-oficina-mecanica | KONG-08 e KONG-10 | Token falso, vencido ou ausente é recusado, e o token da equipe passa nas rotas fechadas. |
| KONG-12 | Limitar o token do cliente às rotas de cliente | pos-fiap-oficina-mecanica | KONG-11 | O token do CPF recebe acesso negado na listagem geral de OS e nas rotas da equipe (ponto 1). |
| KONG-13 | Passar o CORS da API para o Kong | pos-fiap-oficina-mecanica | KONG-10 e ponto em aberto 8 | O navegador chama a API a partir dos sites permitidos, inclusive com o `Idempotency-Key`, e a regra sai da API (ponto 4). |
| KONG-14 | Configurar os limites de chamadas | pos-fiap-oficina-mecanica | KONG-10 | Limites por IP iguais aos da tabela de proteções, e a 6ª tentativa de login por CPF no mesmo minuto é bloqueada. |
| KONG-15 | Configurar os erros do Kong | pos-fiap-oficina-mecanica | KONG-10 e ponto em aberto 7 | Erros do Kong com mensagem simples. O Kong não repete pedidos que gravam dados e respeita o tempo máximo de espera pela API. |

### Login por CPF

| ID | Tarefa | Repositório ou responsável | Dependência | Critério de conclusão |
|---|---|---|---|---|
| KONG-16 | Ligar a rota de login por CPF à Lambda | pos-fiap-oficina-mecanica | KONG-07, KONG-10 e a Lambda publicada (RFC da Lambda) | `POST /autenticacao/cpf` responde pelo Kong no mesmo formato do login atual, e o CPF não aparece nos logs. |
| KONG-17 | Aceitar no Kong o token gerado pela Lambda | pos-fiap-oficina-mecanica | KONG-11, KONG-16 e ponto em aberto 5 | O token do CPF passa nas rotas de cliente, e o segredo fica guardado só em local protegido. |

### Monitoramento

| ID | Tarefa | Repositório ou responsável | Dependência | Critério de conclusão |
|---|---|---|---|---|
| KONG-18 | Enviar os dados do Kong ao New Relic | infra-oficina-k8s | KONG-02 e KONG-04 | Tempo de resposta e falhas por rota aparecem no New Relic, sem CPF nem token. Alinhada à OBS-11 da RFC do New Relic. |
| KONG-19 | Gerar o código de rastreio no Kong | pos-fiap-oficina-mecanica | KONG-10 | Toda requisição recebe um `X-Correlation-ID`, que chega à API e à Lambda e aparece nos logs. Alinhada às OBS-08 e OBS-11. |

Os painéis, a verificação de disponibilidade e os alertas ficam nas tarefas OBS-14, OBS-16 e
OBS-18 da RFC do New Relic.

### Validação e registro

| ID | Tarefa | Repositório ou responsável | Dependência | Critério de conclusão |
|---|---|---|---|---|
| KONG-20 | Rodar o teste de carga pelo Kong | pos-fiap-oficina-mecanica | KONG-14 e KONG-18 | O teste passa pelo Kong, o Kong e a API escalam sozinhos, e os limites finais ficam definidos (ponto em aberto 9). |
| KONG-21 | Conferir a lista de validação | Equipe | KONG-05 a KONG-20 | Todos os itens de "Como vamos validar" marcados, com evidências. |
| KONG-22 | Registrar as decisões finais | Equipe | KONG-21 | Pontos em aberto respondidos e registrados em ADRs, e o README explica como acessar a API pelo Kong. |
