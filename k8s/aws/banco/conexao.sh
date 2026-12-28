# Carregado pelos outros scripts. Prepara a conexao do psql a partir da configuracao da API.
export PGHOST="$DB_HOST" PGPORT="$DB_PORT" PGUSER="$DB_USER" PGPASSWORD="$DB_PASSWORD"
export PGCONNECT_TIMEOUT=10 PGSSLMODE="${DB_SSLMODE:-prefer}"
if [ "$PGSSLMODE" = verify-full ]; then
  export PGSSLROOTCERT=/tmp/rds-ca.pem
  wget -q -T 30 -O "$PGSSLROOTCERT" https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem
fi
