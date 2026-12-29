# Tarefas da implementação da AWS Lambda

Plano vinculado à [RFC-003 – Estratégia de implementação da AWS Lambda](RFC-003-estrategia-aws-lambda.md).
Todas as tarefas estão pendentes, e os responsáveis serão definidos pela equipe.

As tarefas cobrem só a implementação da função de login por CPF, no repositório
`app-lambda-oficina-auth`. A ligação com o Kong está nas
[tarefas da integração do Kong com a AWS Lambda](tarefas-integracao-kong-lambda.md).

## Visão geral

| ID | Tarefa | Depende de |
| --- | --- | --- |
| LAMBDA-01 | Criar o repositório `app-lambda-oficina-auth` | — |
| LAMBDA-02 | Validação e normalização do CPF | LAMBDA-01 |
| LAMBDA-03 | Consulta do cliente no banco | LAMBDA-01 |
| LAMBDA-04 | Geração do JWT | LAMBDA-01 |
| LAMBDA-05 | Caso de uso "autenticar cliente" | LAMBDA-02, LAMBDA-03 e LAMBDA-04 |
| LAMBDA-06 | Contrato HTTP e tratamento de erros | LAMBDA-05 |
| LAMBDA-07 | Logs estruturados | LAMBDA-06 |
| LAMBDA-08 | Infraestrutura da função com Terraform | LAMBDA-01 |
| LAMBDA-09 | Pipeline de CI/CD com deploy automático | LAMBDA-08 |
| LAMBDA-10 | Monitoramento da função no New Relic | LAMBDA-07 e LAMBDA-09 |
| LAMBDA-11 | README e coleção Postman | LAMBDA-09 |

## Base do projeto

### LAMBDA-01 – Criar o repositório `app-lambda-oficina-auth`

**Depende de:** nada

- [ ] Criar o repositório na organização e adicionar o usuário `soat-architecture`.
- [ ] Criar a estrutura em camadas: domínio, aplicação, infraestrutura e apresentação.
- [ ] Adicionar o teste de arquitetura que garante a direção das dependências entre as camadas.
- [ ] Criar as branches `main` e `homologacao` e protegê-las: sem commit direto, merge só por pull
  request com a CI aprovada.

**Critério de conclusão:** o repositório compila, o teste de arquitetura passa e as duas branches
estão protegidas.

## Regras da autenticação

### LAMBDA-02 – Validação e normalização do CPF

**Depende de:** LAMBDA-01

- [ ] Remover tudo que não for dígito.
- [ ] Exigir exatamente 11 dígitos e recusar CNPJ.
- [ ] Recusar sequências repetidas, como `00000000000`.
- [ ] Conferir os dois dígitos verificadores.
- [ ] Testes: CPF com e sem máscara, repetido, dígito errado, 10 e 12 dígitos, CNPJ e letras no meio.

**Critério de conclusão:** todos os casos de teste passam.

### LAMBDA-03 – Consulta do cliente no banco

**Depende de:** LAMBDA-01

- [ ] Buscar o id do cliente pelo documento, só se for CPF e o cliente estiver ativo.
- [ ] Usar o usuário só de leitura, com conexão criptografada e poucas conexões por execução.
- [ ] Devolver "não encontrado" para cliente inexistente, inativo ou CNPJ, e "banco indisponível"
  quando a conexão falhar.
- [ ] Teste de integração com banco de teste: cliente ativo, inativo, inexistente e cadastrado com
  CNPJ.

**Critério de conclusão:** a consulta devolve o id só para cliente ativo com CPF, e o teste de
integração passa.

### LAMBDA-04 – Geração do JWT

**Depende de:** LAMBDA-01

- [ ] Assinar com HS256 e a chave `JWT_SECRET`.
- [ ] Preencher emissor `oficina-auth-cpf`, id do cliente (`sub` e `clienteId`), permissões
  `os:ler` e `orcamentos:decidir`, emissão e expiração em 1 hora.
- [ ] Não incluir id de OS nem dados pessoais.
- [ ] Testes com relógio fixo: conteúdo, validade de 1 hora, algoritmo e recusa de token adulterado.

**Critério de conclusão:** os testes passam, e o token tem só as informações da seção 6 da RFC-003.

### LAMBDA-05 – Caso de uso "autenticar cliente"

**Depende de:** LAMBDA-02, LAMBDA-03 e LAMBDA-04

- [ ] Criar os contratos para buscar o cliente e para gerar o token.
- [ ] Juntar validação do CPF, consulta e geração do token.
- [ ] Devolver erros de negócio: CPF inválido, não autorizado e banco indisponível.
- [ ] Testes com dublês: cliente ativo, inativo e inexistente, e falha do banco.

**Critério de conclusão:** os testes do caso de uso passam sem banco e sem AWS.

### LAMBDA-06 – Contrato HTTP e tratamento de erros

**Depende de:** LAMBDA-05

- [ ] Ler `{ "cpf": "..." }` do corpo da requisição.
- [ ] Responder `200` com `accessToken`, `tokenType` e `expiresIn`, sem dados pessoais.
- [ ] Responder `400` para corpo inválido, CPF ausente ou inválido.
- [ ] Responder `401` para não cadastrado, CNPJ ou inativo, sempre com a mesma mensagem.
- [ ] Responder `503` para banco indisponível e `500` para falha inesperada, sem detalhes internos.
- [ ] Usar o formato de erro Problem Details.
- [ ] Testes para cada status da tabela de erros da seção 2 da RFC-003.

**Critério de conclusão:** cada linha da tabela de erros tem um teste que passa.

### LAMBDA-07 – Logs estruturados

**Depende de:** LAMBDA-06

- [ ] Um registro em JSON por chamada, com `correlationId`, resultado, CPF mascarado e duração.
- [ ] Resultados: `sucesso`, `cpf_invalido`, `nao_autorizado`, `erro_banco` ou `erro_interno`.
- [ ] CPF só com os dois últimos dígitos.
- [ ] Nunca registrar o token, a chave do JWT nem a senha do banco.
- [ ] Teste que confere a máscara e a ausência de segredos no log.

**Critério de conclusão:** os logs aparecem no CloudWatch no formato definido, sem dados sensíveis.

## Infraestrutura, deploy e operação

### LAMBDA-08 – Infraestrutura da função com Terraform

**Depende de:** LAMBDA-01

- [ ] Criar as funções `oficina-auth-cpf-homologacao` e `oficina-auth-cpf-producao`.
- [ ] Usar a role disponível no AWS Academy (LabRole).
- [ ] Colocar a função na rede privada, sem conexões de entrada e com acesso só ao banco.
- [ ] Passar a chave do JWT e a senha do banco como variáveis de ambiente criptografadas, vindas dos
  Secrets do GitHub.
- [ ] Reservar o limite de execuções simultâneas, conferindo se a conta do Academy permite.
- [ ] Criar o grupo de logs no CloudWatch, com retenção definida.
- [ ] Publicar versões e criar o alias `live`.

**Critério de conclusão:** o Terraform cria as duas funções, e cada uma alcança o banco do seu
ambiente.

### LAMBDA-09 – Pipeline de CI/CD com deploy automático

**Depende de:** LAMBDA-08

- [ ] CI em pull request para `homologacao` ou `main`: testes, cobertura mínima de 80%, build e
  validação do Terraform.
- [ ] Deploy automático da função de homologação a cada merge na `homologacao`.
- [ ] Deploy automático da função de produção a cada merge na `main`.
- [ ] Usar os Secrets de cada ambiente e conferir a conta AWS antes de mudar qualquer recurso.
- [ ] Teste pós-deploy: acionar a função com o CPF de um cliente de teste e esperar `200` com token.
- [ ] Se o teste pós-deploy falhar, voltar o alias `live` para a versão anterior.

**Critério de conclusão:** um merge na `homologacao` publica a função sem passo manual, e um teste
pós-deploy com falha desfaz o deploy.

### LAMBDA-10 – Monitoramento da função no New Relic

**Depende de:** LAMBDA-07 e LAMBDA-09

- [ ] Encaminhar os logs da função do CloudWatch para o New Relic.
- [ ] Painel do login por CPF: erros, tempo de resposta e logins com sucesso e negados por minuto.
- [ ] Alerta para qualquer `erro_banco` ou `erro_interno` em 5 minutos.
- [ ] Alerta para pico de `nao_autorizado`.

**Critério de conclusão:** uma chamada à função aparece no painel, e um erro forçado dispara o
alerta.

### LAMBDA-11 – README e coleção Postman

**Depende de:** LAMBDA-09

- [ ] README com propósito, tecnologias, passos de execução e deploy e diagrama da função.
- [ ] Explicar no README que não há Dockerfile, porque a função é publicada como `.zip`.
- [ ] Coleção Postman de `POST /autenticacao/cpf`: sucesso, CPF inválido e não autorizado.
- [ ] Link da coleção no README.

**Critério de conclusão:** outra pessoa do grupo consegue rodar os testes, fazer o deploy e chamar
a função seguindo só o README.
