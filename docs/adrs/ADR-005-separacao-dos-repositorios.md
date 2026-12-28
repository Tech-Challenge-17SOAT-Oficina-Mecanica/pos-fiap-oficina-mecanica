# ADR-005 – Separar o projeto em quatro repositórios

**Data:** 28/12/2026

**Status:** Proposta

**Decisões relacionadas:** [ADR-001 – AWS](ADR-001-aws-como-provedora-de-nuvem.md),
[ADR-002 – Kong](ADR-002-kong-como-api-gateway.md) e
[ADR-004 – Estratégia de deploy](ADR-004-estrategia-de-deploy.md)

## Contexto

A API, os manifests do Kubernetes, o Terraform do cluster e do banco e as migrations ficavam todos em
`pos-fiap-oficina-mecanica`. O login por CPF, em AWS Lambda, seria mais uma parte com deploy próprio.

Com tudo junto, uma pull request da API podia alterar também o cluster ou o banco. Mudar a infraestrutura exigia passar
pelas validações da API, e o contrário também.

O Tech Challenge exige quatro repositórios separados: Lambda, infraestrutura do Kubernetes, infraestrutura do banco e
aplicação principal. Cada um deve ter CI/CD com deploy automático para a nuvem. Além de atender ao desafio, precisamos:

- alterar o cluster ou o banco sem publicar uma versão nova da API;
- evitar que uma mudança na API altere a infraestrutura por engano;
- manter a API, as migrations e os manifests compatíveis, mesmo em lugares diferentes.

## Decisão

Separaremos o projeto em **quatro repositórios**, cada um com sua pipeline e suas branches `homolog` e `main`:

| Repositório | Responsabilidade |
| --- | --- |
| `infra-oficina-k8s` | Cluster EKS, namespaces, manifests, script de deploy, ambiente local com Kind e instalação do Kong |
| `infra-oficina-db` | PostgreSQL 16 no Amazon RDS, migrations e dados iniciais |
| `pos-fiap-oficina-mecanica` | Código da API, publicação das imagens, início do deploy e rotas e regras de acesso do Kong |
| `app-lambda-oficina-auth` | Função de login por CPF |

A divisão do Kong segue a proposta da
[PR #90](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/pos-fiap-oficina-mecanica/pull/90): a instalação fica
com o cluster, e as rotas ficam com a API, porque mudam junto com ela.

### Como os repositórios se conectam

```mermaid
flowchart LR
    K8S[infra-oficina-k8s] -->|manifests e script de deploy| API[pos-fiap-oficina-mecanica]
    DB[infra-oficina-db] -->|migrations e dados iniciais| API
    API -->|deploy| EKS[API no EKS]
    K8S -->|Terraform| CL[Cluster EKS]
    DB -->|Terraform| RDS[(Amazon RDS)]
    AUTH[app-lambda-oficina-auth] --> L[Login por CPF na Lambda]
```

O deploy da API busca os manifests e as migrations na branch do mesmo ambiente: `homolog` usa `homolog`, e `main` usa
`main`. Nenhum arquivo é copiado de um repositório para outro.

As migrations ficam com o banco, mas são aplicadas no deploy da API, antes da troca de versão. O RDS não tem acesso
público, e por isso elas rodam dentro do cluster.

### Regras de trabalho

- **Mudança em um só repositório:** segue o fluxo normal da ADR-004.
- **Mudança em mais de um:** usa o mesmo nome de branch em todos. As validações da API e do banco testam essas branches
  juntas.
- **Ordem do merge:** `infra-oficina-k8s`, `infra-oficina-db` e `pos-fiap-oficina-mecanica`. No primeiro
  deploy, a Lambda vem por último, porque consulta o banco. Depois, segue o próprio ritmo.
- **Mudança só em manifests ou migrations:** vale a partir do próximo deploy da API, que também pode ser iniciado
  manualmente.

### Validação em cada repositório

| Repositório | O que a CI verifica em toda pull request |
| --- | --- |
| `infra-oficina-k8s` | Scripts, manifests e Terraform |
| `infra-oficina-db` | Scripts, Terraform, migrations e testes da API com o banco alterado |
| `pos-fiap-oficina-mecanica` | Build, testes, cobertura mínima de 80%, workflows e dados iniciais |
| `app-lambda-oficina-auth` | Build, testes e cobertura mínima de 80%, assim que houver código |

## Consequências

### Positivas

- O cluster e o banco podem mudar sem uma versão nova da API.
- Uma pull request da API não altera a infraestrutura, e cada revisão trata de um só assunto.
- Cada pipeline executa só as validações da sua parte.
- Uma migration que quebra a API é encontrada na pull request do banco, antes do merge.

### Negativas

| Limitação | Como lidaremos |
| --- | --- |
| **Mais de uma pull request por mudança:** um campo novo na API pode exigir outra no banco | Usar o mesmo nome de branch e seguir a ordem do merge |
| **Versões diferentes entre repositórios:** a API pode chegar a um ambiente antes da migration de que precisa | Fazer o merge do banco primeiro e manter as migrations compatíveis com a versão atual e a nova da API |
| **Dependência entre pipelines:** a CI e o deploy da API precisam acessar os outros repositórios | Manter os repositórios públicos e interromper o deploy se um deles não puder ser acessado |
| **Lambda ainda sem deploy:** o repositório tem somente a CI | Incluir o Terraform e o deploy automático junto com o código da função |
| **Configuração repetida:** as regras de branch e os workflows existem em quatro lugares | Cadastrar secrets e variáveis na organização e manter as mesmas regras em todos |
| **Ambiente local depende da internet:** o `make setup` baixa as migrations na primeira vez | Guardar a cópia baixada e permitir usar um clone local do `infra-oficina-db` |

Aceitamos essas limitações porque a separação atende ao desafio, protege a infraestrutura de mudanças acidentais e
permite que cada parte evolua no seu ritmo.
