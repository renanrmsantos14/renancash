#!/bin/bash
# SessionStart: prepara a VM das sessões cloud do Claude Code (Flutter do CI e dependências do app novo).
# Roda aqui, e não no setup script do ambiente, para valer em qualquer ambiente em que o repositório
# seja aberto. Fora da nuvem (CLAUDE_CODE_REMOTE ≠ true) não faz nada.
set -uo pipefail
[ "${CLAUDE_CODE_REMOTE:-}" = "true" ] || exit 0

cd "${CLAUDE_PROJECT_DIR:-$(dirname "$0")/../..}"
LOG="${CLOUD_SETUP_LOG:-/tmp/cloud-setup.log}"  # override só para testes locais
DONE="${CLOUD_SETUP_DONE:-/tmp/cloud-setup.done}"
rm -f "$DONE"
if bash scripts/cloud-setup.sh >> "$LOG" 2>&1; then
  touch "$DONE"
  grep '^\[cloud-setup\]' "$LOG" | tail -1
else
  # Não bloqueia a sessão: o resumo entra no contexto para a sessão relatar e corrigir.
  echo "[cloud-setup] FALHOU (exit $?). Últimas linhas de $LOG:"
  tail -15 "$LOG"
fi
exit 0
