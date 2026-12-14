# RFC-003 – Estratégia de implementação da AWS Lambda

**Data:** 08/12/2026

**Status:** Rascunho

**Autor:** João Victor

**Decisões relacionadas:** [ADR-001 – AWS](../adrs/ADR-001-aws-como-provedora-de-nuvem.md),
[ADR-002 – Kong](../adrs/ADR-002-kong-como-api-gateway.md),
[ADR-003 – New Relic](../adrs/ADR-003-new-relic-para-observabilidade.md) e
[RFC-002 – Estratégia do Kong Gateway](RFC-002-estrategia-kong-gateway.md)

> **Dependências em revisão:** os documentos acima ainda estão em pull requests abertas e só
> aparecem nesta pasta depois do merge: ADR-001 ([#86](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/pos-fiap-oficina-mecanica/pull/86)),
> ADR-002 ([#87](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/pos-fiap-oficina-mecanica/pull/87)),
> ADR-003 ([#88](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/pos-fiap-oficina-mecanica/pull/88))
> e RFC-002 ([#90](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/pos-fiap-oficina-mecanica/pull/90)).

## Resumo

Detalhar a função AWS Lambda que autentica o cliente pelo CPF: em Go, acionada pelo Kong sem
endereço público, ela confirma no banco de dados que o cliente está cadastrado e ativo e devolve um JWT que
o Kong e a API já sabem validar.

## Problema

**O que a Fase 3 exige:** rotas sensíveis protegidas por autenticação via CPF, com uma função
serverless que valida o CPF, consulta o cliente e devolve um JWT.

**O que já foi decidido:** a função roda na AWS Lambda (ADR-001), fica atrás do Kong, que a aciona
pelo plugin `aws-lambda` (ADR-002), e os dados de monitoramento vão para o New Relic (ADR-003). A
RFC-002 definiu o lado do Kong: a rota `POST /autenticacao/cpf`, o limite por IP, a validação do
token pelo claim `iss` e a ACL que restringe o cliente a quatro rotas. Faltava definir **a função
em si**.

**Cenário atual**, na `main` de 08/12/2026:

- Só os usuários internos se autenticam, em `POST /autenticacao/login`, com e-mail e senha. O token
  é um JWT HS256 assinado com `JWT_SECRET`, com validade de uma hora.
- `JWT.GerarCliente` ([jwt.go](../../internal/infrastructure/seguranca/jwt.go)) gera um token de
  cliente preso a **uma** OS, com validade de 24 horas, e nenhum código de produção chama essa
  função. No login por CPF o cliente ainda não escolheu nenhuma OS.
- O banco do cliente já tem o que a função precisa: `cliente.documento` guardado só com dígitos,
  `tipo_documento`, `ativo` e um índice único para os clientes ativos.

**As limitações da API** que impedem o uso do token de cliente (escopo `os:ler` abrindo a listagem
de todas as OS, consulta exigindo `ordemServicoId` e tokens sem `iss`) já estão descritas na
RFC-002 e são resolvidas lá. Esta RFC só depende dessas correções.

Além disso, saber o CPF de alguém não prova que a pessoa é dona dele. CPF circula em notas fiscais,
cadastros e vazamentos. Esta RFC precisa atender ao enunciado sem esconder esse risco.

## Proposta técnica

### Visão geral

```mermaid
sequenceDiagram
    autonumber
    participant C as Cliente
    participant K as Kong
    participant L as Lambda oficina-auth-cpf
    participant DB as Banco de dados
    C->>K: POST /autenticacao/cpf com o CPF (HTTPS)
    K->>K: confere o limite por IP e gera o X-Correlation-ID
    K->>L: aciona a função (plugin aws-lambda)
    L->>L: normaliza e valida o CPF
    L->>DB: o cliente existe, é CPF e está ativo?
    DB-->>L: id do cliente ou nenhuma linha
    L->>L: assina o JWT (HS256, iss oficina-auth-cpf)
    L-->>K: 200 com accessToken
    K-->>C: 200 com accessToken e X-Correlation-ID
```

A Lambda faz uma única coisa: troca um CPF válido de um cliente ativo por um token. Ela não conhece
ordens de serviço nem orçamentos. O Kong confere o token na entrada, e a API continua conferindo o
escopo e se o recurso é do cliente, como define a ADR-002.

```mermaid
flowchart TB
    Cliente(["Cliente"])
    subgraph VPC["AWS · VPC em us-east-1"]
        NLB["Network Load Balancer"]
        Kong["Kong Gateway · EKS"]
        API["API da oficina · EKS"]
        L["Lambda oficina-auth-cpf<br/>SG próprio"]
        DB[("Banco de dados<br/>PostgreSQL privado")]
    end
    subgraph OBS["Observabilidade"]
        CW["CloudWatch Logs"]
        NR["New Relic"]
    end
    Cliente -- "HTTPS" --> NLB
    NLB --> Kong
    Kong -- "POST /autenticacao/cpf<br/>plugin aws-lambda" --> L
    Kong -- "demais rotas" --> API
    L -- "5432 · TLS<br/>usuário só leitura" --> DB
    API --> DB
    L -.-> CW
    CW -.-> NR
    Kong -. "OpenTelemetry" .-> NR
```

O Kong aciona a função pela API da AWS (`Invoke`), e não pela rede: a Lambda não tem endereço
público nem Function URL. Ela fica dentro da VPC só para alcançar o banco de dados.

### 1. Linguagem, runtime e estrutura

| Item | Escolha | Motivo |
| --- | --- | --- |
| Linguagem | Go 1.25 | Mesma linguagem e versão da API. O time já domina `pgx` e `golang-jwt`, e a regra de CPF é a mesma. |
| Runtime | `provided.al2023` (runtime de Go da AWS desde a descontinuação do `go1.x`) | O binário compilado se chama `bootstrap` e roda sem interpretador. O cold start fica bem abaixo do de Java ou .NET. |
| Arquitetura | `arm64` | Mais barata por GB-segundo que `x86_64` e suficiente para a carga. |
| Memória e timeout | 256 MB e 5 s | A função é curta: uma consulta e uma assinatura. O prazo fica abaixo dos 10 s que a RFC-002 define para o Kong. |
| Biblioteca | `github.com/aws/aws-lambda-go` (`lambda.Start` com `events.APIGatewayProxyRequest`) | Biblioteca oficial. Com `awsgateway_compatible`, o Kong envia o evento no formato do API Gateway, que já tem tipo pronto. |
| Build | `CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -tags lambda.norpc -o bootstrap` | Binário estático. A tag `lambda.norpc` remove o servidor RPC, que não é usado no `provided.al2023`. |
| Nome | `oficina-auth-cpf`, com um sufixo por ambiente | Igual ao `iss` do token e ao consumidor `cliente-cpf` do Kong. |

O código fica no repositório `app-lambda-oficina-auth`, como prevê a RFC-002. A estrutura segue a
mesma Clean Architecture da API: o caso de uso depende só de contratos, e os adaptadores implementam
esses contratos e são ligados no `main`.

```text
app-lambda-oficina-auth/
├── cmd/oficina-auth-cpf/main.go        # composição: cria adaptadores, injeta dependências e chama lambda.Start
├── internal/
│   ├── domain/                         # CPF (normalização e validação) e Cliente
│   ├── application/                    # caso de uso AutenticarCliente e contratos ClienteRepository e EmissorToken
│   ├── infrastructure/
│   │   ├── postgres/                   # ClienteRepository com pgx
│   │   └── token/                      # EmissorToken com golang-jwt
│   └── presentation/                   # traduz o evento do Kong para o caso de uso e devolve a resposta
├── tests/architecture/                 # mesma verificação de direção das dependências da API
├── infra/                              # Terraform da função
├── certs/global-bundle.pem             # certificados públicos da AWS para o TLS com o banco de dados
└── go.mod
```

Com os contratos, os testes do caso de uso trocam o banco e o emissor de token por dublês. Só a
camada de apresentação conhece o formato do evento. Isso atende a ADR-001, que pede separar a
validação do CPF do código específico da AWS.

A regra de CPF é copiada de [`validation.IsCPF`](../../internal/shared/validation/documento.go),
junto com os casos de teste. Ela não pode ser importada, porque está em `internal/` de outro módulo.

### 2. Contrato da autenticação

**Requisição**, igual à rota da RFC-002:

```http
POST /autenticacao/cpf
Content-Type: application/json

{ "cpf": "123.456.789-09" }
```

- `cpf` é obrigatório e aceita o número com ou sem máscara.
- Qualquer outro campo é ignorado. O corpo tem limite de 1 KB.

**Resposta de sucesso: `200 OK`**, no mesmo formato do login atual, como pede a RFC-002:

```json
{
  "accessToken": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...",
  "tokenType": "Bearer",
  "expiresIn": 3600
}
```

A resposta não traz nome, e-mail nem identificador do cliente. Quem só conhece um CPF não deve
receber dados pessoais de volta. O `clienteId` vai dentro do token.

**Erros**, no formato Problem Details (D-03), com `Content-Type: application/problem+json`:

| Status | Quando | Quem responde | `detail` |
| --- | --- | --- | --- |
| `400` | Corpo ausente, JSON inválido, `cpf` ausente ou CPF com formato ou dígito verificador inválido | Lambda | Indica o campo (`erros[].campo = "cpf"`) |
| `401` | CPF válido, mas não cadastrado, cadastrado como CNPJ ou com cliente inativo | Lambda | Sempre o mesmo texto: "não foi possível autenticar com os dados informados" |
| `429` | Limite por IP atingido | Kong | Formato de erro do Kong (RFC-002) |
| `500` | Falha inesperada | Lambda | "erro interno ao autenticar" |
| `503` | Banco indisponível ou tempo de conexão esgotado | Lambda | "serviço de autenticação indisponível, tente novamente" |
| `502` ou `504` | Falha ao acionar a função ou prazo esgotado | Kong | Formato de erro do Kong (RFC-002) |

Os três casos do `401` dão a mesma resposta de propósito. Mensagens diferentes para "não cadastrado"
e "inativo" deixariam qualquer pessoa descobrir quais CPFs são clientes da oficina, como também exige
a RFC-002.

O `type` dos erros segue o que a API já usa (`https://api.oficina-mecanica.dev/errors/autenticacao`
e `.../validacao`).

### 3. Integração com o Kong

O lado do Kong está na RFC-002. Para a função, o plugin `aws-lambda` da rota `POST /autenticacao/cpf`
precisa destas opções:

| Opção do plugin | Valor | Motivo |
| --- | --- | --- |
| `function_name` e `qualifier` | nome da função do ambiente e o alias `live` | Cada ambiente aciona a própria função, na versão promovida (seção 9) |
| `aws_region` | `us-east-1` | Região da ADR-001 |
| `awsgateway_compatible` | `true` | O evento chega no formato do API Gateway, que a função lê com `events.APIGatewayProxyRequest` |
| `is_proxy_integration` | `true` | O Kong usa o `statusCode`, os headers e o corpo devolvidos pela função, e assim o `401` e o Problem Details chegam ao cliente como a função respondeu |
| `forward_request_body` e `forward_request_headers` | `true` | A função precisa do corpo e do `X-Correlation-ID` |
| `timeout` | `6000` (ms) | Um pouco acima do timeout da função, dentro do prazo de 10 s da RFC-002 |

A credencial AWS do Kong vem da role do nó (LabRole), sem chave fixa, como define a RFC-002. O pod
do Kong precisa alcançar o serviço de metadados da instância (IMDS) do nó para obter essa credencial.
Isso entra no teste do critério 3 da RFC-002, antes do resto da implementação.

### 4. Validação e normalização do CPF

A ordem das regras é a mesma da API (`DocumentoParaConsulta` e `validation.IsCPF`):

1. Remove tudo que não for dígito (`123.456.789-09` → `12345678909`).
2. Exige exatamente 11 dígitos. CNPJ (14 dígitos) é recusado com `400`, porque o enunciado pede
   autenticação por CPF.
3. Recusa sequências repetidas (`00000000000` a `99999999999`).
4. Confere os dois dígitos verificadores pelo módulo 11.

Esse é o mesmo formato gravado em `cliente.documento`: só dígitos, sem máscara. Por isso a busca é
por igualdade e usa o índice existente.

### 5. Consulta de existência e situação do cliente

```sql
SELECT id
FROM cliente
WHERE documento = $1
  AND tipo_documento = 'CPF'
  AND ativo;
```

- O índice único parcial `ux_cliente_documento_ativo` (`documento WHERE ativo`) garante no máximo
  um cliente ativo por documento. A consulta usa esse índice.
- Cliente inativo (D-19: `ativo = false`) não autentica. Se o cliente for reativado, o mesmo CPF
  volta a funcionar.
- A consulta usa só PostgreSQL padrão e funciona igual em qualquer banco de dados PostgreSQL, na AWS ou local.
  Isso segue a ADR-001, que pede manter a compatibilidade com PostgreSQL.
- A função usa um usuário próprio do banco, `oficina_auth_cpf`, com permissão só de leitura nas
  colunas necessárias:

  ```sql
  GRANT SELECT (id, documento, tipo_documento, ativo) ON cliente TO oficina_auth_cpf;
  ```

  Ele não lê nome, e-mail, telefone nem nenhuma outra tabela. Se a função for comprometida, o
  estrago fica limitado a confirmar se um CPF existe.
- A conexão usa `pgx` com TLS `sslmode=verify-full`, com os certificados públicos da AWS embarcados
  no pacote, como a imagem da API já faz. O pool fica em uma variável global, com no máximo duas
  conexões, para ser reaproveitado entre invocações do mesmo ambiente de execução. O timeout de
  conexão é de 3 s e o de consulta, de 2 s.
- A concorrência reservada de 5 limita a função de cada ambiente a no máximo 10 conexões no banco de dados,
  que também atende a API (HPA) de homologação e de produção.

### 6. Geração, assinatura, expiração e validação do JWT

O token segue o contrato da RFC-002, para que o plugin `jwt` do Kong encontre o consumidor
`cliente-cpf` e a API aceite o token sem mudar a validação da assinatura.

| Claim | Valor | Uso |
| --- | --- | --- |
| `iss` | `oficina-auth-cpf` | O plugin `jwt` do Kong usa esse valor para achar a credencial do consumidor `cliente-cpf` e aplicar a ACL do grupo `clientes` |
| `sub` | id do cliente | O middleware da API exige `sub` preenchido |
| `clienteId` | id do cliente | Mesmo nome que `GerarCliente` já usa. A API confere o dono da OS por esse claim |
| `escopos` | `["os:ler", "orcamentos:decidir"]` | Os escopos que a API já confere nas rotas do cliente (ADR-002) |
| `iat` e `exp` | emissão e emissão + 1 hora | `exp` é conferido pelo Kong (`claims_to_verify: [exp]`) e pela API |

- **Assinatura:** HS256, com o mesmo `JWT_SECRET` da API e do Kong. A API recusa qualquer outro
  algoritmo ([jwt.go](../../internal/infrastructure/seguranca/jwt.go)).
- **Sem `ordemServicoId`:** o token vale para todas as OS **do cliente**. Quem confere o dono de cada
  OS é a API, depois do ajuste da limitação 2 da RFC-002.
- **Validade:** 1 hora, sem refresh token, igual ao token da equipe. A RFC-002 deixou em aberto entre
  1 e 24 horas, e esta RFC recomenda 1 hora: autenticar de novo custa só um CPF, e um token obtido com
  o CPF de outra pessoa dura menos.
- **Validação em duas camadas:** o Kong confere assinatura, `exp` e `iss` na entrada, e a ACL deixa o
  token do cliente passar só nas quatro rotas de cliente. A API confere de novo a assinatura, o
  escopo e se a OS é do cliente.

**Dependências na API**, fora do escopo desta RFC:

- as correções das limitações 1 a 3 da RFC-002;
- **autorização na própria API:** o middleware recusa com `403` todo token com `clienteId` fora das
  quatro rotas de cliente, mesmo que ele traga `os:ler`. A ACL do Kong não basta, porque `ClusterIP`
  não impede outros pods do cluster de chamar a API direto, e `GET /ordens-servico` aceita `os:ler`;
- uma rota para o cliente listar as próprias OS (ver [Pontos em aberto](#pontos-em-aberto)).

### 7. Segurança das credenciais, permissões IAM e acesso ao banco

| Credencial | Onde fica | Como chega à função |
| --- | --- | --- |
| `JWT_SECRET` | Secret da organização no GitHub, o mesmo usado pela API e pelo Kong | Variável de ambiente da função, criptografada em repouso pelo KMS com a chave gerenciada pela AWS |
| Senha de `oficina_auth_cpf` | Secret da organização no GitHub, compartilhado com o repositório da API | Variável de ambiente da função, também criptografada |
| Endpoint do banco de dados, VPC, sub-redes e SG do banco | Saídas do Terraform da infraestrutura | Lidas do estado remoto no S3 pelo Terraform da função |

Nenhum segredo vai para o repositório, para os logs ou para a resposta. O Terraform recebe os
segredos por `TF_VAR_*`, como já acontece hoje em `provision-aws.yml`.

**Por que variáveis de ambiente e não o Secrets Manager** (ponto em aberto 3 da RFC-002): a função
roda dentro da VPC para alcançar o banco de dados. Ler o Secrets Manager exigiria um VPC endpoint, cobrado por
hora em cada zona, ou uma saída para a internet. No desafio, a variável criptografada atende. Em
produção, o recomendado é o Secrets Manager com rotação.

**IAM**

- **Execução da função:** no AWS Academy não é possível criar funções IAM. A função usa a role que a
  conta oferece (LabRole), lida por `data "aws_iam_role"`, como o Terraform atual já faz com as roles
  do cluster e dos nós.
- **Quem aciona a função:** no fluxo previsto, o Kong, com a role do nó do EKS. A função não tem
  Function URL nem integração com o AWS API Gateway.
- **Limitação no Academy:** essa role é do node group, não do Kong. Qualquer pod que alcance o serviço
  de metadados do nó, e qualquer pessoa com as credenciais da conta, também consegue acionar a função
  sem passar pelo limite por IP do Kong. No laboratório isso fica registrado como limitação: a
  concorrência reservada limita o volume, a resposta não traz dados pessoais e o alerta de tentativas
  negadas (seção 8) mostra o abuso.
- **Ambiente real:** uma role de execução dedicada, só com `AWSLambdaVPCAccessExecutionRole` (rede na
  VPC e escrita no CloudWatch Logs), e uma identidade IAM exclusiva do Kong (EKS Pod Identity ou IRSA)
  com `lambda:InvokeFunction` apenas nas funções de autenticação. A política de recurso da função
  aceita só essa identidade, e os demais pods ficam sem acesso às credenciais do nó (IMDSv2 com limite
  de um salto).

**Rede**

- A função usa sub-redes privadas da VPC e ganha um security group próprio, **sem regras de entrada**.
- O Terraform cria uma regra no SG do banco de dados liberando a porta 5432 a partir do SG da função. Para isso,
  o Terraform da infraestrutura precisa exportar a VPC, as sub-redes e o SG do banco.
- A função não precisa de internet para autenticar: a única dependência dela é o banco de dados. A saída para
  a internet só importa para a observabilidade (seção 8).

**Proteção contra abuso:** o limite por IP é do Kong (5 por minuto no login por CPF, RFC-002). A
concorrência reservada de 5 protege o banco de dados mesmo quando o limite do Kong é contornado, por falha
ou por uma chamada que não passa por ele.

### 8. Tratamento de erros, logs e observabilidade

**Erros:** o caso de uso devolve erros de domínio (`ErrCPFInvalido`, `ErrNaoAutorizado`,
`ErrBancoIndisponivel`) e só a camada de apresentação traduz esses erros para status HTTP, como a API
faz hoje. Pânicos são recuperados e respondidos com `500`, sem stack trace no corpo.

**Logs:** JSON estruturado com `log/slog`, um registro por invocação, com o `X-Correlation-ID` que o
Kong gera (RFC-002):

```json
{
  "level": "INFO",
  "msg": "autenticacao_cpf",
  "correlationId": "7a1c2f0e-...",
  "requestId": "c6af9ac6-7b61-11e6-9a41-93e8deadbeef",
  "resultado": "sucesso",
  "cpf": "***.***.***-09",
  "clienteId": "0b8f0c1e-...",
  "duracaoMs": 42
}
```

- `resultado` assume `sucesso`, `cpf_invalido`, `nao_autorizado`, `erro_banco` ou `erro_interno`.
- O CPF **nunca** aparece completo. A máscara segue `validation.MascararDocumento` (só os dois
  últimos dígitos), como exigem a ADR-003 e a RFC-002.
- O corpo da requisição, o token, o `JWT_SECRET` e a senha do banco nunca são registrados.

**Envio ao New Relic** (ADR-003): os logs da função vão para o CloudWatch Logs sem passar pela VPC, e
dali são encaminhados ao New Relic pela função de ingestão de logs que o próprio New Relic fornece,
assinada no grupo de logs da função. Esse caminho não depende de saída para a internet na VPC.

| A ADR-003 pede da Lambda | De onde vem |
| --- | --- |
| Erros | Logs com `resultado` `erro_banco` ou `erro_interno`, e respostas 5xx da rota no Kong |
| Duração | `duracaoMs` de cada log e a latência da rota `POST /autenticacao/cpf` no Kong |
| Timeouts | Respostas `504` da rota no Kong e o registro de timeout que a Lambda grava no CloudWatch |
| Clientes conseguindo entrar | Contagem de `sucesso` e `nao_autorizado` por minuto |

Alertas sugeridos no New Relic: qualquer `erro_banco` ou `erro_interno` em 5 minutos, e
`nao_autorizado` muito acima do normal, que indica alguém testando CPFs.

**Traces:** o trace do Kong já mede o tempo do acionamento da função. Para a função enviar os
próprios spans por OpenTelemetry, ela precisa de saída para a internet, e a ADR-003 deixou isso como
algo a garantir. Com saída disponível, a função continua o trace pelo `traceparent` que o Kong envia.
Sem saída, o trace do Kong mais o `correlationId` nos logs bastam para localizar a requisição.

### 9. Estratégia de testes e deploy automatizado

**Testes**, mantendo a cobertura mínima de 80% que a CI da API já exige:

| Nível | O que cobre |
| --- | --- |
| Unitário: domínio | Tabela de CPFs: com e sem máscara, dígitos repetidos, dígito verificador errado, 10 e 12 dígitos, CNPJ e letras no meio |
| Unitário: caso de uso | Cliente ativo, inativo e inexistente, e falha do banco, com dublês dos contratos |
| Unitário: token | Claims da tabela da seção 6, `exp` de 1 hora com relógio fixo, algoritmo HS256 e recusa de token adulterado |
| Unitário: apresentação | Eventos `APIGatewayProxyRequest` como o Kong envia, para cada linha da tabela de erros, e o corpo Problem Details |
| Arquitetura | Direção das dependências entre as camadas, no mesmo modelo de [tests/architecture](../../tests/architecture/dependencies_test.go) |
| Integração | PostgreSQL efêmero com as migrations da API aplicadas, conferindo cliente ativo, inativo, inexistente e cadastro com CNPJ, além da permissão só de leitura do usuário |
| Contrato | Um token emitido pela função com um segredo de teste é validado pelo `JWT.Validar` da API e precisa abrir `GET /ordens-servico/{osId}` de uma OS do cliente e devolver `403` na OS de outro cliente e em `GET /ordens-servico`, chamando a API direto, sem o Kong |
| Smoke pós-deploy | `POST /autenticacao/cpf` pelo endereço HTTPS do Kong, com o CPF do seed, devolve `200`, e o token abre a OS correspondente |

O smoke test cobre o critério 3 da RFC-002, e o teste de contrato antecipa o critério 4.

**Deploy**, no mesmo modelo de três etapas da pipeline atual:

| Etapa | No repositório `app-lambda-oficina-auth` |
| --- | --- |
| 1. Verificações automáticas (PR e push na `main`) | `go vet`, testes, cobertura mínima de 80% e build do `bootstrap`, mais `terraform init -backend=false`, `validate` e `terraform test` com mocks |
| 2. Provisionamento | Não muda nada na função. A infraestrutura (VPC, EKS e banco de dados) precisa existir e exportar as saídas da seção 7 |
| 3. Deploy manual (Run workflow) | Exige CI aprovado no SHA escolhido, confere a conta esperada e usa as credenciais de sessão do Academy. Gera o `.zip` com o `bootstrap` e os certificados, aplica o Terraform da função (estado no mesmo bucket S3, chave própria), publica uma nova versão e roda o smoke test |

- **O que o Terraform da função cria:** `aws_lambda_function` com concorrência reservada, o SG da
  função, a regra no SG do banco de dados e o grupo de logs com retenção de 14 dias e o filtro de assinatura
  para o New Relic.
- **Uma função por ambiente:** `oficina-auth-cpf-homologacao` e `oficina-auth-cpf-producao`, cada
  uma com as próprias variáveis (banco, usuário e segredos) e a própria concorrência reservada. Um alias
  não serve para separar ambientes, porque não tem variáveis próprias: ele só aponta para uma versão
  publicada, que carrega a configuração.
- **Alias `live` para promoção e rollback:** o plugin `aws-lambda` de cada ambiente aciona o alias
  `live` da função do seu ambiente. Cada deploy publica uma versão e move o alias. Voltar o alias para
  a versão anterior desfaz o deploy em segundos.
- **Usuário do banco:** uma migration Flyway no repositório da API cria a role `oficina_auth_cpf` sem
  login (`NOLOGIN`) e o `GRANT` por coluna. A criação é idempotente (`IF NOT EXISTS` em um bloco `DO`),
  porque a role vale para o servidor PostgreSQL inteiro e as mesmas migrations rodam no Docker Compose,
  no Kind e nos bancos temporários da CI. A senha **não** fica na migration: o Job de migrations do
  deploy da API ativa o login com `ALTER ROLE oficina_auth_cpf LOGIN PASSWORD ...`, lendo o Secret da
  organização. O Job roda dentro do EKS, porque o banco de dados não é acessível de fora da VPC.
- **Merge não faz deploy**, igual aos workflows AWS atuais.

### Passos de implementação

1. Aprovar esta RFC junto com a RFC-002.
2. Testar na conta do Academy se o Kong consegue acionar uma função de teste pela role do nó (critério
   3 da RFC-002). Se não conseguir, esta RFC e a RFC-002 precisam ser revistas juntas.
3. Repositório da API: migration da role `oficina_auth_cpf` e as correções das limitações 1 a 3 da
   RFC-002.
4. `app-lambda-oficina-auth`: código, testes, Terraform e as duas pipelines.
5. Repositório da API: rota e plugins do Kong apontando para o alias `live` da função de cada
   ambiente.
6. New Relic: assinatura dos logs, dashboard do login por CPF e alertas.

## Impacto esperado

**Benefícios**

- O cliente passa a ter acesso autenticado para acompanhar a OS e decidir orçamentos, o que fecha a
  lacuna da aprovação externa levantada na Fase 2.
- A autenticação escala sozinha e só gera custo quando é usada, sem ocupar os nós do EKS (ADR-001).
- A função não tem endereço público: para quem está fora da AWS, a entrada é o Kong, com HTTPS e
  limite por IP.
- A API e o Kong aceitam o token sem nenhuma mudança na validação da assinatura.

**Riscos**

| Risco | Mitigação nesta proposta |
| --- | --- |
| Quem souber o CPF de outra pessoa entra como ela e pode **aprovar ou recusar orçamentos** em nome dela | Token de 1 hora, ACL restrita a quatro rotas, nenhum dado pessoal na resposta, limite por IP e alerta de tentativas negadas. A solução de verdade é o OTP (ver Alternativas) |
| O Kong não conseguir acionar a função com a role do nó no Academy | É o primeiro teste da implementação. Se falhar, a alternativa é Function URL com um header secreto que só o Kong envia, a decidir junto com a RFC-002 |
| `JWT_SECRET` compartilhado entre a API, o Kong e a função: se vazar num lugar, vale nos três | Só em Secret e em variável criptografada, nunca em log. RS256 como evolução, como registra a RFC-002 |
| Uso do token de cliente na listagem geral de OS por um caminho que não passa pelo Kong | `ClusterIP` não restringe a origem: outros pods do cluster, inclusive do outro ambiente, chegam à API. Por isso a API recusa token de cliente fora das quatro rotas de cliente (seção 6), sem depender da ACL do Kong. Uma NetworkPolicy aceitando só o Kong é um reforço opcional |
| Acionamento da função sem passar pelo Kong, com a role do nó ou as credenciais da conta | Limitação do Academy (seção 7). Concorrência reservada, resposta sem dados pessoais e alerta de tentativas negadas. No ambiente real, identidade IAM exclusiva do Kong |
| Esgotar as conexões do banco de dados | Pool de no máximo duas conexões por ambiente de execução e concorrência reservada de 5 |
| Cold start na VPC somado ao TLS com o banco | Go é o runtime mais rápido nesse ponto, e o pool é reaproveitado entre invocações. A primeira chamada deve ficar abaixo de 1 s, a confirmar no smoke test |

**Impactos operacionais**

- Mais um repositório, duas pipelines e mais um estado Terraform para manter.
- As credenciais de sessão do Academy expiram, e os Secrets precisam ser renovados antes de cada
  deploy, como já acontece hoje.
- Para remover a infraestrutura, o estado da função sai **antes** do estado do banco, porque depende
  do SG do banco de dados.

**Custos** (estimativa para o volume do desafio)

- Lambda: dentro da cota gratuita de 1 milhão de requisições por mês.
- CloudWatch Logs: desprezível, com 14 dias de retenção.
- New Relic: os logs da função consomem uma parte mínima da cota de 100 GB por mês (ADR-003).
- Não há custo fixo novo. Secrets Manager com VPC endpoint e NAT Gateway, que são cobrados por hora,
  ficaram fora da proposta.

**Restrições técnicas**

- O token só vale para clientes com **CPF**. Clientes cadastrados com CNPJ não autenticam por esta
  função.
- A função depende das correções da API e da configuração do Kong descritas na RFC-002.

## Alternativas consideradas

| Alternativa | Por que não foi escolhida |
| --- | --- |
| AWS API Gateway na frente da função | Descartado pela ADR-002: a entrada única é o Kong, e o validador nativo do API Gateway não aceita HS256 |
| Function URL com header secreto | Daria um endereço público à função. Fica como alternativa se o Kong não conseguir acionar a função pela role do nó |
| Login de cliente dentro da própria API Go | O enunciado pede uma função serverless, e a autenticação ficaria acoplada à disponibilidade da API |
| Função consultando a API (`GET /clientes?documento=`) em vez do banco | Exigiria uma credencial interna com `clientes:ler`, que devolve dados pessoais completos. A leitura direta de quatro colunas com um usuário restrito expõe menos |
| Escopos exclusivos de cliente na API (`cliente:os:ler` e `cliente:orcamentos:decidir`) | Também resolveriam a autorização na API, mas mudariam os escopos que a ADR-002 e a RFC-002 mantêm. Recusar token com `clienteId` fora das rotas de cliente tem o mesmo efeito sem mudar o contrato do token |
| Amazon Cognito | Já suporta MFA e OTP, mas exige trocar a validação para RS256 com JWKS no Kong e na API, e sincronizar os clientes entre o banco e o User Pool. É candidato se o OTP for adotado |
| Assinatura assimétrica (RS256 com chave no KMS) | É mais segura, porque só a função poderia emitir tokens. Fica como evolução, como registra a RFC-002 |
| Secrets Manager para `JWT_SECRET` e senha do banco | Recomendado em produção, por causa da rotação e da auditoria. Ficou de fora porque exige um VPC endpoint ou um NAT Gateway, cobrados por hora |
| RDS Proxy | Resolveria o limite de conexões, mas tem custo por hora e não é necessário com concorrência reservada baixa |
| Node.js ou Python | Obrigariam a reescrever a regra de CPF e a lógica de JWT em outra linguagem. O time trabalha em Go |
| Implementar o OTP agora | O enunciado pede autenticação por CPF. O OTP dobra o fluxo, precisa guardar códigos e depende de o cliente ter e-mail cadastrado, que hoje é opcional. Fica como evolução recomendada, detalhada abaixo |

### Avaliação do mecanismo adicional (OTP)

**Conclusão:** em um ambiente real, autenticar só com CPF **não é suficiente**. O token permite
aprovar orçamentos, uma ação com efeito financeiro para o cliente. A recomendação é adotar OTP por
**e-mail** como segunda etapa, quando o sistema sair do contexto do desafio:

1. `POST /autenticacao/cpf/codigo { cpf }`: gera um código de 6 dígitos, grava só o hash, com
   validade de 5 minutos e no máximo 5 tentativas, e envia o código ao e-mail cadastrado. A resposta é
   sempre `202`, exista o CPF ou não.
2. `POST /autenticacao/cpf { cpf, codigo }`: confere o código e emite o mesmo JWT desta RFC.

O e-mail é preferível ao SMS porque o cliente já tem `email` no cadastro e a API já envia e-mails pelo
Resend. SMS exige Amazon SNS fora do sandbox e tem custo por mensagem. O contrato e o token desta RFC
foram desenhados para que a segunda etapa seja **acrescentada** sem quebrar quem já consome a
autenticação, e as duas rotas cabem no mesmo limite por IP do Kong.

## Pontos em aberto

| # | Ponto | Recomendação desta RFC |
| --- | --- | --- |
| 1 | O Kong consegue acionar a função pela role do nó no Academy? | Testar antes de tudo (critério 3 da RFC-002). Se não conseguir, Function URL com header secreto |
| 2 | Validade do token do cliente, que a RFC-002 deixou entre 1 e 24 horas | 1 hora, igual ao token da equipe |
| 3 | `JWT_SECRET` e senha do banco em variável criptografada ou no Secrets Manager (ponto 3 da RFC-002) | Variável criptografada no desafio. Secrets Manager em produção |
| 4 | A VPC terá saída para a internet (NAT) para a função enviar traces ao New Relic, como a ADR-003 prevê? | Sem NAT no desafio: logs pelo CloudWatch e trace pelo Kong. Com NAT, acrescentar spans da própria função |
| 5 | Homologação e produção usam bancos de dados ou usuários separados? | Um usuário `oficina_auth_cpf` por banco, e a função de cada ambiente com as credenciais do seu |
| 6 | Rota para o cliente listar as próprias OS, que precisa entrar na ACL do Kong da RFC-002 | Criar no repositório da API, filtrada pelo `clienteId` do token, e incluir na lista de rotas do cliente |
| 7 | O token emitido só com CPF já pode aprovar e recusar orçamentos, ou só consultar até existir o OTP? | Liberar os dois, porque o desafio pede o fluxo completo, com o risco registrado. Rever ao adotar o OTP |
| 8 | O e-mail de orçamento continua usando `GerarCliente` (token por OS) para um link direto? | Apontar para o login por CPF e remover `GerarCliente` quando não houver mais uso |
| 9 | Clientes com CNPJ terão alguma forma de autenticação? | Não nesta entrega. Registrar como limitação |
| 10 | Cota de concorrência da conta do Academy comporta a concorrência reservada de 5? | Conferir na conta antes do primeiro deploy |
