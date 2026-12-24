#!/usr/bin/env bash
# Trava "original intacto": app/ é o Cashew original (commit 9cfbe50). Reprova
# qualquer mudança fora do que está em scripts/original/:
#   manifesto.sha256  hash de cada arquivo como veio do original
#   alterados.txt     arquivos do original que mudamos, com o hash aprovado de cada um
#   novos.txt         onde arquivo novo é aceito (pasta com "/" no fim, ou arquivo exato)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

dir=scripts/original
declare -A original aprovado
novos=()
violacoes=()
intactos=0 alterados=0 qtd_novos=0

# Linhas úteis de uma lista: sem comentário, sem espaço no fim, sem vazias.
ler_lista() {
  sed -e 's/^#.*//' -e 's/[[:space:]]#.*//' -e 's/[[:space:]]*$//' -e '/^$/d' "$1"
}

# alterados.txt: "<sha256 aprovado, ou a palavra removido>  <caminho>  # motivo"
while read -r hash caminho; do
  aprovado["$caminho"]=$hash
done < <(ler_lista "$dir/alterados.txt")
mapfile -t novos < <(ler_lista "$dir/novos.txt")

# Formato do sha256sum: 64 hex, dois caracteres de separação, caminho.
while IFS= read -r linha || [[ -n $linha ]]; do
  [[ -z $linha ]] && continue
  hash=${linha:0:64}
  caminho=${linha:66}
  original["$caminho"]=1
  atual=""
  if [[ -f $caminho ]]; then
    atual=$(sha256sum <"$caminho")
    atual=${atual:0:64}
  fi
  if [[ $atual == "$hash" ]]; then
    intactos=$((intactos + 1))
  elif [[ ${aprovado["$caminho"]:-} == "${atual:-removido}" ]]; then
    alterados=$((alterados + 1))
  elif [[ -n $atual ]]; then
    violacoes+=("alterado: $caminho (agora $atual)")
  else
    violacoes+=("removido: $caminho")
  fi
done <"$dir/manifesto.sha256"

while IFS= read -r -d '' caminho; do
  [[ -n ${original["$caminho"]:-} ]] && continue
  aceito=0
  for prefixo in "${novos[@]}"; do
    if [[ $caminho == "$prefixo" ]] || [[ $prefixo == */ && $caminho == "$prefixo"* ]]; then
      aceito=1
      break
    fi
  done
  if ((aceito)); then
    qtd_novos=$((qtd_novos + 1))
  else
    violacoes+=("novo fora do permitido: $caminho")
  fi
done < <(git ls-files -z --cached --others --exclude-standard app)

if ((${#violacoes[@]})); then
  echo "Original violado (${#violacoes[@]}):" >&2
  printf '  %s\n' "${violacoes[@]}" >&2
  echo "Desfaça a mudança ou, se for mesmo necessária, registre o hash novo em $dir/alterados.txt (ou o lugar em $dir/novos.txt) com o motivo." >&2
  exit 1
fi

echo "Original intacto: $intactos intactos, $alterados alterados permitidos, $qtd_novos novos."
