# ADR-003 – Utilizar o New Relic para monitoramento e observabilidade

**Data:** 08/12/2026

**Status:** Aceita

**Decisões relacionadas:** [ADR-001 – AWS](ADR-001-aws-como-provedora-de-nuvem.md) e
[ADR-002 – Kong](ADR-002-kong-como-api-gateway.md)

## Contexto

Com o sistema na nuvem, uma requisição da oficina pode passar pelo Kong, pela Lambda, pela API e pelo banco.
Quando algo falha ou fica lento, é preciso descobrir em qual desses pontos está o problema.

Hoje, a API informa se está ativa (`/health`) e se consegue acessar o banco (`/ready`), e seus logs são textos
simples. Isso não mostra por que uma ordem de serviço falhou, quanto tempo uma chamada levou nem em que etapa o
atendimento atrasa.

Para atender a várias unidades, precisamos de uma ferramenta que:

- reúna logs, métricas e traces de todos os componentes;
- acompanhe a mesma requisição do Kong até o banco;
- mostre indicadores técnicos e da operação da oficina;
- gere alertas quando o processamento de uma OS falhar;
- tenha baixo custo e não ocupe demais o cluster, que terá até dois nós.

## Decisão

Utilizaremos o **New Relic** como plataforma de observabilidade. A API e o Kong enviarão seus dados com
**OpenTelemetry**, um padrão aberto.

Escolhemos o New Relic por três motivos:

1. **Plano gratuito sem prazo:** inclui 100 GB de dados por mês e não expira. Podemos voltar a demonstrar o
   projeto depois da entrega, sem perder o acesso à ferramenta.
2. **Tudo em um lugar:** logs, métricas, traces, dashboards e alertas ficam na mesma ferramenta.
3. **Menos operação:** por ser um serviço pronto, não precisamos hospedar servidores de monitoramento.

```mermaid
flowchart LR
    subgraph F["Fontes de telemetria"]
        K[Kong Gateway]
        API[API no Kubernetes]
        L[AWS Lambda]
        DB[(Amazon RDS<br/>PostgreSQL 16)]
    end
    subgraph NR["New Relic"]
        D[Logs, métricas e traces] --> P[Dashboards]
        D --> A[Alertas]
    end
    K -->|OpenTelemetry| D
    API -->|OpenTelemetry| D
    L --> D
    DB --> D
```

### O que coletaremos

| Fonte | Dados | Pergunta que responde |
| --- | --- | --- |
| **Kong** | Latência, erros e traces | As unidades estão conseguindo acessar o sistema? |
| **API** | Latência, logs em JSON, traces e indicadores da OS | Qual operação falhou ou está lenta? |
| **Kubernetes** | CPU, memória e saúde dos pods | O cluster suporta o movimento atual? |
| **Lambda** | Erros, duração e timeouts | Os clientes estão conseguindo entrar com o CPF? |
| **Amazon RDS (PostgreSQL 16)** | Conexões, CPU, armazenamento e desempenho | O banco é o gargalo? |

Cada requisição terá um identificador, presente nos logs e nos traces. Assim, será possível seguir seu caminho
entre os componentes. Para proteger os clientes, **CPF, senhas e tokens não serão registrados**.

### O que acompanharemos

| Visão | Dashboards | Alertas |
| --- | --- | --- |
| **Operação da oficina** | Volume diário de OS e tempo médio em diagnóstico, execução e finalização | Falhas no processamento de OS |
| **Integrações** | Erros e falhas no login por CPF e no envio de e-mails | Aumento de falhas nas integrações |
| **Infraestrutura** | Latência das APIs, CPU, memória e disponibilidade | Sistema fora do ar, lentidão ou falta de recursos |

## Alternativas consideradas

| Critério | New Relic | Datadog | Prometheus e Grafana | Amazon CloudWatch |
| --- | --- | --- | --- | --- |
| **Logs, métricas e traces** | Em uma plataforma | Em uma plataforma | Exige outras ferramentas, como Loki e Tempo | Em um conjunto de serviços da AWS |
| **Custo** | Gratuito por tempo indeterminado, com cota mensal | Teste completo de apenas 14 dias | Sem licença, mas usa recursos do cluster | Pago por uso, após a franquia gratuita |
| **Operação** | Feita pelo fornecedor | Feita pelo fornecedor | Feita pelo time | Feita pela AWS |
| **Dependência** | Reduzida pelo OpenTelemetry | Reduzida pelo OpenTelemetry | Baixa | Alta em relação à AWS |

- **Datadog:** é tão completo quanto o New Relic, mas o teste gratuito com todos os recursos dura apenas 14
  dias. Depois disso, teríamos que pagar para demonstrar o projeto novamente.
- **Prometheus e Grafana:** são abertos e muito usados com Kubernetes, mas o time teria que manter várias
  ferramentas em um cluster pequeno.
- **Amazon CloudWatch:** já se integra aos serviços da AWS, mas aumentaria a dependência do provedor.

## Consequências

### Positivas

- O time encontra a causa de uma falha sem procurar em cada componente.
- Problemas podem ser percebidos antes que as unidades reclamem.
- A direção da oficina enxerga o volume de OS e as etapas que atrasam o atendimento.
- O HPA e os limites do cluster podem ser ajustados com base em dados.
- Com o OpenTelemetry, uma troca de ferramenta exige menos mudanças na API e no Kong.

### Negativas

| Limitação | Como lidaremos |
| --- | --- |
| **Limite do plano gratuito:** ao atingir 100 GB no mês, a coleta é interrompida | Acompanhar o consumo e evitar logs desnecessários |
| **Acesso completo para uma pessoa:** as demais têm acesso básico | Definir quem administra a conta e compartilhar os dashboards |
| **Mudanças no código:** a API precisa gerar logs em JSON, traces e indicadores da OS | Começar pelos fluxos de OS e de login |
| **Dependência da internet:** os dados são enviados para fora da AWS | Garantir a saída de rede do EKS e da Lambda |
| **Consumo do cluster:** a coleta usa parte dos nós | Definir limites de CPU e memória |
| **Permissões do AWS Academy:** podem limitar a coleta de dados do RDS | Testar a integração e, se preciso, medir o banco pela API |

Aceitamos essas limitações porque o New Relic oferece a visibilidade necessária sem custo inicial e sem
acrescentar uma plataforma inteira para o time manter.
