# Tarefas da implementação do Kong Gateway

Plano vinculado à [RFC-001 – Estratégia de implementação do Kong Gateway](RFC-001-estrategia-kong-gateway.md).
Todas as tarefas estão pendentes, e os responsáveis serão definidos pela equipe.

As tarefas cobrem a instalação do Kong, no repositório `infra-oficina-k8s`, e as rotas e regras de acesso, no
`pos-fiap-oficina-mecanica`. A ligação com a Lambda está nas
[tarefas da integração do Kong com a AWS Lambda](tarefas-integracao-kong-lambda.md).

As tarefas KONG-06, KONG-15 e KONG-16 passaram para a integração, como INT-02, INT-05 e INT-08. Os demais números foram
mantidos para não quebrar as referências entre os documentos.

## Visão geral

| ID | Tarefa | Onde | Depende de |
| --- | --- | --- | --- |
| KONG-01 | Escolher a versão do Kong | infra-oficina-k8s | — |
| KONG-02 | Gerar o certificado autoassinado | infra-oficina-k8s | — |
| KONG-03 | Instalar o Kong no cluster | infra-oficina-k8s | KONG-01 |
| KONG-04 | Ativar o HTTPS na entrada | infra-oficina-k8s | KONG-02 e KONG-03 |
| KONG-05 | Tirar o endereço público da API | infra-oficina-k8s | KONG-04 e KONG-09 |
| KONG-07 | Informar o emissor nos tokens da equipe | pos-fiap-oficina-mecanica | — |
| KONG-08 | Aceitar o token do cliente sem uma OS fixa | pos-fiap-oficina-mecanica | — |
| KONG-09 | Cadastrar as rotas da API no Kong | pos-fiap-oficina-mecanica | KONG-03 |
| KONG-10 | Conferir os tokens no Kong | pos-fiap-oficina-mecanica | KONG-07 e KONG-09 |
| KONG-11 | Limitar o token do cliente às rotas de cliente | pos-fiap-oficina-mecanica | KONG-10 |
| KONG-12 | Passar o CORS da API para o Kong | pos-fiap-oficina-mecanica | KONG-09 |
| KONG-13 | Configurar os limites de chamadas | pos-fiap-oficina-mecanica | KONG-09 |
| KONG-14 | Configurar os erros do Kong | pos-fiap-oficina-mecanica e infra-oficina-k8s | KONG-09 |
| KONG-17 | Enviar os dados do Kong ao New Relic | infra-oficina-k8s | KONG-01 e KONG-03 |
| KONG-18 | Gerar o código de rastreio no Kong | pos-fiap-oficina-mecanica | KONG-09 |
| KONG-19 | Rodar o teste de carga pelo Kong | infra-oficina-k8s e pos-fiap-oficina-mecanica | KONG-13 e KONG-17 |
| KONG-20 | Conferir a lista de validação | Equipe | KONG-04 a KONG-19 e tarefas da integração |
| KONG-21 | Registrar as decisões finais | Equipe | KONG-20 |

## Decisão

### KONG-01 – Escolher a versão do Kong

**Onde:** infra-oficina-k8s · **Depende de:** nada

As versões mais novas podem exigir licença paga, e a versão escolhida muda a forma de enviar as métricas ao New Relic.

- [ ] Listar as versões do pacote: `helm repo add kong https://charts.konghq.com` e
  `helm search repo kong/ingress --versions`.
- [ ] Conferir se a versão roda sem licença e tem os plugins usados: `jwt`, `acl`, `rate-limiting`, `cors`,
  `correlation-id`, `aws-lambda` e o de métricas.
- [ ] Combinar com a RFC de métricas do Kong (PR #94) como as métricas chegam ao New Relic.
- [ ] Registrar a versão escolhida na RFC-001 (ponto em aberto 1).

**Critério de conclusão:** a versão do Kong e a do pacote estão definidas e registradas.

## Instalação

### KONG-02 – Gerar o certificado autoassinado

**Onde:** infra-oficina-k8s · **Depende de:** nada

Como o projeto não tem domínio próprio, a equipe gera o próprio certificado do HTTPS.

- [ ] Gerar o certificado:
  `openssl req -x509 -newkey rsa:2048 -nodes -days 365 -keyout tls.key -out tls.crt -subj "/CN=oficina-mecanica"`.
- [ ] Guardar no cluster como segredo, em cada ambiente:
  `kubectl -n <namespace> create secret tls kong-tls --cert=tls.crt --key=tls.key`.
- [ ] Manter o `tls.key` e o `tls.crt` fora do Git.
- [ ] De preferência, gerar pelo Terraform (`tls_self_signed_cert`), para o pipeline recriar sozinho.

**Critério de conclusão:** o segredo `kong-tls` existe nos dois ambientes, e os arquivos não estão no Git.

### KONG-03 – Instalar o Kong no cluster

**Onde:** infra-oficina-k8s · **Depende de:** KONG-01 e ponto em aberto 2 (um Kong por ambiente ou um só)

Instalar o Kong pelo pacote oficial (Helm). Nesse ponto ele ainda não conhece nenhuma rota.

- [ ] Criar o arquivo de configuração do pacote (por exemplo `k8s/kong/values.yaml`) com duas cópias e escala
  automática:

  ```yaml
  gateway:
    replicaCount: 2
    autoscaling:
      enabled: true
      minReplicas: 2
      maxReplicas: 5
  ```

- [ ] Instalar: `helm install kong kong/ingress -n kong --create-namespace --version <versão da KONG-01> -f k8s/kong/values.yaml`.
- [ ] Incluir a instalação no pipeline, para homologação e produção.
- [ ] Repetir no Kind, para os testes locais.
- [ ] Conferir que `kubectl -n kong get pods` mostra `kong-controller` e `kong-gateway` em `Running`, e que
  `kubectl -n kong get hpa` mostra a escala automática.

**Critério de conclusão:** o Kong roda com duas cópias e escala automática, e `curl -k https://<endereço do Kong>/`
responde `no Route matched with those values`, ou seja, o Kong funciona, ainda sem rotas.

### KONG-04 – Ativar o HTTPS na entrada

**Onde:** infra-oficina-k8s · **Depende de:** KONG-02 e KONG-03

O Kong atende por HTTPS com o certificado da equipe e não aceita chamadas sem criptografia.

- [ ] No `values.yaml`, montar o segredo `kong-tls` e usá-lo como certificado padrão do Kong (`ssl_cert` e
  `ssl_cert_key`).
- [ ] Redirecionar HTTP para HTTPS com as anotações `konghq.com/protocols: https` e
  `konghq.com/https-redirect-status-code: "301"` nas rotas da KONG-09.
- [ ] Na AWS, configurar o serviço externo do Kong com `externalTrafficPolicy: Local`, para o Kong enxergar o IP real de
  quem chama. Sem isso, o limite por IP da KONG-13 conta todos como um IP só.
- [ ] No Kind, acessar o Kong com `kubectl -n kong port-forward svc/kong-gateway-proxy 8443:443`.

**Critério de conclusão:** `curl -k -v https://<endereço do Kong>/health` mostra o certificado da equipe, e as chamadas
por `http://` são redirecionadas.

### KONG-05 – Tirar o endereço público da API

**Onde:** infra-oficina-k8s · **Depende de:** KONG-04 e KONG-09

Hoje, em produção, a API tem endereço próprio na internet. Com o Kong, só ele fala com a API.

- [ ] Confirmar que as rotas da KONG-09 já respondem pelo Kong, para a API não ficar fora do ar.
- [ ] Remover o `k8s/aws/producao/service-publico.yaml` do `kustomization.yaml` de produção.
- [ ] Conferir que `kubectl -n <namespace> get svc oficina-api` mostra `ClusterIP`.
- [ ] Atualizar o README e a coleção do Bruno com o endereço do Kong.

**Critério de conclusão:** o endereço antigo da API não responde mais, e a API responde normalmente pelo Kong.

## Ajustes na API

### KONG-07 – Informar o emissor nos tokens da equipe

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** nada

O Kong usa o emissor do token (campo `iss`) para saber em quem confiar. Sem ele, o Kong recusa o token da equipe.

- [ ] Em `internal/infrastructure/seguranca/jwt.go`, na função `Gerar`, incluir `Issuer: "oficina-api"` em
  `jwt.RegisteredClaims`.
- [ ] Em `jwt_test.go`, testar que o token gerado tem `iss` igual a `oficina-api`.
- [ ] Rodar `make test`.

**Critério de conclusão:** o token do login da equipe traz `"iss": "oficina-api"`, e os testes passam.

### KONG-08 – Aceitar o token do cliente sem uma OS fixa

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** nada

Hoje o token de cliente vale para uma OS só, porque traz o `ordemServicoId`. O token do login por CPF vale para o
cliente, e a API passa a conferir se a OS é dele.

- [ ] Na consulta da OS (`internal/presentation/ordemservico`) e no middleware de segurança
  (`internal/presentation/seguranca`), deixar de exigir `ordemServicoId` no token de cliente.
- [ ] Comparar o dono da OS com o `clienteId` do token e responder `403` se for de outro cliente.
- [ ] Aplicar a mesma regra em consultar, aprovar e recusar o orçamento.
- [ ] Responder `403` ao token de cliente fora das quatro rotas de cliente, como pede a RFC da Lambda.
- [ ] Testes: o cliente vê a própria OS e recebe `403` na OS de outro cliente e na listagem geral.
- [ ] Rodar `make test`.

**Critério de conclusão:** com um token de cliente sem `ordemServicoId`, o cliente vê só as próprias OS, e os testes
passam.

## Rotas e regras de acesso

### KONG-09 – Cadastrar as rotas da API no Kong

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** KONG-03

Cada grupo de rotas vira um arquivo de regra (`Ingress`) que diz ao Kong para onde mandar cada chamada.

- [ ] Criar uma pasta para as regras do Kong (por exemplo `kong/`).
- [ ] Rotas públicas: `GET /health`, `GET /ready` e `POST /autenticacao/login`. O `POST /autenticacao/cpf` é a INT-05.
- [ ] Rotas do cliente: `GET /ordens-servico/{osId}`, `GET /ordens-servico/{osId}/orcamento`,
  `POST /orcamentos/{orcamentoId}/aprovar` e `POST /orcamentos/{orcamentoId}/recusar`. Os caminhos com id usam
  expressão regular (começam com `/~`), e o método é limitado pela anotação `konghq.com/methods`.
- [ ] Rotas da equipe: todo o resto (`/`).
- [ ] Apontar tudo para o Service `oficina-api`, porta 80, com `ingressClassName: kong`.
- [ ] Aplicar os arquivos no deploy da API, nos dois ambientes.
- [ ] Testar no Bruno, com o endereço do ambiente trocado para o do Kong.

**Critério de conclusão:** as rotas públicas, do cliente e da equipe respondem pelo Kong.

### KONG-10 – Conferir os tokens no Kong

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** KONG-07 e KONG-09

O Kong passa a exigir token verdadeiro e dentro da validade nas rotas do cliente e da equipe.

- [ ] Criar o plugin `jwt` com `key_claim_name: iss` e `claims_to_verify: [exp]`.
- [ ] Cadastrar o consumidor `equipe-oficina` com credencial `jwt`: `key: oficina-api`, `algorithm: HS256` e `secret`
  igual ao `JWT_SECRET` da API.
- [ ] Criar a credencial como Secret com o rótulo `konghq.com/credential: jwt`, pelo pipeline, a partir dos secrets do
  GitHub. Nunca no Git.
- [ ] Ligar o plugin às rotas do cliente e da equipe com a anotação `konghq.com/plugins`.
- [ ] Testes: sem token, token vencido ou token alterado recebem `401`. Token da equipe recebe `200`.

**Critério de conclusão:** só token válido passa nas rotas fechadas.

### KONG-11 – Limitar o token do cliente às rotas de cliente

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** KONG-10

Hoje o token de cliente abre a listagem de todas as OS, com os dados de todos os clientes (ponto 1 do problema).

- [ ] Criar o plugin `acl` das rotas da equipe, liberando só o grupo `equipe`.
- [ ] Criar o plugin `acl` das rotas do cliente, liberando os grupos `equipe` e `clientes`.
- [ ] Colocar o consumidor `equipe-oficina` no grupo `equipe`, com credencial `acl`. O emissor da Lambda entra no grupo
  `clientes` na INT-08.
- [ ] Para testar antes da INT-08, criar um consumidor de teste no grupo `clientes` e gerar localmente um token para
  ele, sem colar o segredo real em sites.
- [ ] Testes com esse token: `GET /ordens-servico` recebe `403`, e a própria OS recebe `200`.

**Critério de conclusão:** o token de cliente recebe `403` na listagem geral e nas rotas da equipe.

### KONG-12 – Passar o CORS da API para o Kong

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** KONG-09 e ponto em aberto 5 (sites permitidos)

A regra que diz quais sites podem chamar a API pelo navegador sai da API e vai para o Kong, já com o `Idempotency-Key`
(ponto 4 do problema).

- [ ] Definir com o grupo os sites permitidos.
- [ ] Criar o plugin `cors` para todas as rotas (`KongClusterPlugin` com o rótulo `global: "true"`), com os sites
  permitidos e os cabeçalhos `Authorization`, `Content-Type`, `If-Match` e `Idempotency-Key`.
- [ ] Decidir como fica o ambiente local antes de tirar o CORS da API: no `docker-compose` não há Kong, e o Swagger
  (porta 8081) chama a API (porta 8080) pelo navegador.
- [ ] Remover o `sharedhttp.CORS(mux)` de `cmd/oficina-mecanica/routes.go` e o `internal/shared/http/cors.go` com o
  teste, conforme a decisão anterior.
- [ ] Testar a consulta prévia do navegador e conferir o `Idempotency-Key` na resposta:

  ```bash
  curl -k -i -X OPTIONS https://<endereço do Kong>/veiculos \
    -H "Origin: <site permitido>" \
    -H "Access-Control-Request-Method: POST" \
    -H "Access-Control-Request-Headers: Idempotency-Key"
  ```

**Critério de conclusão:** o navegador chama a API a partir dos sites permitidos, inclusive com o `Idempotency-Key`.

### KONG-13 – Configurar os limites de chamadas

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** KONG-09

Quem passa do limite recebe `429`, que quer dizer "tente mais tarde".

- [ ] Criar três plugins `rate-limiting` com `limit_by: ip` e `policy: local`: login por CPF com `minute: 5`, login da
  equipe com `minute: 10` e demais rotas com `minute: 300`.
- [ ] Ligar o limite do login da equipe e o das demais rotas às suas rotas. O do login por CPF é ligado na INT-07.
- [ ] Registrar a limitação: com `policy: local`, cada cópia do Kong conta separado, e com duas cópias o limite real
  pode chegar ao dobro.
- [ ] Na AWS, conferir que o Kong vê o IP real de quem chama (KONG-04).
- [ ] Testar: a 11ª tentativa de login da equipe no mesmo minuto recebe `429`.

**Critério de conclusão:** os limites funcionam, e quem passa deles recebe `429`.

### KONG-14 – Configurar os erros do Kong

**Onde:** pos-fiap-oficina-mecanica e infra-oficina-k8s · **Depende de:** KONG-09 e ponto em aberto 4 (formato dos
erros)

Definir o que o Kong responde quando algo dá errado e impedir que ele repita pedidos que gravam dados.

- [ ] Decidir com o grupo o formato das mensagens: próximo do padrão da API (D-03) ou o padrão do Kong.
- [ ] Se for próximo do padrão da API, configurar o modelo de erro em JSON do Kong (`error_template_json`, no
  `values.yaml` da KONG-03).
- [ ] No Service da API (`k8s/base/api/service.yaml`, no `infra-oficina-k8s`), incluir `konghq.com/retries: "0"`.
- [ ] No mesmo Service, definir o tempo máximo de espera, em milissegundos, com `konghq.com/connect-timeout`,
  `konghq.com/read-timeout` e `konghq.com/write-timeout`.
- [ ] No Kind, desligar a API (`kubectl scale deploy/oficina-api --replicas=0`) e conferir a mensagem do Kong.

**Critério de conclusão:** os erros do Kong saem no formato combinado, e nenhum pedido é repetido.

## Monitoramento

### KONG-17 – Enviar os dados do Kong ao New Relic

**Onde:** infra-oficina-k8s · **Depende de:** KONG-01 e KONG-03

Tempo de resposta e falhas de cada rota no New Relic.

- [ ] Escolher o caminho com as RFCs de observabilidade (PRs #92 e #94): plugin `opentelemetry` direto ao New Relic ou
  plugin de métricas com um Collector.
- [ ] Guardar a chave do New Relic num Secret, fora do Git.
- [ ] Configurar o caminho escolhido.
- [ ] Conferir que CPF e token não chegam ao New Relic.

**Critério de conclusão:** tempo de resposta e erros por rota aparecem no New Relic, sem dados sensíveis.

### KONG-18 – Gerar o código de rastreio no Kong

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** KONG-09

Cada chamada ganha um código (`X-Correlation-ID`) que segue até a API e a Lambda e aparece nos logs.

- [ ] Criar o plugin `correlation-id` para todas as rotas (`KongClusterPlugin` com o rótulo `global: "true"`), com
  `header_name: X-Correlation-ID`, `generator: uuid` e `echo_downstream: true`.
- [ ] Registrar o código nos logs da API, alinhado à tarefa OBS-08 da RFC do New Relic.
- [ ] Testar: `curl -k -i https://<endereço do Kong>/health` mostra o `X-Correlation-ID`, e o mesmo código aparece nos
  logs do Kong e da API.

**Critério de conclusão:** o mesmo código aparece na resposta e nos logs do Kong e da API. A chegada à Lambda é a
INT-10.

## Validação e registro

### KONG-19 – Rodar o teste de carga pelo Kong

**Onde:** infra-oficina-k8s e pos-fiap-oficina-mecanica · **Depende de:** KONG-13 e KONG-17

Repetir o teste de carga que já existe, agora passando pelo Kong.

- [ ] Apontar o teste k6 (`k8s/tests/carga-k6.yaml`, no `infra-oficina-k8s`, e o workflow `performance.yml`, no
  `pos-fiap-oficina-mecanica`) para o endereço do Kong.
- [ ] Subir o limite das demais rotas durante o teste, porque ele sai de um endereço só.
- [ ] Acompanhar o Kong e a API escalando com `kubectl get hpa -A -w`.
- [ ] Registrar tempo de resposta, erros e quantidade de cópias, e definir os limites finais (ponto em aberto 6).
- [ ] Voltar o limite ao normal.

**Critério de conclusão:** o teste passa pelo Kong, o Kong e a API escalam sozinhos, e os limites finais estão
definidos.

### KONG-20 – Conferir a lista de validação

**Onde:** equipe · **Depende de:** KONG-04 a KONG-19 e as tarefas da integração

Passar pela lista "Como vamos validar" da RFC-001 e guardar as evidências.

- [ ] A API só responde pelo Kong, e por HTTPS.
- [ ] Token falso, vencido ou ausente é recusado, e token válido passa.
- [ ] O login por CPF funciona para cliente ativo, recusa CPF inválido e dá a mesma resposta para CPF não cadastrado,
  de cliente inativo ou cadastrado como CNPJ.
- [ ] Com o token do CPF, o cliente vê a própria OS, mas não a de outro cliente nem a listagem geral.
- [ ] A 6ª tentativa de login por CPF no mesmo minuto é bloqueada.
- [ ] O navegador chama a API a partir dos sites permitidos.
- [ ] Uma mesma requisição aparece no New Relic, do Kong até a API.
- [ ] O teste de carga passa pelo Kong, e o Kong e a API escalam sozinhos.

**Critério de conclusão:** todos os itens marcados, com print ou log como evidência.

### KONG-21 – Registrar as decisões finais

**Onde:** equipe · **Depende de:** KONG-20

Fechar a RFC-001.

- [ ] Responder cada ponto em aberto da RFC-001 e registrar a decisão, numa ADR ou na própria RFC.
- [ ] Atualizar o status da RFC-001.
- [ ] No README do `pos-fiap-oficina-mecanica`, explicar como acessar a API pelo Kong: endereço, HTTPS com certificado
  autoassinado e ambiente do Bruno.
- [ ] No README do `infra-oficina-k8s`, explicar como instalar e atualizar o Kong.

**Critério de conclusão:** não sobra ponto em aberto, e outra pessoa consegue usar a API pelo Kong seguindo só o README.
