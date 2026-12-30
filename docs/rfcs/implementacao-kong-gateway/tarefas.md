# Tarefas da implementação do Kong Gateway

Plano vinculado à [RFC-001 – Estratégia de implementação do Kong Gateway](README.md).
A KONG-01 está concluída. As demais tarefas estão pendentes, e os responsáveis serão definidos pela equipe.

As tarefas cobrem a instalação do Kong, no repositório `infra-oficina-k8s`, e as rotas e regras de acesso, no
`pos-fiap-oficina-mecanica`. A ligação com a Lambda está nas
[tarefas da integração do Kong com a AWS Lambda](../integracao-kong-lambda/tarefas.md).

As tarefas KONG-06, KONG-15 e KONG-16 passaram para a integração, como INT-02, INT-05 e INT-08. Os demais números foram
mantidos para não quebrar as referências entre os documentos.

## Visão geral

| ID | Tarefa | Onde | Depende de |
| --- | --- | --- | --- |
| KONG-01 | Escolher a versão do Kong | infra-oficina-k8s | — |
| KONG-02 | Gerar o certificado do HTTPS | infra-oficina-k8s | — |
| KONG-03 | Instalar um Kong em cada ambiente | infra-oficina-k8s | KONG-01 |
| KONG-04 | Ativar o HTTPS | infra-oficina-k8s | KONG-02 e KONG-03 |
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

- [x] Escolher uma versão do Kong que não exija licença paga.
- [x] Confirmar que a versão faz tudo o que a RFC-001 usa: conferir tokens, controlar o acesso, limitar chamadas,
  CORS, código de rastreio, chamar a Lambda e enviar métricas.
- [x] Combinar com a RFC de métricas do Kong como os dados chegam ao New Relic.
- [x] Registrar a versão escolhida na RFC-001.

**Critério de conclusão:** a versão está escolhida e registrada.

**Decisão:** Kong Gateway 3.9.5, na edição gratuita. As métricas vão pelo plugin Prometheus, como na RFC de métricas do
Kong, e os traces pelo plugin OpenTelemetry.

## Instalação

### KONG-02 – Gerar o certificado do HTTPS

**Onde:** infra-oficina-k8s · **Depende de:** nada

- [ ] Gerar um certificado autoassinado para o Kong.
- [ ] Guardar o certificado como segredo no cluster, em homologação e em produção.
- [ ] Garantir que o certificado e a chave dele não vão para o Git.

**Critério de conclusão:** o certificado está guardado nos dois ambientes, fora do Git.

### KONG-03 – Instalar um Kong em cada ambiente

**Onde:** infra-oficina-k8s · **Depende de:** KONG-01

- [ ] Instalar um Kong em produção e outro em homologação, pelo pacote oficial, na versão 3.9.5.
- [ ] Fazer cada Kong atender só o seu ambiente.
- [ ] Produção: pelo menos duas cópias, escala automática como a da API e o endereço público.
- [ ] Homologação: uma cópia e sem endereço público, como a API de homologação hoje.
- [ ] Incluir a instalação no pipeline, para homologação e produção.
- [ ] Instalar também no ambiente local (Kind), para testes.

**Critério de conclusão:** cada ambiente tem o seu Kong. O de produção roda com duas cópias, escala automática e
endereço público, e o de homologação com uma cópia, sem endereço público.

### KONG-04 – Ativar o HTTPS

**Onde:** infra-oficina-k8s · **Depende de:** KONG-02 e KONG-03

- [ ] Fazer o Kong responder por HTTPS com o certificado da KONG-02.
- [ ] Redirecionar as chamadas feitas por HTTP para HTTPS.
- [ ] Garantir que o Kong enxerga o IP real de quem chama, para o limite de chamadas funcionar.

**Critério de conclusão:** o Kong responde por HTTPS, e as chamadas por HTTP são redirecionadas.

### KONG-05 – Tirar o endereço público da API

**Onde:** infra-oficina-k8s · **Depende de:** KONG-04 e KONG-09

- [ ] Confirmar que a API já responde pelo Kong.
- [ ] Remover o endereço público da API em produção.
- [ ] Atualizar o README e a coleção do Bruno com o endereço do Kong.

**Critério de conclusão:** a API só responde pelo Kong.

## Ajustes na API

### KONG-07 – Informar o emissor nos tokens da equipe

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** nada

- [ ] Incluir o emissor `oficina-api` (campo `iss`) no token gerado no login da equipe.
- [ ] Testes: o token da equipe traz o emissor correto.

**Critério de conclusão:** o token da equipe informa o emissor, e os testes passam.

### KONG-08 – Aceitar o token do cliente sem uma OS fixa

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** nada

- [ ] Deixar de exigir o id da OS no token do cliente.
- [ ] Conferir se a OS é do cliente do token ao consultar a OS e ao consultar, aprovar ou recusar o orçamento.
- [ ] Recusar o token do cliente fora das quatro rotas de cliente.
- [ ] Testes: o cliente acessa a própria OS e é recusado na OS de outro cliente e na listagem geral.

**Critério de conclusão:** o cliente acessa só as próprias OS, e os testes passam.

## Rotas e regras de acesso

### KONG-09 – Cadastrar as rotas da API no Kong

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** KONG-03

- [ ] Cadastrar as rotas públicas: verificação de saúde e login da equipe. O login por CPF é a INT-05.
- [ ] Cadastrar as rotas do cliente: consultar a OS, consultar o orçamento, aprovar e recusar o orçamento.
- [ ] Cadastrar as demais rotas como rotas da equipe.
- [ ] Aplicar as rotas no deploy da API, nos dois ambientes.

**Critério de conclusão:** todas as rotas da API respondem pelo Kong.

### KONG-10 – Conferir os tokens no Kong

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** KONG-07 e KONG-09

- [ ] Exigir token válido nas rotas do cliente e da equipe.
- [ ] Cadastrar no Kong o emissor da equipe, com a mesma chave secreta da API.
- [ ] Guardar a chave secreta só em segredo do cluster, fora do Git.
- [ ] Testes: token ausente, vencido ou alterado é recusado, e o token da equipe passa.

**Critério de conclusão:** só token válido passa nas rotas fechadas.

### KONG-11 – Limitar o token do cliente às rotas de cliente

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** KONG-10

- [ ] Liberar as rotas da equipe só para o token da equipe.
- [ ] Liberar as rotas do cliente para o token de cliente e o da equipe.
- [ ] Testes: o token de cliente é recusado na listagem geral de OS e nas rotas da equipe.

**Critério de conclusão:** o token de cliente só passa nas rotas de cliente.

### KONG-12 – Passar o CORS da API para o Kong

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** KONG-09

- [ ] Configurar o CORS no Kong, incluindo o cabeçalho `Idempotency-Key`.
- [ ] Liberar só o endereço do Swagger, se o grupo publicar o Swagger online. Sem Swagger publicado, nenhum site.
- [ ] Deixar o CORS da API ligado só no ambiente local (docker-compose), por configuração, e desligado no cluster.
- [ ] Testes: no cluster, a resposta traz o cabeçalho de CORS uma vez só, e o Swagger local continua funcionando.

**Critério de conclusão:** no cluster, só o Kong responde ao CORS, inclusive com o `Idempotency-Key`, e o Swagger
local continua chamando a API.

### KONG-13 – Configurar os limites de chamadas

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** KONG-09

- [ ] Limitar o login da equipe a 10 tentativas por minuto por IP.
- [ ] Limitar as demais rotas a 300 chamadas por minuto por IP.
- [ ] Deixar pronto o limite de 5 por minuto do login por CPF, que é ligado na INT-07.
- [ ] Testes: quem passa do limite recebe o aviso para tentar mais tarde.

**Critério de conclusão:** os limites funcionam, e quem passa deles é bloqueado.

### KONG-14 – Configurar os erros do Kong

**Onde:** pos-fiap-oficina-mecanica e infra-oficina-k8s · **Depende de:** KONG-09

- [ ] Manter o formato padrão do Kong nos erros gerados por ele (`{"message": "..."}`).
- [ ] Documentar quais erros vêm do Kong: `401`, `403`, `404`, `429`, `502` e `504`.
- [ ] Impedir que o Kong repita pedidos quando a API falha.
- [ ] Definir quanto tempo o Kong espera pela resposta da API.
- [ ] Testes: com a API fora do ar, o Kong responde no formato padrão dele.

**Critério de conclusão:** os erros do Kong saem no formato padrão dele e estão documentados, e nenhum pedido é
repetido.

## Monitoramento

### KONG-17 – Enviar os dados do Kong ao New Relic

**Onde:** infra-oficina-k8s · **Depende de:** KONG-01 e KONG-03

- [ ] Definir, com as RFCs de observabilidade, como os dados do Kong chegam ao New Relic.
- [ ] Enviar o tempo de resposta e os erros de cada rota.
- [ ] Guardar a chave do New Relic fora do Git.
- [ ] Garantir que CPF e token não chegam ao New Relic.

**Critério de conclusão:** o tempo de resposta e os erros por rota aparecem no New Relic, sem dados sensíveis.

### KONG-18 – Gerar o código de rastreio no Kong

**Onde:** pos-fiap-oficina-mecanica · **Depende de:** KONG-09

- [ ] Gerar um código de rastreio (`X-Correlation-ID`) para cada chamada.
- [ ] Repassar o código para a API e devolvê-lo na resposta.
- [ ] Registrar o código nos logs da API.
- [ ] Testes: o mesmo código aparece na resposta e nos logs do Kong e da API.

**Critério de conclusão:** uma chamada pode ser encontrada nos logs do Kong e da API pelo mesmo código.

## Validação e registro

### KONG-19 – Rodar o teste de carga pelo Kong

**Onde:** infra-oficina-k8s e pos-fiap-oficina-mecanica · **Depende de:** KONG-13 e KONG-17

- [ ] Apontar o teste de carga para o endereço do Kong.
- [ ] Aumentar o limite de chamadas durante o teste e voltar ao normal depois.
- [ ] Acompanhar o Kong e a API escalando.
- [ ] Registrar os resultados e definir os limites finais de chamadas.

**Critério de conclusão:** o teste passa pelo Kong, o Kong e a API escalam sozinhos, e os limites finais estão
definidos.

### KONG-20 – Conferir a lista de validação

**Onde:** equipe · **Depende de:** KONG-04 a KONG-19 e as tarefas da integração

- [ ] A API só responde pelo Kong, e por HTTPS.
- [ ] Token falso, vencido ou ausente é recusado, e token válido passa.
- [ ] O login por CPF funciona para cliente ativo, recusa CPF inválido e dá a mesma resposta para CPF não cadastrado,
  de cliente inativo ou cadastrado como CNPJ.
- [ ] Com o token do CPF, o cliente vê a própria OS, mas não a de outro cliente nem a listagem geral.
- [ ] A 6ª tentativa de login por CPF no mesmo minuto é bloqueada.
- [ ] O navegador chama a API a partir dos sites permitidos.
- [ ] Uma mesma chamada aparece no New Relic, do Kong até a API.
- [ ] O teste de carga passa pelo Kong, e o Kong e a API escalam sozinhos.

**Critério de conclusão:** todos os itens marcados, com evidências.

### KONG-21 – Registrar as decisões finais

**Onde:** equipe · **Depende de:** KONG-20

- [ ] Registrar a decisão de cada ponto em aberto da RFC-001.
- [ ] Atualizar o status da RFC-001.
- [ ] Explicar no README como acessar a API pelo Kong.
- [ ] Explicar no README do `infra-oficina-k8s` como instalar e atualizar o Kong.

**Critério de conclusão:** não sobra ponto em aberto, e o README explica como usar a API pelo Kong.
