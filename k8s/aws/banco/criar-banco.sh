# Cria o banco do ambiente se ele ainda nao existir. Nunca altera nem remove um banco.
set -eu
. "$(dirname "$0")/conexao.sh"
psql -X -v ON_ERROR_STOP=1 -v banco="$DB_NAME" -d postgres <<'SQL'
SELECT format('CREATE DATABASE %I', :'banco')
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = :'banco')
\gexec
SQL
echo "Banco $DB_NAME disponivel."
