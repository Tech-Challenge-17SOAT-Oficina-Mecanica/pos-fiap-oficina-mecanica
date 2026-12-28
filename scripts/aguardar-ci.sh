#!/usr/bin/env bash
# Uso: bash scripts/aguardar-ci.sh build.yml [outro.yml ...]
# Espera os workflows de validacao do mesmo commit e so libera o deploy se todos passarem.
set -euo pipefail
: "${GITHUB_REPOSITORY:?}" "${GITHUB_SHA:?}" "${GITHUB_REF_NAME:?}"
tentativas=${CI_TENTATIVAS:-120}
intervalo=${CI_INTERVALO:-15}
for workflow in "$@"; do
  resultado=''
  for ((i = 0; i < tentativas; i++)); do
    resultado=$(gh api --method GET "repos/$GITHUB_REPOSITORY/actions/workflows/$workflow/runs" \
      -f head_sha="$GITHUB_SHA" -f event=push -f branch="$GITHUB_REF_NAME" \
      --jq '.workflow_runs | sort_by(.run_number) | last | if . == null then "" elif .status == "completed" then .conclusion else "" end')
    [[ -z "$resultado" ]] || break
    sleep "$intervalo"
  done
  if [[ "$resultado" != success ]]; then
    echo "::error::$workflow nao passou para este commit (${resultado:-sem resultado}). Deploy interrompido." >&2
    exit 1
  fi
  echo "$workflow passou."
done
