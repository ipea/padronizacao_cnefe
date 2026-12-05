#!/usr/bin/env bash
# Roda medir_uf_preliminar.R para as 27 UFs, 4 em paralelo, maiores primeiro.
# uso: bash rodar_todas.sh [N_PARALELO]
# pula UFs que ja tem resultados/controle_<uf>_<sigla>.parquet.
cd "$(dirname "$0")" || exit 1
P="${1:-4}"
# ordem decrescente de tamanho do CNEFE (SP, MG, RJ, BA, RS, PR, PE, CE, SC, GO, PA, MA, ...)
UFS="35 31 33 29 43 41 26 23 42 52 15 21 25 32 51 22 24 27 50 53 28 13 17 11 12 16 14"
for uf in $UFS; do
  if ls resultados/controle_${uf}_*.parquet >/dev/null 2>&1; then continue; fi
  echo "$uf"
done | xargs -P "$P" -I{} sh -c 'Rscript medir_uf_preliminar.R {} > logs/{}.log 2>&1; echo "UF {} exit=$?"'
