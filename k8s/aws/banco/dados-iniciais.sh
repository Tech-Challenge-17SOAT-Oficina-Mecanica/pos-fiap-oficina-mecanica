# Preenche um banco recem-criado, depois das migrations. Com qualquer usuario ja
# cadastrado, nao faz nada: um novo deploy nunca sobrescreve dados.
set -eu
. "$(dirname "$0")/conexao.sh"
usuarios=$(psql -X -At -v ON_ERROR_STOP=1 -d "$DB_NAME" -c 'SELECT count(*) FROM usuario')
if [ "$usuarios" != 0 ]; then
  echo 'O banco ja tem usuarios; dados iniciais ignorados.'
  exit 0
fi
psql -X -q -v ON_ERROR_STOP=1 -d "$DB_NAME" -f "$(dirname "$0")/dados.sql"
echo 'Dados iniciais incluidos.'
