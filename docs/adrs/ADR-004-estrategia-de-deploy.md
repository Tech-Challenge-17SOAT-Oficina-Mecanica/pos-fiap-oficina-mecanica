# ADR-004 – Utilizar rolling update com deploy automático em dois ambientes

**Data:** 14/12/2026

**Status:** Proposta

**Decisões relacionadas:** [ADR-001 – AWS](ADR-001-aws-como-provedora-de-nuvem.md) e
[ADR-003 – New Relic](ADR-003-new-relic-para-observabilidade.md)

## Contexto

As unidades da oficina usam o sistema durante todo o atendimento. Publicar uma versão nova não pode impedir a
abertura de uma OS nem a aprovação de um orçamento.

O projeto já tem pipelines no GitHub Actions:

| Workflow | Quando roda | O que faz |
| --- | --- | --- |
| `build.yml` | Pull request e push na `main` | Build, testes e cobertura mínima de 80% |
| `deploy-validation.yml` | Pull request e push na `main` | Valida os manifests do Kubernetes e o Terraform |
| `sonarqube.yml` e `performance.yml` | Pull request e push na `main` | Análise de qualidade e teste de desempenho com k6 |
| `provision-aws.yml` | Manual | Cria a infraestrutura na AWS com Terraform |
| `docker-build-push.yml` | Manual | Confere o CI do commit, publica as imagens no ECR, roda as migrations e atualiza a API |

A API já é atualizada com rolling update no Kubernetes. Porém, o deploy depende de alguém clicar em
**Run workflow**, existe um único ambiente (namespace `oficina`) e, se a versão nova falhar, a volta à anterior é
manual.

Precisamos de uma estratégia que:

- tenha dois ambientes, homologação e produção;
- publique em homologação automaticamente, a cada merge;
- atualize a API sem parar o sistema;
- desfaça sozinha uma publicação que não fique saudável;
- funcione em um cluster de até dois nós, compartilhado pelos dois ambientes.

## Decisão

Manteremos o **rolling update** para atualizar a API no EKS e tornaremos o **deploy automático pelo GitHub
Actions**, com **rollback automático** em caso de falha.

### Ambientes

| Ambiente | Namespace no EKS | Quando publica |
| --- | --- | --- |
| Homologação | `oficina-homologacao` | Automaticamente, após o merge de uma pull request na `main` |
| Produção | `oficina-producao` | Após o deploy em homologação dar certo e um integrante aprovar |

A aprovação de produção usa um *environment* do GitHub (`producao`) com revisores obrigatórios. Depois dela, o
deploy segue sozinho. A `main` será protegida: nenhuma alteração entra sem pull request revisada e CI aprovado.

A imagem é construída uma única vez, com o SHA do commit como tag, e promovida de homologação para produção.
Assim, o que chega à produção é exatamente o que foi testado.

### Como funciona o rolling update

O Kubernetes cria um pod com a versão nova e só remove um antigo quando o novo está pronto, até trocar todos. A
configuração atual do `deployment.yaml` será mantida:

| Configuração | Valor | Efeito |
| --- | --- | --- |
| `maxUnavailable` | 0 | O número de pods disponíveis não diminui durante a troca |
| `maxSurge` | 1 | Só um pod a mais é criado por vez |
| Readiness em `/ready` | A cada 5 s | O pod novo só recebe requisições quando responde e acessa o banco |
| `progressDeadlineSeconds` | 300 | Uma troca sem progresso por 5 minutos é considerada falha |

### Fluxo de deploy

```mermaid
flowchart TD
    PR[Pull request] --> CI[Build, testes e validações]
    CI --> M[Aprovação e merge na main]
    M --> IMG[Imagens publicadas no ECR com o SHA do commit]
    IMG --> H[Homologação: migrations e rolling update]
    H --> HC{Versão nova saudável?}
    HC -->|não| HR[Rollback automático: não segue para produção]
    HC -->|sim| AP{Aprovação para produção}
    AP --> P[Produção: migrations e rolling update]
    P --> PC{Versão nova saudável?}
    PC -->|não| PB[Rollback automático]
    PC -->|sim| OK[Deploy concluído]
```

Em cada ambiente, o deploy segue estes passos:

1. O Flyway aplica as migrations. Se elas falharem, a API não é alterada.
2. O Kubernetes faz o rolling update com a imagem nova.
3. A pipeline espera o fim da troca e confere `/health` e `/ready`.
4. Se a troca ou as verificações falharem, a pipeline executa `kubectl rollout undo`, que restaura a versão
   anterior, e marca o deploy como falho.

Depois do deploy, o time acompanha erros e latência no New Relic (ADR-003).

### Banco de dados

O rollback restaura a API, **mas não desfaz as migrations**. Durante a troca, as versões antiga e nova também
usam o mesmo banco. Por isso, toda migration deve funcionar com as duas.

Para remover uma coluna, por exemplo, primeiro publicamos uma versão que não a usa e só a excluímos em um deploy
posterior.

## Alternativas consideradas

- **Canary:** libera a versão nova para parte do tráfego e limita o impacto de uma falha, mas exige dividir o
  tráfego e comparar métricas a cada deploy. É uma complexidade alta para o tamanho do time e do projeto.
- **Blue-green:** tem o rollback mais rápido, mas mantém duas cópias completas da API durante a troca, o que
  pesa em um cluster de até dois nós compartilhado.
- **Recreate:** é simples e não usa pods a mais, mas pararia as unidades a cada publicação.
- **Manter o deploy por botão:** dá controle sobre o momento, mas depende de uma pessoa e não atende à
  necessidade de deploy automático.

## Consequências

### Positivas

- A oficina continua atendendo durante as atualizações.
- Homologação sempre tem a versão mais recente da `main`, e os problemas podem ser encontrados antes da produção.
- Uma versão que não fica saudável é desfeita sem esperar por alguém do time.
- Aproveitamos o rolling update, as verificações de saúde e a conferência do CI que o projeto já possui.

### Negativas

| Limitação | Como lidaremos |
| --- | --- |
| **Nem toda falha é detectada:** `/health` e `/ready` não encontram erros de regra de negócio, e a versão nova chega a todos os usuários | Testar os fluxos em homologação antes de aprovar e acompanhar o New Relic depois do deploy |
| **Duas versões no ar:** a antiga e a nova convivem durante a troca | Manter a API e o banco compatíveis entre versões seguidas |
| **Migrations não são desfeitas:** um erro no banco exige correção | Testar em homologação e corrigir com uma nova migration |
| **Cluster compartilhado:** cada deploy precisa de espaço para um pod a mais | Definir limites de CPU e memória por ambiente e publicar em um ambiente por vez |
| **Sessão do AWS Academy:** com as credenciais vencidas, o deploy falha | Renovar os secrets antes do merge e da aprovação de produção |

Aceitamos essas limitações porque o rolling update mantém a oficina em funcionamento com poucos recursos e pouca
complexidade, usando o que o projeto já tem.
