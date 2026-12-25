# RenanCash

Finanças pessoais do Renan. Merge na `main` publica direto (APK, web e servidor): só com o ok do Renan. Repositório público: nenhum segredo nem dado real entra.

## Onde mexer
- `app/`: app novo ("RenanCash 2", `br.renan.renancash2`). É o Cashew original, cópia fiel, com as transações do banco entrando sozinhas. Código nosso só em `app/lib/banco/`, `app/packages/banco_nucleo/` e `app/test/banco/`; `scripts/conferir-original.sh` reprova qualquer outra mudança sem registro em `scripts/original/`.
- `budget/`: app atual (`br.renan.meucashew`), fork alterado do Cashew. Mudança nele na `main` publica APK e web (`release-android.yml`).
- `apps/worker/`: servidor (Cloudflare Worker + D1). Mudança nele na `main` publica (`deploy.yml`).
- Feature em andamento: `docs/features/<slug>/estado.md` e `spec.md`. Verificação por área: `.claude/skills/verificar-index.md`.

## Ambiente cloud
- Ambiente "Padrão" de claude.ai/code, sem variável nem segredo. O hook SessionStart (`.claude/hooks/session-start.sh`) roda `scripts/cloud-setup.sh` só com `CLAUDE_CODE_REMOTE=true`; log em `/tmp/cloud-setup.log`, `/tmp/cloud-setup.done` quando termina bem. Falha não trava a sessão: o resumo `[cloud-setup] FALHOU` entra no contexto.
- O setup instala o Flutter do CI (versão lida de `checks-app.yml`) em `~/.cloud-setup/flutter`, põe no PATH e baixa as dependências de `app/` e do núcleo do banco. `budget/` e `apps/worker/` não são preparados (servidor: `pnpm install` na raiz quando for mexer).
- Roda na VM: `bash scripts/conferir-original.sh`; em `app/`, `flutter analyze --no-fatal-warnings --no-fatal-infos` e `flutter test test/banco`; em `app/packages/banco_nucleo/`, `dart test`.
- Não roda na VM: APK (sem Android SDK; sai do "Checks do app" do PR), o app no aparelho, servidor e banco reais.
- Proibido na nuvem: `wrangler deploy`, `wrangler secret`, `wrangler login`, qualquer escrita na Cloudflare ou no D1, criar tag ou release à mão, mexer na keystore e push na `main`.
