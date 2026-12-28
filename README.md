# 🔧 POS FIAP — Oficina Mecânica

Backend do Tech Challenge da FIAP para gestão de clientes, veículos, estoque,
orçamentos e ordens de serviço de uma oficina mecânica. Desenvolvido em Go, com
PostgreSQL, Clean Architecture e princípios de Domain-Driven Design (DDD).

A aplicação pode ser executada de três formas, com bancos e dados independentes:

| Ambiente | Uso | Como executar |
| --- | --- | --- |
| Docker Compose | Desenvolvimento no computador | `make setup` |
| Kubernetes local | Execução e testes de infraestrutura com Kind | [Guia local](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/infra-oficina-k8s/blob/homolog/terraform/local/README.md), no `infra-oficina-k8s` |
| AWS Academy | Homologação e produção no EKS | [Guia de deploy](docs/06-deploy-eks.md) |

Para usar Kubernetes, não é necessário iniciar antes a aplicação pelo Compose.
No ambiente local, Kind utiliza Docker como base para executar o cluster.

## 📑 Conteúdo

- [Arquitetura](#arquitetura)
- [Modelagem de dados](#modelagem-de-dados)
- [Por que PostgreSQL](#por-que-postgresql)
- [Pré-requisitos e execução local](#execucao-local)
- [Kubernetes e infraestrutura](#infraestrutura)
- [CI/CD e workflows](#cicd)
- [APIs e testes](#apis-e-testes)
- [Persistência e HPA](#persistencia-e-hpa)
- [Encerramento](#encerramento)
- [Estrutura de pastas](#estrutura)
- [Segurança](#seguranca)
- [Documentação complementar](#documentacao)
- [Integrantes](#integrantes)

<a id="arquitetura"></a>

## 🏗️ Arquitetura

O projeto utiliza **Clean Architecture**, mantendo a organização por contextos de
negócio e os princípios de Domain-Driven Design (DDD).

- **`domain`**: entidades, valores e regras de negócio.
- **`application`**: casos de uso e interfaces de persistência e serviços externos.
- **`presentation`**: entrada HTTP e conversão de requisições/respostas.
- **`infrastructure`**: implementações de PostgreSQL, JWT, bcrypt e notificações.
- **`cmd/oficina-mecanica`**: composição das dependências e inicialização da API.
- **`shared`**: validações de valores e recursos técnicos compartilhados, respeitando
  as dependências permitidas por camada.

Os casos de uso dependem de contratos e recebem os adaptadores na inicialização.
Os testes em `tests/architecture` verificam automaticamente a direção das
dependências. O desenho e os exemplos implementados estão em
[Clean Architecture](docs/07-clean-architecture.md).

<a id="modelagem-de-dados"></a>

## 🗃️ Modelagem de dados

O [Modelo Entidade-Relacionamento](docs/04-modelo-entidade-relacionamento.md)
apresenta as entidades, os relacionamentos e as decisões de modelagem.

- `db/migrations/`: scripts SQL de criação e evolução do schema.
- `db/seeds/`: dados iniciais para desenvolvimento e demonstração local.
- `Dockerfile.migrations`: imagem Flyway usada pelo deploy AWS para aplicar
  migrations pendentes e registrar versões e checksums.

Terraform cria a infraestrutura do banco; as migrations criam e atualizam as
tabelas. O deploy AWS não carrega o seed automaticamente.

<a id="por-que-postgresql"></a>

## 🗄️ Por que PostgreSQL

O banco de dados principal da API é o **PostgreSQL**, um banco **SQL relacional**. A decisão
foi tomada porque o domínio da oficina é fortemente relacional e transacional: clientes,
veículos, ordens de serviço, orçamentos, peças/insumos e movimentações de estoque se
relacionam entre si e precisam permanecer consistentes mesmo quando várias entidades são
alteradas na mesma operação (por exemplo, dar baixa em um item de estoque ao mesmo tempo em
que se registra o consumo em uma ordem de serviço).

Principais motivos:

- **Relacionamentos nativos** — chaves estrangeiras e `JOIN`s representam naturalmente as
  relações um-para-muitos e muitos-para-muitos do domínio (um cliente com vários veículos, uma
  ordem de serviço com vários itens de estoque, etc.).
- **Integridade referencial no próprio banco** — restrições como `FOREIGN KEY`, `NOT NULL`,
  `UNIQUE` e `CHECK` evitam estados inválidos (ex.: ordem de serviço para veículo inexistente)
  independentemente de qual código acessa o banco.
- **Transações ACID** — operações que precisam ser "tudo ou nada", como aprovar um orçamento,
  reservar itens de estoque e atualizar a ordem de serviço, são executadas de forma atômica.
- **Consultas e relatórios cruzados** — SQL é adequado para os relatórios operacionais do
  domínio (tempo médio de execução, fila de atendimento, itens abaixo do mínimo, histórico por
  cliente/veículo), que cruzam várias entidades.
- **Flexibilidade quando necessário** — o tipo `JSONB` permite armazenar atributos variáveis
  (ex.: dados específicos de diagnóstico) sem abrir mão do modelo relacional no núcleo do
  sistema.

Alternativas NoSQL (como MongoDB) foram avaliadas e descartadas como banco principal: elas são
tecnicamente capazes, mas deslocariam para a aplicação parte do trabalho de integridade e
consistência que o PostgreSQL já resolve nativamente, sem trazer vantagem clara para este
domínio (não há requisito de dados extremamente heterogêneos, agregados independentes ou
escala horizontal extrema que justifique essa troca). A análise completa está registrada em
[docs/02-decisoes-arquiteturais.md](docs/02-decisoes-arquiteturais.md) e no
[Modelo Entidade-Relacionamento](docs/04-modelo-entidade-relacionamento.md).

<a id="execucao-local"></a>

## 🛠️ Pré-requisitos e execução com Docker Compose

Instale Git, Docker Desktop (containers Linux) ou Docker Engine, Docker Compose
e GNU Make. No Windows, execute os comandos `make` pelo Git Bash.
Go e PostgreSQL não precisam estar instalados no computador para esse fluxo.

Da pasta em que deseja clonar o projeto:

```bash
git clone https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/pos-fiap-oficina-mecanica.git
cd pos-fiap-oficina-mecanica
cp .env.example .env
```

Ajuste o `.env` para seu ambiente; os valores de exemplo são destinados ao uso
local. Não versione credenciais reais. O arquivo `.env` é ignorado pelo Git.

Na primeira execução, prepare o banco e inicie os containers:

```bash
make setup
curl --fail http://localhost:8080/health
curl --fail http://localhost:8080/ready
```

`make setup` inicia o PostgreSQL, aplica os SQLs, carrega o seed e constrói os
containers. Use-o para a preparação inicial de um banco vazio; as migrations desse
caminho usam `psql`, sem o histórico do Flyway utilizado na AWS.

| Situação | Comando |
| --- | --- |
| Iniciar novamente um ambiente já preparado | `make up` |
| Incorporar mudanças no código Go à API | `docker compose up -d --build app` |
| Conferir os containers | `docker compose ps` |
| Acompanhar os logs da API | `docker compose logs -f app` |
| Conferir os dados iniciais | `make db-verify` |
| Listar os comandos disponíveis | `make help` |

<a id="infraestrutura"></a>

## ☸️ Kubernetes e infraestrutura

Cada parte do projeto fica no seu repositório:

| Repositório | Conteúdo |
| --- | --- |
| Este | API, migrations, testes e publicação das imagens |
| [`infra-oficina-k8s`](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/infra-oficina-k8s) | Cluster EKS, namespaces, manifestos do Kubernetes, script de deploy e ambiente local com Kind |
| [`infra-oficina-db`](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/infra-oficina-db) | PostgreSQL 16 no Amazon RDS |
| [`app-lambda-oficina-auth`](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/app-lambda-oficina-auth) | Autenticação por CPF |

```mermaid
flowchart LR
    API[pos-fiap-oficina-mecanica] -->|imagens| ECR[Amazon ECR]
    K8S[infra-oficina-k8s] -->|manifestos e script de deploy| API
    API -->|deploy| EKS[Amazon EKS]
    K8S -->|Terraform| EKS
    DB[infra-oficina-db] -->|Terraform| RDS[(Amazon RDS)]
    ECR --> EKS
    EKS --> RDS
```

O deploy daqui baixa os manifestos do `infra-oficina-k8s`, na branch do mesmo ambiente. O passo a passo está no
[guia de deploy](docs/06-deploy-eks.md).

### Configuração do GitHub

Em `Settings → Secrets and variables → Actions`, configure:

Na aba **Variables**, crie a variável de repositório **`AWS_ACCOUNT_ID`** com o ID
de 12 dígitos da conta das credenciais AWS. O workflow lê `vars.AWS_ACCOUNT_ID`;
cadastrá-la somente em **Secrets** não fornece esse valor.

Na aba **Secrets**, configure:

| Secret | Finalidade |
| --- | --- |
| `AWS_ACCESS_KEY_ID` | Chave de acesso temporária do Academy |
| `AWS_SECRET_ACCESS_KEY` | Chave secreta da mesma sessão |
| `AWS_SESSION_TOKEN` | Token da mesma sessão |
| `AWS_DB_PASSWORD` | Senha estável do RDS: 16+ caracteres, letras, números, `_` ou `-` |
| `JWT_SECRET_HOMOLOGACAO` e `JWT_SECRET_PRODUCAO` | Chaves da API na AWS, diferentes entre si, com pelo menos 32 caracteres |
| `ADMIN_EMAIL` e `ADMIN_SENHA` | Primeiro acesso de produção; senha com 12 ou mais caracteres |
| `CI_DB_PASSWORD` | Senha do banco temporário dos testes |
| `JWT_SECRET` | Chave de autenticação dos testes |
| `SONAR_TOKEN` | Token da análise SonarQube, atualmente desativada |

As credenciais temporárias devem pertencer à conta escolhida e estar válidas.
Renovar a sessão não exige mudar a senha do banco nem a chave JWT da aplicação.
`AWS_REGION` e `ECR_URI` não são necessários como secrets nos workflows atuais.

<a id="cicd"></a>

## ⚙️ CI/CD e workflows

### Ordem de execução

Os gatilhos são definidos pelo campo `on:` nos arquivos de `.github/workflows/`.
Os números dos nomes servem para orientar a execução.

| Workflow | Quando executa | O que faz |
| --- | --- | --- |
| **1.0 · 🏗️ Build** | PR, push na `homolog` ou `main`, ou acionamento manual | Compila, executa testes e verifica cobertura mínima de 80% |
| **1.1 · 🔎 Validate deployment** | PR e push na `homolog` ou `main` | Valida workflows, migrations e dados iniciais |
| **1.2 · 📊 SonarQube** | **Desativado no GitHub Actions** | Arquivo mantido no repositório para a análise de qualidade |
| **03 · 🐳 Docker Build and Deploy** | Push na `homolog` ou na `main` | Publica imagens, executa migrations, atualiza a API do ambiente e volta para a versão anterior se ela não ficar saudável |

As verificações ativas `1.0` e `1.1` podem executar em paralelo. O SonarQube (`1.2`)
está desativado.
**O merge na `homolog` publica em homologação, e o merge na `main` publica em produção**, desde que a
variable `DEPLOY_ENABLED` seja `true`. PR nunca faz deploy.

Os outros repositórios da organização podem chamar os workflows de Go e
Terraform seguindo o [guia de CI reutilizável](docs/09-ci-reutilizavel.md).

Para instalar em uma conta nova, configure as variables e os secrets e siga a ordem:
`infra-oficina-k8s`, `infra-oficina-db`, este repositório e `app-lambda-oficina-auth`.
O passo a passo está no [guia de deploy](docs/06-deploy-eks.md).

O IP administrativo opcional permite usar `kubectl` no seu computador. Sem ele,
o endpoint Kubernetes permanece privado fora das execuções; a pipeline abre acesso
público somente para o IP do seu executor e o fecha ao terminar. Com o IP preenchido,
preserva esse acesso administrativo e remove somente o IP temporário do executor.
Isso se refere à administração do Kubernetes, não a uma URL pública da API da oficina.
Os detalhes estão no
[guia de deploy](docs/06-deploy-eks.md).

<a id="apis-e-testes"></a>

## 🔗 Acesso às APIs e testes

No Docker Compose:

| Recurso | Endereço |
| --- | --- |
| Health check da API | <http://localhost:8080/health> |
| Readiness da API | <http://localhost:8080/ready> |
| Swagger UI | <http://localhost:8081> |
| Mailpit: mensagens de e-mail locais | <http://localhost:8025> |

Em homologação e no Kind, o Service é interno. Após o deploy, com kubeconfig e acesso
configurados, encaminhe uma porta para usar a API no seu computador:

```bash
# AWS; para Kind, use --context kind-oficina -n oficina.
kubectl --context oficina-aws -n oficina-homologacao port-forward service/oficina-api 8080:80
```

Mantenha esse terminal aberto e, em outro terminal, consulte os endpoints:

```bash
curl --fail http://localhost:8080/health
curl --fail http://localhost:8080/ready
```

Esse encaminhamento não publica uma URL na internet. Swagger UI e Mailpit são
serviços do Compose e não são instalados pelo deploy AWS.

Para chamadas de negócio, abra a [coleção Bruno](bruno/oficina-mecanica), ajuste a
URL base e execute o fluxo de autenticação antes das rotas protegidas. Use o token
retornado como `Authorization: Bearer <token>`. Homologação recebe os
usuários do seed; produção recebe somente o administrador definido nos secrets.

Consulte também o [catálogo de endpoints](docs/03-endpoints.md) e a
[especificação OpenAPI](openapi.yaml).

Testes locais em containers:

```bash
make test
make coverage
```

`make coverage` gera `coverage.out`. Saúde e readiness não substituem um teste
funcional: valide também uma operação autenticada que grave e consulte o banco.

<a id="persistencia-e-hpa"></a>

## 📈 Validação de persistência e HPA

### Persistência

- **Compose:** o PostgreSQL usa o volume nomeado `postgres_data`.
- **Kind:** PV/PVC ligam o PostgreSQL ao diretório persistente preparado no computador.
- **AWS:** o banco fica no RDS, independente dos pods da API.

Cadastre e consulte um registro pela API. No Kind, recrie somente o pod do banco e
consulte o mesmo registro novamente; na AWS, recrie um pod da API e repita a consulta.
Isso verifica a continuidade dos dados nesse cenário, sem substituir testes de
backup e recuperação. Procedimento local: [persistência](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/infra-oficina-k8s/blob/homolog/terraform/local/README.md).

### Escala automática

O HPA está configurado para manter **2 a 5 réplicas** da API, com metas de
**70% de CPU e 80% de memória**, calculadas em relação aos recursos solicitados
pelos containers. Precisa de Metrics Server funcionando.

```bash
# Para Kind, use --context kind-oficina -n oficina.
kubectl --context oficina-aws -n oficina-producao top pods
kubectl --context oficina-aws -n oficina-producao get hpa
kubectl --context oficina-aws -n oficina-producao get deployment oficina-api
kubectl --context oficina-aws -n oficina-producao describe hpa oficina-api-hpa
```

Confira as duas métricas disponíveis e acompanhe as réplicas antes, durante e após
uma carga de requisições. O HPA aumenta pods, não o número de máquinas. A capacidade
do nó limita a escala, e a redução de réplicas tem estabilização de 300 segundos.

Roteiros de carga e observação: [Kubernetes](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/infra-oficina-k8s/blob/homolog/docs/kubernetes.md) e
[guia local](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/infra-oficina-k8s/blob/homolog/terraform/local/README.md). YAML configurado não comprova escala real;
registre métricas e réplicas durante o teste.

<a id="encerramento"></a>

## 🛑 Encerramento e remoção dos recursos

**Docker Compose:** para encerrar sem remover os dados persistidos:

```bash
make db-down
```

`make db-reset` e `make recreate` removem o volume local e reinicializam o banco.
Use-os apenas quando quiser descartar esses dados.

**Kubernetes local:** veja os [comandos de remoção local](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/infra-oficina-k8s/blob/homolog/terraform/local/README.md).
O diretório persistente continua no computador.

**AWS:** faça backup e remova na ordem inversa da criação: API, banco (`infra-oficina-db`) e cluster
(`infra-oficina-k8s`). O RDS tem proteção de exclusão, que precisa ser desativada antes.

Encerrar a sessão Academy não remove toda a infraestrutura. Snapshots e o bucket
S3 podem permanecer após a remoção do ambiente. Preserve os estados enquanto
existirem recursos sob gerenciamento do Terraform.

<a id="estrutura"></a>

## 📁 Estrutura de pastas

```text
pos-fiap-oficina-mecanica/
├── cmd/oficina-mecanica/         # Entrada da API
├── internal/
│   ├── presentation/            # Handlers HTTP e rotas
│   ├── application/             # Casos de uso e contratos de persistência/serviços
│   ├── domain/                  # Entidades e regras de negócio
│   ├── infrastructure/          # Repositórios e integrações
│   └── shared/                  # Configuração, banco e HTTP compartilhados
├── db/
│   ├── migrations/              # Evolução do schema
│   └── seeds/                   # Dados de desenvolvimento local
├── tests/
│   ├── integration/             # Testes de integração
│   └── architecture/            # Direção das dependências e limites das camadas
├── bruno/oficina-mecanica/      # Coleção de requisições
├── docs/                       # Arquitetura e documentação funcional
├── scripts/                    # Testes e validações
├── .github/workflows/          # GitHub Actions
├── .env.example                # Exemplo de configuração local
├── Dockerfile                  # Imagem da API
├── Dockerfile.migrations       # Imagem Flyway
├── docker-compose.yml          # Ambiente de desenvolvimento
├── Makefile                    # Comandos de execução e testes
├── openapi.yaml                # Contrato da API
├── go.mod
├── go.sum
└── README.md
```

<a id="seguranca"></a>

## 🔐 Segurança e vulnerabilidades corrigidas

|Problema| O docker-compose.yml possuía credenciais fixas do PostgreSQL versionadas no repositório. Isso é considerado risco porque expõe segredo diretamente no código e facilita reutilização indevida em ambientes diferentes.|A imagem final baseada em Alpine executava a aplicação com o usuário padrão root. Isso aumenta o impacto de uma eventual exploração dentro do container.|
|--------|------------------------------------------------------------------|------------------------------------------------------------------------------------|
|Correção Aplicada|As credenciais fixas foram removidas e substituídas por variáveis de ambiente obrigatórias.|Foi criado um usuário não-root específico para a aplicação e o container passou a executar com esse usuário.|
|Relatório|<img width="500" height="538" alt="_Tech Challenge - 17SOAT - Pos Tech  Software Arquiteture - Fase 1" src="https://github.com/user-attachments/assets/d1897d2e-8ed0-4638-a87c-b92cffd7b7ef" />|<img width="583" height="540" alt="_Tech Challenge - 17SOAT - Pos Tech  Software Arquiteture - Fase 1 (1)" src="https://github.com/user-attachments/assets/5c4c9961-9d5f-4c4c-a6a0-e2235cecfe4f" />|

<a id="documentacao"></a>

## 📚 Documentação complementar

| Documento | Conteúdo |
| --- | --- |
| [Visão geral](docs/00-visao-geral.md) | Contexto e funcionalidades |
| [Guia de documentação](docs/01-guia-de-documentacao.md) | Organização dos documentos |
| [Decisões arquiteturais](docs/02-decisoes-arquiteturais.md) | Escolhas e justificativas |
| [Clean Architecture](docs/07-clean-architecture.md) | Contratos e direção das dependências |
| [Clean Code](docs/06-clean-code.md) | Práticas de legibilidade e organização |
| [Testes de desempenho](docs/08-testes-desempenho.md) | k6 na pipeline, perfis de carga e relatórios |
| [Modelo Entidade-Relacionamento](docs/04-modelo-entidade-relacionamento.md) | Modelagem de dados |
| [Catálogo de endpoints](docs/03-endpoints.md) | Rotas e autorização |
| [OpenAPI](openapi.yaml) e [Bruno](bruno/oficina-mecanica) | Contrato e chamadas da API |
| [Kubernetes](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/infra-oficina-k8s/blob/homolog/docs/kubernetes.md) | Recursos, diagnóstico e carga |
| [Organização dos manifestos](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/infra-oficina-k8s/blob/homolog/k8s/README.md) | Base e diferenças entre ambientes |
| [Infraestrutura local](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/infra-oficina-k8s/blob/homolog/terraform/local/README.md) | Kind, banco, persistência e HPA |
| [Recursos da AWS](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/infra-oficina-k8s/blob/homolog/docs/aws.md) | Papel de cada serviço, estados e funções IAM |
| [Deploy EKS](docs/06-deploy-eks.md) | Imagens, migrations e atualização da API |

<a id="integrantes"></a>

## 👥 Integrantes

| Integrante | RM | Usuário | LinkedIn |
| --- | --- | --- | --- |
| João Victor | RM376616 | jhonnysket | [Perfil](https://www.linkedin.com/in/joão-victor-de-oliveira-63a883143/) |
| José Lázaro | RM371406 | joselzro | [Perfil](https://www.linkedin.com/in/lazaro-contato/) |
| Hemily Nara | RM373944 | hemilyynara | [Perfil](https://www.linkedin.com/in/hemilynara/) |
| Carlos Henrique | RM376201 | caohz_55485 | [Perfil](https://www.linkedin.com/in/carlos1br/) |
| Helena Miranda | RM376202 | helenamiranda6974 | [Perfil](https://www.linkedin.com/in/hmirandas/) |
