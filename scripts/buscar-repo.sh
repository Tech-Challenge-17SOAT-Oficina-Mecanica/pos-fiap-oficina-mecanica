#!/usr/bin/env bash
# Baixa outro repositorio da oficina em .repos/, pasta ignorada pelo Git.
# Uso: bash scripts/buscar-repo.sh infra-oficina-db
#
# Branch escolhida:
#   1. a de mesmo nome da branch atual, para testar juntas mudancas em mais de um repositorio;
#   2. senao, main quando o destino e a main, e homolog nos outros casos.
set -euo pipefail
repo=${1:?Informe o repositorio}
cd "$(dirname "$0")/.."
destino=".repos/$repo"
url="${REPOS_URL:-https://github.com/Tech-Challenge-17SOAT-Oficina-Mecanica}/$repo"
origem=${GITHUB_HEAD_REF:-${GITHUB_REF_NAME:-$(git branch --show-current)}}
alvo=${GITHUB_BASE_REF:-$origem}

ref=homolog
if [[ "$alvo" == main ]]; then ref=main; fi
if ! branches=$(git ls-remote --heads "$url"); then
  if [[ -z "${GITHUB_ACTIONS:-}" && -d "$destino/.git" ]]; then
    echo "Sem acesso a $repo; usando a copia ja baixada." >&2
    exit 0
  fi
  echo "Nao foi possivel acessar $url." >&2
  exit 1
fi
if [[ -n "$origem" && "$origem" != main && "$origem" != homolog ]] &&
  cut -f2 <<< "$branches" | grep -Fxq "refs/heads/$origem"; then
  ref=$origem
fi

if [[ ! -d "$destino/.git" ]]; then
  mkdir -p "$destino"
  git init -q "$destino"
fi
# Sem forcar: uma alteracao feita na copia interrompe em vez de ser perdida.
git -C "$destino" fetch -q --depth=1 "$url" "refs/heads/$ref"
git -C "$destino" checkout -q --detach FETCH_HEAD
echo "$repo: branch $ref, commit $(git -C "$destino" rev-parse --short HEAD)"
