#!/usr/bin/env bash
# Executa em um PostgreSQL descartavel os scripts que o deploy usa para criar o banco e incluir os
# dados iniciais. Eles ficam em infra-oficina-k8s: K8S_DIR aponta para o checkout desse repositorio.
set -euo pipefail
K8S_DIR=$(cd "${K8S_DIR:-../infra-oficina-k8s}" && pwd)
container="oficina-dados-iniciais-$$"
trap 'docker rm -f "$container" > /dev/null 2>&1 || true' EXIT
senha=senha-de-teste-123
docker run -d --name "$container" -e POSTGRES_USER=oficina -e POSTGRES_PASSWORD=teste \
  -e DB_HOST=127.0.0.1 -e DB_PORT=5432 -e DB_USER=oficina -e DB_PASSWORD=teste -e DB_SSLMODE=disable \
  -v "$K8S_DIR/k8s/aws/banco:/banco:ro" -v "$PWD/db:/db:ro" postgres:16-alpine > /dev/null
for ((i = 0; i < 30; i++)); do
  if docker exec "$container" pg_isready -q -h 127.0.0.1 -U oficina; then break; fi
  sleep 1
done
executar() { # banco comando
  docker exec -e DB_NAME="$1" -e ADMIN_EMAIL=' Admin@Example.com ' -e ADMIN_SENHA="$senha" "$container" sh -ec "$2"
}
consultar() { docker exec "$container" psql -X -At -U oficina -d "$1" -c "$2"; }

for ambiente in homologacao producao; do
  banco="oficina_$ambiente"
  dados=/banco/producao.sql
  if [[ "$ambiente" == homologacao ]]; then dados=/db/seeds/V900__dados_iniciais.sql; fi
  executar "$banco" 'sh /banco/criar-banco.sh && sh /banco/criar-banco.sh'
  executar "$banco" 'for f in /db/migrations/*.sql; do psql -X -q -v ON_ERROR_STOP=1 -U oficina -d "$DB_NAME" -f "$f"; done' > /dev/null
  executar "$banco" "mkdir -p /tmp/$ambiente && cp /banco/*.sh /tmp/$ambiente/ && cp $dados /tmp/$ambiente/dados.sql && sh /tmp/$ambiente/dados-iniciais.sh"
  consultar "$banco" "UPDATE usuario SET ativo = FALSE" > /dev/null
  antes=$(consultar "$banco" 'SELECT count(*) FROM usuario_escopo')
  executar "$banco" "sh /tmp/$ambiente/dados-iniciais.sh" | grep -q 'ignorados'
  [[ $(consultar "$banco" 'SELECT count(*) FROM usuario_escopo') == "$antes" ]]
  [[ $(consultar "$banco" 'SELECT bool_or(ativo) FROM usuario') == f ]]
done
echo 'PASS: bancos separados; um novo deploy nao altera dados existentes.'

[[ $(consultar oficina_producao "SELECT count(*) FROM usuario WHERE email = 'admin@example.com' AND senha_hash = crypt('$senha', senha_hash)") == 1 ]]
[[ $(consultar oficina_producao 'SELECT (SELECT count(*) FROM usuario) || (SELECT count(*) FROM cliente)::text') == 10 ]]
[[ $(consultar oficina_homologacao "SELECT count(*) FROM usuario WHERE email = 'mecanico@oficina.local'") == 1 ]]
echo 'PASS: producao recebe so o administrador; a conta de exemplo fica em homologacao.'

# Os escopos do administrador precisam ser os mesmos aceitos pela API.
oficiais=$(sed -n 's/^\tEscopo[A-Za-z]* *= "\(.*\)"$/\1/p' internal/domain/seguranca/escopos.go | sort)
[[ -n "$oficiais" && $(consultar oficina_producao 'SELECT escopo FROM usuario_escopo' | sort) == "$oficiais" ]]
echo 'PASS: administrador de producao tem todos os escopos oficiais.'
