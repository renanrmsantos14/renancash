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
- Banco local e `banco.json` na mesma transação, na leitura e ao salvar a escolha: o arquivo é gravado antes de ela fechar, e a falha de um desfaz o outro.
- `banco.json` ilegível (até com bytes inválidos) volta a "não conectado", sem travar.
- O que está no registro e falta no banco local conta como apagado pelo usuário **só se o Cashew registrou a exclusão** (tabela `DeleteLogs`). Sem esse registro o banco local foi trocado (backup restaurado, app zerado): a entrada sai do registro e a leitura é completa.
- Token só em `banco.json`, nunca em `appStateSettings` nem em log. No Android o arquivo fica em `no_backup/`, fora do backup automático do sistema.
- Ao abrir o app lê sempre; ao voltar para ele, no máximo uma vez a cada cinco minutos, salvo depois de falha. "Sincronizar agora" lê sempre.
- A sincronização nunca recria carteira apagada; só `escolherContas` cria, e só para conta nova ou para conta que a tela já mostrava parada (`contasSemCarteira` antes de salvar).
- As carteiras são conferidas em três momentos, com a mesma função: ao abrir a tela (`conferirCarteiras`, sem servidor), antes de cada leitura e dentro da transação de cada gravação.
- Carteira que troca de chave com as transações dentro (apagar a carteira "0" do Cashew, juntar carteiras): a conta segue as transações. Carteira apagada com transações da conta: a conta para, e parada não segue mais nada (nem o registro dela).
- "Saiu com a carteira" vem de `DeleteLogs` na ordem de gravação (`rowId`), agrupado por carteira apagada: as transações registradas entre a exclusão da carteira anterior e a dela, até um minuto antes. Contam a exclusão da carteira e as de qualquer carteira apagada depois; na principal, todas as exclusões ainda não conferidas.
- Só carteira em real vale (`chavesDasCarteirasEmReal`): noutra moeda a conta para sem mudar de chave e retoma quando a moeda volta. A principal só vira `mb:principal-apagada` quando foi apagada.
- O registro de conta desmarcada segue as transações quando a carteira dele some (senão a conta que a continua duplica).
- `Importada.ondeEntrou`: onde a transação está no app quando a conta passou a lançar noutra carteira; é com ele que "intocada" compara. Fica nulo quando a transação mudou de carteira junto com a conta.
- No núcleo, o índice de conteúdo procura na carteira do registro e na carteira atual de cada conta por onde a transação veio; a conta parada entra na disputa pela sucessora (`paradas`).
- A chave "0" nunca some: apagada, outra carteira assume a chave. A exclusão é vista pela contagem de exclusões da carteira "0" no Cashew (`exclusoesDaPrincipal` em `banco.json`; nulo = ainda não conferido, nunca tratado como exclusão nova).
- Marcar de novo uma conta parada traz só o que saiu com a carteira; o apagado uma a uma antes e o que está noutra carteira ficam como estão.
- Conta desmarcada e marcada de novo: o registro do que já entrou por ela acompanha a carteira nova, com as contas que ela continuava (senão a reconexão do banco duplica).
- A tela manda para `escolherContas` só as contas marcadas. A conta desconectada no banco (sem caixa) o serviço mantém sozinho, até a carteira dela ser apagada ou uma conta marcada escolher continuar essa carteira. Duas contas que só dividem a carteira não viram uma a anterior da outra.
- Conta parada que a tela mostrava desmarcada e não veio marcada continua em `escolhidas` e em `semCarteira` (senão perde o aviso e não retoma quando a carteira volta para real). Marcada de novo, a tela mostra a linha da carteira, como para conta nova.
- Erro que não é `FalhaBanco` vai para a tela só com o tipo: o texto do SQLite traz o comando e os dados da transação.
- "Apagar todos os dados" do Cashew chama `banco.esquecerTudo()` antes de zerar o banco local (gancho em `app/lib/pages/aboutPage.dart`, registrado em `scripts/original/alterados.txt`). O gancho em si não tem teste: prova no celular.
- Saldo inicial: só conta corrente (`BANK`) ativa, um por carteira, só na leitura completa (a parcial devolve cursor nulo e o serviço relê). Valor: soma dos saldos das contas correntes da carteira menos o total dela (`totaisDasCarteiras`: tudo o que está pago, como o "Corrigir saldo total" do Cashew), contando o que entra e o que sai na mesma leitura.
- O saldo só vale com o servidor parado: `RespostaBanco.saldoDe` devolve nulo sem `balance`, sem `updated_at` na conta, sem `sincronizado_em` na resposta ou com a conta gravada depois dele (o servidor grava o saldo antes das transações). Com alguma conta corrente da carteira sem saldo, não lança nem pede a leitura completa.
- Vale o saldo inicial que está na carteira (onde a transação está no app) e o que o usuário apagou dela (pelo registro). Ele é da carteira: não tem vínculo com a conta e fica onde foi lançado quando a conta passa a lançar noutra. Chave `mb:saldo-inicial:<conta>:<data de início>`, com `:2`, `:3` quando a chave já existe.
- Saldo inicial não é reajustado. Data de início recuada: o intocado vai para a data nova, e o que entra na carteira dele com data anterior sai do valor (cada transação de um saldo só). Não depende do saldo do banco nem de a conta ainda lançar na carteira.
- Servidor de mentira dos testes: as contas saem com `updated_at` e a resposta com `sincronizado_em` (`Servidor.sincronizadoEm`, `sincronizada:` no `AppFalso`); sem eles nenhum saldo inicial nasce.
- Nos testes, a conta só manda saldo quando o teste pede (`saldo:` nos ajudantes `conta`): com saldo em toda conta, cada teste ganharia uma transação a mais.
- Regra nova no serviço ou na tela ganha teste que falha sem ela: confira trocando a linha e rodando o teste.
- Sequências aleatórias (grupo `sequências aleatórias de carteiras` do `banco_test.dart`, 400 sementes, dentro do `flutter test test/banco`): cada semente é uma sequência fixa de passos (apagar, juntar e mover carteiras, desmarcar e marcar contas, reconectar o banco, apagar o saldo inicial) e a cada passo confere que nada duplica, nada some, e que o saldo inicial nasce batendo com o banco, não se repete e não volta depois de apagado. Falhou: a saída traz os passos dados; repita só ela com `flutter test test/banco/banco_test.dart --name 'carteiras semente <n>$'`. Não substitui o teste por regra: sozinha acusou 5 de 13 regras desfeitas.

## Atualizador (`app/lib/banco/atualizador.dart`)
- Escolha (`atualizacaoEntre`, pura): maior build acima do instalado entre os APKs `renancash2-<versão>+<build>.apk` das releases; fora rascunho, APK sem `.sha256` ao lado, endereço que não seja das releases deste repositório, tamanho ausente ou acima de 300 MB, e a tag `app-teste` quando o APK instalado é o oficial (`canalDeTeste` vem de `--dart-define=CANAL_TESTE=true`, que o "Checks do app" só passa em PR).
- Download (`baixarConferido`): lê o `.sha256` antes; para se passar do tamanho publicado ou ficar 30 s sem receber; só devolve o arquivo com tamanho e SHA-256 iguais; em qualquer falha apaga.
- API recusou (403: 60 consultas por hora por rede, sem login): `atualizacaoNoFeed` lê `releases.atom`, que não tem esse limite nem o tamanho; o tamanho vem do download e o SHA-256 continua obrigatório. Só versões oficiais; sem versão nova, APK de teste ou feed sem nenhuma oficial dá o erro da consulta, não "já está na mais recente".
- Aviso: `sincronizarBanco()` (ao abrir e ao voltar) chama `procurarAtualizacaoAoAbrir`, no máximo uma vez por hora e calado na falha (falha ou app bloqueado: tenta de novo na próxima volta); uma oferta e um download por vez; o diálogo de progresso não fecha com Voltar; "Depois", ou fechar a oferta, guarda `atualizacaoOfertada = <build>|<dia>` nas configurações do Cashew. A linha "Procurar atualização" da tela sempre responde.
- Testes: `flutter test test/banco/atualizador_test.dart` (cliente HTTP de mentira do pacote `http`). O aviso, a barra de progresso e o instalador só se provam no aparelho: instalar um APK de PR, abrir outro PR ou dar push, abrir o app e tocar em "Atualizar".

## Fila de validação (`validar.dart`, `sugestao_divida.dart`, `tela_validar.dart`, `avisos.dart`)
- Fila = chaves em `aValidar` no `banco.json`. Entra o que o plano insere, menos `categoriaAjuste`; sai com `validar`, `emprestar` ou `naoSei`, e `desfazer` devolve como estava e à frente da fila (vale para os quatro tipos; restaura também o par de "os dois não contam" e apaga o empréstimo criado na hora que ficou vazio); `categorizar` não tira. `aValidar` nulo (app atualizado) monta a fila só com "A classificar".
- Arquivo sem `contrapartes` zera o cursor: a leitura completa traz os nomes sem duplicar nada.
- Sugestão de empréstimo (`sugerirDividas`, pura), nesta ordem: quem o usuário já ligou a um empréstimo aberto (a ligação mais recente vale); o nome do empréstimo aparece no nome da contraparte (3 letras ou mais); o empréstimo predominante da carteira (3 ou mais ligações e mais da metade). É só sugestão: nada grava sem o toque. Categoria só do exemplo no mesmo sentido e no mesmo empréstimo, nunca "A classificar" nem "Não sei".
- Tela: uma pendente por vez. Abas de tipo em cima: Gasto (Ganho na receita), Empréstimo, Reembolso (só receita que pode ser reembolso) e Não conta; abre em Empréstimo quando há sugestão. Gasto: 6 atalhos (`Pendente.atalhos`) mais "Não sei" e "Outra"; tocar na categoria grava. Empréstimo: sugerida marcada, pessoa do Pix como "novo", demais abertos e "Outra pessoa"; tocar grava (`emprestar`, que reusa o empréstimo de mesmo nome ou cria). Botão principal só com algo a confirmar ("Confirmar · <nome>"). "Deixar para depois" não grava e dá a volta; arrastar para a direita confirma, para a esquerda deixa para depois. Cada gravação mostra aviso "Toque para desfazer".
- "Não sei" não ensina título (`normalizarTitulos` no núcleo ignora a categoria).
- O que o usuário validou não pode ser mexido pela leitura seguinte: os testes comparam a transação inteira antes e depois.
- Testes: `banco_test.dart` (grupo "fila de validação"), `sugestao_divida_test.dart`, `tela_validar_test.dart`; prints `validar-*` no `tela_prints_test.dart`.
- Dois arquivos originais mudam por causa dela (`homePage.dart`, `initializeNotifications.dart`), registrados na trava.

## Reembolso (`reembolso.dart`, `painel/reembolso.dart`)
- "Não conta" = categoria `'0'` do Cashew: fora de entrada, saída e orçamento; o saldo da conta não muda. Se há um Pix de mesmo valor e sentido contrário a até 7 dias (mesma pessoa, quando o banco diz), a tela pergunta se os dois se anulam.
- "Abater de um gasto" = despesa com valor **positivo** (`income: false`, `amount > 0`), com `pairedTransactionFk` = o gasto, na categoria, subcategoria, meta e orçamentos dele. Tela ou soma nova que decide pelo sinal do valor precisa perguntar `ehAbatimento`.
- `acertarAbatimentos()` roda em `_atualizarPendentes` (abrir, ler, validar) e a cada mudança em transação enquanto houver abatimento (`mudouComAbatimento`, ligado em `sincronizarBanco`): o abatimento acompanha o gasto; gasto apagado ou que não conta mais solta o recebido, que volta para "A classificar" e para a fila.
- Só oferece gasto dos 60 dias anteriores, pago, na mesma moeda, em que o valor ainda cabe. Nada é marcado sem toque.
- A pergunta "atualizar as duas transferências?" do Cashew só vale para categoria `'0'` (trava em `addTransactionPage.dart`): sem isso, editar um gasto com abatimento reescrevia o recebido.
- O abatimento conta no mês em que o dinheiro voltou, não no do gasto.
- Não use "Corrigir polaridade" da tela de depuração do Cashew: ela inverte os abatimentos.
- Testes: `reembolso_test.dart` (somas do Cashew, do Painel e do orçamento), `banco_test.dart` ("reembolso sai da fila"), `tela_validar_test.dart`, `painel_test.dart` ("Editar" e "Transações"). Prints: `CENAS` `pix-validar`, `pix-abate`, `pix-gasto`, `pix-lista`, com `TOQUES="Abater de um gasto"`.

## Painel (`app/lib/banco/painel/`, a cara e as telas principais)
- `pele.dart` tem as cores (`Tons`, claro e escuro), a letra e o tempo das animações; as cores do Cashew saem dele. Sombra fica desligada pela preferência `disableShadows`.
- Início: cartão do orçamento geral do mês (`orcamentoGeral`: mensal, de gasto, sem ser de uma categoria só) em dois blocos (gastei; por dia e resta, ou passei, ou sobrou); embaixo as categorias, da maior para a menor. A lista usa os filtros e o período dele (`transacoesDe`, `periodoDoOrcamento`): a soma da lista tem que bater com "Gastei". Categoria aberta mostra as subcategorias (`subcategoriasDe`; sem ela, "Outros"), e cada uma abre as compras; uma só já vem aberta. Datas da nossa pele saem sempre em português (`diaCurto`, `nomeDoMes`); o formato de número vira brasileiro uma vez em celular de outro idioma (`_numeroBrasileiro`).
- Sem orçamento geral: o que saiu e "Novo orçamento". Semana, 3 meses e ano: só o que saiu.
- Transações (`dias.dart`, `o_que_conta.dart`, `trocar_categoria.dart`): a lista do Cashew por dia, sem totais no topo (os quatro blocos saíram em 26/12/2026, a pedido). No topo, abas de texto (`Aba`: Tudo, Validar, Entradas, Fora, Não conta); Validar e Fora mostram quantas têm, e Fora some sem orçamento geral. A aba filtra pelo conjunto `so` do `OQueConta`; o funil saiu do topo (filtros completos na busca). Cada dia é um cartão (`CartaoDoDia`) e o título do dia traz o gasto que conta (`totalDoDia`: No orçamento + Fora; sem gasto, o que entrou com "+"; só "não conta" fica vazio). Cada transação tem um destino (No orçamento, Fora do orçamento, Entrou, Não conta); fora do orçamento leva selo compacto, e o que não conta vira linha fina (cinza, valor riscado, só o motivo). A que espera no Validar (mesma fila da tela Validar) leva ponto azul e o botão da categoria: escolher já valida e avisa. O que o Cashew soma no orçamento geral vai para "No orçamento" antes de qualquer regra (o orçamento pode incluir renda e empréstimo) e tem que bater com "Gastei" do Início; o resto segue `contaNoMes` (`mes.dart`). Transação tirada à mão do orçamento volta do Cashew com `paid: false` na leitura do orçamento, não some dela. Os orçamentos continuam com a linha do Cashew (a nossa só vale dentro de `OQueConta`), mas o título do dia (`TituloDia`) é o mesmo em todas as listas.
- Busca (`resumo_busca.dart`, dentro da tela do Cashew): pílulas de período em um toque (Este ano, o mês, Tudo) e o cartão Total, Transações e Média. Total e média somam só o que conta no mês (`ResumoMes`); Transações conta todas as encontradas. Sem resultado, o cartão some.
- Testes: `painel_test.dart` (grupo "Transações: o que conta", com a busca). Prints: `SO="2-transacoes"`, `"2-transacoes-validar"` e `"busca"`, um tema por comando.
- Todo valor leva o símbolo na frente (`dinheiro`, `semCentavos`): pedido do Renan.
- Barra (`barra.dart`): quatro abas em vidro e, com pendentes, o botão de Validar com o número. O + de lançar só existe em tela larga; na estreita fica no topo de Transações. Com a barra lateral e uma coluna só (700 a ~1000 px), o Validar fica no topo do Início.
- Tela larga (barra lateral) continua com a disposição do Cashew.
- Testes: `painel_test.dart`. Nunca grave no banco com a tela aberta (`runAsync(gravar)` depois de `abrirTela` trava o teste), nem leia de novo uma consulta que a tela já ouve.
- Prints: `PRINTS_PELE=<pasta> SO="1-inicial escuro" flutter test --plain-name "1-inicial escuro" test/banco/pele_prints_test.dart`; variáveis `TELA`, `FONTE`, `VAZIO`, `QUADROS`, `JANELA`, `MES`, `LIMITE`, `ABERTA`.

## Importar do backup (`importar_backup.dart`)
- Abre uma cópia do arquivo como outro `FinanceDatabase`; cria só o que falta (categoria por chave ou por nome no mesmo lugar, título por categoria + texto, orçamento por nome); tudo numa transação.
- Teste: `flutter test test/banco/importar_backup_test.dart` (monta um backup de mentira em arquivo). O seletor de arquivo só se prova no aparelho.
- Backup real nunca entra no repositório nem em teste versionado.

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
- Atualizador no aparelho: aviso ao abrir, download, pedido do Android para liberar a instalação e o instalador.
- Fila no aparelho: faixa na tela inicial, notificação ao chegar, lembrete das 20h e o toque que abre "Validar".
- Servidor real, celular real e APK. Que `no_backup/` fica mesmo fora do backup do Google só se prova trocando de aparelho.
