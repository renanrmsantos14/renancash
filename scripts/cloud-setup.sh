#!/usr/bin/env bash
# Prepara a VM das sessões cloud do Claude Code (chamado pelo hook .claude/hooks/session-start.sh):
# o Flutter do CI em ~/.cloud-setup/flutter, com o PATH no $CLAUDE_ENV_FILE (o shell da sessão não
# lê ~/.bashrc), e as dependências do app novo (app/) e do núcleo do banco. Idempotente; sem
# segredos. Não compila APK (a VM não tem Android SDK): isso é do CI.
set -euo pipefail
log() { printf '\n[cloud-setup] %s\n' "$*"; }

cd "$(dirname "$0")/.."

VERSAO="$(sed -n "s/^ *flutter-version: *'\(.*\)'.*/\1/p" .github/workflows/checks-app.yml | head -1)"
[ -n "$VERSAO" ] || { echo "[cloud-setup] ERRO: versão do Flutter não encontrada em checks-app.yml." >&2; exit 1; }
BASE="$HOME/.cloud-setup"
FLUTTER="$BASE/flutter"

mkdir -p "$BASE"
# Uma execução por vez (hook de startup/resume/clear, ou um setup órfão depois do timeout do hook).
if command -v flock >/dev/null; then exec 9>"$BASE/.lock"; flock 9; fi
# Temporário no mesmo disco do destino (mv atômico), apagado ao sair.
rm -rf "$BASE"/tmp.*
TMP="$(mktemp -d "$BASE/tmp.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

if [ "$(cat "$FLUTTER/version" 2>/dev/null)" != "$VERSAO" ]; then
  log "Baixando o Flutter $VERSAO (storage.googleapis.com, ~700 MB)"
  curl -fsSL --retry 3 --retry-connrefused -o "$TMP/flutter.tar.xz" \
    "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${VERSAO}-stable.tar.xz"
  tar -xJf "$TMP/flutter.tar.xz" -C "$TMP"
  rm -rf "$FLUTTER"
  mv "$TMP/flutter" "$FLUTTER"
fi
export PATH="$FLUTTER/bin:$PATH"
# O SDK é um repositório git com outro dono: sem isto o git o recusa e o Flutter não informa a versão.
git config --global --get-all safe.directory | grep -qxF "$FLUTTER" || git config --global --add safe.directory "$FLUTTER"
flutter --disable-analytics >/dev/null 2>&1 || true
dart --disable-analytics >/dev/null 2>&1 || true

# Os testes do banco usam o SQLite do sistema (app/test/banco).
if ! ldconfig -p | grep -q 'libsqlite3\.so '; then
  log "Instalando libsqlite3-dev"
  SUDO=""; [ "$(id -u)" = 0 ] || SUDO="sudo"
  $SUDO apt-get update -qq
  $SUDO apt-get install -y -qq libsqlite3-dev
fi

log "Dependências de app/ e do núcleo do banco"
(cd app && flutter pub get --enforce-lockfile >/dev/null)
(cd app/packages/banco_nucleo && dart pub get >/dev/null)

if [ -n "${CLAUDE_ENV_FILE:-}" ] && ! grep -qsF "$FLUTTER/bin" "$CLAUDE_ENV_FILE"; then
  echo "export PATH=\"$FLUTTER/bin:\$PATH\"" >> "$CLAUDE_ENV_FILE"
fi

log "Pronto. $(flutter --version 2>/dev/null | head -1)"
