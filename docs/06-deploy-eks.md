# Deploy no EKS em homologação e produção

O deploy segue a [ADR-004](adrs/ADR-004-estrategia-de-deploy.md): dois ambientes no mesmo cluster, publicação
automática após o merge, rolling update e rollback automático.

| Branch | Ambiente | Namespace | Banco | Acesso |
| --- | --- | --- | --- | --- |
| `homolog` | Homologação | `oficina-homologacao` | `oficina_homologacao` | `kubectl port-forward` |
| `main` | Produção | `oficina-producao` | `oficina_producao` | Load balancer público |

## Ordem entre os repositórios

1. [`infra-oficina-k8s`](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/infra-oficina-k8s): cluster, ECR e namespaces.
2. [`infra-oficina-db`](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/infra-oficina-db): RDS PostgreSQL 16, migrations e dados iniciais.
3. Este repositório: API. O deploy também cria os bancos e aplica as migrations.
4. [`app-lambda-oficina-auth`](https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica/app-lambda-oficina-auth): autenticação por CPF.

## O que fica em cada repositório

| Repositório | Conteúdo |
| --- | --- |
| Este | Código da API e o workflow que publica as imagens |
| `infra-oficina-k8s` | Cluster, namespaces, manifestos (`k8s/`), script de deploy e ambiente local com Kind |
| `infra-oficina-db` | Instância do banco, migrations e dados iniciais |

Na hora de publicar, o workflow daqui baixa os dois repositórios de infraestrutura na branch do mesmo ambiente: `homolog`
usa `homolog`, e `main` usa `main`. Uma mudança só em manifestos ou migrations vale a partir do próximo deploy da API;
para aplicá-la logo, use **Run workflow**.

Quando uma mudança depende de mais de um repositório, use o **mesmo nome de branch** em todos: a validação das pull
requests testa as branches juntas. Faça o merge nesta ordem: `infra-oficina-k8s`, `infra-oficina-db` e este repositório.

## Fluxo

O workflow `docker-build-push.yml` roda no push para `homolog` ou `main`, ou por **Run workflow** nessas branches:

1. Espera `build.yml` e `deploy-validation.yml` passarem para o **mesmo commit**.
2. Publica no ECR a imagem da API (`<commit>`) e a do Flyway (`migrations-<commit do infra-oficina-db>`).
3. Cria ou atualiza o Secret e o ConfigMap do ambiente, com o endereço do RDS.
4. Cria o banco do ambiente, se ele ainda não existir.
5. Executa as migrations com Flyway.
6. Inclui os dados iniciais, somente se não houver nenhum usuário cadastrado.
7. Atualiza a API com rolling update e consulta `/health` e `/ready`.

Se as etapas 4 a 6 falharem, a API não é alterada. Se a etapa 7 falhar, o script executa `kubectl rollout undo` para a
versão que estava no ar e marca o deploy como falho.

> O rollback **não desfaz migrations** nem mudanças no Secret e no ConfigMap. Toda migration deve funcionar com a
> versão atual e com a nova.

Mudanças apenas em documentação não disparam o deploy. Se já houver código mais novo na branch, o deploy antigo é
ignorado com um aviso, porque o mais novo tem o próprio deploy. Os ambientes publicam um por vez, sem cancelar um ao
outro.

## Configuração no GitHub

Em **Settings → Secrets and variables → Actions**. O que é usado por mais de um repositório deve ficar na organização.
Um secret do repositório com o mesmo nome tem prioridade: apague os antigos daqui ao criar os da organização.

| Tipo | Nome | Valor |
| --- | --- | --- |
| Variable | `AWS_ACCOUNT_ID` | ID de 12 dígitos da conta |
| Variable | `DEPLOY_ENABLED` | `true` para permitir deploys. Sem ela, o workflow é ignorado |
| Secret | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` | Sessão do AWS Academy |
| Secret | `AWS_DB_PASSWORD` | A mesma senha usada por `infra-oficina-db` |
| Secret | `JWT_SECRET_HOMOLOGACAO`, `JWT_SECRET_PRODUCAO` | Chaves **diferentes**, com 32 ou mais caracteres |
| Secret | `ADMIN_EMAIL`, `ADMIN_SENHA` | Primeiro acesso de produção; senha com 12 ou mais caracteres |

As chaves JWT precisam ser diferentes porque a conta de exemplo de homologação é pública neste repositório: com a mesma
chave, um token gerado lá seria aceito em produção. A pipeline recusa chaves iguais.

## Dados iniciais

- **Homologação** recebe os dados de exemplo, com a conta `mecanico@oficina.local` e os cenários de teste.
- **Produção** recebe somente um administrador, com os Secrets acima, e as categorias do estoque, que não têm cadastro
  pela API. O administrador cria os demais usuários.

## Consultar os ambientes

```bash
aws eks update-kubeconfig --region us-east-1 --name oficina-academy --alias oficina-aws
kubectl --context oficina-aws -n oficina-homologacao port-forward service/oficina-api 8080:80
kubectl --context oficina-aws -n oficina-producao get service oficina-api
kubectl --context oficina-aws -n oficina-producao get pods,jobs
```

O endpoint do cluster aceita somente IPs autorizados. O runner recebe um acesso `/32` temporário, removido ao terminar.
Para usar `kubectl` no seu computador, configure `ADMIN_CIDR` em `infra-oficina-k8s`.

O load balancer de produção usa HTTP. Não envie dados reais antes de o HTTPS ser configurado no Kong (ADR-002).

## Migrations

O Flyway registra versões e checksums em `flyway_schema_history` e executa somente o que está pendente. Não edite um SQL
já aplicado: crie uma versão nova. O Flyway roda dentro do cluster, com TLS verificado, porque o RDS não é público.

## Testes sem AWS

| O que é testado | Onde |
| --- | --- |
| Ordem das etapas, segredos, fila e rollback | `scripts/test-deploy-eks.sh`, no `infra-oficina-k8s` |
| Migrations e dados iniciais | `scripts/test-migrations.sh` e `test-dados-iniciais.sh`, no `infra-oficina-db` |

Eles não comprovam as permissões do Academy nem a rede: isso só é verificado no primeiro deploy.
