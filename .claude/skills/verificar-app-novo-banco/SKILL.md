---
name: verificar-app-novo-banco
description: "Verifica o importador de banco do app novo (RenanCash 2): parear, ler o servidor, gravar no banco local do Cashew, registro e cursor. Cobre também a tela Configurações › Banco. Use ao mexer em app/lib/banco/**, app/test/banco/** ou app/packages/banco_nucleo/**."
---
# Verificar o importador do app novo

## Cobre
- `app/packages/banco_nucleo/`: regras puras (o que lançar e o que remover).
- `app/lib/banco/`: `banco.dart` (API da tela e ganchos), `cliente.dart` (HTTP), `cashew.dart` (banco local), `dados.dart` (arquivo `banco.json`).
- `app/lib/banco/tela.dart`: a tela Configurações › Banco, aberta pelo item "Banco" de `settingsPage.dart`.
- Ganchos `sincronizarBanco()` em `main.dart` (ao voltar) e `navigationFramework.dart` (ao abrir).

## Regras que precisam valer
- Banco local primeiro, numa transação só; `banco.json` depois.
- O que está no registro e falta no banco local conta como apagado pelo usuário **só se o Cashew registrou a exclusão** (tabela `DeleteLogs`). Sem esse registro o banco local foi trocado (backup restaurado, app zerado): a entrada sai do registro e a leitura é completa.
- Token só em `banco.json`, nunca em `appStateSettings` nem em log. No Android o arquivo fica em `no_backup/`, fora do backup automático do sistema.
- Ao abrir o app lê sempre; ao voltar para ele, no máximo uma vez a cada cinco minutos, salvo depois de falha. "Sincronizar agora" lê sempre.
- A sincronização nunca recria carteira apagada; só `escolherContas` cria, e grava o arquivo antes de fechar a transação que cria a carteira.
- Carteira que troca de chave com as transações dentro (apagar a carteira "0" do Cashew, juntar carteiras): a conta segue as transações, na leitura e ao salvar a escolha. Carteira apagada com transações da conta (exclusão da transação registrada pelo Cashew até um minuto antes da exclusão da carteira): a conta para.
- Marcar de novo uma conta parada traz só o que saiu com a carteira; o apagado uma a uma antes e o que está noutra carteira ficam como estão.

- A tela manda para `escolherContas` a lista completa. Conta desconectada no banco vai junto (sem caixa), salvo se a carteira dela foi apagada ou se uma conta nova marcada vai continuar essa carteira.

## Roteiro
1. Em `app/`: `flutter pub get`, `flutter test test/banco` → `All tests passed!`. Usa servidor falso em loopback e Drift em memória (precisa de `libsqlite3.so` no sistema).
2. Em `app/packages/banco_nucleo/`: `dart pub get && dart test`.
3. `flutter analyze --no-fatal-warnings --no-fatal-infos` sem `error` e, na raiz, `bash scripts/conferir-original.sh`.

4. Mexeu na tela: `PRINTS_BANCO=<pasta> flutter test test/banco/tela_prints_test.dart` gera PNGs dos estados em tema claro e escuro; abra e confira. Sem a variável o teste é pulado.

## Armadilhas
- Testes da tela (`tela_test.dart`, arnês em `arnes_tela.dart`): sem `pumpAndSettle` (o indicador de sincronização não para) e sem `database.close()` no fim (trava). Canal de plugin sem resposta de mentira também trava.
- Não chame `TestWidgetsFlutterBinding.ensureInitialized()` nesses testes: ele troca o `HttpClient` e toda chamada volta 400.
- `test` está no `app/pubspec.yaml` só para o analyze enxergar os testes do núcleo.

## Não verificado aqui
- Servidor real, celular real e APK. Que `no_backup/` fica mesmo fora do backup do Google só se prova trocando de aparelho.
