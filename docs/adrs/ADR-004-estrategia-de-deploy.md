# ADR-004 – Utilizar deploy canary automático em homologação e produção

**Data:** 14/12/2026

**Status:** Proposta

**Decisões relacionadas:** [ADR-001 – AWS](ADR-001-aws-como-provedora-de-nuvem.md),
[ADR-002 – Kong](ADR-002-kong-como-api-gateway.md) e
[ADR-003 – New Relic](ADR-003-new-relic-para-observabilidade.md)

## Contexto

As unidades da oficina usam o sistema durante todo o atendimento. Publicar uma versão nova não pode impedir a
abertura de uma OS nem a aprovação de um orçamento, e uma versão com defeito não pode chegar a todos os usuários
de uma vez.

Hoje, as pipelines já fazem parte do trabalho:

| Workflow | Quando roda | O que faz |
| --- | --- | --- |
| `build.yml` | Pull request e push na `main` | Build, testes e cobertura mínima de 80% |
| `deploy-validation.yml` | Pull request e push na `main` | Valida os manifests do Kubernetes e o Terraform |
| `sonarqube.yml` e `performance.yml` | Pull request e push na `main` | Análise de qualidade e teste de desempenho com k6 |
| `provision-aws.yml` | Manual | Cria a infraestrutura na AWS com Terraform |
| `docker-build-push.yml` | Manual | Confere se o CI passou no commit, publica as imagens no ECR, roda as migrations e atualiza a API |

O deploy, portanto, depende de alguém clicar em **Run workflow**, existe um único ambiente (namespace `oficina`)
e a versão nova substitui a anterior para todos os usuários. Se ela falhar, a volta também é manual.

Precisamos de uma estratégia que:

- tenha dois ambientes, homologação e produção;
- publique em homologação sem intervenção, a cada merge;
- exponha a versão nova a uma parte do tráfego antes de liberá-la para todos;
- desfaça sozinha uma versão com problema;
- funcione em um cluster de até dois nós, compartilhado pelos dois ambientes.

## Decisão

Utilizaremos **deploy canary** nos dois ambientes, com **deploy automático pelo GitHub Actions**:

- **Homologação:** recebe a versão automaticamente após o merge na `main`.
- **Produção:** recebe a **mesma imagem** depois que um integrante aprova o deploy no GitHub.

No canary, a versão nova sobe ao lado da atual e recebe só uma parte das requisições. A pipeline compara as
métricas das duas no New Relic: se a versão nova estiver saudável, ela substitui a atual; se não, é removida.

### Ambientes

| Ambiente | Namespace no EKS | Quando publica |
| --- | --- | --- |
| Homologação | `oficina-homologacao` | Automaticamente, após o merge de uma pull request na `main` |
| Produção | `oficina-producao` | Após o canary de homologação ser aprovado e um integrante aprovar o deploy |

A aprovação de produção usa um *environment* do GitHub (`producao`) com revisores obrigatórios. A `main` será
protegida: nenhuma alteração entra sem pull request revisada e CI aprovado.

A imagem é construída uma única vez, com o identificador do commit como tag, e promovida de homologação para
produção. Assim, o que chega a produção é exatamente o que foi testado.

### Como o tráfego é dividido

Cada ambiente terá dois Deployments da API atrás do mesmo Service:

| Deployment | Réplicas | Rótulo |
| --- | --- | --- |
| `oficina-api` | Controladas pelo HPA, no mínimo 2 | `track: stable` |
| `oficina-api-canary` | 1, só durante o deploy | `track: canary` |

O Service seleciona os pods pelo rótulo comum da API, e o Kong distribui as requisições entre todos eles. Com dois
pods estáveis e um canary, cerca de **um terço** do tráfego vai para a versão nova. A proporção depende do número
de pods e não é exata, mas basta para observar a versão com usuários reais sem ferramentas adicionais no cluster.

### Fluxo de deploy

```mermaid
flowchart TD
    PR[Pull request] --> CI[Build, testes, validações e SonarQube]
    CI --> M[Aprovação e merge na main]
    M --> IMG[Imagens publicadas no ECR com o SHA do commit]
    IMG --> H[Homologação: migrations + canary]
    H --> HA{Métricas no New Relic}
    HA -->|reprovado| HR[Canary removido: deploy interrompido]
    HA -->|aprovado| HP[Versão promovida em homologação]
    HP --> AP{Aprovação de produção}
    AP --> P[Produção: migrations + canary]
    P --> PA{Métricas no New Relic}
    PA -->|reprovado| PR2[Canary removido: versão atual continua]
    PA -->|aprovado| PP[Versão promovida em produção]
```

Em cada ambiente, o deploy segue estes passos:

1. O Flyway aplica as migrations. Se elas falharem, nada muda na API.
2. A pipeline cria o pod canary com a imagem nova e espera `/health` e `/ready`.
3. Durante a janela de observação de **10 minutos**, o canary recebe parte do tráfego. Em homologação, onde há
   pouco uso, o teste k6 do `performance.yml` gera as requisições.
4. A pipeline consulta o New Relic e compara o canary com a versão estável.
5. Se aprovado, atualiza o Deployment estável com rolling update (`maxUnavailable: 0`, `maxSurge: 1`, como já
   está configurado) e remove o canary.
6. Se reprovado, remove o canary e marca o deploy como falho. A versão estável não chegou a ser alterada.

### Critérios de análise

As métricas vêm do OpenTelemetry (ADR-003), separadas pelo atributo `service.version`, que recebe o SHA do commit.

| Métrica | O canary é reprovado se |
| --- | --- |
| Taxa de respostas 5xx | Passar de 2% ou ficar mais de 1 ponto percentual acima da versão estável |
| Latência p95 | Ficar mais de 20% acima da versão estável |
| Reinícios do pod | Houver qualquer reinício durante a janela |
| Volume de requisições | Não houver requisições suficientes para comparar |

Os limites são um ponto de partida e serão ajustados com o histórico do New Relic.

### Banco de dados

A reversão do canary remove a versão nova, **mas não desfaz as migrations**. Durante a janela, as versões antiga
e nova também usam o mesmo banco. Por isso, toda migration deve funcionar com as duas.

Para remover uma coluna, por exemplo, primeiro publicamos uma versão que não a usa e só a excluímos em um deploy
posterior.

## Alternativas consideradas

- **Rolling update simples:** é o que o projeto já faz e não para o sistema, mas a versão nova chega a todos os
  pods em poucos minutos. Uma falha que não derruba o `/health`, como um erro em uma regra de negócio, só é
  percebida depois de afetar todas as unidades.
- **Blue-green:** dá a reversão mais rápida, mas mantém duas cópias completas da API em cada ambiente, o que não
  cabe em um cluster de dois nós compartilhado.
- **Canary com Argo Rollouts:** divide o tráfego por percentual exato e automatiza os passos, mas acrescenta um
  controlador para instalar e manter no cluster.
- **Canary por pesos no Kong:** usa o gateway da ADR-002 para definir percentuais, mas a pipeline teria de alterar
  a configuração do Kong a cada deploy.
- **Recreate:** é simples, mas pararia as unidades a cada publicação.
- **Manter o deploy por botão:** dá controle sobre o momento, mas depende de uma pessoa e não atende à necessidade
  de deploy automático em homologação.

## Consequências

### Positivas

- A oficina continua atendendo durante as atualizações.
- Uma versão com defeito atinge só parte das requisições e é removida sem esperar por alguém do time.
- A decisão de promover usa dados reais de erro e latência, e não só a resposta do `/health`.
- Homologação recebe cada merge automaticamente, e produção recebe a mesma imagem já testada.
- Aproveitamos o rolling update, as verificações de saúde e a verificação de CI por commit que o projeto já possui.

### Negativas

| Limitação | Como lidaremos |
| --- | --- |
| **Proporção imprecisa:** o percentual depende do número de pods e muda quando o HPA escala | Aceitar a divisão aproximada; Argo Rollouts é a evolução se precisarmos de percentuais exatos |
| **Pouco tráfego em homologação:** sem requisições, não há o que comparar | Gerar tráfego com o k6 durante a janela e reprovar o canary sem volume mínimo |
| **Deploy mais lento:** cada ambiente espera a janela de observação | Manter a janela em 10 minutos e rodar os ambientes em sequência |
| **Duas versões no ar:** a antiga e a nova convivem durante a janela | Manter a API e o banco compatíveis entre versões seguidas |
| **Migrations não são desfeitas:** um erro no banco exige correção | Testar em homologação e corrigir com uma nova migration |
| **Cluster compartilhado:** cada canary ocupa um pod a mais | Definir limites de CPU e memória por ambiente e não rodar os dois canaries ao mesmo tempo |
| **Dependência do New Relic:** sem acesso às métricas, a pipeline não decide | Tratar a falta de dados como reprovação |
| **Sessão do AWS Academy:** com as credenciais vencidas, o deploy falha | Renovar os secrets antes do merge |

Aceitamos essas limitações porque o canary reduz o impacto de uma versão com defeito usando só recursos que o
projeto já tem: Kubernetes, GitHub Actions e New Relic.
