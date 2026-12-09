# RFC-001 – Escolha da provedora de nuvem

**Data:** 07/12/2026

**Status:** Encerrada – Aprovada

**Decisão originada:** [ADR-001 – Utilizar a AWS como provedora de nuvem](../adrs/ADR-001-aws-como-provedora-de-nuvem.md)

## Resumo

Propomos migrar o sistema da oficina para a AWS, usando a conta do AWS Academy. O objetivo é atender às
várias unidades com segurança e escalabilidade, sem que o time precise manter servidores.

## Problema

O MVP, executado localmente, resolveu a desorganização do atendimento e o controle de ordens de serviço,
orçamentos e estoque. O desafio agora é levar esses resultados para todas as unidades.

Com mais clientes e mais unidades usando o mesmo sistema, uma parada afeta toda a operação. Uma única
máquina não oferece a disponibilidade, a capacidade e a segurança de que a oficina precisa.

Precisamos de um lugar para hospedar a API, o banco e a autenticação que:

- continue funcionando quando um componente falhar;
- acompanhe os picos de atendimento;
- proteja o CPF e os demais dados dos clientes;
- permita provisionar a infraestrutura com Terraform;
- possa ser operado por um time de cinco pessoas, com pouco orçamento.

## Proposta técnica

Usar a AWS na região `us-east-1`, com uma única conta do AWS Academy para o grupo.

| Necessidade da oficina | Serviço proposto | Como será usado |
| --- | --- | --- |
| Executar a API e o Kong | **Amazon EKS** | Um cluster com até dois nós; homologação e produção em namespaces separados |
| Guardar clientes, OS, orçamentos e estoque | **Aurora Serverless v2** | Banco compatível com PostgreSQL, sem acesso público |
| Autenticar o cliente por CPF | **AWS Lambda** | Valida o CPF, consulta o cliente e gera o JWT |
| Receber as requisições | **Network Load Balancer** | Encaminha o tráfego para o Kong |
| Isolar a rede | **Amazon VPC** | Conecta EKS, Lambda e Aurora |
| Controlar permissões | **AWS IAM** | Define o que cada serviço pode acessar |
| Guardar o estado do Terraform | **Amazon S3** | Compartilha o estado entre o time e as pipelines |

O monitoramento será feito no New Relic, fora da AWS.

## Impacto esperado

### Ganhos

Com a migração da execução local para a nuvem:

- **As unidades trabalham integradas:** todas usam o mesmo sistema e os mesmos dados, sem um servidor em cada
  local.
- **O atendimento fica mais estável:** uma falha em um contêiner não interrompe a oficina.
- **O sistema suporta os picos:** a API e o banco acompanham o volume de ordens de serviço.
- **Os dados ficam mais protegidos:** o banco tem rede privada e backup automático.
- **As melhorias chegam com menos risco:** cada versão passa por homologação antes da produção.
- **O time foca no sistema:** a AWS mantém o plano de controle do Kubernetes e os servidores do banco.
- **O investimento inicial é baixo:** usamos os créditos do Academy.

### Riscos e restrições

| Risco ou restrição | Efeito | Resposta proposta |
| --- | --- | --- |
| Credenciais temporárias do Academy | O deploy falha quando a sessão expira | Renovar os secrets antes de cada deploy |
| Permissões restritas do Academy | Algum serviço pode ser bloqueado | Testar cada serviço na conta antes de implementá-lo |
| Créditos limitados | O ambiente pode parar | Acompanhar o consumo e usar um só cluster |
| Dois ambientes no mesmo cluster | Homologação pode afetar produção | Limitar os recursos por namespace |
| Dados nos Estados Unidos | Maior latência e atenção à LGPD | Não usar dados reais; em uma operação real, preferir São Paulo |
| Dependência da AWS | Trocar de nuvem exige retrabalho | Usar Kubernetes e PostgreSQL, que existem em outras nuvens |

## Alternativas consideradas

| Alternativa | A favor | Contra | Conclusão |
| --- | --- | --- | --- |
| **AWS** | Oferece todos os serviços e tem os créditos do Academy | Limites do Academy e plano de controle do EKS cobrado por hora | **Proposta** |
| **Azure** | O AKS tem uma camada gratuita para o plano de controle | Sem os créditos do Academy | Descartada |
| **Google Cloud** | O GKE é muito maduro e tem um crédito mensal gratuito | Sem os créditos do Academy | Descartada |
| **Várias nuvens** | Menor dependência de um provedor | Mais redes, credenciais e pipelines para manter | Descartada |
| **Servidor próprio** | Controle total do ambiente | Compra de equipamentos e operação por conta do time | Descartada |

As três nuvens atendem tecnicamente, e o custo foi o critério decisivo.

## Resultado

A proposta foi aprovada pelo grupo. A decisão está registrada na
[ADR-001](../adrs/ADR-001-aws-como-provedora-de-nuvem.md).
