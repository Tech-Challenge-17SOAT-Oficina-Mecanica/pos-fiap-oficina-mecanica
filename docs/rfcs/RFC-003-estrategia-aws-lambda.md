# RFC-003 – Estratégia de implementação da AWS Lambda

**Data:** 08/12/2026

**Status:** Rascunho

**Autor:** João Victor

## Resumo

Detalhar a função AWS Lambda que autentica o cliente pelo CPF: em Go, acionada pelo Kong sem
endereço público, ela confirma no banco de dados que o cliente está cadastrado e ativo e devolve um
JWT que o Kong e a API já sabem validar.

## Problema

**O que a Fase 3 exige:** rotas sensíveis protegidas por autenticação via CPF, com uma função
serverless que valida o CPF, consulta o cliente e devolve um JWT.

**Premissas:** a função roda na AWS Lambda, atrás do Kong, que é a entrada única da API. O Kong já
valida os tokens JWT com o plugin JWT, usando a mesma chave secreta e o mesmo algoritmo (HS256) da
API. O monitoramento do projeto é feito no New Relic. Esta RFC define **a função em si** e o que ela
precisa do Kong e da API.

**Cenário atual:**

- Só os usuários internos fazem login, com e-mail e senha. O token é um JWT assinado com uma chave
  secreta compartilhada, com validade de uma hora.
- Existe um gerador de token de cliente, mas ele prende o token a **uma** ordem de serviço e não é
  usado em nenhum fluxo. No login por CPF o cliente ainda não escolheu nenhuma OS.
- O cadastro de clientes já tem o que a função precisa: o documento guardado só com dígitos, o tipo
  do documento (CPF ou CNPJ) e se o cliente está ativo.
- A API ainda não está pronta para um token de cliente: a permissão de leitura de OS também abre a
  listagem de **todas** as OS, as consultas exigem que o token traga o id da OS e os tokens não
  dizem quem os emitiu. Esses ajustes ficam na API e são pré-requisito desta RFC (seção 6).

Além disso, saber o CPF de alguém não prova que a pessoa é dona dele. CPF circula em notas fiscais,
cadastros e vazamentos. Esta RFC precisa atender ao enunciado sem esconder esse risco.

## Proposta técnica

### Visão geral

```mermaid
sequenceDiagram
    autonumber
    participant C as Cliente
    participant K as Kong
    participant L as Lambda
    participant DB as Banco de dados
    C->>K: POST /autenticacao/cpf com o CPF (HTTPS)
    K->>K: confere o limite de tentativas por IP
    K->>L: aciona a função
    L->>L: normaliza e valida o CPF
    L->>DB: o cliente existe, é CPF e está ativo?
    DB-->>L: id do cliente ou nenhum resultado
    L->>L: gera e assina o JWT
    L-->>K: 200 com o token
    K-->>C: 200 com o token
```

A Lambda faz uma única coisa: troca um CPF válido de um cliente ativo por um token. Ela não conhece
ordens de serviço nem orçamentos. O Kong confere o token na entrada, e a API continua conferindo a
permissão e se o recurso é do cliente.

```mermaid
flowchart TB
    Cliente(["Cliente"])
    subgraph AWS["AWS · rede privada"]
        Kong["Kong Gateway"]
        API["API da oficina"]
        L["Lambda de autenticação"]
        DB[("Banco de dados")]
    end
    subgraph OBS["Observabilidade"]
        CW["CloudWatch Logs"]
        NR["New Relic"]
    end
    Cliente -- "HTTPS" --> Kong
    Kong -- "POST /autenticacao/cpf" --> L
    Kong -- "demais rotas" --> API
    L -- "somente leitura" --> DB
    API --> DB
    L -.-> CW
    CW -.-> NR
    Kong -.-> NR
```

O Kong aciona a função diretamente pela AWS, e não pela internet: a Lambda não tem endereço público.
Ela fica na rede privada só para alcançar o banco de dados.

### 1. Linguagem, runtime e estrutura

| Item | Escolha | Motivo |
| --- | --- | --- |
| Linguagem | Go | Mesma linguagem da API. O time já domina, e a regra de validação do CPF é a mesma. |
| Runtime | Runtime oficial da AWS para Go (`provided.al2023`) | Go roda como um executável próprio, sem interpretador, e tem uma das partidas mais rápidas entre as linguagens da Lambda. |
| Repositório | `app-lambda-oficina-auth` | Repositório próprio da função, com código, testes, infraestrutura e pipeline. |

A estrutura segue a mesma organização em camadas da API:

- **Domínio:** regra do CPF (normalização e validação).
- **Aplicação:** o caso de uso "autenticar cliente", que depende só de contratos para buscar o
  cliente e para gerar o token.
- **Infraestrutura:** as implementações desses contratos: consulta ao banco e geração do JWT.
- **Apresentação:** traduz a chamada do Kong para o caso de uso e monta a resposta.

Com isso, a regra do CPF e o caso de uso são testados sem banco e sem AWS. A regra do CPF é a mesma
da API, copiada junto com os casos de teste.

### 2. Contrato da autenticação

**Requisição:**

```http
POST /autenticacao/cpf
Content-Type: application/json

{ "cpf": "123.456.789-09" }
```

O `cpf` é obrigatório e aceita o número com ou sem máscara.

**Resposta de sucesso: `200 OK`**, no mesmo formato do login atual:

```json
{
  "accessToken": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...",
  "tokenType": "Bearer",
  "expiresIn": 3600
}
```

A resposta não traz nome, e-mail nem identificador do cliente. Quem só conhece um CPF não deve
receber dados pessoais de volta. O id do cliente vai dentro do token.

**Erros**, no mesmo padrão de erros da API (Problem Details):

| Status | Quando | Quem responde |
| --- | --- | --- |
| `400` | Corpo ausente ou inválido, CPF ausente ou CPF inválido | Lambda |
| `401` | CPF válido, mas não cadastrado, cadastrado como CNPJ ou de cliente inativo | Lambda |
| `429` | Limite de tentativas por IP atingido | Kong |
| `500` | Falha inesperada | Lambda |
| `503` | Banco de dados indisponível | Lambda |
| `502` ou `504` | Falha ao acionar a função ou demora excessiva | Kong |

Os três casos do `401` dão a mesma resposta, com a mesma mensagem, de propósito. Mensagens
diferentes para "não cadastrado" e "inativo" deixariam qualquer pessoa descobrir quais CPFs são
clientes da oficina.

### 3. Integração com o Kong

O Kong aciona a função pelo plugin `aws-lambda`, na rota `POST /autenticacao/cpf`, e devolve ao
cliente a resposta da função como ela veio, inclusive os erros.

Para acionar a função, o Kong usa a credencial da AWS disponível no cluster (no AWS Academy, a
LabRole), sem chave fixa. Esse é o primeiro teste da implementação (ponto em aberto 1).

Além disso, a autenticação por CPF depende desta configuração do Kong:

- limite de tentativas por IP na rota de login por CPF, mais rígido que nas demais (sugestão: 5 por
  minuto);
- no plugin JWT, que já valida os tokens, cadastrar o emissor da função (`oficina-auth-cpf`) e
  liberar o cliente só nas quatro rotas de cliente: consultar a OS, consultar o orçamento, aprovar e
  recusar o orçamento;
- gerar um identificador de correlação (`X-Correlation-ID`) para cada requisição.

### 4. Validação e normalização do CPF

As regras são as mesmas da API:

1. Remove tudo que não for dígito (`123.456.789-09` → `12345678909`).
2. Exige exatamente 11 dígitos. CNPJ é recusado, porque o enunciado pede autenticação por CPF.
3. Recusa sequências repetidas, como `00000000000`.
4. Confere os dois dígitos verificadores.

Esse é o mesmo formato em que o CPF fica gravado no banco: só dígitos. Por isso a busca é direta.

### 5. Consulta de existência e situação do cliente

```sql
SELECT id
FROM cliente
WHERE documento = $1
  AND tipo_documento = 'CPF'
  AND ativo;
```

- O banco garante no máximo um cliente ativo por documento.
- Cliente inativo não autentica. Se o cliente for reativado, o mesmo CPF volta a funcionar.
- A função usa um **usuário próprio do banco, só de leitura**, que enxerga apenas as quatro colunas
  necessárias (id, documento, tipo do documento e situação). Ele não lê nome, e-mail, telefone nem
  outras tabelas. Se a função for comprometida, o estrago fica limitado a confirmar se um CPF existe.
- A conexão com o banco é criptografada.
- A função limita quantas execuções rodam ao mesmo tempo e quantas conexões cada uma abre, para não
  disputar o banco com a API em um pico de logins.

### 6. Geração, assinatura, expiração e validação do JWT

| Informação no token | Valor | Para que serve |
| --- | --- | --- |
| Emissor (`iss`) | `oficina-auth-cpf` | O Kong reconhece que o token veio da função e aplica as regras de cliente |
| Cliente (`sub` e `clienteId`) | id do cliente | A API confere se a OS pertence ao cliente |
| Permissões (`escopos`) | `os:ler` e `orcamentos:decidir` | As permissões que a API já confere nas rotas do cliente |
| Emissão e expiração (`iat` e `exp`) | emissão + 1 hora | O Kong e a API recusam token vencido |

- **Assinatura:** HS256, com a mesma chave secreta (`JWT_SECRET`) da API e do Kong. Assim os dois
  aceitam o token sem mudar a forma de validar.
- **Sem id de OS:** o token vale para todas as OS **do cliente**. Quem confere o dono de cada OS é a
  API.
- **Validade:** 1 hora, sem renovação automática, igual ao token da equipe. Autenticar de novo custa
  só um CPF, e um token obtido com o CPF de outra pessoa dura menos.
- **Validação em duas camadas:** o Kong confere assinatura, validade e emissor na entrada, e só deixa
  o cliente passar nas quatro rotas de cliente. A API confere de novo a assinatura, a permissão e se
  a OS é do cliente.

**Ajustes necessários na API**, fora do escopo desta RFC:

- aceitar o token sem id de OS, conferindo o dono da OS pelo id do cliente;
- recusar com `403` qualquer token de cliente fora das quatro rotas de cliente. A regra do Kong não
  basta sozinha, porque outras aplicações dentro do cluster conseguem chamar a API sem passar por ele;
- uma rota para o cliente listar as próprias OS (ponto em aberto 5).

### 7. Segurança das credenciais, permissões IAM e acesso ao banco

**Credenciais:** a chave do JWT e a senha do usuário do banco ficam nos Secrets do GitHub e chegam à
função como variáveis de ambiente, criptografadas pela AWS. Nenhum segredo vai para o código, para
os logs ou para a resposta.

O ideal em produção é o AWS Secrets Manager, que permite trocar as senhas periodicamente. Ele ficou
de fora porque, de dentro da rede privada, só é acessível com recursos cobrados por hora.

**IAM**

- **Permissão da função:** o AWS Academy não permite criar permissões IAM próprias. A função usa a
  role que a conta oferece (LabRole).
- **Quem aciona a função:** o Kong. A função não tem endereço público.
- **Limitação no Academy:** essa permissão é do servidor do cluster, não só do Kong. Outras
  aplicações do cluster, ou quem tiver as credenciais da conta, também conseguiriam acionar a
  função. No laboratório isso fica registrado como limitação: o limite de execuções simultâneas
  segura o volume, a resposta não traz dados pessoais e o alerta de tentativas negadas (seção 8)
  mostra o abuso.
- **Ambiente real:** uma permissão exclusiva para a função e outra exclusiva para o Kong, que só
  consegue acionar as funções de autenticação.

**Rede:** a função fica na rede privada e não aceita conexões de entrada. Só ela e a API acessam o
banco. A função não precisa de internet para autenticar.

**Proteção contra abuso:** o limite de tentativas por IP fica no Kong. O limite de execuções
simultâneas da função protege o banco mesmo quando alguém contorna o Kong.

### 8. Tratamento de erros, logs e observabilidade

**Erros:** o caso de uso devolve erros de negócio (CPF inválido, não autorizado, banco
indisponível), e só a camada de apresentação os traduz para os status HTTP da seção 2. Falhas
inesperadas viram `500`, sem detalhes internos na resposta.

**Logs:** um registro em JSON por chamada, com o identificador de correlação do Kong:

```json
{
  "msg": "autenticacao_cpf",
  "correlationId": "7a1c2f0e-...",
  "resultado": "sucesso",
  "cpf": "***.***.***-09",
  "duracaoMs": 42
}
```

- `resultado` assume `sucesso`, `cpf_invalido`, `nao_autorizado`, `erro_banco` ou `erro_interno`.
- O CPF **nunca** aparece completo: só os dois últimos dígitos, como a API já faz.
- O token, a chave do JWT e a senha do banco nunca são registrados.

**Envio ao New Relic:** os logs da função vão para o CloudWatch Logs e de lá são encaminhados ao New
Relic. Esse caminho não depende de internet na rede privada.

| O que monitorar | De onde vem |
| --- | --- |
| Erros | Logs com `erro_banco` ou `erro_interno` e erros 5xx da rota no Kong |
| Tempo de resposta | `duracaoMs` dos logs e o tempo da rota no Kong |
| Logins com sucesso e negados | Contagem de `sucesso` e `nao_autorizado` por minuto |

**Alertas sugeridos:** qualquer erro de banco ou erro interno em 5 minutos, e um pico de
`nao_autorizado`, que indica alguém testando CPFs.

**Rastreamento:** o identificador de correlação aparece no Kong, na função e na API, e permite
seguir uma requisição de ponta a ponta.

### 9. Estratégia de testes e deploy automatizado

**Testes**, com cobertura mínima de 80%, como na API:

| Tipo | O que cobre |
| --- | --- |
| Unitários | CPFs válidos e inválidos (com e sem máscara, repetidos, dígito errado, CNPJ), cliente ativo, inativo e inexistente, falha do banco, conteúdo e validade do token e cada erro da seção 2 |
| Arquitetura | As camadas só dependem na direção permitida, como na API |
| Integração | Banco de dados de teste com cliente ativo, inativo, inexistente e cadastrado com CNPJ, e o usuário só de leitura |
| Contrato | Um token gerado pela função é aceito pela API na OS do próprio cliente e recusado (`403`) na OS de outro cliente e na listagem geral |
| Pós-deploy | Login com o CPF de um cliente de teste pelo Kong devolve `200`, e o token abre a OS dele |

**Deploy automático por branch**, como exige a Fase 3:

| Quando | O que acontece |
| --- | --- |
| Pull request para `homologacao` ou `main` | Testes, cobertura e validação do Terraform. O merge só é liberado com tudo aprovado |
| Merge na `homologacao` | Deploy automático da função de homologação |
| Merge na `main` | Deploy automático da função de produção |

- **Cada deploy** publica uma nova versão da função e roda o teste pós-deploy. Se ele falhar, a
  função volta sozinha para a versão anterior.
- **Uma função por ambiente:** homologação e produção têm funções separadas, cada uma com o próprio
  banco e os próprios segredos.
- **Regras de proteção:** `main` e `homologacao` não aceitam commit direto. Toda mudança entra por
  pull request.
- **Usuário do banco:** o usuário só de leitura é criado por uma migration, sem senha no código. A
  senha é definida no deploy, a partir de um Secret.

### Passos de implementação

1. Aprovar esta RFC.
2. Testar no AWS Academy se o Kong consegue acionar uma função de teste. Se não conseguir, esta RFC
   precisa ser revista (ponto em aberto 1).
3. Fazer os ajustes na API (seção 6) e criar o usuário só de leitura no banco.
4. Implementar a função em `app-lambda-oficina-auth`: código, testes, Terraform, pipeline e README
   com propósito, tecnologias, passos de execução e deploy, diagrama e coleção Postman do login por
   CPF.
5. Configurar a rota de login por CPF no Kong.
6. Criar no New Relic o painel do login por CPF e os alertas.

## Impacto esperado

**Benefícios**

- O cliente passa a ter acesso autenticado para acompanhar a OS e decidir orçamentos.
- A autenticação escala sozinha e só gera custo quando é usada.
- A função não tem endereço público: a única entrada é o Kong, com HTTPS e limite de tentativas.
- A API e o Kong aceitam o token sem mudar a forma de validar.

**Riscos**

| Risco | Mitigação nesta proposta |
| --- | --- |
| Quem souber o CPF de outra pessoa entra como ela e pode **aprovar ou recusar orçamentos** em nome dela | Token de 1 hora, acesso restrito a quatro rotas, nenhum dado pessoal na resposta, limite de tentativas e alerta de tentativas negadas. A solução de verdade é o OTP (ver Alternativas) |
| O Kong não conseguir acionar a função no AWS Academy | É o primeiro teste da implementação. Se falhar, a alternativa é dar à função um endereço protegido por uma chave que só o Kong conhece |
| A chave do JWT é compartilhada entre a API, o Kong e a função: se vazar num lugar, vale nos três | Só em Secrets e em variável criptografada, nunca em log. Assinatura com chave pública e privada como evolução |
| Token de cliente usado na API por um caminho que não passa pelo Kong | A API também recusa token de cliente fora das rotas de cliente (seção 6) |
| Acionamento da função sem passar pelo Kong, com a permissão compartilhada do Academy | Limite de execuções simultâneas, resposta sem dados pessoais e alerta de tentativas negadas. No ambiente real, permissão exclusiva do Kong |
| Sobrecarga do banco em um pico de logins | Limite de execuções simultâneas e de conexões por execução |

**Impactos operacionais**

- Mais um repositório, com pipeline própria e uma função por ambiente.
- As credenciais do AWS Academy expiram. Um deploy com credenciais vencidas falha antes de mudar
  qualquer recurso e é executado de novo depois de renovar os Secrets.

**Custos** (estimativa para o volume do desafio)

- Lambda: dentro da cota gratuita de 1 milhão de chamadas por mês.
- Logs no CloudWatch e no New Relic: desprezíveis no volume do desafio.
- Não há custo fixo novo.

**Restrições técnicas**

- O login vale só para clientes com **CPF**. Clientes cadastrados com CNPJ não autenticam por esta
  função.
- A função depende dos ajustes na API e da configuração do Kong descritos nas seções 3 e 6.

## Alternativas consideradas

| Alternativa | Por que não foi escolhida |
| --- | --- |
| AWS API Gateway na frente da função | O Kong já é a entrada única da API, e o API Gateway não valida nativamente tokens HS256 |
| Endereço público da função (Function URL) | Exporia a função na internet. Fica como alternativa se o Kong não conseguir acionar a função |
| Login de cliente dentro da própria API | O enunciado pede uma função serverless, e a autenticação ficaria presa à disponibilidade da API |
| Função consultando a API em vez do banco | Exigiria uma credencial que devolve o cadastro completo do cliente. Ler só quatro colunas com um usuário restrito expõe menos |
| Amazon Cognito | Já oferece código por e-mail e SMS, mas exigiria mudar a forma de validar tokens no Kong e na API e manter os clientes em dois lugares. É candidato se o OTP for adotado |
| Assinatura com chave pública e privada (RS256) | É mais segura, porque só a função poderia emitir tokens, mas exige mudar a validação no Kong e na API. Fica como evolução |
| AWS Secrets Manager | Recomendado em produção, por permitir trocar as senhas periodicamente. Ficou de fora por ter custo por hora para ser acessado da rede privada |
| Node.js ou Python | Obrigariam a reescrever a regra do CPF e a geração do token em outra linguagem. O time trabalha em Go |
| Implementar o OTP agora | O enunciado pede autenticação por CPF. O OTP dobra o fluxo, precisa guardar códigos e depende de o cliente ter e-mail cadastrado, que hoje é opcional. Fica como evolução recomendada, detalhada abaixo |

### Avaliação do mecanismo adicional (OTP)

**Conclusão:** em um ambiente real, autenticar só com CPF **não é suficiente**. O token permite
aprovar orçamentos, uma ação com efeito financeiro para o cliente. A recomendação é adotar um código
de uso único (OTP) por **e-mail** como segunda etapa, quando o sistema sair do contexto do desafio:

1. O cliente informa o CPF em `POST /autenticacao/cpf/codigo` e recebe no e-mail cadastrado um
   código de 6 dígitos, válido por 5 minutos e com no máximo 5 tentativas. A resposta é sempre a
   mesma, exista o CPF ou não.
2. O cliente envia o CPF e o código em `POST /autenticacao/cpf` e recebe o mesmo token desta RFC.

O e-mail é preferível ao SMS porque o cliente já tem e-mail no cadastro e a API já envia e-mails. SMS
tem custo por mensagem. O contrato e o token desta RFC foram desenhados para que a segunda etapa seja
**acrescentada** sem quebrar quem já usa a autenticação.

## Pontos em aberto

| # | Ponto | Recomendação desta RFC |
| --- | --- | --- |
| 1 | O Kong consegue acionar a função com a permissão disponível no AWS Academy? | Testar antes de tudo. Se não conseguir, endereço da função protegido por uma chave que só o Kong conhece |
| 2 | Validade do token do cliente: 1 hora ou 24 horas? | 1 hora, igual ao token da equipe |
| 3 | Segredos em variável criptografada ou no AWS Secrets Manager? | Variável criptografada no desafio. Secrets Manager em produção |
| 4 | Homologação e produção usam bancos ou usuários separados? | Um usuário só de leitura por banco, e a função de cada ambiente com as credenciais do seu |
| 5 | Rota para o cliente listar as próprias OS | Criar na API, filtrada pelo cliente do token, e incluir nas rotas de cliente do Kong |
| 6 | O token obtido só com CPF já pode aprovar e recusar orçamentos, ou só consultar até existir o OTP? | Liberar os dois, porque o desafio pede o fluxo completo, com o risco registrado. Rever ao adotar o OTP |
| 7 | Clientes com CNPJ terão alguma forma de autenticação? | Não nesta entrega. Registrar como limitação |
| 8 | A conta do AWS Academy permite reservar execuções simultâneas para a função? | Conferir na conta antes do primeiro deploy |

## Tarefas de implementação

Tarefas da implementação da AWS Lambda, no repositório `app-lambda-oficina-auth`.

| # | Tarefa | Depende de |
| --- | --- | --- |
| 1 | Criar o repositório `app-lambda-oficina-auth` | — |
| 2 | Validação e normalização do CPF | 1 |
| 3 | Consulta do cliente no banco | 1 |
| 4 | Geração do JWT | 1 |
| 5 | Caso de uso "autenticar cliente" | 2, 3 e 4 |
| 6 | Contrato HTTP e tratamento de erros | 5 |
| 7 | Logs estruturados | 6 |
| 8 | Infraestrutura da função com Terraform | 1 |
| 9 | Pipeline de CI/CD com deploy automático | 8 |
| 10 | Monitoramento da função no New Relic | 7 e 9 |
| 11 | README e coleção Postman | 9 |

### 1. Criar o repositório `app-lambda-oficina-auth`

- [ ] Criar o repositório na organização e adicionar o usuário `soat-architecture`.
- [ ] Criar a estrutura em camadas: domínio, aplicação, infraestrutura e apresentação.
- [ ] Adicionar o teste de arquitetura que garante a direção das dependências entre as camadas.
- [ ] Criar as branches `main` e `homologacao` e protegê-las: sem commit direto, merge só por pull
  request com a CI aprovada.

**Critério de aceite:** o repositório compila, o teste de arquitetura passa e as duas branches
estão protegidas.

### 2. Validação e normalização do CPF

- [ ] Remover tudo que não for dígito.
- [ ] Exigir exatamente 11 dígitos e recusar CNPJ.
- [ ] Recusar sequências repetidas, como `00000000000`.
- [ ] Conferir os dois dígitos verificadores.
- [ ] Testes: CPF com e sem máscara, repetido, dígito errado, 10 e 12 dígitos, CNPJ e letras no meio.

**Critério de aceite:** todos os casos de teste passam.

### 3. Consulta do cliente no banco

- [ ] Buscar o id do cliente pelo documento, só se for CPF e o cliente estiver ativo.
- [ ] Usar o usuário só de leitura, com conexão criptografada e poucas conexões por execução.
- [ ] Devolver "não encontrado" para cliente inexistente, inativo ou CNPJ, e "banco indisponível"
  quando a conexão falhar.
- [ ] Teste de integração com banco de teste: cliente ativo, inativo, inexistente e cadastrado com
  CNPJ.

**Critério de aceite:** a consulta devolve o id só para cliente ativo com CPF, e o teste de
integração passa.

### 4. Geração do JWT

- [ ] Assinar com HS256 e a chave `JWT_SECRET`.
- [ ] Preencher emissor `oficina-auth-cpf`, id do cliente (`sub` e `clienteId`), permissões
  `os:ler` e `orcamentos:decidir`, emissão e expiração em 1 hora.
- [ ] Não incluir id de OS nem dados pessoais.
- [ ] Testes com relógio fixo: conteúdo, validade de 1 hora, algoritmo e recusa de token adulterado.

**Critério de aceite:** os testes passam, e o token tem só as informações da seção 6.

### 5. Caso de uso "autenticar cliente"

- [ ] Criar os contratos para buscar o cliente e para gerar o token.
- [ ] Juntar validação do CPF, consulta e geração do token.
- [ ] Devolver erros de negócio: CPF inválido, não autorizado e banco indisponível.
- [ ] Testes com dublês: cliente ativo, inativo e inexistente, e falha do banco.

**Critério de aceite:** os testes do caso de uso passam sem banco e sem AWS.

### 6. Contrato HTTP e tratamento de erros

- [ ] Ler `{ "cpf": "..." }` do corpo da requisição.
- [ ] Responder `200` com `accessToken`, `tokenType` e `expiresIn`, sem dados pessoais.
- [ ] Responder `400` para corpo inválido, CPF ausente ou inválido.
- [ ] Responder `401` para não cadastrado, CNPJ ou inativo, sempre com a mesma mensagem.
- [ ] Responder `503` para banco indisponível e `500` para falha inesperada, sem detalhes internos.
- [ ] Usar o formato de erro Problem Details.
- [ ] Testes para cada status da tabela de erros da seção 2.

**Critério de aceite:** cada linha da tabela de erros tem um teste que passa.

### 7. Logs estruturados

- [ ] Um registro em JSON por chamada, com `correlationId`, resultado, CPF mascarado e duração.
- [ ] Resultados: `sucesso`, `cpf_invalido`, `nao_autorizado`, `erro_banco` ou `erro_interno`.
- [ ] CPF só com os dois últimos dígitos.
- [ ] Nunca registrar o token, a chave do JWT nem a senha do banco.
- [ ] Teste que confere a máscara e a ausência de segredos no log.

**Critério de aceite:** os logs aparecem no CloudWatch no formato definido, sem dados sensíveis.

### 8. Infraestrutura da função com Terraform

- [ ] Criar as funções `oficina-auth-cpf-homologacao` e `oficina-auth-cpf-producao`.
- [ ] Usar a role disponível no AWS Academy (LabRole).
- [ ] Colocar a função na rede privada, sem conexões de entrada e com acesso só ao banco.
- [ ] Passar a chave do JWT e a senha do banco como variáveis de ambiente criptografadas, vindas dos
  Secrets do GitHub.
- [ ] Reservar o limite de execuções simultâneas, conferindo se a conta do Academy permite.
- [ ] Criar o grupo de logs no CloudWatch, com retenção definida.
- [ ] Publicar versões e criar o alias `live`.

**Critério de aceite:** o Terraform cria as duas funções, e cada uma alcança o banco do seu
ambiente.

### 9. Pipeline de CI/CD com deploy automático

- [ ] CI em pull request para `homologacao` ou `main`: testes, cobertura mínima de 80%, build e
  validação do Terraform.
- [ ] Deploy automático da função de homologação a cada merge na `homologacao`.
- [ ] Deploy automático da função de produção a cada merge na `main`.
- [ ] Usar os Secrets de cada ambiente e conferir a conta AWS antes de mudar qualquer recurso.
- [ ] Teste pós-deploy: acionar a função com o CPF de um cliente de teste e esperar `200` com token.
- [ ] Se o teste pós-deploy falhar, voltar o alias `live` para a versão anterior.

**Critério de aceite:** um merge na `homologacao` publica a função sem passo manual, e um teste
pós-deploy com falha desfaz o deploy.

### 10. Monitoramento da função no New Relic

- [ ] Encaminhar os logs da função do CloudWatch para o New Relic.
- [ ] Painel do login por CPF: erros, tempo de resposta e logins com sucesso e negados por minuto.
- [ ] Alerta para qualquer `erro_banco` ou `erro_interno` em 5 minutos.
- [ ] Alerta para pico de `nao_autorizado`.

**Critério de aceite:** uma chamada à função aparece no painel, e um erro forçado dispara o alerta.

### 11. README e coleção Postman

- [ ] README com propósito, tecnologias, passos de execução e deploy e diagrama da função.
- [ ] Explicar no README que não há Dockerfile, porque a função é publicada como `.zip`.
- [ ] Coleção Postman de `POST /autenticacao/cpf`: sucesso, CPF inválido e não autorizado.
- [ ] Link da coleção no README.

**Critério de aceite:** outra pessoa do grupo consegue rodar os testes, fazer o deploy e chamar a
função seguindo só o README.
