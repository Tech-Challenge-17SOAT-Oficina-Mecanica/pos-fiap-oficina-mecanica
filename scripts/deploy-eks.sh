#!/usr/bin/env bash
# Publica um commit em homologacao ou producao: configuracao, banco, migrations e API.
# Se a versao nova nao ficar saudavel, volta para a anterior. As migrations nao sao desfeitas.
set -euo pipefail

: "${AMBIENTE:?Informe homologacao ou producao}"
: "${SOURCE_SHA:?Published commit is required}"
: "${AWS_REGION:?AWS region is required}"
: "${ECR_REPOSITORY:?ECR repository is required}"
: "${GITHUB_RUN_ID:?Workflow run ID is required}"
: "${CLUSTER_NAME:?EKS cluster is required}"

case "$AMBIENTE" in
  homologacao) branch=homolog; dados=db/seeds/V900__dados_iniciais.sql ;;
  producao)
    branch=main; dados=k8s/aws/banco/producao.sql
    if [[ -z "${ADMIN_EMAIL:-}" || ${#ADMIN_SENHA} -lt 12 ]]; then
      echo 'Configure os Secrets ADMIN_EMAIL e ADMIN_SENHA, com 12 ou mais caracteres.' >&2
      exit 1
    fi ;;
  *) echo "Ambiente desconhecido: $AMBIENTE" >&2; exit 1 ;;
esac
if [[ ! "${DB_PASSWORD:-}" =~ ^[A-Za-z0-9_-]{16,}$ || ${#JWT_SECRET} -lt 32 ]]; then
  echo 'Configure AWS_DB_PASSWORD (16+ letras, numeros, _ ou -) e o Secret JWT do ambiente (32+ caracteres).' >&2
  exit 1
fi
namespace="oficina-$AMBIENTE"

current_revision=$(git ls-remote origin "refs/heads/$branch" | cut -f1)
if [[ "$SOURCE_SHA" != "$current_revision" ]]; then
  echo "$branch advanced; skipping deployment of $SOURCE_SHA."
  exit 0
fi

registry=$(aws ecr describe-repositories --repository-names "$ECR_REPOSITORY" \
  --region "$AWS_REGION" --query 'repositories[0].repositoryUri' --output text)
db_host=$(aws rds describe-db-instances --db-instance-identifier "$CLUSTER_NAME-postgres" \
  --region "$AWS_REGION" --query 'DBInstances[0].Endpoint.Address' --output text)
[[ "$db_host" == *.rds.amazonaws.com ]] || { echo 'RDS nao encontrado. Execute antes infra-oficina-db.' >&2; exit 1; }

kubectl get namespace "$namespace" -o name
kubectl auth can-i create jobs.batch -n "$namespace" --quiet
kubectl auth can-i create deployments.apps -n "$namespace" --quiet

# Usado para voltar somente ao que estava no ar antes deste deploy.
revisao() {
  kubectl get deployment oficina-api -n "$namespace" --ignore-not-found \
    -o jsonpath='{.metadata.annotations.deployment\.kubernetes\.io/revision}'
}
revisao_anterior=$(revisao)

# Os valores chegam pela entrada padrao para nao aparecerem na lista de processos.
aplicar_secret() {
  kubectl create secret generic "$1" -n "$namespace" --from-env-file=/dev/stdin --dry-run=client -o yaml |
    kubectl apply -f - > /dev/null
}
printf 'DB_USER=oficina\nDB_PASSWORD=%s\nJWT_SECRET=%s\n' "$DB_PASSWORD" "$JWT_SECRET" | aplicar_secret oficina-api-secret
configuracao=$(jq -cn --arg namespace "$namespace" --arg host "$db_host" --arg banco "oficina_$AMBIENTE" '{
  metadata: {namespace: $namespace},
  data: {DB_HOST: $host, DB_NAME: $banco, DB_SSLMODE: "verify-full",
    DB_SSLROOTCERT: "/etc/ssl/certs/aws-rds-global-bundle.pem"}}')
kubectl kustomize k8s/base/config | kubectl patch --local -f - --type=merge -p "$configuracao" -o yaml | kubectl apply -f -

esperar_job() {
  if ! kubectl wait --for=condition=complete "job/$1" -n "$namespace" --timeout="$2"; then
    kubectl logs "job/$1" -n "$namespace" --all-containers=true --tail=100 || true
    kubectl describe job "$1" -n "$namespace" || true
    return 1
  fi
  kubectl logs "job/$1" -n "$namespace" --all-containers=true
}
executar_banco() {
  kubectl delete job "oficina-banco-$1" -n "$namespace" --ignore-not-found --wait=true
  sed "s/ETAPA/$1/g" k8s/aws/banco/job.yaml | kubectl apply -n "$namespace" -f -
  esperar_job "oficina-banco-$1" 330s
}
kubectl create configmap oficina-banco-scripts -n "$namespace" --dry-run=client -o yaml \
  --from-file=k8s/aws/banco/conexao.sh --from-file=k8s/aws/banco/criar-banco.sh \
  --from-file=k8s/aws/banco/dados-iniciais.sh --from-file="dados.sql=$dados" | kubectl apply -f -

(cd k8s/aws/comum && kustomize edit set image "oficina-api=$registry:$SOURCE_SHA")
suffix="-${SOURCE_SHA:0:12}-${GITHUB_RUN_ID}"
job_name="oficina-migrations$suffix"
(
  cd k8s/aws/migrations
  kustomize edit set namespace "$namespace"
  kustomize edit set image "oficina-migrations=$registry:$SOURCE_SHA-migrations"
  kustomize edit set namesuffix -- "$suffix"
)

# Tudo que acessa o RDS roda dentro do EKS e termina antes de a API ser atualizada.
executar_banco criar-banco
kubectl delete job "$job_name" -n "$namespace" --ignore-not-found --wait=true
kubectl apply -k k8s/aws/migrations
esperar_job "$job_name" 630s
if [[ "$AMBIENTE" == producao ]]; then
  printf 'ADMIN_EMAIL=%s\nADMIN_SENHA=%s\n' "$ADMIN_EMAIL" "$ADMIN_SENHA" | aplicar_secret oficina-usuario-inicial
fi
resultado=0
executar_banco dados-iniciais || resultado=1
kubectl delete secret oficina-usuario-inicial -n "$namespace" --ignore-not-found
[[ "$resultado" == 0 ]] || exit 1

forward_pid=''
trap '[[ -z "$forward_pid" ]] || kill "$forward_pid" 2>/dev/null || true' EXIT
verificar_api() {
  kubectl rollout status deployment/oficina-api -n "$namespace" --timeout=330s || return 1
  kubectl port-forward service/oficina-api -n "$namespace" 18080:80 > /tmp/oficina-port-forward.log 2>&1 &
  forward_pid=$!
  local rota
  for rota in health ready; do
    curl --fail --silent --show-error --retry 10 --retry-all-errors --retry-delay 2 "http://localhost:18080/$rota" || return 1
  done
}

if kubectl apply -k "k8s/aws/$AMBIENTE" && verificar_api; then
  echo "Deploy de $SOURCE_SHA concluido em $AMBIENTE."
  exit 0
fi

echo "::error::A versao $SOURCE_SHA nao ficou saudavel em $AMBIENTE." >&2
kubectl get pods -n "$namespace" -l app=oficina-api || true
kubectl logs deployment/oficina-api -n "$namespace" --tail=50 || true
revisao_atual=$(revisao)
if [[ -z "$revisao_anterior" ]]; then
  echo 'Primeiro deploy do ambiente: nao ha versao anterior para restaurar.' >&2
elif [[ "$revisao_atual" == "$revisao_anterior" ]]; then
  echo 'O Deployment nao mudou: nada para desfazer.' >&2
else
  kubectl rollout undo deployment/oficina-api -n "$namespace" --to-revision="$revisao_anterior"
  kubectl rollout status deployment/oficina-api -n "$namespace" --timeout=330s
  echo 'Rollback concluido: a versao anterior voltou. As migrations nao foram desfeitas.' >&2
fi
exit 1
