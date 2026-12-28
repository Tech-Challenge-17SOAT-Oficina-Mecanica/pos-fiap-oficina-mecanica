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
manual. Além disso, a `main` não é protegida: é possível enviar commits direto para ela, sem revisão.

Precisamos de uma estratégia que:

- proteja as branches dos ambientes, sem commits diretos;
- exija pull request para qualquer merge;
- tenha dois ambientes, homologação e produção, cada um com a sua branch;
- publique automaticamente nos dois ambientes, a cada merge;
- atualize a API sem parar o sistema;
- desfaça sozinha uma publicação que não fique saudável;
- funcione em um cluster de até dois nós, compartilhado pelos dois ambientes.

## Decisão

Manteremos o **rolling update** para atualizar a API no EKS e adotaremos:

- **branches `main` e `homolog` protegidas**, sem commits diretos;
- **pull request obrigatória** para todo merge;
- **deploy automático** das branches de homologação e produção pelo GitHub Actions;
- **rollback automático** em caso de falha.

### Branches e ambientes

| Branch | Ambiente | Namespace no EKS | Deploy |
| --- | --- | --- | --- |
| `homolog` | Homologação | `oficina-homologacao` | Automático, após o merge de uma pull request na `homolog` |
| `main` | Produção | `oficina-producao` | Automático, após o merge da pull request de `homolog` para `main` |

O caminho de uma mudança é sempre o mesmo:

1. A pessoa cria uma branch de trabalho (`feature/...`) a partir da `homolog`.
2. Abre uma pull request para a `homolog`. Com o CI aprovado, ela mesma pode fazer o merge, e a versão sobe para
   homologação.
3. Depois de testar em homologação, abre uma pull request da `homolog` para a `main`. Após a aprovação de
   outro integrante e o merge, a mesma versão sobe para produção.

Não há etapa manual depois do merge: **a aprovação da pull request para a `main` é a autorização para publicar em
produção**.

### Regras das branches protegidas

As regras são configuradas no GitHub (*branch protection*):

| Regra | `homolog` | `main` | Efeito |
| --- | --- | --- | --- |
| **Sem commits diretos** | Sim | Sim | Nenhum integrante, nem administrador, envia alterações direto para a branch |
| **Pull request obrigatória** | Sim | Sim | Toda alteração entra por pull request |
| **Pelo menos uma aprovação** | Não | Sim | Outro integrante precisa revisar e aprovar a pull request |
| **CI obrigatório** | Sim | Sim | O merge só é liberado com build, testes e validações aprovados |
| **Branch atualizada** | Sim | Não | A pull request precisa estar atualizada com a branch de destino antes do merge |
| **Sem *force push* nem exclusão** | Sim | Sim | O histórico das branches não pode ser reescrito nem apagado |

A `homolog` não exige aprovação para que o time possa testar sem esperar por outra pessoa. A revisão obrigatória
acontece antes de produção.

A `main` não exige branch atualizada porque as entregas vêm da `homolog`. Com a regra, seria preciso trazer a `main` de
volta para a `homolog` a cada entrega.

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
    CI --> M[Merge na homolog]
    M --> H[Deploy automático em homologação]
    H --> HC{Versão nova saudável?}
    HC -->|não| HR[Rollback automático]
    HC -->|sim| T[Testes em homologação]
    T --> PM[Pull request de homolog para main: aprovação e merge]
    PM --> P[Deploy automático em produção]
    P --> PC{Versão nova saudável?}
    PC -->|não| PB[Rollback automático]
    PC -->|sim| OK[Deploy concluído]
```

Em cada ambiente, o deploy segue estes passos:

1. A pipeline publica as imagens no ECR com o SHA do commit como tag.
2. O Flyway aplica as migrations. Se elas falharem, a API não é alterada.
3. O Kubernetes faz o rolling update com a imagem nova.
4. A pipeline espera o fim da troca e confere `/health` e `/ready`.
5. Se a troca ou as verificações falharem, a pipeline executa `kubectl rollout undo`, que restaura a versão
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
- **Só a `main`, com aprovação manual para produção:** evita manter duas branches, mas acrescenta uma etapa manual
  depois do merge e não separa o código de homologação do de produção.

## Consequências

### Positivas

- A oficina continua atendendo durante as atualizações.
- Nenhuma alteração chega a homologação ou produção sem pull request e CI aprovado, e nenhuma chega a produção sem
  revisão.
- Cada branch mostra exatamente o que está em cada ambiente, e os problemas podem ser encontrados em homologação.
- Uma versão que não fica saudável é desfeita sem esperar por alguém do time.
- Aproveitamos o rolling update, as verificações de saúde e a conferência do CI que o projeto já possui.

### Negativas

| Limitação | Como lidaremos |
| --- | --- |
| **Nem toda falha é detectada:** `/health` e `/ready` não encontram erros de regra de negócio, e a versão nova chega a todos os usuários | Testar os fluxos em homologação antes de aprovar e acompanhar o New Relic depois do deploy |
| **Duas versões no ar:** a antiga e a nova convivem durante a troca | Manter a API e o banco compatíveis entre versões seguidas |
| **Migrations não são desfeitas:** um erro no banco exige correção | Testar em homologação e corrigir com uma nova migration |
| **Duas branches para manter:** `homolog` e `main` podem divergir | Levar para a `main` só o que passou pela `homolog` e, em uma correção urgente, abrir a pull request também para a `homolog` |
| **Cluster compartilhado:** cada deploy precisa de espaço para um pod a mais | Definir limites de CPU e memória por ambiente e publicar em um ambiente por vez |
| **Sessão do AWS Academy:** com as credenciais vencidas, o deploy falha | Renovar os secrets antes do merge |

Aceitamos essas limitações porque o rolling update mantém a oficina em funcionamento com poucos recursos e pouca
complexidade, usando o que o projeto já tem.
