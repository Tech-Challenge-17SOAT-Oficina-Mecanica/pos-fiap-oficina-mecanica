# ADR-004 – Utilizar rolling update com deploy automático

**Data:** 08/12/2026

**Status:** Aceita

**Decisões relacionadas:** [ADR-001 – AWS](ADR-001-aws-como-provedora-de-nuvem.md) e
[ADR-003 – New Relic](ADR-003-new-relic-para-observabilidade.md)

## Contexto

As unidades da oficina usam o sistema durante todo o atendimento. Publicar uma versão nova não pode impedir a
abertura de uma OS nem a aprovação de um orçamento.

Hoje, a pipeline testa o código automaticamente, mas o deploy é iniciado por uma pessoa, em um único ambiente.
Se a versão publicada falhar, a volta à anterior também é manual.

Precisamos de uma estratégia que:

- publique novas versões sem parar o sistema;
- permita testar em homologação antes da produção;
- impeça alterações sem revisão;
- desfaça automaticamente uma publicação com problema;
- funcione em um cluster de até dois nós, compartilhado pelos dois ambientes.

## Decisão

Utilizaremos **rolling update** para atualizar a API no EKS, com **deploy automático pelo GitHub Actions** e
**rollback automático** em caso de falha.

No rolling update, o Kubernetes cria um pod com a versão nova e só remove um antigo quando o novo está pronto.
Assim, o número de pods disponíveis não diminui durante a troca.

### Branches e ambientes

| Branch | Ambiente | Quando publica |
| --- | --- | --- |
| `homolog` | Homologação | Após o merge de uma pull request |
| `main` | Produção | Após o merge de uma pull request de `homolog` |

As duas branches serão protegidas, sem commits diretos. A aprovação da pull request é a autorização para
publicar, e não haverá outra etapa manual.

### Fluxo de deploy da API

```mermaid
flowchart TD
    PR[Pull request] --> CI[Build, testes e validações]
    CI --> AP[Aprovação e merge]
    AP --> IMG[Publicação das imagens no ECR]
    IMG --> MIG[Migrations do banco]
    MIG -->|falha| STOP[Deploy interrompido: a versão atual continua no ar]
    MIG -->|sucesso| RU[Rolling update no EKS]
    RU --> HC{Versão nova saudável?}
    HC -->|sim| OK[Deploy concluído]
    HC -->|não| RB[Rollback automático]
```

1. A pipeline executa build, testes, com cobertura mínima de 80%, e validações.
2. Após o merge, publica a imagem com o identificador do commit, o que permite saber qual código está no ar.
3. O Flyway aplica as migrations. Se elas falharem, a API não é alterada.
4. O Kubernetes faz o rolling update.
5. A pipeline confere `/health` e `/ready`. Se a versão nova não ficar saudável, restaura a anterior e marca o
   deploy como falho.

### Banco de dados

O rollback restaura a API, **mas não desfaz as migrations**. Durante a troca, as versões antiga e nova também
usam o mesmo banco. Por isso, toda migration deve funcionar com as duas.

Para remover uma coluna, por exemplo, primeiro publicamos uma versão que não a usa e só a excluímos em um deploy
posterior.

## Alternativas consideradas

| Critério | Rolling update | Blue-green | Canary | Recreate |
| --- | --- | --- | --- | --- |
| **Como funciona** | Troca os pods aos poucos | Sobe a versão nova completa e muda o tráfego | Libera a versão nova para parte dos usuários | Remove a versão antiga e sobe a nova |
| **Indisponibilidade** | Não | Não | Não | Sim |
| **Consumo do cluster** | Um pod a mais | O dobro de pods | Alguns pods a mais | Nenhum a mais |
| **Rollback** | Gradual | Imediato | Rápido, com poucos afetados | Lento, com nova parada |
| **Complexidade** | Baixa | Média | Alta | Baixa |

- **Blue-green:** oferece o rollback mais rápido, mas duplicaria os pods em um cluster pequeno.
- **Canary:** reduz o impacto de uma falha, mas exige dividir o tráfego e comparar métricas a cada versão.
- **Recreate:** é simples, mas pararia as unidades a cada publicação.
- **Manter o deploy por botão:** daria mais controle sobre o momento, mas depende de uma pessoa e não atende à
  necessidade de deploy automático.

## Consequências

### Positivas

- A oficina continua atendendo durante as atualizações.
- Os problemas podem ser encontrados em homologação, antes de chegar às unidades.
- Toda mudança passa por testes e revisão.
- Uma versão que não inicia corretamente é desfeita sem esperar por alguém do time.
- Aproveitamos o rolling update e as verificações de saúde que o projeto já possui.

### Negativas

| Limitação | Como lidaremos |
| --- | --- |
| **Duas versões no ar:** a antiga e a nova convivem por alguns instantes | Manter a API e o banco compatíveis entre versões seguidas |
| **Migrations não são desfeitas:** um erro no banco exige correção | Testar em homologação e corrigir com uma nova migration |
| **Nem toda falha é detectada:** `/health` e `/ready` não encontram erros de regra de negócio | Testar os fluxos em homologação e acompanhar os alertas no New Relic |
| **Cluster compartilhado:** um deploy precisa de espaço para um pod a mais | Definir limites de CPU e memória por ambiente |
| **Sessão do AWS Academy:** com as credenciais vencidas, o deploy falha | Renovar os secrets antes do merge |

Aceitamos essas limitações porque o rolling update mantém a oficina em funcionamento com o menor consumo de
recursos e a menor complexidade para o time.
