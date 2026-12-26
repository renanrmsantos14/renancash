---
name: verificar-app-novo
description: "Verifica a base do app novo (app/, RenanCash 2): cópia fiel do Cashew original, trava 'original intacto', dependências travadas, analyze e o APK de teste do workflow 'Checks do app'. Use ao mexer em app/** (fora do banco), scripts/conferir-original.sh, scripts/original/** ou .github/workflows/checks-app.yml."
---
# Verificar app novo (base do Cashew original)

## Cobre
- `app/`: cópia de `jameskokoska/Cashew` `budget/` no commit `9cfbe50` (v5.4.3+416). É o Cashew original; o código nosso fica em `app/lib/banco/`, `app/packages/banco_nucleo/` e `app/test/banco/`.
- `scripts/conferir-original.sh` com `scripts/original/`: `manifesto.sha256` (hash de cada arquivo do original), `alterados.txt` (hash aprovado de cada arquivo do original que mudamos, com o motivo), `novos.txt` (onde arquivo novo é aceito) e `fora-da-copia.txt`.
- `.github/workflows/checks-app.yml` ("Checks do app"): trava, `pub get` com o lock travado, analyze, testes e APK release assinado no artefato `renancash2-apk`; o job `publicar` põe o APK numa pré-release (`app-teste` para um PR, trocada a cada push; `app-v<versão>` na `main`). O APK de PR é compilado com `--dart-define=CANAL_TESTE=true` (o atualizador dele enxerga a `app-teste`); o da `main`, sem.

## Regras que precisam valer
- Funções, dados e telas internas do Cashew continuam. A cara e as telas principais são as do Painel (`app/lib/banco/painel/`, ver `verificar-app-novo-banco`). Arquivo do original só muda com o hash novo e o motivo em `alterados.txt`; arquivo novo só nas pastas de `novos.txt`.
- O app novo é `br.renan.renancash2` ("RenanCash 2") e convive com o atual (`budget/`, `br.renan.meucashew`). Nada em `app/` dispara `release-android.yml` nem `deploy.yml`.
- `app/pubspec.lock` é versionado à força (o `.gitignore` do original o ignora): mudou dependência, rode `flutter pub get` e `git add -f app/pubspec.lock`.
- Sem Firebase: `main.dart` não inicializa e não existe `google-services.json`. Login Google e backup no Drive não funcionam.
- Recursos Pro liberados (`premiumPopupEnabled = false`): a loja não tem produtos para o id novo.
- O APK usa a chave do repositório (secrets `ANDROID_KEYSTORE_*`) e um número de build que cresce a cada execução (`1000 + run_number`): instala por cima do anterior sem apagar dados.
- O app novo sai sempre como pré-release. O atualizador do app antigo lê `releases/latest` e pega o primeiro `.apk`; pré-release nunca é a `latest`.

## Roteiro
1. Na raiz: `bash scripts/conferir-original.sh` → `Original intacto: N intactos, M alterados permitidos, K novos.` e saída 0.
2. Caso negativo (desfaça depois): acrescente uma linha a `app/lib/colors.dart` → a trava sai com 1 e mostra `alterado: app/lib/colors.dart (agora <hash>)`. Arquivo novo em `app/lib/pages/` → `novo fora do permitido`.
3. Na VM cloud, com o Flutter 3.24.5 (`export PATH=/home/user/sdk/flutter/bin:$PATH`; baixar de `storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.24.5-stable.tar.xz`): em `app/`, `flutter pub get --enforce-lockfile` sai 0 e `flutter analyze --no-fatal-warnings --no-fatal-infos` não mostra nenhum `error` (cerca de 300 avisos herdados do Cashew são esperados).
4. No PR: "Checks do app" verde (jobs `app` e `publicar`) e o artefato `renancash2-apk` presente. A VM não tem Android SDK: o APK só é provado no CI.
4b. Publicação: `gh api repos/renanrmsantos14/renancash/releases/tags/app-teste` → `prerelease: true` e dois assets (`.apk` e `.apk.sha256`); `gh api repos/renanrmsantos14/renancash/releases/latest` → continua a release `v*` do app atual, com o `.apk` dele.
5. No aparelho (com o Renan): instalar o APK → abre como "RenanCash 2", com as telas do Painel, ao lado do RenanCash atual; criar um segundo orçamento não abre a página Premium.

## Casos de borda
- Arquivo listado em `alterados.txt` alterado de novo sem atualizar o hash → reprova.
- Arquivo do original removido sem a palavra `removido` na lista → reprova.
- Caminho com espaço no manifesto (há ícones assim) confere normalmente.

## Não verificado aqui
- App aberto no celular, widgets da tela inicial e instalação por cima: só no aparelho.
