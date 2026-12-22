# RFC-004 – Integração do Kong com a AWS Lambda

**Data:** 22/12/2026

**Status:** Rascunho

**Autor:** João Victor

**Documentos relacionados:** [RFC-001 – Estratégia de implementação do Kong Gateway](RFC-001-estrategia-kong-gateway.md)
e [RFC-003 – Estratégia de implementação da AWS Lambda](RFC-003-estrategia-aws-lambda.md)

> A RFC-001 está em revisão na branch `docs/rfc-kong-gateway` e só aparece nesta pasta depois do
> merge.

## Resumo

Definir como o Kong e a função de login por CPF se conectam: como o Kong aciona a função, qual
função cada ambiente usa, o que passa de um lado para o outro, como os erros chegam ao cliente,
como o Kong passa a aceitar o token gerado pela função e como validar o caminho completo.

## Problema

A RFC-001 define o Kong: instalação, rotas, conferência dos tokens, proteções e monitoramento. A
RFC-003 define a Lambda: validação do CPF, consulta do cliente e geração do token. A RFC-001 deixa
os detalhes da integração com a Lambda para um documento próprio, e a RFC-003 lista o que precisa
do Kong sem detalhar como as duas partes se encaixam.

Sem esta RFC, ficam sem dono:

- a forma como o Kong aciona a função e com qual credencial;
- qual função o Kong de cada ambiente aciona e o que acontece quando a função é atualizada;
- o que o Kong repassa para a função e o que devolve ao cliente, inclusive nos erros;
- quanto tempo o Kong espera pela função e o que faz quando ela falha;
- o cadastro, no Kong, do token gerado pela função;
- o rastreio de uma requisição do Kong até a função;
- o teste do caminho completo: login pelo Kong e uso do token nas rotas do cliente.

Além disso, as duas RFCs divergem em alguns pontos, que precisam ser alinhados (seção 8).

## Proposta técnica

### Visão geral

```mermaid
sequenceDiagram
    autonumber
    participant C as Cliente
    participant K as Kong
    participant L as Lambda
    participant A as API
    C->>K: POST /autenticacao/cpf com o CPF (HTTPS)
    K->>K: confere o limite de tentativas e gera o código de rastreio
    K->>L: aciona a função pela AWS, com o CPF e o código de rastreio
    L-->>K: resposta da função (token ou erro)
    K-->>C: mesma resposta, com o código de rastreio
    C->>K: consulta a própria OS com o token
    K->>K: o token é verdadeiro, está na validade e é de cliente?
    K->>A: repassa a consulta
    A-->>K: dados da OS
    K-->>C: dados da OS
```

O Kong é a única entrada. A função não tem endereço público e só é acionada pelo Kong. Depois do
login, o token do cliente é conferido pelo Kong e pela API, sem passar de novo pela função.

### 1. Como o Kong aciona a função

- O Kong usa o plugin `aws-lambda` e aciona a função **diretamente pela AWS**, e não pela internet.
  A função continua sem endereço público.
- Para acionar a função, o Kong usa a credencial da AWS disponível no cluster (no AWS Academy, a
  LabRole), sem chave fixa guardada no Kong.
- Esse é o **primeiro teste da integração**: as duas RFCs dependem dele (tarefa INT-02).
- **Plano B**, se o Kong não conseguir acionar a função dessa forma: a função ganha um endereço
  próprio, que só aceita chamadas com uma chave secreta que apenas o Kong conhece. É o mesmo plano B
  das RFC-001 e RFC-003.

### 2. Uma função para cada ambiente

| Ambiente | O Kong aciona |
| --- | --- |
| Homologação | A versão publicada (alias `live`) da função de homologação |
| Produção | A versão publicada (alias `live`) da função de produção |

- Cada deploy da Lambda publica uma nova versão e move o alias `live`. O Kong sempre aciona o alias,
  então **não precisa mudar** a cada deploy da função.
- Se a equipe optar por um único Kong para os dois ambientes (ponto em aberto 2 da RFC-001), cada
  ambiente terá a própria rota de login apontando para a sua função.

### 3. Rota de login por CPF

- A rota `POST /autenticacao/cpf` é pública, como na RFC-001.
- O limite de tentativas por IP (5 por minuto, RFC-001) é conferido **antes** de acionar a função.
  Quem passa do limite recebe `429` sem chegar a ela.
- O Kong gera o código de rastreio (`X-Correlation-ID`) e repassa para a função o corpo da
  requisição e esse código.
- O Kong devolve ao cliente a resposta da função **como ela veio**: o status, o corpo e os
  cabeçalhos. Assim, o token e os erros chegam no formato definido pela RFC-003.
- O CPF e o token não aparecem nos logs do Kong.

### 4. Respostas, erros e tempo de espera

| Status | Quando | Quem gera |
| --- | --- | --- |
| `200` | Cliente ativo: devolve o token | Lambda |
| `400` | CPF ausente ou inválido | Lambda |
| `401` | CPF não cadastrado, cadastrado como CNPJ ou de cliente inativo, sempre com a mesma mensagem | Lambda |
| `503` | Banco de dados indisponível | Lambda |
| `500` | Falha inesperada na função | Lambda |
| `429` | Limite de tentativas atingido | Kong |
| `502` | O Kong não conseguiu acionar a função | Kong |
| `504` | A função demorou mais que o tempo de espera | Kong |

- O Kong espera um pouco mais que o tempo máximo da função, para não cortar uma resposta válida.
- O Kong **não repete** a chamada à função quando ela falha. O cliente recebe o erro e pode tentar
  de novo, dentro do limite de tentativas.
- Os erros gerados pelo Kong (`429`, `502` e `504`) seguem o formato de erro do Kong, que ainda está
  em aberto na RFC-001 (ponto em aberto 6).

### 5. Aceitar no Kong o token gerado pela função

O Kong já confere os tokens JWT com o plugin JWT (RFC-001). Para aceitar o token da função:

- cadastrar no plugin JWT o emissor da função, `oficina-auth-cpf`, com a mesma chave secreta usada
  pela função;
- identificar esse emissor como **cliente** e liberar o token só nas quatro rotas de cliente:
  consultar a OS, consultar o orçamento, aprovar e recusar o orçamento;
- manter a segunda conferência na API, que verifica a permissão e se a OS é do cliente.

**Chave secreta dos tokens:** é a mesma na API, no Kong e na função. Na função, ela fica numa
variável de ambiente criptografada (RFC-003); no Kong, num segredo do cluster. Isso responde ao
ponto em aberto 4 da RFC-001. Uma troca da chave precisa ser feita nos três lugares ao mesmo tempo.

### 6. Rastreio de ponta a ponta

- O Kong gera o `X-Correlation-ID`, envia para a função e devolve ao cliente.
- A função registra esse código em cada log (RFC-003), e o Kong registra o mesmo código nos logs
  dele.
- Com isso, uma tentativa de login pode ser localizada nos dois lados pelo mesmo código.

**Sinais da integração** que o monitoramento deve mostrar:

| Sinal | De onde vem |
| --- | --- |
| Falhas ao acionar a função e demoras | Respostas `502` e `504` da rota de login no Kong |
| Tempo de resposta do login | Tempo da rota de login no Kong |
| Logins com sucesso e negados | Logs da função |
| Tentativas bloqueadas | Respostas `429` da rota de login no Kong |

A forma de enviar esses dados ao New Relic segue a RFC de observabilidade.

### 7. Como vamos validar

- [ ] O Kong aciona a função pela AWS, e a função não tem endereço público.
- [ ] O Kong de cada ambiente aciona a função do seu ambiente.
- [ ] Um deploy da Lambda passa a valer sem nenhuma mudança no Kong.
- [ ] Login pelo Kong com o CPF de um cliente ativo devolve `200` com o token.
- [ ] CPF inválido devolve `400`. CPF inexistente, de cliente inativo ou cadastrado como CNPJ devolve
  o mesmo `401`.
- [ ] A 6ª tentativa no mesmo minuto, do mesmo IP, recebe `429` sem acionar a função.
- [ ] Com a função fora do ar ou lenta, o Kong devolve `502` ou `504`, sem repetir a chamada.
- [ ] O token da função abre a própria OS e é recusado na OS de outro cliente, na listagem geral e
  nas rotas da equipe.
- [ ] Um token com outro emissor ou outra chave é recusado.
- [ ] O mesmo `X-Correlation-ID` aparece na resposta, nos logs do Kong e nos logs da função.
- [ ] O CPF e o token não aparecem nos logs do Kong.

### 8. Alinhamentos entre as RFCs

| Tema | RFC-001 (Kong) | RFC-003 (Lambda) | Proposta desta RFC |
| --- | --- | --- | --- |
| Resposta de erro do login | Mesma mensagem para CPF inválido, inexistente ou de cliente inativo | `400` para CPF inválido e o mesmo `401` para inexistente, inativo ou CNPJ | Seguir a RFC-003: um CPF com formato errado não revela nada sobre os clientes, e o `401` continua igual nos casos que revelariam. Ajustar o texto da RFC-001 |
| CPF nos logs | CPF nunca aparece nos logs | CPF mascarado, com os dois últimos dígitos | Decidir em grupo. A regra mais rígida (sem CPF nem mascarado) também é a da RFC de observabilidade |
| Validade do token do cliente | 1 hora no texto, mas em aberto entre 1 e 24 horas | 1 hora | 1 hora, nas duas RFCs |
| Chave secreta dos tokens na função | Em aberto | Variável de ambiente criptografada | Variável criptografada no desafio e Secrets Manager em produção |
| Plano B para acionar a função | Endereço da função protegido por senha | Endereço da função protegido por chave | Iguais: manter o mesmo texto nas duas RFCs |

## Impacto esperado

**Benefícios**

- O login por CPF passa a funcionar pela mesma entrada da API, com HTTPS e limite de tentativas.
- A função continua sem endereço público.
- Deploys da função não exigem mudança no Kong.
- Cada tentativa de login pode ser rastreada do Kong até a função.

**Riscos**

| Risco | Como lidamos |
| --- | --- |
| O Kong não conseguir acionar a função com a credencial do AWS Academy | Primeiro teste da integração (INT-02). Se falhar, plano B (INT-03) |
| A credencial do cluster também permite que outras aplicações acionem a função, sem passar pelo Kong | Limitação do AWS Academy, registrada na RFC-003. A função limita as execuções simultâneas, não devolve dados pessoais e há alerta de tentativas negadas |
| Função fora do ar ou lenta impede todos os logins de clientes | O Kong devolve `502` ou `504` rapidamente, e o alerta de falhas da rota de login avisa a equipe |
| Chave secreta diferente entre a função e o Kong faz todos os tokens de cliente serem recusados | Teste do token pelo Kong em cada deploy (INT-12) e troca da chave feita nos três lugares ao mesmo tempo |
| Kong apontando para a função do ambiente errado | Um teste por ambiente confirma qual função respondeu (INT-04) |

**Custos:** nenhum custo novo. O acionamento da função pelo Kong entra na cota gratuita da Lambda.

## Alternativas consideradas

| Alternativa | Por que não foi escolhida |
| --- | --- |
| AWS API Gateway entre o Kong e a função | Seria uma segunda porta de entrada, com custo e configuração a mais, sem ganho sobre o acionamento direto |
| Endereço próprio da função, protegido por chave | Expõe a função na internet. Fica como plano B |
| Kong chamar a API, e a API acionar a função | A API viraria intermediária do login, e uma falha nela também derrubaria a autenticação |
| Repetir a chamada à função quando ela falha | Somaria tempo de espera ao cliente e mascararia falhas. O cliente pode tentar de novo dentro do limite |

## Pontos em aberto

| # | Ponto | Recomendação desta RFC |
| --- | --- | --- |
| 1 | O Kong consegue acionar a função com a credencial do AWS Academy? | Testar antes de tudo (INT-02). Se não conseguir, plano B |
| 2 | Um Kong por ambiente ou um só para os dois (ponto em aberto 2 da RFC-001)? | Qualquer um funciona: cada ambiente aponta para a própria função |
| 3 | Formato dos erros `429`, `502` e `504` do Kong (ponto em aberto 6 da RFC-001) | Aproximar do formato de erro da API, para o cliente tratar tudo do mesmo jeito |
| 4 | CPF mascarado nos logs da função ou nenhum CPF nos logs? | Decidir em grupo (seção 8) |

## Tarefas de implementação

As tarefas abaixo cobrem só a ligação entre o Kong e a Lambda. A instalação do Kong está na
RFC-001, e a construção da função, na RFC-003. Algumas tarefas substituem tarefas da RFC-001, para
não haver trabalho duplicado: INT-02 equivale à KONG-06, INT-05 à KONG-15 e INT-08 à KONG-16.

| ID | Tarefa | Onde | Dependência | Critério de conclusão |
| --- | --- | --- | --- | --- |
| INT-01 | Alinhar as RFCs do Kong e da Lambda | Equipe | — | Os pontos da seção 8 decididos e refletidos nas RFC-001 e RFC-003. |
| INT-02 | Testar se o Kong consegue acionar a função | infra-oficina-k8s | KONG-03 | O Kong aciona uma função de teste pela AWS, com a credencial do cluster e sem chave fixa. Se não conseguir, o plano B é adotado. |
| INT-03 | Adotar o plano B (só se a INT-02 falhar) | app-lambda-oficina-auth e pos-fiap-oficina-mecanica | INT-02 | A função tem endereço próprio que só aceita chamadas com a chave do Kong, guardada em segredo dos dois lados. |
| INT-04 | Ligar cada ambiente à sua função | pos-fiap-oficina-mecanica | INT-02 ou INT-03 e a função publicada (RFC-003) | O Kong de homologação aciona a função de homologação e o de produção, a de produção, sempre pelo alias `live`. Um deploy da função passa a valer sem mudar o Kong. |
| INT-05 | Criar a rota de login por CPF ligada à função | pos-fiap-oficina-mecanica | INT-04 e KONG-09 | `POST /autenticacao/cpf` aciona a função, repassa o corpo e o código de rastreio e devolve a resposta como ela veio. O CPF não aparece nos logs do Kong. |
| INT-06 | Configurar o tempo de espera e as falhas da chamada | pos-fiap-oficina-mecanica | INT-05 e KONG-14 | O Kong espera um pouco mais que a função, não repete a chamada e devolve `502` ou `504` quando a função falha ou demora. |
| INT-07 | Aplicar o limite de tentativas antes de acionar a função | pos-fiap-oficina-mecanica | INT-05 e KONG-13 | A 6ª tentativa no mesmo minuto, do mesmo IP, recebe `429` sem acionar a função. |
| INT-08 | Aceitar no Kong o token gerado pela função | pos-fiap-oficina-mecanica | INT-05, KONG-10 e KONG-11 | Emissor `oficina-auth-cpf` cadastrado como cliente. O token passa nas quatro rotas de cliente e é recusado nas demais. Token com outro emissor ou outra chave é recusado. |
| INT-09 | Alinhar a chave secreta dos tokens nos três lados | Equipe | INT-08 | A mesma chave na API, no Kong e na função, guardada só em segredos e variáveis criptografadas, com o passo a passo da troca documentado. |
| INT-10 | Levar o código de rastreio até a função | pos-fiap-oficina-mecanica e app-lambda-oficina-auth | INT-05 e KONG-18 | O mesmo `X-Correlation-ID` aparece na resposta, nos logs do Kong e nos logs da função. |
| INT-11 | Rodar o teste ponta a ponta | Equipe | INT-05 a INT-10 e KONG-08 | Todos os itens de "Como vamos validar" marcados, com evidências. |
| INT-12 | Testar o login pelo Kong após cada deploy | pos-fiap-oficina-mecanica e app-lambda-oficina-auth | INT-11 | Depois de cada deploy do Kong ou da função, um login pelo Kong com o CPF de um cliente de teste devolve `200`, e o token abre a OS dele. Se falhar, o deploy é marcado como falho. |
| INT-13 | Documentar a integração | app-lambda-oficina-auth e pos-fiap-oficina-mecanica | INT-11 | O README explica como o Kong aciona a função (e o plano B, se adotado), e a coleção Postman faz o login pelo Kong. |
