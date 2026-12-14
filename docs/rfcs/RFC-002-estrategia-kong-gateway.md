# RFC-002 – Estratégia de implementação do Kong Gateway

**Data:** 08/12/2026

**Status:** Aberta para comentários

**Decisão relacionada:** [ADR-002 – Utilizar o Kong como API Gateway](../adrs/ADR-002-kong-como-api-gateway.md)

## Resumo

Detalhar como o Kong Gateway vai funcionar no EKS como entrada única da API, por HTTPS: ele valida o
JWT, protege as rotas sensíveis com o login por CPF feito na AWS Lambda, aplica CORS e limite de
requisições e envia dados ao New Relic.

## Problema

**Cenário atual**, na `main` de 08/12/2026:

- A API é exposta direto por um NLB público, criado pelo patch `k8s/aws/service-publico.yaml`
  (PR #83). Não existe gateway.
- Quem autentica é a própria API: JWT HS256 assinado com `JWT_SECRET`. Há 3 rotas públicas
  (`GET /health`, `GET /ready` e `POST /autenticacao/login`) e 55 protegidas por escopo
  (`RequireScope` e `RequireAnyScope` em `cmd/oficina-mecanica/routes.go`).
- Não há limite de requisições nem um ID que ligue os logs de uma mesma requisição.

**O que a Fase 3 exige:**

- um API Gateway para controle e roteamento;
- rotas sensíveis protegidas por autenticação via CPF, com uma Function Serverless que valida o
  CPF, consulta o cliente e devolve um JWT;
- monitoramento de latência, healthchecks, uptime e erros, com logs em JSON e correlação entre
  requisições.

**Decisões já registradas:** AWS como nuvem
([ADR-001](../adrs/ADR-001-aws-como-provedora-de-nuvem.md)), Kong como API Gateway
([ADR-002](../adrs/ADR-002-kong-como-api-gateway.md)) e New Relic com OpenTelemetry
([ADR-003](../adrs/ADR-003-new-relic-para-observabilidade.md)). A ADR-002 deixou para depois quais
tokens o Kong valida e quantos Kongs haverá por ambiente.

**Limitações encontradas no código** ao preparar o login por CPF:

1. O token de cliente leva o escopo `os:ler`, que também abre a listagem completa
   (`GET /ordens-servico`), a fila (`GET /fila-atendimento`) e as rotas de tempo de execução. A
   listagem não filtra pelo cliente do token (`internal/presentation/ordemservico/listar.go`): um
   cliente logado veria nome e documento das OS de todos os clientes.
2. A consulta de OS e a de orçamento recusam token de cliente que não traga a OS
   (`claims.OrdemServicoID != osID` em `internal/presentation/ordemservico/consultar.go` e
   `internal/presentation/orcamento/handler.go`). O token do CPF identifica só o cliente.
3. Os tokens não têm o claim `iss`, que o plugin JWT do Kong usa para encontrar a credencial de
   quem emitiu o token.
4. O CORS da API libera qualquer origem (`Access-Control-Allow-Origin: *` em
   `internal/shared/http/cors.go`) e não permite o header `Idempotency-Key`, que a API exige nas
   operações que movimentam saldo.

## Proposta técnica

### Escopo

**Entra:** implantação do Kong no EKS, HTTPS, rotas, validação do JWT, políticas de segurança,
CORS, limite de requisições, tratamento de erros e integração com o New Relic.

**Fica fora:**

- Os detalhes da integração entre Kong e Lambda, que terão documento próprio (ADR-002).
- Implementar a Lambda e instrumentar a API no New Relic. São cards próprios; esta RFC define
  só o contrato deles com o Kong.
- Kong Enterprise e Konnect.

### Visão geral

```mermaid
flowchart LR
    cliente["Cliente<br/>Bruno, Postman, navegador"] -->|HTTPS| nlb["NLB público"]
    nlb --> kong["Kong Gateway<br/>namespace kong"]
    kong -->|"POST /autenticacao/cpf"| lambda["AWS Lambda<br/>login por CPF"]
    kong -->|"demais rotas"| api["oficina-api<br/>Service ClusterIP"]
    lambda --> db[("Banco de dados")]
    api --> db
    kong -.->|OpenTelemetry| nr["New Relic"]
    api -.->|OpenTelemetry| nr
```

Login por CPF seguido de uma chamada protegida:

```mermaid
sequenceDiagram
    autonumber
    participant C as Cliente
    participant K as Kong
    participant L as Lambda
    participant DB as Banco de dados
    participant A as API
    C->>K: POST /autenticacao/cpf com o CPF
    K->>K: confere o limite por IP
    K->>L: aciona a função
    L->>L: valida os dígitos do CPF
    L->>DB: o cliente existe e está ativo?
    DB-->>L: cliente
    L-->>K: 200 com accessToken
    K-->>C: 200 com accessToken e X-Correlation-ID
    C->>K: GET /ordens-servico/{osId} com o token
    K->>K: jwt confere assinatura, exp e iss
    K->>K: acl confere o grupo clientes
    K->>A: encaminha com X-Correlation-ID e traceparent
    A->>A: confere o escopo e se a OS é do cliente
    A-->>K: 200 com a OS
    K-->>C: 200 com a OS
```

### Como se encaixa na arquitetura atual

O Kong entra no EKS pelo chart Helm oficial (`kong/ingress`), em modo DB-less: sem banco
próprio, configurado por recursos do Kubernetes versionados no Git. Ele termina o TLS: o NLB
repassa a porta 443 para o proxy do Kong, e o certificado fica num Secret.

| Repositório | O que fica nele |
|---|---|
| `infra-oficina-k8s` | Instalação do Kong pelo Terraform, com o proxy no NLB público, o certificado TLS, o HPA e os Secrets do JWT e do New Relic |
| `pos-fiap-oficina-mecanica` | Rotas, plugins e consumidores no overlay `k8s/aws`. A API perde o NLB e volta a `ClusterIP` |
| `app-lambda-oficina-auth` | A função de login por CPF, acionada pelo Kong |

O proxy do Kong precisa de:

- no mínimo 2 réplicas, com HPA e limites de CPU e memória, porque divide os nós do cluster com
  a API, e a Admin API fechada;
- `externalTrafficPolicy: Local`, para o limite por IP enxergar o IP real do cliente.

Homologação e produção ficam em namespaces separados no mesmo cluster
([RFC-001](RFC-001-escolha-da-nuvem.md)). Se cada ambiente terá o próprio Kong ou se um Kong
atende os dois continua em aberto.

### Rotas públicas e protegidas

| Rota | Destino | Acesso | Plugins |
|---|---|---|---|
| `GET /health` e `GET /ready` | API | Pública | — |
| `POST /autenticacao/login` | API | Pública | `rate-limiting` por IP |
| `POST /autenticacao/cpf` (nova) | Lambda | Pública | `rate-limiting` por IP, mais rígido |
| `GET /ordens-servico/{osId}`, `GET /ordens-servico/{osId}/orcamento`, `POST /orcamentos/{orcamentoId}/aprovar` e `POST /orcamentos/{orcamentoId}/recusar` | API | Protegida: token do cliente ou da equipe | `jwt`, `acl` (grupos `clientes` e `equipe`) e `rate-limiting` por IP |
| Demais rotas | API | Protegida: só token da equipe | `jwt`, `acl` (grupo `equipe`) e `rate-limiting` por IP |

Todas as rotas recebem também os plugins globais de CORS e de observabilidade. A nova rota segue o
padrão da API: sem prefixo de versão e com a mesma resposta do login atual (`accessToken`,
`tokenType` e `expiresIn`).

### Validação do JWT

O plugin `jwt` do Kong valida o token em todas as rotas protegidas, conferindo a assinatura e a
expiração (`claims_to_verify: [exp]`). Ele identifica quem emitiu o token pelo claim `iss`:

| Consumidor | Emissor | `iss` | Grupo da ACL |
|---|---|---|---|
| `equipe-oficina` | API (`POST /autenticacao/login`) | `oficina-api` | `equipe` |
| `cliente-cpf` | Lambda (`POST /autenticacao/cpf`) | `oficina-auth-cpf` | `clientes` |

- **Assinatura:** HS256 com o `JWT_SECRET` que a API já usa, guardado em Secret do Kubernetes e
  na Lambda.
- **Token da Lambda:** `iss`, `sub` e `clienteId` com o id do cliente, `escopos` (`os:ler` e
  `orcamentos:decidir`), `iat` e `exp`, com validade de 1 hora.
- **Mudança na API (limitação 3):** os tokens da equipe passam a ter `iss`.

O Kong barra o token inválido na entrada, e a API continua conferindo o escopo e se o recurso é
do cliente.

### Segurança, autenticação e autorização

- **HTTPS:** o Kong recebe as chamadas por TLS, como define a ADR-002, protegendo o CPF e o token
  no caminho.
- **ACL no Kong (limitação 1):** o token do cliente só passa nas 4 rotas de cliente. O escopo
  `os:ler` deixa de abrir a listagem, a fila e os tempos de execução.
- **Ajuste na API (limitação 2):** a consulta só compara `ordemServicoId` quando o token traz esse
  campo. O caso de uso continua conferindo se a OS é do cliente.
- **Login por CPF e LGPD:** limite por IP mais rígido, o mesmo `401` para CPF inválido,
  inexistente ou inativo, e nada de CPF, corpo da requisição ou `Authorization` nos logs.
- **Exposição mínima:** só o Kong tem endereço público, e ele não anuncia a própria versão nas
  respostas.

### Integração com a Lambda

Como define a ADR-002, o Kong aciona a Lambda pelo plugin `aws-lambda`, sem que a função tenha
endereço público. O plugin precisa de credencial AWS, e no Academy só a role do nó (LabRole)
serve. Essa permissão precisa ser testada antes do resto (critério 3). Os detalhes ficam no
documento da integração entre Kong e Lambda.

### CORS (limitação 4)

Plugin `cors` global no Kong, com origens explícitas (como o Swagger UI) e os cabeçalhos
`Authorization`, `Content-Type`, `If-Match`, `Idempotency-Key` e `X-Correlation-ID`. Na AWS o
CORS sai da API, porque o cabeçalho duplicado faz o navegador recusar a resposta. No Compose
local, sem Kong, a API continua respondendo CORS.

### Rate limiting

Plugin `rate-limiting` contando por IP, com política `local`: cada réplica conta na própria
memória, porque o modo DB-less não tem o banco que a política `cluster` usa. Limites iniciais, a
calibrar no teste de carga (`docs/08-testes-desempenho.md`):

| Rota | Limite por IP |
|---|---|
| `POST /autenticacao/cpf` | 5 por minuto |
| `POST /autenticacao/login` | 10 por minuto |
| Rotas protegidas | 300 por minuto |

Estourado o limite, o Kong responde `429` com `Retry-After`. Com a política `local`, o limite
efetivo pode chegar ao valor configurado vezes o número de réplicas.

### Tratamento de erros

Os erros da API, em Problem Details (D-03), passam sem alteração. Os do próprio Kong saem em JSON
com o campo `message`: `401` (token), `403` (ACL), `429` (limite), `404` (rota inexistente) e
`502`, `503` ou `504` (API indisponível).

- **Formato:** o `error_template_json` do Kong aproxima esses erros do D-03, por exemplo
  `{"title": "%s", "requestId": "%s"}`.
- **Prazos e tentativas:** `retries: 0`, para não repetir escrita, e prazos de 10 s, no lugar do
  padrão do Kong (60 s e 5 tentativas).

### Observabilidade com o New Relic

Como define a ADR-003, o Kong envia os dados ao New Relic por OpenTelemetry. Plugins globais, que
valem para todas as rotas:

- **`correlation-id`:** cria o `X-Correlation-ID`, que vai para a API e volta ao cliente.
- **`opentelemetry`:** traces e logs de acesso enviados ao New Relic por OTLP
  (`https://otlp.nr-data.net:4318`), com propagação W3C até a API. Os logs saem sem o header
  `Authorization`, e a license key vem de um Secret, nunca do Git. Se a versão escolhida do Kong
  também enviar métricas por OpenTelemetry, elas seguem pelo mesmo plugin; senão, o plugin
  `prometheus` fica como alternativa para as métricas.

Como isso atende o PDF:

| O PDF pede | De onde vem |
|---|---|
| Latência das APIs | Latência por rota, enviada pelo Kong |
| Healthchecks e uptime | Monitor sintético do New Relic chamando `GET /health` pelo endereço do Kong |
| Erros e falhas nas integrações | Respostas 5xx por rota, incluindo a rota da Lambda |
| Logs estruturados com correlação | `X-Correlation-ID` do Kong gravado nos logs da API |
| Alertas | Taxa de 5xx, latência p95 e réplicas do Kong indisponíveis |

### Passos de implementação

1. Aprovar esta RFC.
2. `infra-oficina-k8s`: instalar o Kong, com o NLB, o certificado TLS, o HPA e os Secrets.
3. `pos-fiap-oficina-mecanica`: `iss` nos tokens, ajuste da consulta, API em `ClusterIP`, e
   rotas e plugins no `k8s/aws`.
4. `app-lambda-oficina-auth`: login por CPF acionado pelo Kong.
5. New Relic: plugins, dashboards e alertas. Depois, registrar as decisões finais em ADRs.

### Critérios de validação

- [ ] 1. O proxy do Kong tem o endereço do NLB, a API está em `ClusterIP`, e `GET /health` pelo
  Kong, por HTTPS, responde `200`.
- [ ] 2. Sem token, com token expirado ou com assinatura errada: `401`. Com token válido: `200`.
- [ ] 3. O Kong aciona a Lambda pela role do nó, e o login por CPF responde `200` com
  `accessToken` para cliente ativo, e o mesmo `401` nos outros casos.
- [ ] 4. Com o token do CPF: a própria OS responde `200`, a de outro cliente `403`, e a listagem
  `403` pela ACL.
- [ ] 5. A 6ª chamada em um minuto ao login por CPF, do mesmo IP, recebe `429`, e outro IP
  continua passando.
- [ ] 6. Os cabeçalhos CORS aparecem uma única vez, e só para origens permitidas.
- [ ] 7. O `X-Correlation-ID` aparece em toda resposta e no log da API, e os traces, os logs e
  as métricas do Kong chegam ao New Relic.
- [ ] 8. O teste de carga passa pelo Kong, com o HPA do Kong e o da API escalando.

### Exemplos de configuração

Rascunhos para a implementação. Os campos precisam ser conferidos na versão do Kong escolhida, e
nenhum segredo entra no Git: os valores entre `< >` vêm de Secrets criados pelo Terraform. O
namespace `oficina` é ilustrativo: homologação e produção terão cada uma o seu.

Plugin JWT, usado pelas rotas protegidas:

```yaml
apiVersion: configuration.konghq.com/v1
kind: KongPlugin
metadata:
  name: jwt
  namespace: oficina
plugin: jwt
config:
  key_claim_name: iss
  claims_to_verify:
    - exp
```

Consumidor dos tokens da Lambda, com as credenciais de JWT e de ACL:

```yaml
apiVersion: configuration.konghq.com/v1
kind: KongConsumer
metadata:
  name: cliente-cpf
  namespace: oficina
  annotations:
    kubernetes.io/ingress.class: kong
username: cliente-cpf
credentials:
  - cliente-cpf-jwt
  - cliente-cpf-acl
---
apiVersion: v1
kind: Secret
metadata:
  name: cliente-cpf-jwt
  namespace: oficina
  labels:
    konghq.com/credential: jwt
stringData:
  key: oficina-auth-cpf # igual ao iss dos tokens da Lambda
  algorithm: HS256
  secret: <JWT_SECRET>
---
apiVersion: v1
kind: Secret
metadata:
  name: cliente-cpf-acl
  namespace: oficina
  labels:
    konghq.com/credential: acl
stringData:
  group: clientes
```

ACL das rotas do cliente, que aceita clientes e equipe:

```yaml
apiVersion: configuration.konghq.com/v1
kind: KongPlugin
metadata:
  name: acl-cliente-e-equipe
  namespace: oficina
plugin: acl
config:
  allow:
    - clientes
    - equipe
```

Limite do login por CPF:

```yaml
apiVersion: configuration.konghq.com/v1
kind: KongPlugin
metadata:
  name: limite-login-cpf
  namespace: oficina
plugin: rate-limiting
config:
  minute: 5
  limit_by: ip
  policy: local
```

Correlação, global para todas as rotas:

```yaml
apiVersion: configuration.konghq.com/v1
kind: KongClusterPlugin
metadata:
  name: correlation-id
  annotations:
    kubernetes.io/ingress.class: kong
  labels:
    global: "true"
plugin: correlation-id
config:
  header_name: X-Correlation-ID
  generator: uuid
  echo_downstream: true
```

Traces e logs para o New Relic, global:

```yaml
apiVersion: configuration.konghq.com/v1
kind: KongClusterPlugin
metadata:
  name: opentelemetry
  annotations:
    kubernetes.io/ingress.class: kong
  labels:
    global: "true"
plugin: opentelemetry
config:
  traces_endpoint: https://otlp.nr-data.net:4318/v1/traces
  logs_endpoint: https://otlp.nr-data.net:4318/v1/logs
  headers:
    api-key: <NEW_RELIC_LICENSE_KEY>
  propagation:
    default_format: w3c
```

## Impacto esperado

**Benefícios:**

- Uma única entrada pública, por HTTPS, com a API e a Lambda fora do alcance direto da internet.
- Token conferido na borda: requisição sem token válido nem chega na API.
- Proteção contra abuso e contra a enumeração de CPFs, pelo limite por IP.
- Latência e erros por rota, e um ID de correlação de ponta a ponta, que atendem os requisitos de
  monitoramento do PDF.
- Configuração do gateway versionada no Git e revisada por PR.

**Impactos operacionais:**

- Mais um componente para operar no cluster: réplicas, HPA, certificado e atualização de versão
  do Kong.
- Mudanças na API: `iss` nos tokens, consulta aceitando token sem `ordemServicoId`, Service em
  `ClusterIP` e CORS fora da API na AWS.
- Um contrato novo com a Lambda: a rota e o formato do token.
- O teste de carga passa a atravessar o Kong e sai de um IP só. No ambiente de teste, o limite
  das rotas protegidas precisa ser maior; senão o teste mede o `429`, e não a API.

**Custos:**

- O NLB público passa da API para o Kong. Continua sendo um NLB só.
- As réplicas do Kong disputam CPU e memória com a API nos nós do cluster, que são até dois
  ([RFC-001](RFC-001-escolha-da-nuvem.md)).
- O plano gratuito do New Relic coleta até 100 GB por mês, e os logs do Kong consomem esse
  limite.

**Riscos e restrições:**

| Risco | Mitigação |
|---|---|
| Sem domínio próprio, ainda não há como emitir um certificado reconhecido pelos navegadores | A forma do certificado está nos pontos em aberto |
| As credenciais do Academy expiram a cada sessão | Não usar chave fixa no plugin `aws-lambda`; testar a role do nó primeiro |
| O segredo HS256 fica em três componentes: se vazar num lugar, vale nos três | Só em Secret e variável criptografada; RS256 como evolução |
| O limite `local` multiplica pelo número de réplicas | Documentado; `redis` se for preciso contar entre réplicas |
| O Kong vira o único ponto de entrada: se cair, a API fica inacessível | 2 réplicas, HPA e alerta de réplicas indisponíveis |

## Alternativas consideradas

**Gateway:** a escolha do Kong e a comparação com AWS API Gateway, Traefik e o NLB atual estão na
[ADR-002](../adrs/ADR-002-kong-como-api-gateway.md).

**Onde validar o JWT:**

| Alternativa | Por que foi descartada |
|---|---|
| Só no Kong | A API passaria a confiar em qualquer chamada interna, e a autorização dela teria de mudar |
| Só na API | O gateway não protegeria nada, e o controle que o PDF pede ficaria só na aplicação |

## Pontos em aberto

1. **Versão e imagem do Kong:** imagem open source da linha 3.x ou `kong/kong-gateway` em modo
   gratuito. Conferir qual o chart `kong/ingress` usa por padrão. A versão também define se as
   métricas saem por OpenTelemetry.
2. **Certificado TLS:** como emitir o certificado do Kong sem domínio próprio.
3. **Kong por ambiente:** um Kong para homologação e outro para produção, ou um só para os dois.
4. **Plano B para a Lambda:** se o plugin `aws-lambda` não conseguir usar a role do nó no
   Academy, usar a Function URL da função com um header secreto que só o Kong envia.
5. **Segredo do JWT na Lambda:** variável de ambiente criptografada ou Secrets Manager.
6. **Validade do token do cliente:** 1 hora, como sugerido, ou 24 horas, como o `GerarCliente`
   de hoje.
7. **Formato dos erros do Kong:** modelo próprio com `error_template_json` ou o padrão do Kong,
   documentado.
8. **Origens permitidas no CORS.**
9. **Valores finais dos limites,** depois do teste de carga.
