# ADR-001 – Utilizar a AWS como provedora de nuvem

**Data:** 08/12/2026

**Status:** Aceita

## Contexto

O sistema da oficina nasceu como um MVP executado localmente. Ele organizou o atendimento, as ordens de
serviço, os orçamentos e o estoque, que antes dependiam de anotações e planilhas.

Com a expansão para várias unidades e o aumento de clientes, o sistema se tornou essencial: se ele para, a
oficina não consegue abrir uma OS, aprovar um orçamento nem reservar uma peça. Executá-lo em uma única
máquina já não atende a essa operação.

Migrar para a nuvem é o passo que transforma o MVP em uma plataforma para toda a rede. As unidades passam a
usar um ambiente central, a capacidade acompanha a demanda e o time pode se dedicar a evoluir o sistema.

A nuvem escolhida precisa oferecer Kubernetes gerenciado, banco compatível com PostgreSQL, funções
serverless e suporte a Terraform, com um custo viável para o projeto.

## Decisão

Utilizaremos a **AWS** como provedora de nuvem, na região `us-east-1`, permitida pelo AWS Academy, e
provisionaremos a infraestrutura com Terraform.

Escolhemos a AWS por três motivos:

1. **Atende a toda a arquitetura.** Cluster, banco e autenticação ficam na mesma nuvem e se comunicam por
   rede privada.
2. **Reduz o trabalho de operação.** EKS, RDS e Lambda são gerenciados, o que é importante para um time
   de cinco pessoas.
3. **Tem custo viável pelo AWS Academy.** A FIAP oferece aos alunos acesso ao AWS Academy, com créditos
   para usar a AWS sem custo para o grupo.

### Benefício do AWS Academy pela FIAP

O AWS Academy é o programa da AWS para instituições de ensino. Pela parceria com a FIAP, o grupo recebe:

- **Créditos sem custo:** o projeto roda na AWS sem cartão de crédito e sem investimento do grupo.
- **Sem cobrança inesperada:** quando os créditos acabam, os recursos param, em vez de gerar fatura.
- **Os mesmos serviços de uma conta real:** EKS, RDS, Lambda e os demais serviços desta decisão estão
  disponíveis, então o que aprendemos e configuramos vale fora do curso.
- **Uma conta para o grupo:** os cinco integrantes trabalham sobre a mesma infraestrutura, sem dividir
  despesas.

Nenhuma outra nuvem que avaliamos tem esse benefício pela FIAP. Sem ele, o grupo pagaria pela
infraestrutura ou dependeria de testes gratuitos com prazo.

### Serviços utilizados

| Serviço | Para que usaremos | Benefício para a oficina |
| --- | --- | --- |
| **Amazon EKS** | Executar a API e o Kong, com nós EC2 e imagens no ECR | Se um contêiner falha, outro o substitui; nos picos, o número de cópias da API aumenta |
| **Amazon RDS (PostgreSQL 16)** | Guardar clientes, OS, orçamentos e estoque | Continuamos com o banco que o projeto já usa, com backup automático e criptografia, sem administrar o servidor |
| **AWS Lambda** | Autenticar o cliente por CPF e gerar o JWT | Escala sozinha e só gera custo quando é usada |
| **Network Load Balancer** | Receber o tráfego e encaminhá-lo ao Kong | As unidades usam uma única entrada |
| **Amazon VPC** | Isolar a rede | O banco não fica exposto à internet |
| **AWS IAM** | Controlar permissões | Define quais serviços e pessoas acessam cada recurso |
| **Amazon S3** | Guardar o estado do Terraform | O time trabalha sobre o mesmo estado da infraestrutura |

```mermaid
flowchart LR
    U[Unidades e clientes] --> NLB[Network Load Balancer]
    subgraph AWS["AWS · us-east-1"]
        NLB --> K
        subgraph VPC["VPC"]
            subgraph EKS["Amazon EKS"]
                K[Kong] --> API[API da oficina]
            end
            API --> DB[(Amazon RDS<br/>PostgreSQL 16)]
            L[Lambda de autenticação] --> DB
        end
        K -->|login por CPF| L
    end
```

## Alternativas consideradas

- **Azure:** atende à arquitetura e se destaca em empresas que já usam o ecossistema Microsoft, o que não
  é o caso do projeto. Foi descartada por não ter o benefício do AWS Academy.
- **Google Cloud:** atende à arquitetura e tem um Kubernetes muito maduro. Foi descartada pelo mesmo motivo.
- **Servidor próprio:** evita a dependência de uma nuvem, mas deixa com o time a compra, a segurança
  e a manutenção dos equipamentos.

## Consequências

### Positivas

A migração para a nuvem traz estes ganhos em relação à execução local:

| Aspecto | Ganho com a AWS |
| --- | --- |
| **Expansão** | Uma nova unidade só precisa de internet para usar o sistema, sem instalar um servidor |
| **Disponibilidade** | O Kubernetes substitui um contêiner com falha e mantém mais de uma cópia da API |
| **Horários de pico** | A API ganha cópias quando aumenta o volume de ordens de serviço |
| **Segurança** | O banco fica em rede privada, e as requisições passam pelo Kong antes de chegar à API |
| **Proteção dos dados** | O histórico de clientes e veículos tem backup automático e fica criptografado |
| **Evolução** | Cada versão é testada em homologação e publicada por pipeline |

### Negativas

- **Custo variável:** cluster, nós e banco consomem créditos mesmo com pouco movimento. Precisamos acompanhar
  os gastos.
- **Limites do AWS Academy:** as credenciais são temporárias, e as permissões, restritas. O deploy depende de
  credenciais renovadas, e cada serviço novo precisa ser testado na conta.
- **Banco com capacidade fixa e em uma única zona:** o RDS não cresce sozinho nos picos, e uma falha na zona deixa
  o sistema sem banco até a recuperação. Se for preciso, aumentamos a instância ou ativamos o Multi-AZ.
- **Dados fora do Brasil:** `us-east-1` fica nos Estados Unidos, o que aumenta a latência. Em uma operação real,
  São Paulo (`sa-east-1`) seria a região indicada, para manter os dados dos clientes no Brasil.
- **Dependência da internet:** uma unidade sem conexão fica sem acesso ao sistema.

### Riscos de dependência do provedor

| Componente | Risco | Como reduzimos |
| --- | --- | --- |
| **API e Kong no EKS** | Baixo | Usamos contêineres e Kubernetes, que funcionam em outras nuvens |
| **Amazon RDS** | Baixo | Usamos o PostgreSQL 16 padrão, que pode ser migrado para outra nuvem ou servidor |
| **Lambda** | Médio | Separamos a validação do CPF do código específico da AWS |
| **Terraform, IAM e rede** | Alto | Mantemos tudo versionado e documentado, mas uma troca exigiria reescrita |

Aceitamos essa dependência. Os ativos mais importantes, o código da API e os dados da oficina, podem ser
levados para outra nuvem. Já trabalhar com vários provedores aumentaria o custo e a complexidade.
