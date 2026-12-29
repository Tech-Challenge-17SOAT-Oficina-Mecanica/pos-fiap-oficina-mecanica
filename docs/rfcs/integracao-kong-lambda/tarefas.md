# Tarefas da integração do Kong com a AWS Lambda

Plano vinculado à RFC-004 — Integração do Kong com a AWS Lambda, cujo documento ainda não está disponível.
Consulte os [materiais e a pendência desta proposta](README.md).
Todas as tarefas estão pendentes, e os responsáveis serão definidos pela equipe.

As tarefas cobrem só a ligação entre o Kong e a Lambda. A instalação do Kong está na RFC-001, e a
construção da função, na RFC-003. Algumas tarefas substituem tarefas da RFC-001, para não haver
trabalho duplicado: INT-02 equivale à KONG-06, INT-05 à KONG-15 e INT-08 à KONG-16.

## Visão geral

| ID | Tarefa | Onde | Depende de |
| --- | --- | --- | --- |
| INT-01 | Alinhar as RFCs do Kong e da Lambda | Equipe | — |
| INT-02 | Testar se o Kong consegue acionar a função | infra-oficina-k8s | KONG-03 |
| INT-03 | Adotar o plano B (só se a INT-02 falhar) | app-lambda-oficina-auth e pos-fiap-oficina-mecanica | INT-02 |
| INT-04 | Ligar cada ambiente à sua função | pos-fiap-oficina-mecanica | INT-02 ou INT-03 e a função publicada |
| INT-05 | Criar a rota de login por CPF ligada à função | pos-fiap-oficina-mecanica | INT-04 e KONG-09 |
| INT-06 | Configurar o tempo de espera e as falhas da chamada | pos-fiap-oficina-mecanica | INT-05 e KONG-14 |
| INT-07 | Aplicar o limite de tentativas antes de acionar a função | pos-fiap-oficina-mecanica | INT-05 e KONG-13 |
| INT-08 | Aceitar no Kong o token gerado pela função | pos-fiap-oficina-mecanica | INT-05, KONG-10 e KONG-11 |
| INT-09 | Alinhar a chave secreta dos tokens nos três lados | Equipe | INT-08 |
| INT-10 | Levar o código de rastreio até a função | pos-fiap-oficina-mecanica e app-lambda-oficina-auth | INT-05 e KONG-18 |
| INT-11 | Rodar o teste ponta a ponta | Equipe | INT-05 a INT-10 e KONG-08 |
| INT-12 | Testar o login pelo Kong após cada deploy | pos-fiap-oficina-mecanica e app-lambda-oficina-auth | INT-11 |
| INT-13 | Documentar a integração | app-lambda-oficina-auth e pos-fiap-oficina-mecanica | INT-11 |

## Preparação

### INT-01 – Alinhar as RFCs do Kong e da Lambda

**Onde:** equipe · **Depende de:** nada

As RFC-001 e RFC-003 divergem em alguns pontos que afetam a integração. Eles precisam ser decididos
antes da configuração.

- [ ] Resposta de erro do login: `400` para CPF inválido e o mesmo `401` para inexistente, inativo
  ou CNPJ, como na RFC-003.
- [ ] CPF nos logs da função: mascarado ou nenhum CPF.
- [ ] Validade do token do cliente: 1 hora nas duas RFCs.
- [ ] Chave secreta dos tokens na função: variável criptografada no desafio.
- [ ] Mesmo texto para o plano B nas duas RFCs.

**Critério de conclusão:** os pontos decididos e refletidos nas RFC-001 e RFC-003.

### INT-02 – Testar se o Kong consegue acionar a função

**Onde:** infra-oficina-k8s · **Depende de:** KONG-03 (Kong instalado)

Primeiro teste da integração. As duas RFCs dependem dele.

- [ ] Criar uma função de teste simples.
- [ ] Configurar uma rota de teste no Kong com o plugin `aws-lambda`.
- [ ] Usar a credencial da AWS disponível no cluster (LabRole), sem chave fixa no Kong.
- [ ] Chamar a rota de teste e confirmar a resposta da função.
- [ ] Registrar o resultado e remover a rota e a função de teste.

**Critério de conclusão:** o Kong aciona a função de teste pela AWS. Se não conseguir, a INT-03 é
executada.

### INT-03 – Adotar o plano B (só se a INT-02 falhar)

**Onde:** app-lambda-oficina-auth e pos-fiap-oficina-mecanica · **Depende de:** INT-02

- [ ] Dar à função um endereço próprio.
- [ ] Fazer a função aceitar só chamadas com uma chave secreta que apenas o Kong conhece.
- [ ] Guardar essa chave em segredo, na função e no Kong.
- [ ] Atualizar as RFC-001, RFC-003 e RFC-004 com a decisão.

**Critério de conclusão:** o Kong aciona a função pelo endereço próprio, e uma chamada sem a chave é
recusada.

## Ligação do Kong com a função

### INT-04 – Ligar cada ambiente à sua função

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** INT-02 ou INT-03 e a função publicada
(RFC-003)

- [ ] Configurar o Kong de homologação para acionar a função de homologação, pelo alias `live`.
- [ ] Configurar o Kong de produção para acionar a função de produção, pelo alias `live`.
- [ ] Se houver um único Kong, criar uma rota de login por ambiente.
- [ ] Fazer um deploy da função e confirmar que ele passa a valer sem mudar o Kong.

**Critério de conclusão:** cada ambiente aciona a própria função, confirmado por um teste em cada um.

### INT-05 – Criar a rota de login por CPF ligada à função

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** INT-04 e KONG-09 (rotas cadastradas)

- [ ] Criar a rota pública `POST /autenticacao/cpf` acionando a função.
- [ ] Repassar à função o corpo da requisição e o `X-Correlation-ID`.
- [ ] Devolver ao cliente a resposta da função como ela veio: status, corpo e cabeçalhos.
- [ ] Garantir que o CPF e o token não aparecem nos logs do Kong.

**Critério de conclusão:** o login pelo Kong devolve `200` com o token para cliente ativo, e os
erros chegam no formato da função.

### INT-06 – Configurar o tempo de espera e as falhas da chamada

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** INT-05 e KONG-14 (erros do Kong)

- [ ] Configurar o Kong para esperar um pouco mais que o tempo máximo da função.
- [ ] Desligar a repetição automática da chamada à função.
- [ ] Devolver `502` quando o Kong não conseguir acionar a função.
- [ ] Devolver `504` quando a função demorar mais que o tempo de espera.

**Critério de conclusão:** com a função fora do ar ou lenta, o Kong devolve `502` ou `504` sem
repetir a chamada.

### INT-07 – Aplicar o limite de tentativas antes de acionar a função

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** INT-05 e KONG-13 (limites de chamadas)

- [ ] Conferir o limite de 5 tentativas por minuto, por IP, antes de acionar a função.
- [ ] Confirmar nos logs da função que as tentativas bloqueadas não chegam a ela.

**Critério de conclusão:** a 6ª tentativa no mesmo minuto, do mesmo IP, recebe `429` sem acionar a
função, e outro IP continua passando.

## Token e segurança

### INT-08 – Aceitar no Kong o token gerado pela função

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** INT-05, KONG-10 (conferência dos tokens) e
KONG-11 (rotas de cliente)

- [ ] Cadastrar no plugin JWT o emissor `oficina-auth-cpf`, com a mesma chave secreta da função.
- [ ] Identificar esse emissor como cliente.
- [ ] Liberar o token só nas quatro rotas de cliente: consultar a OS, consultar o orçamento, aprovar
  e recusar o orçamento.
- [ ] Testar que um token com outro emissor ou outra chave é recusado.

**Critério de conclusão:** o token da função passa nas quatro rotas de cliente e é recusado na
listagem geral e nas rotas da equipe.

### INT-09 – Alinhar a chave secreta dos tokens nos três lados

**Onde:** equipe · **Depende de:** INT-08

- [ ] Usar a mesma chave na API, no Kong e na função.
- [ ] Guardar a chave só em segredos do cluster e em variáveis criptografadas da função, nunca no
  Git.
- [ ] Documentar o passo a passo para trocar a chave nos três lugares ao mesmo tempo.

**Critério de conclusão:** a chave está igual nos três lados, e a troca está documentada.

## Rastreio, testes e documentação

### INT-10 – Levar o código de rastreio até a função

**Onde:** pos-fiap-oficina-mecanica e app-lambda-oficina-auth · **Depende de:** INT-05 e KONG-18
(código de rastreio)

- [ ] Repassar à função o `X-Correlation-ID` gerado pelo Kong.
- [ ] Registrar o código nos logs do Kong e da função.
- [ ] Devolver o código ao cliente na resposta.

**Critério de conclusão:** uma mesma tentativa de login é localizada nos logs do Kong e da função
pelo mesmo código.

### INT-11 – Rodar o teste ponta a ponta

**Onde:** equipe · **Depende de:** INT-05 a INT-10 e KONG-08 (API aceita o token do cliente)

- [ ] Cliente ativo: login pelo Kong devolve `200` com o token.
- [ ] CPF inválido: `400`.
- [ ] CPF inexistente, de cliente inativo ou cadastrado como CNPJ: o mesmo `401`.
- [ ] 6ª tentativa no mesmo minuto: `429`.
- [ ] Função fora do ar ou lenta: `502` ou `504`.
- [ ] O token abre a própria OS e é recusado na OS de outro cliente, na listagem geral e nas rotas
  da equipe.
- [ ] O mesmo `X-Correlation-ID` aparece na resposta e nos logs do Kong e da função.
- [ ] O CPF e o token não aparecem nos logs do Kong.

**Critério de conclusão:** todos os itens de "Como vamos validar" da RFC-004 marcados, com
evidências.

### INT-12 – Testar o login pelo Kong após cada deploy

**Onde:** pos-fiap-oficina-mecanica e app-lambda-oficina-auth · **Depende de:** INT-11

- [ ] Depois de cada deploy do Kong ou da função, fazer um login pelo Kong com o CPF de um cliente
  de teste.
- [ ] Usar o token recebido para abrir a OS desse cliente.
- [ ] Marcar o deploy como falho se o login ou a consulta falharem.

**Critério de conclusão:** o teste roda sozinho nas pipelines e falha quando a integração quebra.

### INT-13 – Documentar a integração

**Onde:** app-lambda-oficina-auth e pos-fiap-oficina-mecanica · **Depende de:** INT-11

- [ ] Explicar no README como o Kong aciona a função e, se adotado, o plano B.
- [ ] Incluir na coleção Postman o login pelo Kong e o uso do token nas rotas de cliente.

**Critério de conclusão:** outra pessoa do grupo consegue fazer o login pelo Kong e usar o token
seguindo só a documentação.
