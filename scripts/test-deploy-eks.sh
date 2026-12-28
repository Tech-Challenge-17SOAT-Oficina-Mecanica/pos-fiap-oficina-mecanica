#!/usr/bin/env bash
# Testes do deploy sem AWS nem cluster: comandos simulados registram cada chamada.
set -euo pipefail

test_dir=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$test_dir"' EXIT
mkdir "$test_dir/bin"
export LOG="$test_dir/commands.log" REVISAO="$test_dir/revisao" ENTRADA="$test_dir/entrada"
export SOURCE_SHA=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
export REMOTE_SHA="$SOURCE_SHA" CLUSTER_NAME=oficina-academy
export AWS_REGION=us-east-1 ECR_REPOSITORY=oficina-mecanica GITHUB_RUN_ID=123
export DB_PASSWORD=fake-password-123456 JWT_SECRET=fake-jwt-key-only-for-tests-1234567890
export ADMIN_EMAIL=admin@example.com ADMIN_SENHA=senha-de-teste-123
export JOB_FALHA='' ROLLOUT_FALHA=0 CURL_FALHA=0

printf '#!/usr/bin/env bash\nprintf "%%s\\t%%s\\n" "$REMOTE_SHA" "$3"\n' > "$test_dir/bin/git"
cat > "$test_dir/bin/aws" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == rds ]]; then echo db.example.us-east-1.rds.amazonaws.com
else echo example.dkr.ecr.us-east-1.amazonaws.com/oficina-mecanica; fi
EOF
cat > "$test_dir/bin/kubectl" <<'EOF'
#!/usr/bin/env bash
echo "kubectl $*" >> "$LOG"
case "$*" in
  'get deployment '*) cat "$REVISAO" ;;
  'create secret '*) cat >> "$ENTRADA" ;;
  *'-f -'*) cat > /dev/null ;;
  "wait "*) [[ -z "$JOB_FALHA" || "$*" != *"$JOB_FALHA"* ]] || exit 1 ;;
  'apply -k k8s/aws/homologacao'|'apply -k k8s/aws/producao') [[ ! -s "$REVISAO" ]] || echo 8 > "$REVISAO" ;;
  'rollout undo '*) touch "$REVISAO.desfeita" ;;
  'rollout status '*) [[ "$ROLLOUT_FALHA" == 0 || -e "$REVISAO.desfeita" ]] || exit 1 ;;
esac
EOF
printf '#!/usr/bin/env bash\necho "kustomize $*" >> "$LOG"\n' > "$test_dir/bin/kustomize"
printf '#!/usr/bin/env bash\nexit "$CURL_FALHA"\n' > "$test_dir/bin/curl"
chmod +x "$test_dir/bin/"*
export PATH="$test_dir/bin:$PATH"

novo() { : > "$LOG"; : > "$ENTRADA"; echo 7 > "$REVISAO"; rm -f "$REVISAO.desfeita"; }
publicar() { AMBIENTE=$1 bash scripts/deploy-eks.sh > "$test_dir/saida" 2>&1; }
falha() { if "$@"; then echo "ERRO: deveria falhar: $*" >&2; cat "$test_dir/saida" >&2; exit 1; fi; }
tem() { grep -Fq -- "$1" "$LOG" || { echo "ERRO: faltou: $1" >&2; cat "$test_dir/saida" >&2; exit 1; }; }
sem() { if grep -Fq -- "$1" "$LOG"; then echo "ERRO: chamada inesperada: $1" >&2; exit 1; fi; }
linha() { grep -nF -- "$1" "$LOG" | head -1 | cut -d: -f1; }

novo; publicar homologacao
tem 'kubectl apply -k k8s/aws/homologacao'; tem '-n oficina-homologacao'; tem 'dados.sql=db/seeds/V900__dados_iniciais.sql'
sem oficina-producao; sem 'rollout undo'; sem 'secret generic oficina-usuario-inicial'
novo; publicar producao
tem 'kubectl apply -k k8s/aws/producao'; tem 'dados.sql=k8s/aws/banco/producao.sql'; tem 'delete secret oficina-usuario-inicial'
sem oficina-homologacao; sem 'db/seeds'
echo 'PASS: cada ambiente usa o proprio namespace, banco e dados iniciais.'

(( $(linha job/oficina-banco-criar-banco) < $(linha job/oficina-migrations) ))
(( $(linha job/oficina-migrations) < $(linha job/oficina-banco-dados-iniciais) ))
(( $(linha job/oficina-banco-dados-iniciais) < $(linha 'apply -k k8s/aws/producao') ))
echo 'PASS: ordem banco, migrations, dados iniciais e API.'

for segredo in "$DB_PASSWORD" "$JWT_SECRET" "$ADMIN_SENHA"; do
  sem "$segredo"
  grep -Fq "$segredo" "$ENTRADA"
  if grep -Fq "$segredo" "$test_dir/saida"; then echo 'ERRO: segredo no log.' >&2; exit 1; fi
done
echo 'PASS: segredos nao aparecem em argumentos nem no log.'

for JOB_FALHA in oficina-banco-criar-banco oficina-migrations oficina-banco-dados-iniciais; do
  novo; falha publicar producao
  sem 'apply -k k8s/aws/producao'; sem 'rollout undo'
done
tem 'delete secret oficina-usuario-inicial'
JOB_FALHA=''
echo 'PASS: falha no banco impede a atualizacao da API.'

novo; ROLLOUT_FALHA=1 falha publicar producao
tem 'rollout undo deployment/oficina-api -n oficina-producao --to-revision=7'
novo; CURL_FALHA=22 falha publicar homologacao
tem 'rollout undo deployment/oficina-api -n oficina-homologacao --to-revision=7'
echo 'PASS: versao que nao fica saudavel volta para a anterior e o deploy falha.'

novo; : > "$REVISAO"; ROLLOUT_FALHA=1 falha publicar producao
sem 'rollout undo'
echo 'PASS: primeiro deploy com falha nao tenta desfazer.'

novo; REMOTE_SHA=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb publicar producao
[[ ! -s "$LOG" ]]
novo; falha publicar outro
novo; JWT_SECRET=curta falha publicar homologacao
novo; ADMIN_SENHA=curta falha publicar producao
[[ ! -s "$LOG" ]]
echo 'PASS: commit antigo e ignorado; ambiente ou segredo invalido interrompe.'

export GITHUB_REPOSITORY=org/repo GITHUB_SHA=abc GITHUB_REF_NAME=main CI_TENTATIVAS=1 CI_INTERVALO=0
printf '#!/usr/bin/env bash\necho "$CI_RESULTADO"\n' > "$test_dir/bin/gh"; chmod +x "$test_dir/bin/gh"
CI_RESULTADO=success bash scripts/aguardar-ci.sh build.yml > /dev/null
if CI_RESULTADO=failure bash scripts/aguardar-ci.sh build.yml > /dev/null 2>&1; then exit 1; fi
echo 'PASS: deploy exige a CI do mesmo commit.'
