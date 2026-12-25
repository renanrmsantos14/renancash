---
name: verificar-ambiente-cloud
description: "Verifica o preparo da VM das sessões cloud do Claude Code no RenanCash: hook SessionStart (.claude/hooks/session-start.sh + .claude/settings.json) que roda scripts/cloud-setup.sh (Flutter do CI e dependências do app novo). Use após mudar esses arquivos, a versão do Flutter em checks-app.yml ou a seção \"Ambiente cloud\" do CLAUDE.md."
---
# Verificar ambiente cloud

## Cobre
- `scripts/cloud-setup.sh`, `.claude/hooks/session-start.sh`, `.claude/settings.json` (SessionStart, matcher `startup|resume|clear|compact`, timeout 1200 s) e a seção "Ambiente cloud" do `CLAUDE.md`.
- O hook só roda com `CLAUDE_CODE_REMOTE=true`, grava em `/tmp/cloud-setup.log`, cria `/tmp/cloud-setup.done` no sucesso e nunca trava a sessão.
- O script lê a versão do Flutter de `.github/workflows/checks-app.yml` (`flutter-version`), instala em `~/.cloud-setup/flutter`, baixa as dependências de `app/` (lock travado) e do núcleo do banco, e escreve o PATH no `$CLAUDE_ENV_FILE`.

## Regras que precisam valer
- A versão do Flutter da VM é a do CI: muda num lugar só (`checks-app.yml`).
- Sem segredo, sem Android SDK, sem `budget/` nem `apps/worker/`.
- Nada do preparo entra no `app/`: a trava "original intacto" não pode acusar arquivo novo.

## Roteiro (HOME limpo, numa cópia; ~2 min e ~700 MB de download na primeira vez)
1. `bash -n scripts/cloud-setup.sh .claude/hooks/session-start.sh && python3 -m json.tool .claude/settings.json >/dev/null` → sem saída.
2. Copie `.github`, `scripts`, `.claude/hooks` e `app` (sem `build/` e `.dart_tool/`) para uma pasta de teste e rode o hook com `env -i`, `HOME` vazio, `CLAUDE_CODE_REMOTE=true`, `CLAUDE_PROJECT_DIR=<cópia>`, `CLAUDE_ENV_FILE=<arquivo>`, `CLOUD_SETUP_LOG` e `CLOUD_SETUP_DONE` na pasta de teste (repasse `HTTPS_PROXY` e `SSL_CERT_FILE` da sessão).
3. Esperado na primeira vez: última linha `[cloud-setup] Pronto. Flutter <versão do CI> …`, o arquivo de `CLOUD_SETUP_DONE` existe e o `CLAUDE_ENV_FILE` tem uma linha de PATH.
4. Rode de novo: termina em segundos, sem baixar, e o `CLAUDE_ENV_FILE` continua com uma linha.
5. Sem `CLAUDE_CODE_REMOTE`: saída 0, nenhuma saída, nada instalado.
6. Com o PATH do `CLAUDE_ENV_FILE`: em `app/`, `flutter test test/banco` → `All tests passed!`; em `app/packages/banco_nucleo/`, `dart test` → `All tests passed!`.
7. Apague a pasta de teste.

## Definitivo (depois do merge na `main`, numa sessão cloud nova)
Só leitura: `/tmp/cloud-setup.done` existe, `/tmp/cloud-setup.log` termina em `[cloud-setup] Pronto.`, `which flutter` aponta para `~/.cloud-setup/flutter/bin` e `bash scripts/conferir-original.sh` sai 0.

## Casos de borda
- Versão do Flutter mudou em `checks-app.yml` → a sessão seguinte baixa a nova e troca a pasta.
- Download caiu no meio → o hook mostra `[cloud-setup] FALHOU` com as últimas linhas do log; a sessão seguinte recomeça (o temporário fica em `~/.cloud-setup/tmp.*` e é apagado).
- `storage.googleapis.com` fora da rede do ambiente → falha no download; a sessão segue sem Flutter e o resumo entra no contexto.

## Evidência
Saída das duas execuções do hook (com o tempo), a linha do `CLAUDE_ENV_FILE` e as duas linhas `All tests passed!`.
