#!/usr/bin/env bash
# Deixa duas OS com orcamento enviado, aguardando a decisao do cliente, e imprime os ids.
#
# Aprovar ou recusar consome o orcamento, entao rode de novo a cada tentativa da
# demonstracao. Tudo passa pela API, sem alterar o banco direto.
#
#   eval "$(./scripts/preparar-orcamentos-demo.sh)"
set -euo pipefail
BASE=${BASE:-http://localhost:8080}

# Clientes, veiculos, servico e peca do seed.
ANA=20000000-0000-0000-0000-000000000001
COROLLA=30000000-0000-0000-0000-000000000001
HORIZONTE=20000000-0000-0000-0000-000000000002
FIORINO=30000000-0000-0000-0000-000000000002
TROCA_OLEO=40000000-0000-0000-0000-000000000001
FILTRO=50000000-0000-0000-0000-000000000001

campo() { # nome
  grep -oE "\"$1\":\"[^\"]+\"" | head -1 | cut -d'"' -f4
}

TOKEN=$(curl -sS --fail-with-body -X POST "$BASE/autenticacao/login" -H 'Content-Type: application/json' \
  -d '{"email":"mecanico@oficina.local","senha":"mecanico123"}' | campo accessToken)

api() { # metodo caminho [corpo]
  local corpo=${3:-}
  if [ -n "$corpo" ]; then
    curl -sS --fail-with-body -X "$1" "$BASE$2" -H "Authorization: Bearer $TOKEN" \
      -H 'Content-Type: application/json' -d "$corpo"
  else
    curl -sS --fail-with-body -X "$1" "$BASE$2" -H "Authorization: Bearer $TOKEN"
  fi
}

# Leva uma OS nova de RECEBIDA ate AGUARDANDO_APROVACAO. Imprime "<osId> <orcamentoId>".
preparar() { # clienteId veiculoId
  local os orcamento
  os=$(api POST /ordens-servico "{\"clienteId\":\"$1\",\"veiculoId\":\"$2\",\
\"servicos\":[{\"servicoId\":\"$TROCA_OLEO\"}],\
\"pecas\":[{\"pecaId\":\"$FILTRO\",\"quantidade\":1}]}" | campo ordemServicoId)
  api POST "/ordens-servico/$os/problema-relatado" '{"descricao":"Barulho no motor ao acelerar"}' >/dev/null
  # O id que importa vem depois de "orcamento":{, nao o id do proprio problema.
  orcamento=$(api POST "/ordens-servico/$os/problemas" \
    '{"descricao":"Oleo vencido e filtro saturado","observacoes":"Troca recomendada"}' \
    | grep -oE '"orcamento":\{"id":"[^"]+"' | cut -d'"' -f6)
  api POST "/orcamentos/$orcamento/calcular" >/dev/null
  api POST "/orcamentos/$orcamento/enviar" >/dev/null
  echo "$os $orcamento"
}

read -r OS_APROVAR ORC_APROVAR <<<"$(preparar "$ANA" "$COROLLA")"
read -r OS_RECUSAR ORC_RECUSAR <<<"$(preparar "$HORIZONTE" "$FIORINO")"

echo "OS_APROVAR=$OS_APROVAR"
echo "ORC_APROVAR=$ORC_APROVAR"
echo "OS_RECUSAR=$OS_RECUSAR"
echo "ORC_RECUSAR=$ORC_RECUSAR"
