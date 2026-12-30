# RFC-001 – Estratégia de implementação do Kong Gateway

**Data:** 08/12/2026

**Status:** Aberta para comentários

**Decisão relacionada:** [ADR-002 – Utilizar o Kong como API Gateway](../../adrs/ADR-002-kong-como-api-gateway.md)

## Resumo

Definir como o Kong vai funcionar como porta de entrada única da API na AWS. Ele confere os
tokens, protege as rotas do cliente com o login por CPF, limita o excesso de chamadas e envia
dados de monitoramento ao New Relic.

## Problema

Hoje a API fica exposta direto na internet, sem nenhum intermediário. Toda a segurança está no
código da API, não há limite para o número de chamadas e não dá para seguir uma mesma
requisição nos logs.

O sistema precisa de três coisas que esse cenário não atende:

- um API Gateway como ponto de controle das chamadas;
- login do cliente por CPF, feito por uma função serverless que devolve um token;
- monitoramento de tempo de resposta, disponibilidade e erros, com logs que permitam seguir cada
  requisição.

A escolha da AWS ([ADR-001](../../adrs/ADR-001-aws-como-provedora-de-nuvem.md)), do Kong
([ADR-002](../../adrs/ADR-002-kong-como-api-gateway.md)) e do New Relic
([ADR-003](../../adrs/ADR-003-new-relic-para-observabilidade.md)) já está registrada. Esta RFC detalha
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
    cliente["Cliente"] -->|HTTPS| kong["Kong"]
    kong -->|"login por CPF"| lambda["Lambda"]
    kong -->|"demais chamadas"| api["API da oficina"]
    lambda --> db[("Banco de dados")]
    api --> db
    kong -.->|monitoramento| nr["New Relic"]
    api -.->|monitoramento| nr
```

O Kong passa a ser a única entrada: o cliente chama o Kong, e a API deixa de ter endereço
público. Só o Kong fala com ela.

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

O Kong roda no mesmo cluster Kubernetes (EKS) da API, na versão 3.9.5 da edição gratuita,
instalado pelo pacote oficial, e a configuração dele fica guardada no Git. A linha 3.9 é a última
gratuita: a partir da 3.10, o Kong exige licença paga. Ela tem todos os plugins que esta RFC usa.

Cada repositório cuida de uma parte:

| Repositório | Responsabilidade |
|---|---|
| `infra-oficina-k8s` | Instalar o Kong, o certificado do HTTPS e a escala automática |
| `pos-fiap-oficina-mecanica` | Definir as rotas e as regras de acesso da API |
| `app-lambda-oficina-auth` | A função de login por CPF |

Cada ambiente tem o próprio Kong, e cada um atende só o seu ambiente. Assim, uma regra nova é
testada em homologação antes de chegar a produção.

| Ambiente | Cópias do Kong | Endereço público |
|---|---|---|
| Produção | Pelo menos duas, com escala automática como a da API, para não virar um ponto único de falha | Sim. É a única entrada da API |
| Homologação | Uma, para caber na capacidade do cluster | Não. O acesso é pelo terminal de quem tem permissão no cluster, como a API de homologação hoje |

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
  como define a ADR-002. Como o projeto não terá domínio próprio, o certificado é gerado pela
  própria equipe (autoassinado).
- **Rotas do cliente travadas no Kong:** o token do cliente só passa nas rotas de cliente. Isso
  resolve o ponto 1 do problema.
- **CPF protegido (LGPD):** um CPF com formato inválido recebe um erro de dado inválido (`400`). CPF
  não cadastrado, de cliente inativo ou cadastrado como CNPJ recebe sempre a mesma resposta
  (`401`), para ninguém descobrir quais CPFs são clientes. CPF e token nunca aparecem nos logs.
- **CORS no Kong:** a regra que diz quais sites podem chamar a API pelo navegador passa da API
  para o Kong, já com o cabeçalho que faltava (ponto 4). Como o projeto não tem front-end, o Kong
  libera só o endereço do Swagger, se o grupo publicar o Swagger online. Sem Swagger publicado,
  nenhum site é liberado. No ambiente local, o Swagger do docker-compose chama a API sem passar
  pelo Kong. Por isso, o CORS da API fica ligado só no ambiente local, por configuração, e
  desligado no cluster. Se os dois ficassem ligados, a resposta sairia com o cabeçalho duplicado, e
  o navegador a recusaria.
- **Limite de chamadas por endereço (IP):** quem passa do limite recebe um aviso para tentar mais
  tarde. Os valores iniciais serão ajustados no teste de carga:

| Rota | Limite inicial |
|---|---|
| Login por CPF | 5 por minuto |
| Login da equipe | 10 por minuto |
| Demais rotas | 300 por minuto |

### Integração com a Lambda

Como define a ADR-002, o Kong chama a Lambda diretamente pela AWS, sem que ela precise de endereço
público. As tarefas dessa ligação estão nas
[tarefas da integração do Kong com a AWS Lambda](../integracao-kong-lambda/tarefas.md).

### Erros

- Os erros da API e da Lambda seguem o formato combinado pelo grupo, Problem Details (decisão D-03).
- Os erros gerados pelo próprio Kong mantêm o formato padrão dele, com uma mensagem simples:
  `{"message": "..."}`. São eles: token inválido (`401`), acesso negado (`403`), rota inexistente
  (`404`), excesso de chamadas (`429`) e API ou Lambda fora do ar ou lenta (`502` e `504`).
- O Kong não repete pedidos que gravam dados, para não duplicar operações, e espera no máximo
  alguns segundos pela resposta da API.

### Monitoramento com o New Relic

Como define a ADR-003, os dados do Kong chegam ao New Relic pelo OpenTelemetry. Na versão
gratuita, o plugin OpenTelemetry envia os traces, mas não as métricas. As métricas saem do plugin
Prometheus e são levadas ao New Relic pelo OpenTelemetry Collector, como define a
[RFC de métricas do Kong](../integracao-kong-opentelemetry/README.md).

Cada requisição recebe um código de rastreio (`X-Correlation-ID`), que acompanha a chamada até a
API e aparece nos logs. Com ele, dá para seguir o caminho completo de uma requisição. Junto com
ele, segue o contexto de rastreio no padrão W3C, usado pelos traces, como define a
[RFC de observabilidade](../integracao-new-relic/README.md).

| O que acompanhamos | Como atendemos |
|---|---|
| Tempo de resposta das APIs | Medido pelo Kong em cada rota |
| Disponibilidade | Verificação periódica da rota de saúde pelo New Relic |
| Erros nas integrações | Contagem de falhas por rota, incluindo o login por CPF |
| Logs com correlação | Código de rastreio nos logs do Kong e da API |
| Alertas | Muitas falhas, lentidão ou Kong fora do ar |

### Passos de implementação

1. Aprovar esta RFC.
2. Instalar um Kong em cada ambiente, com HTTPS e escala automática.
3. Ajustar a API (pontos 2, 3 e 4) e configurar as rotas e as regras de acesso.
4. Ligar o login por CPF ao Kong.
5. Configurar o envio de dados, os painéis e os alertas no New Relic.
6. Registrar as decisões finais em ADRs.

As tarefas de cada passo estão em
[Tarefas da implementação do Kong Gateway](tarefas.md).

### Como vamos validar

- [ ] A API só responde pelo Kong, e por HTTPS.
- [ ] Um token falso, vencido ou ausente é recusado, e um token válido passa.
- [ ] O login por CPF funciona para cliente ativo, recusa CPF inválido e dá a mesma resposta para
  CPF não cadastrado, de cliente inativo ou cadastrado como CNPJ.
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
- Monitoramento completo, com cada requisição rastreável do início ao fim.

**Custos e esforço:**

- Mais um componente para o time manter: atualizações, certificado e configuração.
- Três ajustes pequenos na API (pontos 2, 3 e 4).
- O Kong divide a capacidade das máquinas do cluster com a API. Como são dois Kongs, um por
  ambiente, o de homologação roda com uma cópia só.
- Os logs do Kong contam no limite gratuito do New Relic, de 100 GB por mês.
- O teste de carga sai de um único endereço, então precisa de um limite de chamadas mais alto.

**Riscos:**

| Risco | Como lidamos |
|---|---|
| O certificado autoassinado não é reconhecido pelos navegadores, que mostram um aviso de site não seguro | A conexão continua criptografada. Nos testes, a verificação do certificado é desligada |
| A API, o Kong e a Lambda usam o mesmo segredo nos tokens: se vazar em um, vale nos três | Guardar o segredo só em locais protegidos e, no futuro, trocar por um modelo de chave pública |
| Se o Kong cair, ninguém acessa o sistema | Duas cópias em produção, escala automática e alerta |
| Com uma cópia só, o Kong de homologação fica fora do ar durante atualizações | Aceitável, porque homologação não atende clientes |
| A linha 3.9 não recebe recursos novos e pode deixar de receber correções | Fixar a versão 3.9.5 e conferir a licença antes de qualquer atualização |

## Alternativas consideradas

**Gateway:** a escolha do Kong e a comparação com as alternativas estão na
[ADR-002](../../adrs/ADR-002-kong-como-api-gateway.md).

**Onde conferir o token:**

| Alternativa | Por que foi descartada |
|---|---|
| Só no Kong | A API passaria a confiar em qualquer chamada vinda de dentro do cluster |
| Só na API | O gateway não protegeria nada, e todo o controle ficaria só no código |

**Versão do Kong:**

| Alternativa | Por que foi descartada |
|---|---|
| Versão 3.10 ou mais nova | Exige licença paga |

**Kong por ambiente:**

| Alternativa | Por que foi descartada |
|---|---|
| Um Kong só para os dois ambientes | Uma regra nova chegaria a produção ao mesmo tempo que a homologação. Sem domínio próprio, separar os ambientes exigiria prefixos no caminho e rotas duplicadas |

**Formato dos erros do Kong:**

| Alternativa | Por que foi descartada |
|---|---|
| Erros do Kong em Problem Details | Na versão gratuita, exigiria um código próprio dentro do Kong. O modelo de erro que dá para configurar não tem espaço para o status, e o erro de token não usa esse modelo |

## Pontos em aberto

1. **Plano B para a Lambda:** se o Kong não puder chamar a Lambda diretamente, usar um endereço da
   própria Lambda, protegido por uma chave que só o Kong conhece.
2. **Limites finais de chamadas,** depois do teste de carga.
3. **Swagger online:** se o grupo publicar o Swagger, o endereço dele entra na lista do CORS.
