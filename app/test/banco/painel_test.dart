/// Telas do Painel com o banco de verdade em memória: números, mês, dias, edição e menu.
library;

import 'package:budget/banco/painel/barra.dart';
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/dias.dart';
import 'package:budget/banco/painel/editar.dart';
import 'package:budget/banco/painel/inicio.dart';
import 'package:budget/banco/painel/mais.dart';
import 'package:budget/banco/painel/o_que_conta.dart';
import 'package:budget/banco/painel/resumo_busca.dart';
import 'package:budget/banco/painel/trocar_categoria.dart';
import 'package:budget/banco/painel/mes.dart';
import 'package:budget/banco/painel/movimento.dart';
import 'package:budget/banco/painel/orcamentos.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/banco/reembolso.dart';
import 'package:budget/banco/tela_validar.dart';
import 'package:budget/widgets/categoryIcon.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/navigationFramework.dart' show snackbarKey;
import 'package:budget/widgets/selectCategory.dart';
import 'package:budget/banco/validar.dart' show Pendente;
import 'package:budget/database/tables.dart';
import 'package:budget/pages/homePage/homePage.dart';
import 'package:budget/pages/homePage/homePageNetWorth.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/pages/transactionsListPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/transactionEntry/transactionEntry.dart'
    show globalSelectedID;
import 'package:budget/widgets/scrollbarWrap.dart';
import 'package:budget/widgets/accountAndBackup.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/transactionEntries.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'arnes_tela.dart';

final hoje = DateTime.now();
final esteMes = DateTime(hoje.year, hoje.month);
final mesPassado = DateTime(hoje.year, hoje.month - 1);

Transaction t(
  String pk,
  double valor, {
  String cat = 'mercado',
  DateTime? em,
  String conta = '0',
  bool paga = true,
  TransactionSpecialType? tipo,
  String? emprestimo,
  String? nome,
  String? sub,
}) =>
    Transaction(
      transactionPk: pk,
      name: nome ?? 'Exemplo $pk',
      subCategoryFk: sub,
      amount: valor,
      note: 'nota $pk',
      categoryFk: cat,
      walletFk: conta,
      dateCreated: em ?? DateTime(hoje.year, hoje.month, hoje.day, 9, 30),
      income: valor > 0,
      paid: paga,
      skipPaid: false,
      type: tipo,
      objectiveLoanFk: emprestimo,
    );

TransactionCategory subcategoria(String pk, String nome) => TransactionCategory(
      categoryPk: pk,
      name: nome,
      dateCreated: DateTime(2026),
      order: 0,
      income: false,
      mainCategoryPk: 'mercado',
    );

Budget orcamento(
  String pk, {
  double valor = 1000,
  List<String>? categorias,
  List<String>? menos,
  bool renda = false,
  BudgetReoccurence repete = BudgetReoccurence.monthly,
}) =>
    Budget(
      budgetPk: pk,
      name: 'Orçamento $pk',
      amount: valor,
      startDate: DateTime(2026, 1, 1),
      endDate: DateTime(2026, 1, 31),
      categoryFks: categorias,
      categoryFksExclude: menos,
      budgetTransactionFilters: const [
        BudgetTransactionFilters.defaultBudgetTransactionFilters
      ],
      income: renda,
      archived: false,
      addedTransactionsOnly: false,
      periodLength: 1,
      reoccurrence: repete,
      dateCreated: DateTime(2026),
      pinned: true,
      order: 0,
      walletFk: '0',
      isAbsoluteSpendingLimit: false,
    );

final contas = [
  carteira('0', 'Conta'),
  carteira('dolar', 'Dólar', moeda: 'usd').copyWith(order: 1),
];
final carteiras = AllWallets(
    list: contas, indexedByPk: {for (final c in contas) c.walletPk: c});

Future<void> gravar(List<Transaction> lista) async {
  for (final x in lista) {
    await database.createOrUpdateTransaction(x, updateSharedEntry: false);
  }
}

/// O banco responde fora do relógio falso: alterna espera real e quadros.
Future<void> esperar(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> abrirTela(WidgetTester tester, Widget tela,
    {Size tamanho = const Size(412, 1600)}) async {
  await abrir(tester, ServicoFalso(estado()),
      tamanho: tamanho, carteiras: contas, tela: (_) => tela);
  await esperar(tester);
}

/// O número grande do Início, com ou sem centavos. Sem símbolo cadastrado no
/// teste, o Cashew põe a sigla da moeda no fim.
Finder destaque(String valor) => find.byWidgetPredicate((w) =>
    w is NumeroRolante &&
    RegExp('(^|[^\\d.,])${RegExp.escape(valor)}(\\.\\d+)?( BRL)?\$')
        .hasMatch(w.texto));

/// Desmonta antes do fim para o banco soltar as consultas abertas.
Future<void> fechar(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 6));
}

void main() {
  setUpAll(() async {
    await prepararApp();
    await initializeDateFormatting('en');
    appStateSettings['cachedCurrencyExchange'] = {'brl': 5.0, 'usd': 1.0};
    vestirPreferencias(appStateSettings, idioma: 'en_US');
  });
  setUp(() async {
    database = FinanceDatabase(NativeDatabase.memory());
    for (final c in contas) {
      await database.createOrUpdateWallet(c);
    }
    for (final (i, c) in [
      categoria('0', 'Correção'),
      categoria('mercado', 'Mercado'),
      categoria('almoco', 'Almoço'),
      categoria('viagem', 'Viagem'),
      categoria('salario', 'Salário').copyWith(income: true),
    ].indexed) {
      await database.createOrUpdateCategory(c.copyWith(order: i));
    }
    mesDoPainel.value = esteMes;
    janelaDoInicio.value = Janela.mes;
    BarraPainel.servicoDeTeste = ServicoFalso(estado());
  });

  group('números', () {
    test('entrou e saiu são os mesmos do resumo do Cashew', () async {
      await gravar([
        t('a', -100),
        t('b', -20, conta: 'dolar'),
        t('c', 5000, cat: 'salario'),
        t('d', -7, paga: false, tipo: TransactionSpecialType.upcoming),
        t('e', -300, cat: '0'),
        t('f', -40, tipo: TransactionSpecialType.credit),
        t('g', -50, em: DateTime(hoje.year, hoje.month - 1, 15)),
        t('h', -3, em: DateTime(hoje.year, hoje.month + 1, 0, 23, 50)),
      ]);
      final resumo =
          ResumoMes(await transacoesDe(periodoDoMes(esteMes)).first, carteiras);
      Future<double> doCashew(bool renda) async =>
          (await database
                  .watchTotalWithCountOfWallet(
                    isIncome: renda,
                    allWallets: carteiras,
                    onlyIncomeAndExpense: true,
                    forcedDateTimeRange: periodoDoMes(esteMes),
                  )
                  .first)
              ?.total ??
          0;

      expect(resumo.saiu, closeTo(203, 0.001));
      expect(resumo.entrou, 5000);
      expect(resumo.saiu, closeTo((await doCashew(false)).abs(), 0.001));
      expect(resumo.entrou, closeTo(await doCashew(true), 0.001));
      expect(resumo.ondeFoi.single.$1.name, 'Mercado');
    });

    test('dias contam o primeiro e o último, a qualquer hora', () {
      final fim = DateTime(2026, 12, 31);
      expect(diasEntre(DateTime(2026, 12, 25, 23, 50), fim), 7);
      expect(diasEntre(DateTime(2026, 12, 31, 8), fim), 1);
      expect(diasEntre(DateTime(2026, 12), fim), 31);
    });

    test('meses seguidos do orçamento nunca repetem nem pulam período', () {
      // Todo dia de início vale: hoje pode cair antes ou depois dele.
      for (var dia = 1; dia <= 28; dia++) {
        final o =
            orcamento('dia$dia').copyWith(startDate: DateTime(2026, 1, dia));
        final agora = periodoDoOrcamento(o, 0);
        expect(diasEntre(agora.start, hoje), greaterThan(0));
        expect(diasEntre(hoje, agora.end), greaterThan(0));
        for (var n = 0; n < 14; n++) {
          expect(
              diasEntre(periodoDoOrcamento(o, n + 1).end,
                  periodoDoOrcamento(o, n).start),
              2);
        }
      }
    });
  });

  group('preferências', () {
    Map<String, dynamic> deFabrica() => {
          ...appStateSettings,
          'font': 'Avenir',
          'accentSystemColor': true,
          'showWalletSwitcher': true,
          'showPinnedBudgets': true,
          'showSpendingGraph': true,
          'showTransactionsList': true,
          'showUsernameWelcomeBanner': true,
        }..remove('pelePainel');

    test('de fábrica passa para as do Painel, uma vez só', () {
      final prefs = deFabrica();
      vestirPreferencias(prefs);
      expect(prefs['font'], 'Inter');
      expect(prefs['accentSystemColor'], false);
      expect(prefs['showSpendingGraph'], false);

      prefs['font'] = 'Avenir';
      prefs['showSpendingGraph'] = true;
      vestirPreferencias(prefs);
      expect(prefs['font'], 'Avenir');
      expect(prefs['showSpendingGraph'], true);
    });

    test('número vira brasileiro uma vez; o escolhido à mão fica', () {
      final prefs = deFabrica()..remove('numeroBrasileiro');
      vestirPreferencias(prefs, idioma: 'en_US');
      expect(prefs['customNumberFormat'], true);
      expect(prefs['numberFormatDecimal'], ',');
      prefs['customNumberFormat'] = false;
      vestirPreferencias(prefs, idioma: 'en_US');
      expect(prefs['customNumberFormat'], false);

      final escolhido = deFabrica()
        ..remove('numeroBrasileiro')
        ..['customNumberFormat'] = true
        ..['numberFormatDecimal'] = '.';
      vestirPreferencias(escolhido, idioma: 'en_US');
      expect(escolhido['numberFormatDecimal'], '.');

      // Já é brasileiro: segue o celular.
      final daqui = deFabrica()
        ..remove('numeroBrasileiro')
        ..['customNumberFormat'] = false;
      vestirPreferencias(daqui, idioma: 'pt_BR');
      expect(daqui['customNumberFormat'], false);
    });

    test('o que foi escolhido à mão fica', () {
      final prefs = deFabrica()
        ..['font'] = 'DMSans'
        ..['accentSystemColor'] = false
        ..['accentColor'] = '0xFFE53935'
        ..['showNetWorth'] = true;
      vestirPreferencias(prefs);
      expect(prefs['font'], 'DMSans');
      expect(prefs['accentColor'], '0xFFE53935');
      expect(prefs['showSpendingGraph'], true);
      expect(prefs['showNetWorth'], true);
    });
  });

  test('cor escolhida pinta o destaque; Material You tinge o fundo', () {
    final antes = (
      appStateSettings['materialYou'],
      appStateSettings['forceFullDarkBackground'],
    );
    addTearDown(() {
      appStateSettings['materialYou'] = antes.$1;
      appStateSettings['forceFullDarkBackground'] = antes.$2;
    });
    appStateSettings['forceFullDarkBackground'] = false;
    const azul = Color(0xFF1E66F5);
    Tons tons(Color cor, bool tinge) {
      appStateSettings['materialYou'] = tinge;
      return Tons.para(Brightness.light, cor);
    }

    expect(tons(Colors.grey, true).acento, Tons.claro.acento);
    expect(tons(azul, false).acento, isNot(Tons.claro.acento));
    expect(tons(azul, false).sup2, Tons.claro.sup2);
    expect(tons(azul, true).sup2, isNot(Tons.claro.sup2));
  });

  test('virada do mês: só acompanha quem estava no mês atual', () {
    final ultimoDia = DateTime(hoje.year, hoje.month, 0);
    mesDoPainel.value = mesPassado;
    virarDia(ultimoDia);
    expect(mesDoPainel.value, esteMes);

    final antigo = DateTime(hoje.year, hoje.month - 3);
    mesDoPainel.value = antigo;
    virarDia(ultimoDia);
    expect(mesDoPainel.value, antigo);
  });

  group('Início', () {
    const inicio = Scaffold(
        body: SingleChildScrollView(
            child: Column(children: [TopoInicio(), PainelInicio()])));

    testWidgets('orçamento geral: resta, gastei, por dia e só o que conta nele',
        (tester) async {
      await tester.runAsync(() async {
        await gravar([
          t('a', -250),
          t('b', -50, cat: 'almoco'),
          t('fora', -999, cat: 'viagem'),
          t('excluida', -77).copyWith(budgetFksExclude: const Value(['geral'])),
          t('antes', -100, em: DateTime(hoje.year, hoje.month - 1, 10)),
        ]);
        await database.createOrUpdateBudget(
            orcamento('so', valor: 90, categorias: ['almoco']),
            updateSharedEntry: false);
        await database.createOrUpdateBudget(
            orcamento('geral', menos: ['viagem']).copyWith(order: 1),
            updateSharedEntry: false);
      });
      await abrirTela(tester, inicio);
      expect(destaque('300'), findsOneWidget);
      expect(find.text('Restam 700 BRL'), findsOneWidget);
      final dias = diasEntre(hoje, periodoDoMes(esteMes).end);
      expect(find.text('Posso gastar por dia'), findsOneWidget);
      expect(find.text(dias == 1 ? 'no último dia' : 'para $dias dias'),
          findsOneWidget);
      expect(find.text('Viagem'), findsNothing);
      expect(find.text('Novo orçamento'), findsNothing);
      // A que mais gastou vem antes.
      expect(tester.getTopLeft(find.text('Mercado')).dy,
          lessThan(tester.getTopLeft(find.text('Almoço')).dy));

      escolherMes(mesPassado);
      await esperar(tester);
      expect(destaque('100'), findsOneWidget);
      expect(find.text('Sobrou'), findsOneWidget);
      expect(find.text('900 BRL'), findsOneWidget);
      expect(find.text('Posso gastar por dia'), findsNothing);
      await fechar(tester);
    });

    testWidgets('mês que ainda não começou não diz que sobrou', (tester) async {
      await tester.runAsync(() => database
          .createOrUpdateBudget(orcamento('geral'), updateSharedEntry: false));
      mesDoPainel.value = DateTime(hoje.year, hoje.month + 1);
      await abrirTela(tester, inicio);
      expect(find.text('Posso gastar'), findsOneWidget);
      expect(find.text('1.000 BRL'), findsOneWidget);
      expect(find.text('Sobrou'), findsNothing);
      await fechar(tester);
    });

    testWidgets('valor grande com letra maior em 320 px não quebra nem corta',
        (tester) async {
      // A letra do teste é quadrada: 1.4 aqui ocupa mais que 2 no aparelho.
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.runAsync(() async {
        await gravar([t('a', -123456)]);
        await database.createOrUpdateBudget(orcamento('geral', valor: 987654),
            updateSharedEntry: false);
      });
      await abrirTela(tester, inicio, tamanho: const Size(320, 1600));
      expect(tester.takeException(), isNull);
      for (final p in tester.renderObjectList<RenderParagraph>(find.descendant(
          of: find.byType(OrcamentoDoInicio),
          matching: find.byType(RichText)))) {
        expect(p.didExceedMaxLines, isFalse, reason: p.text.toPlainText());
      }
      await fechar(tester);
    });

    testWidgets('orçamento estourado diz quanto passou, sem "por dia"',
        (tester) async {
      await tester.runAsync(() async {
        await gravar([t('a', -1200)]);
        await database.createOrUpdateBudget(orcamento('geral'),
            updateSharedEntry: false);
      });
      await abrirTela(tester, inicio);
      expect(find.text('Passei'), findsOneWidget);
      expect(find.text('200 BRL'), findsOneWidget);
      expect(find.text('Posso gastar por dia'), findsNothing);
      await fechar(tester);
    });

    testWidgets('orçamento que começa noutro dia: a lista soma o período dele',
        (tester) async {
      final o = orcamento('dia10').copyWith(startDate: DateTime(2025, 1, 10));
      final periodo = periodoDoOrcamento(o, 1);
      await tester.runAsync(() async {
        await gravar([
          t('primeiro', -40, em: periodo.start.copyWith(hour: 12)),
          t('ultimo', -60, em: periodo.end.copyWith(hour: 12)),
          t('antes', -500, em: periodo.start.copyWith(hour: -12)),
        ]);
        await database.createOrUpdateBudget(o, updateSharedEntry: false);
      });
      mesDoPainel.value = mesPassado;
      await abrirTela(tester, inicio);
      expect(destaque('100'), findsOneWidget);
      expect(find.text('Sobrou'), findsOneWidget);
      expect(find.text('900 BRL'), findsOneWidget);
      expect(find.text('Posso gastar por dia'), findsNothing);
      await fechar(tester);
    });

    testWidgets('no dia em que o orçamento recomeça, já vale o período novo',
        (tester) async {
      await tester.runAsync(() async {
        await gravar([
          t('hoje', -40, em: DateTime(hoje.year, hoje.month, hoje.day, 12)),
          t('ontem', -500,
              em: DateTime(hoje.year, hoje.month, hoje.day - 1, 12)),
        ]);
        await database.createOrUpdateBudget(
            orcamento('novo')
                .copyWith(startDate: DateTime(hoje.year, hoje.month, hoje.day)),
            updateSharedEntry: false);
      });
      await abrirTela(tester, inicio);
      expect(destaque('40'), findsOneWidget);
      expect(find.text('Restam 960 BRL'), findsOneWidget);
      await fechar(tester);
    });

    testWidgets('trocar o mês não mostra o gasto do outro no meio',
        (tester) async {
      await tester.runAsync(() async {
        await gravar([
          t('a', -300),
          t('b', -100, em: DateTime(hoje.year, hoje.month - 1, 10)),
        ]);
        await database.createOrUpdateBudget(orcamento('geral'),
            updateSharedEntry: false);
      });
      await abrirTela(tester, inicio);
      escolherMes(mesPassado);
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 1)));
        await tester.pump();
        final cartao =
            tester.widget<OrcamentoDoInicio>(find.byType(OrcamentoDoInicio));
        if (cartao.haMeses == 1) {
          expect(destaque('300'), findsNothing);
        }
      }
      await esperar(tester);
      expect(destaque('100'), findsOneWidget);
      await fechar(tester);
    });

    testWidgets('sem orçamento nem transação explica', (tester) async {
      await abrirTela(tester, inicio);
      expect(find.text('Novo orçamento'), findsOneWidget);
      expect(find.text('Nenhum gasto'), findsOneWidget);
      expect(find.byTooltip('Validar'), findsNothing);
      expect(tester.takeException(), isNull);
      await fechar(tester);
    });

    testWidgets('período: semana, 3 meses e ano somam o que devem',
        (tester) async {
      // Longe de hoje, para valer em qualquer dia do ano: maio de 2025.
      await tester.runAsync(() => gravar([
            t('sem', -10, em: DateTime(2025, 5, 28, 12)),
            t('sem-antes', -30, em: DateTime(2025, 5, 20, 12)),
            t('mes', -100, em: DateTime(2025, 5, 2, 12)),
            t('mes-antes', -400, em: DateTime(2025, 4, 30, 12)),
            t('tres', -1000, em: DateTime(2025, 3, 1, 12)),
            t('fora', -5000, em: DateTime(2025, 2, 28, 12)),
          ]));
      mesDoPainel.value = DateTime(2025, 5);
      await abrirTela(tester, inicio);
      expect(destaque('140'), findsOneWidget);

      var titulo = 'Maio 2025';
      for (final (aba, total, novo) in [
        ('Semana', '10', 'Semana, Maio 2025'),
        ('3 meses', '1.540', '3 meses, Maio 2025'),
        ('Ano', '6.540', '2025'),
      ]) {
        await tester.tap(find.text(titulo));
        await esperar(tester);
        await tester.tap(find.text(aba));
        await esperar(tester);
        expect(destaque(total), findsOneWidget, reason: aba);
        expect(find.text(novo), findsOneWidget);
        titulo = novo;
      }
      await fechar(tester);
    });

    testWidgets(
        'tocar na categoria abre ali quanto resta do limite e as compras',
        (tester) async {
      await tester.runAsync(() async {
        await gravar([
          t('a', -200),
          t('c', -50),
          t('b', -30, cat: 'almoco'),
        ]);
        await database.createOrUpdateBudget(
            orcamento('1', valor: 400, categorias: ['mercado']),
            updateSharedEntry: false);
      });
      await abrirTela(tester, inicio);
      expect(find.text('250 BRL'), findsOneWidget);
      expect(find.text('30 BRL'), findsOneWidget);

      await tester.tap(find.text('250 BRL'));
      await esperar(tester);
      expect(find.text('Resta do limite'), findsOneWidget);
      expect(find.text('150 BRL'), findsOneWidget);
      expect(find.text('Exemplo a'), findsOneWidget);
      expect(find.text('Exemplo c'), findsOneWidget);

      // Abrir outra fecha a primeira.
      await tester.tap(find.text('30 BRL'));
      await esperar(tester);
      expect(find.text('Exemplo b'), findsOneWidget);
      expect(find.text('Exemplo a'), findsNothing);
      await fechar(tester);
    });

    testWidgets('subcategorias: abrem com as compras; as sem ela em Outros',
        (tester) async {
      await tester.runAsync(() async {
        for (final (pk, nome) in [('feira', 'Feira'), ('pao', 'Padaria')]) {
          await database.createOrUpdateCategory(
            subcategoria(pk, nome),
            updateSharedEntry: false,
          );
        }
        await gravar([
          t('a', -40, sub: 'pao', nome: 'Compra no débito - Loja A'),
          t('b', -70, sub: 'feira', nome: 'Pix enviado  - Loja B'),
          t('c', -90, nome: 'Loja C'),
          t('d', -15, cat: 'almoco', nome: 'Loja D'),
        ]);
      });
      await abrirTela(tester, inicio);
      // Fechada: diz o que tem dentro.
      expect(find.text('Feira, Padaria'), findsOneWidget);
      expect(find.text('Loja D'), findsOneWidget);

      await tester.tap(find.text('Mercado'));
      await esperar(tester);
      double alturaDe(String x) => tester.getTopLeft(find.text(x)).dy;
      expect(alturaDe('Feira'), lessThan(alturaDe('Padaria')));
      expect(alturaDe('Padaria'), lessThan(alturaDe('Outros')));
      expect(find.text('Loja B'), findsNothing);

      await tester.tap(find.text('Feira'));
      await esperar(tester);
      expect(find.text('Loja B'), findsOneWidget);
      expect(find.text('Pix · Hoje'), findsOneWidget);

      // Abrir outra fecha a primeira.
      await tester.tap(find.text('Outros'));
      await esperar(tester);
      expect(find.text('Loja C'), findsOneWidget);
      expect(find.text('Loja B'), findsNothing);
      await fechar(tester);
    });

    testWidgets('uma subcategoria só já vem aberta', (tester) async {
      await tester.runAsync(() async {
        await database.createOrUpdateCategory(
          subcategoria('feira', 'Feira'),
          updateSharedEntry: false,
        );
        await gravar([t('a', -40, sub: 'feira', nome: 'Loja A')]);
      });
      await abrirTela(tester, inicio);
      await tester.tap(find.text('Mercado'));
      await esperar(tester);
      expect(find.text('Loja A'), findsOneWidget);
      await fechar(tester);
    });

    testWidgets('trocar de mês com a categoria aberta: a única já vem aberta',
        (tester) async {
      await tester.runAsync(() async {
        for (final (pk, nome) in [('feira', 'Feira'), ('pao', 'Padaria')]) {
          await database.createOrUpdateCategory(
            subcategoria(pk, nome),
            updateSharedEntry: false,
          );
        }
        await gravar([
          t('a', -40, sub: 'feira', nome: 'Loja A'),
          t('b', -30, sub: 'pao', nome: 'Loja B'),
          t('c', -20,
              sub: 'pao',
              nome: 'Loja C',
              em: DateTime(hoje.year, hoje.month - 1, 15)),
        ]);
      });
      await abrirTela(tester, inicio);
      await tester.tap(find.text('Mercado'));
      await esperar(tester);
      expect(find.text('Loja A'), findsNothing);
      mesDoPainel.value = DateTime(hoje.year, hoje.month - 1);
      await esperar(tester);
      expect(find.text('Loja C'), findsOneWidget);
      await fechar(tester);
    });

    testWidgets('quem devolveu dinheiro não aparece como loja', (tester) async {
      await tester.runAsync(() => gravar([
            t('a', -90, nome: 'Loja A'),
            t('b', 30, nome: 'Pix recebido - Pessoa')
                .copyWith(income: false, pairedTransactionFk: const Value('a')),
          ]));
      await abrirTela(tester, inicio);
      expect(find.text('Loja A'), findsOneWidget);
      await fechar(tester);
    });

    test('nome da compra e dia curto', () {
      for (final (texto, esperado) in [
        ('Compra no débito - Loja Exemplo', ('Loja Exemplo', 'Débito')),
        ('Compra no crédito - A - B', ('A - B', 'Crédito')),
        ('Pix enviado  - Pessoa', ('Pessoa', 'Pix')),
        ('COMPRA NO DEBITO - LOJA', ('LOJA', 'Débito')),
        ('COMPRA NO CREDITO - LOJA', ('LOJA', 'Crédito')),
        ('TRANSFERENCIA ENVIADA - PESSOA', ('PESSOA', 'TRANSFERENCIA ENVIADA')),
        ('Pix enviado', ('Pix enviado', null)),
        ('Pix enviado - ', ('Pix enviado -', null)),
        ('seguro - moto', ('seguro - moto', null)),
        ('', ('', null)),
      ]) {
        expect(nomeDaCompra(texto), esperado, reason: texto);
      }
      expect(diaCurto(hoje), 'Hoje');
      expect(diaCurto(DateTime(hoje.year, hoje.month, hoje.day - 1)), 'Ontem');
      expect(diaCurto(DateTime(2024, 12, 22)), '22 dez 2024');
    });

    testWidgets('rolar não passa o conteúdo sob a hora do celular',
        (tester) async {
      tester.view.padding = const FakeViewPadding(top: 40);
      addTearDown(tester.view.resetPadding);
      await abrirTela(tester, const HomePage());
      final topo = MediaQuery.paddingOf(tester.element(find.byType(HomePage)));
      expect(topo.top, greaterThan(0));
      expect(tester.getTopLeft(find.byType(ScrollbarWrap).first).dy, topo.top);
      await fechar(tester);
    });

    testWidgets('"Mais" mostra ali o resto das compras', (tester) async {
      await tester.runAsync(() => gravar([
            for (var i = 0; i < 10; i++)
              t('$i', -10, em: DateTime(hoje.year, hoje.month, 1, 9, i)),
          ]));
      await abrirTela(tester, inicio);
      await tester.tap(find.text('Mercado'));
      await esperar(tester);
      expect(find.text('Exemplo 0'), findsNothing);
      await tester.tap(find.text('Mais 2'));
      await esperar(tester);
      expect(find.text('Exemplo 0'), findsOneWidget);
      expect(find.text('Mais 2'), findsNothing);
      await fechar(tester);
    });

    testWidgets('bloco extra ligado aparece abaixo da lista', (tester) async {
      appStateSettings['showNetWorth'] = true;
      addTearDown(() => appStateSettings['showNetWorth'] = false);
      await tester.runAsync(() => gravar([t('a', -300)]));
      await abrirTela(tester, const HomePage(), tamanho: const Size(412, 2400));
      expect(tester.getTopLeft(find.byType(HomePageNetWorth)).dy,
          greaterThan(tester.getBottomLeft(find.byType(PainelInicio)).dy - 1));
      await fechar(tester);
    });
  });

  testWidgets('Transações: o abatimento desconta do que saiu, não entra',
      (tester) async {
    await tester.runAsync(() async {
      await gravar([
        t('jantar', -200),
        t('pix', 80, cat: 'salario'),
        t('salario', 1000, cat: 'salario'),
      ]);
      await gravarAbatimento('pix', 'jantar');
    });
    final periodo = periodoDoMes(esteMes);
    await abrirTela(
        tester,
        SingleChildScrollView(
          child: TransactionEntries(periodo.start, periodo.end,
              listID: 'teste',
              renderType: TransactionEntriesRenderType.nonSlivers,
              enableSpendingSummary: true),
        ));
    final resumo = tester.widget<TransactionsEntriesSpendingSummary>(
        find.byType(TransactionsEntriesSpendingSummary, skipOffstage: false));
    expect(
        (resumo.income, resumo.expense, resumo.netSpending), (1000, -120, 880));
    await fechar(tester);
  });

  group('Transações: o que conta', () {
    /// Um de cada: no orçamento, abatido, fora, entrou e os que não contam.
    Future<void> gravarDeTudo({bool comOrcamento = true}) async {
      if (comOrcamento) {
        await database.createOrUpdateBudget(orcamento('geral'),
            updateSharedEntry: false);
      }
      await gravar([
        t('dentro', -100),
        t('jantar', -200),
        t('devolvido', 80, cat: 'salario'),
        t('hotel', -300).copyWith(budgetFksExclude: const Value(['geral'])),
        t('salario', 1000, cat: 'salario'),
        t('ida', -50, cat: '0'),
        t('prestacao', -70, emprestimo: 'emprestimo'),
        t('futura', -30, paga: false, tipo: TransactionSpecialType.upcoming),
      ]);
      await gravarAbatimento('devolvido', 'jantar');
    }

    Future<LeituraDoMes> ler(WidgetTester tester) async {
      await abrirTela(tester, const TransactionsListPage());
      return tester.widget<OQueConta>(find.byType(OQueConta)).lido;
    }

    /// O PageFramework do Cashew descarta o ScrollController que recebeu, e a
    /// página descarta de novo. Só acontece ao fechar o app.
    Future<void> fecharPagina(WidgetTester tester) async {
      expect(tester.takeException(), isNull);
      await fechar(tester);
      expect('${tester.takeException()}', contains('ScrollController'));
    }

    testWidgets('cada uma num grupo só, e a soma é a do Início',
        (tester) async {
      final periodo = periodoDoPainel(orcamento('geral'), esteMes);
      final (gasto, mes) = (await tester.runAsync(() async {
        await gravarDeTudo();
        return (
          await transacoesDe(periodo, o: orcamento('geral')).first,
          await transacoesDe(periodo).first,
        );
      }))!;
      expect(ResumoMes(gasto, carteiras).saiu, 220);
      final tudo = ResumoMes(mes, carteiras);
      expect((tudo.entrou, tudo.saiu), (1000, 220 + 300));

      final lido = await ler(tester);
      Set<String> chaves(Destino d) =>
          {for (final x in lido.de(d)) x.transactionPk};
      expect(chaves(Destino.noOrcamento), {'dentro', 'jantar', 'devolvido'});
      expect(chaves(Destino.fora), {'hotel'});
      expect(chaves(Destino.entrou), {'salario'});
      expect(chaves(Destino.naoConta), {'ida', 'prestacao', 'futura'});
      expect(lido.soma(Destino.noOrcamento, carteiras), 220);
      expect(lido.soma(Destino.fora, carteiras), 300);
      expect(lido.soma(Destino.entrou, carteiras), 1000);

      expect(lido.periodo, periodo);
      expect(find.text('Fora do orçamento'), findsOneWidget);
      expect(find.textContaining('  Empréstimo', findRichText: true),
          findsOneWidget);
      expect(find.textContaining('  Ainda não paga', findRichText: true),
          findsOneWidget);
      await fecharPagina(tester);
    });

    testWidgets('empréstimo quitado e os dois lados da transferência',
        (tester) async {
      await tester.runAsync(() => gravar([
            t('emprestei', -50, tipo: TransactionSpecialType.credit),
            t('quitado', -60, tipo: TransactionSpecialType.credit, paga: false),
            t('saida', -90, cat: '0'),
            t('chegada', 90, cat: '0')
                .copyWith(pairedTransactionFk: const Value('saida')),
            t('ajuste', -10, cat: '0'),
          ]));
      final lido = await ler(tester);
      expect({
        for (final x in lido.lista) x.transactionPk: lido.motivo(x)
      }, {
        'emprestei': 'Empréstimo',
        'quitado': 'Empréstimo',
        'saida': 'Entre contas',
        'chegada': 'Entre contas',
        'ajuste': '',
      });
      await fecharPagina(tester);
    });

    testWidgets('em tela média, o dia fica alinhado com as linhas',
        (tester) async {
      await tester.runAsync(() => gravar([t('hoje', -22)]));
      await abrirTela(tester, const TransactionsListPage(),
          tamanho: const Size(690, 1600));
      final dia = tester.getTopLeft(find.text('Hoje')).dx;
      final linha = tester.getTopLeft(find.byType(LinhaDaTransacao)).dx;
      expect((linha - dia).abs(), lessThan(5));
      await fecharPagina(tester);
    });

    testWidgets(
        'orçamento com renda e empréstimo, do dia 15: bate com o do Cashew',
        (tester) async {
      final geral = orcamento('geral').copyWith(
        startDate: DateTime(2026, 1, 15),
        budgetTransactionFilters: const Value([
          BudgetTransactionFilters.includeIncome,
          BudgetTransactionFilters.includeDebtAndCredit,
        ]),
      );
      final periodo = periodoDoPainel(geral, esteMes);
      final gastei = await tester.runAsync(() async {
        await gravarDeTudo(comOrcamento: false);
        await database.createOrUpdateBudget(geral, updateSharedEntry: false);
        return gastoDoOrcamento(geral, periodo, carteiras).first;
      });
      final lido = await ler(tester);
      expect(gastei, 220 + 70 - 1000);
      expect(lido.soma(Destino.noOrcamento, carteiras), gastei);
      expect(lido.de(Destino.entrou), isEmpty);
      expect({for (final x in lido.de(Destino.naoConta)) x.transactionPk},
          {'ida', 'futura'});
      expect(find.text('${diaDoMes(periodo.start)} a ${diaDoMes(periodo.end)}'),
          findsOneWidget);
      await fecharPagina(tester);
    });

    testWidgets('filtro mudado no mesmo objeto lê o mês de novo',
        (tester) async {
      await tester.runAsync(gravarDeTudo);
      final filtros = SearchFilters();
      late StateSetter refazer;
      await abrirTela(tester, StatefulBuilder(builder: (_, setState) {
        refazer = setState;
        return Scaffold(
          body: PaginaDias(
            controller: ScrollController(),
            physics: null,
            listID: 'teste',
            searchFilters: filtros,
            selectFilters: () {},
            clearSearchFilters: () {},
          ),
        );
      }));
      LeituraDoMes lido() =>
          tester.widget<OQueConta>(find.byType(OQueConta)).lido;
      refazer(() => filtros.titleContains = 'hotel');
      await esperar(tester);
      expect(lido().lista.single.transactionPk, 'hotel');
      expect(lido().soma(Destino.entrou, carteiras), 0);
      await fechar(tester);
    });

    testWidgets('sem orçamento geral, tudo o que saiu fica num grupo só',
        (tester) async {
      await tester.runAsync(() => gravarDeTudo(comOrcamento: false));
      final lido = await ler(tester);
      expect(lido.soma(Destino.noOrcamento, carteiras), 520);
      expect(lido.de(Destino.fora), isEmpty);
      expect(find.textContaining('orçamento'), findsNothing);
      await fecharPagina(tester);
    });

    testWidgets('trocar o mês lê o outro e segurar seleciona', (tester) async {
      final dia = DateTime(mesPassado.year, mesPassado.month, 10, 12);
      await tester
          .runAsync(() => gravar([t('antes', -11, em: dia), t('hoje', -22)]));
      await ler(tester);
      expect(find.text('Exemplo antes'), findsNothing);
      mesDoPainel.value = mesPassado;
      await esperar(tester);
      expect(find.text('Exemplo antes'), findsOneWidget);
      expect(find.text('Exemplo hoje'), findsNothing);
      await tester.longPress(find.text('Exemplo antes'));
      await esperar(tester);
      expect(globalSelectedID.value.values.expand((x) => x), contains('antes'));
      globalSelectedID.value = {
        for (final lista in globalSelectedID.value.keys) lista: []
      };
      await esperar(tester);
      await fecharPagina(tester);
    });

    testWidgets('abas mostram só o grupo, e o dia soma o que conta',
        (tester) async {
      await tester.runAsync(gravarDeTudo);
      await ler(tester);
      Future<void> tocar(String nome) async {
        final aba =
            find.descendant(of: find.byType(Abas), matching: find.text(nome));
        await tester.ensureVisible(aba);
        await tester.tap(aba);
      }

      // 100 + 200 - 80 do orçamento e 300 de fora.
      expect(tester.widget<TituloDia>(find.byType(TituloDia)).extraInfo,
          contains('520'));
      expect(tester.widget<Abas>(find.byType(Abas)).contagens,
          {Aba.validar: 0, Aba.fora: 1});

      await tocar('Fora');
      await esperar(tester);
      expect(find.text('Exemplo hotel'), findsOneWidget);
      expect(find.text('Exemplo dentro'), findsNothing);

      await tocar('Não conta');
      await esperar(tester);
      expect(find.textContaining('Exemplo ida', findRichText: true),
          findsOneWidget);
      expect(find.text('Exemplo hotel'), findsNothing);
      expect(tester.widget<TituloDia>(find.byType(TituloDia)).extraInfo, '');

      await tocar('Entradas');
      await esperar(tester);
      expect(find.text('Exemplo salario'), findsOneWidget);
      expect(
          find.textContaining('Exemplo ida', findRichText: true), findsNothing);

      await tocar('Validar');
      await esperar(tester);
      expect(find.text('Nada em "Validar" em ${nomeDoMes(esteMes)}.'),
          findsOneWidget);
      await fecharPagina(tester);
    });

    testWidgets('sem orçamento geral não há aba Fora', (tester) async {
      await tester.runAsync(() => gravarDeTudo(comOrcamento: false));
      await ler(tester);
      expect(tester.widget<Abas>(find.byType(Abas)).abas,
          isNot(contains(Aba.fora)));
      await fecharPagina(tester);
    });

    testWidgets('a que espera no Validar troca de categoria na linha',
        (tester) async {
      final servico = BarraPainel.servicoDeTeste! as ServicoFalso;
      servico.pendentes.value = [
        Pendente(transacao: t('dentro', -100), carteira: 'Conta')
      ];
      addTearDown(() => servico.pendentes.value = const []);
      await tester.runAsync(gravarDeTudo);
      await abrirTela(
          tester,
          Stack(children: [
            const TransactionsListPage(),
            GlobalSnackbar(key: snackbarKey),
          ]));
      expect(tester.widget<Abas>(find.byType(Abas)).contagens[Aba.validar], 1);
      expect(find.byType(BotaoTrocarCategoria), findsOneWidget);

      await tester.tap(find.byType(BotaoTrocarCategoria));
      await esperar(tester);
      await tester.tap(find.descendant(
          of: find.byType(SelectCategory),
          matching: find.byWidgetPredicate(
              (w) => w is CategoryIcon && w.categoryPk == 'almoco')));
      await esperar(tester);
      expect(servico.chamadas, contains('validar dentro em almoco'));
      expect(find.text('Almoço · Exemplo dentro'), findsOneWidget);
      // O aviso some sozinho; sem esperar, a animação dele sobra no fim.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await fecharPagina(tester);
    });

    testWidgets('busca: o resumo soma o que conta e troca o período',
        (tester) async {
      await tester.runAsync(gravarDeTudo);
      final filtros = SearchFilters(searchQuery: 'Exemplo');
      var mudou = 0;
      await abrirTela(
          tester,
          Scaffold(
              body: StatefulBuilder(
                  builder: (context, refazer) => ResumoDaBusca(
                      filtros: filtros, mudou: () => refazer(() => mudou++)))));
      String numero(String rotulo) => tester
          .widget<Letra>(find
              .descendant(
                  of: find
                      .ancestor(
                          of: find.text(rotulo), matching: find.byType(Column))
                      .first,
                  matching: find.byType(Letra))
              .last)
          .texto;
      // -100 -200 +80 -300 +1000; ajuste, empréstimo e a não paga ficam fora.
      expect(numero('Total'), startsWith('+480'));
      expect(numero('Transações'), '8');
      expect(numero('Média'), startsWith('+96'));

      await tester.tap(find.text('Este ano'));
      await esperar(tester);
      expect(filtros.dateTimeRange?.start, DateTime(hoje.year));
      await tester.tap(find.text('Tudo'));
      await esperar(tester);
      expect(filtros.dateTimeRange, isNull);
      expect(mudou, 2);
      await fechar(tester);
    });

    testWidgets('busca vazia não mostra total', (tester) async {
      await tester.runAsync(gravarDeTudo);
      await abrirTela(
          tester,
          Scaffold(
              body: ResumoDaBusca(filtros: SearchFilters(), mudou: () {})));
      expect(find.text('Tudo'), findsOneWidget);
      expect(find.text('Total'), findsNothing);
      await fechar(tester);
    });

    testWidgets('texto apagado da busca não mostra total', (tester) async {
      await tester.runAsync(gravarDeTudo);
      await abrirTela(
          tester,
          Scaffold(
              body: ResumoDaBusca(
                  filtros: SearchFilters(searchQuery: ''), mudou: () {})));
      expect(find.text('Total'), findsNothing);
      await fechar(tester);
    });
  });

  group('Orçamentos', () {
    testWidgets('resta, usado e estouro', (tester) async {
      await tester.runAsync(() => gravar([t('a', -300)]));
      await abrirTela(
        tester,
        Scaffold(
          body: ListView(children: [
            CartaoOrcamento(orcamento('1')),
            CartaoOrcamento(
                orcamento('2', valor: 200, categorias: ['mercado'])),
          ]),
        ),
      );
      expect(find.textContaining('restam de'), findsOneWidget);
      expect(find.text('30% usado'), findsOneWidget);
      expect(find.textContaining('acima de'), findsOneWidget);
      expect(find.text('150% usado'), findsOneWidget);
      await fechar(tester);
    });
  });

  testWidgets('Orçamento de renda fala em recebido, não em usado',
      (tester) async {
    await tester.runAsync(() => gravar([t('sal', 300, cat: 'salario')]));
    await abrirTela(tester,
        Scaffold(body: CartaoOrcamento(orcamento('renda', renda: true))));
    expect(find.text('30% recebido'), findsOneWidget);
    expect(find.textContaining('usado'), findsNothing);
    await fechar(tester);
  });

  group('Editar', () {
    Future<Transaction> gravada(WidgetTester tester, String pk) async =>
        (await tester.runAsync(() => database.getTransactionFromPk(pk)))!;

    testWidgets('trocar a categoria e salvar só muda a categoria',
        (tester) async {
      final antes = t('a', -84.9);
      await tester.runAsync(() => gravar([antes]));
      await abrirTela(
          tester,
          AddTransactionPage(
              transaction: antes,
              routesToPopAfterDelete: RoutesToPopAfterDelete.One));
      expect(find.byType(FitaCategorias), findsOneWidget);
      expect(
          find.text('Excluir').evaluate().length +
              find.text('delete').evaluate().length,
          1);

      await tester.tap(find.text('Almoço'));
      await esperar(tester);
      await tester.tap(find.text('Salvar'));
      await esperar(tester);

      final depois = await gravada(tester, 'a');
      expect(depois.categoryFk, 'almoco');
      expect(depois.amount, antes.amount);
      expect(depois.name, antes.name);
      expect(depois.note, antes.note);
      expect(depois.dateCreated, antes.dateCreated);
      expect(depois.walletFk, antes.walletFk);
      expect(depois.paid, isTrue);
      expect(depois.income, isFalse);
      await fechar(tester);
    });

    testWidgets('passar para renda inverte o valor e mostra as de renda',
        (tester) async {
      await tester.runAsync(() => gravar([t('a', -84.9)]));
      await abrirTela(
          tester,
          AddTransactionPage(
              transaction: t('a', -84.9),
              routesToPopAfterDelete: RoutesToPopAfterDelete.One));
      expect(find.text('Salário'), findsNothing);
      await tester.tap(find.text('income'));
      await esperar(tester);
      expect(find.text('Salário'), findsOneWidget);
      await tester.tap(find.text('Salvar'));
      await esperar(tester);
      final depois = await gravada(tester, 'a');
      expect(depois.income, isTrue);
      expect(depois.amount, 84.9);
      await fechar(tester);
    });

    testWidgets('passar para renda mantém à vista a categoria tocada',
        (tester) async {
      await tester.runAsync(() => gravar([t('a', -84.9)]));
      await abrirTela(
          tester,
          AddTransactionPage(
              transaction: t('a', -84.9),
              routesToPopAfterDelete: RoutesToPopAfterDelete.One));
      await tester.tap(find.widgetWithText(Pilula, 'Almoço'));
      await esperar(tester);
      await tester.tap(find.text('income'));
      await esperar(tester);
      expect(find.widgetWithText(Pilula, 'Almoço'), findsOneWidget);
      await fechar(tester);
    });

    Future<void> abrirEdicao(WidgetTester tester, Transaction x) => abrirTela(
        tester,
        AddTransactionPage(
            transaction: x,
            routesToPopAfterDelete: RoutesToPopAfterDelete.One));

    testWidgets('abatimento: salvar mantém o sinal; o gasto diz quanto custou',
        (tester) async {
      await tester.runAsync(() async {
        await gravar([t('jantar', -200), t('pix', 80, cat: 'salario')]);
        await gravarAbatimento('pix', 'jantar');
      });
      await abrirEdicao(tester, await gravada(tester, 'jantar'));
      expect(find.textContaining('Custou 120'), findsOneWidget);

      await fechar(tester);
      await abrirEdicao(tester, await gravada(tester, 'pix'));
      expect(find.text('Abate Exemplo jantar'), findsOneWidget);
      await tester.tap(find.text('Salvar'));
      await esperar(tester);
      var pix = await gravada(tester, 'pix');
      expect(pix.amount, 80);
      expect(ehAbatimento(pix), isTrue);

      await fechar(tester);
      await abrirEdicao(tester, pix);
      await tester.tap(find.byType(Pilula).at(1));
      await esperar(tester);
      await tester.tap(find.text('Salvar'));
      await esperar(tester);
      pix = await gravada(tester, 'pix');
      expect(
          (pix.income, pix.amount, pix.pairedTransactionFk), (true, 80, null));
      await fechar(tester);
    });

    testWidgets('mudar o gasto que tem abatimento não mexe no recebido',
        (tester) async {
      await tester.runAsync(() async {
        await gravar([t('jantar', -200), t('pix', 80, cat: 'salario')]);
        await gravarAbatimento('pix', 'jantar');
      });
      await abrirEdicao(tester, await gravada(tester, 'jantar'));
      await tester.tap(find.text('Almoço'));
      await esperar(tester);
      await tester.tap(find.text('Salvar'));
      await esperar(tester);
      // Sem a pergunta "atualizar as duas transferências?".
      expect(find.byType(AlertDialog), findsNothing);
      expect((await gravada(tester, 'jantar')).categoryFk, 'almoco');
      expect((await gravada(tester, 'pix')).amount, 80);
      await fechar(tester);
    });

    testWidgets('abatimento que vira empréstimo continua dinheiro recebido',
        (tester) async {
      await tester.runAsync(() async {
        await gravar([t('jantar', -200), t('pix', 80, cat: 'salario')]);
        await gravarAbatimento('pix', 'jantar');
      });
      await abrirEdicao(tester, await gravada(tester, 'pix'));
      final pagina = tester.state(find.byType(AddTransactionPage)) as dynamic;
      pagina.setSelectedLoanObjectivePk('emprestimo');
      await esperar(tester);
      await tester.tap(find.text('Salvar'));
      await esperar(tester);
      final pix = await gravada(tester, 'pix');
      expect(
          (pix.income, pix.amount, pix.pairedTransactionFk), (true, 80, null));
      await fechar(tester);
    });

    testWidgets('Reembolso: a lista de gastos usa o valor que acabou de mudar',
        (tester) async {
      await tester.runAsync(
          () => gravar([t('jantar', -60), t('pix', 80, cat: 'salario')]));
      await abrirEdicao(tester, await gravada(tester, 'pix'));
      final pagina = tester.state(find.byType(AddTransactionPage)) as dynamic;
      pagina.setSelectedAmount(50.0, '50');
      await esperar(tester);
      await tester.tap(find.text('Reembolso'));
      await esperar(tester);
      await tester.tap(find.text('Abater de um gasto'));
      await esperar(tester);
      expect(find.text('Exemplo jantar'), findsOneWidget);
      await fechar(tester);
    });

    testWidgets('Reembolso: sem gasto que caiba, a folha explica',
        (tester) async {
      await tester.runAsync(
          () => gravar([t('jantar', -14), t('pix', 80, cat: 'salario')]));
      await abrirEdicao(tester, await gravada(tester, 'pix'));
      await tester.tap(find.text('Reembolso'));
      await esperar(tester);
      await tester.tap(find.text('Abater de um gasto'));
      await esperar(tester);
      expect(find.textContaining('Nenhum gasto de'), findsOneWidget);
      await fechar(tester);
    });

    testWidgets('Reembolso: escolher o gasto na lista abate', (tester) async {
      await tester.runAsync(
          () => gravar([t('jantar', -160), t('pix', 80, cat: 'salario')]));
      await abrirEdicao(tester, await gravada(tester, 'pix'));
      await tester.tap(find.text('Reembolso'));
      await esperar(tester);
      expect(find.text('Não conta'), findsOneWidget);
      await tester.tap(find.text('Abater de um gasto'));
      await esperar(tester);
      await tester.tap(find.text('Exemplo jantar'));
      await esperar(tester);
      final servico = BarraPainel.servicoDeTeste! as ServicoFalso;
      expect(servico.chamadas, contains('abater pix de jantar'));
      await fechar(tester);
    });

    testWidgets('nova sem categoria pede a categoria', (tester) async {
      await abrirTela(
          tester,
          AddTransactionPage(
              startInitialAddTransactionSequence: false,
              routesToPopAfterDelete: RoutesToPopAfterDelete.None));
      expect(find.text('select-category'), findsOneWidget);
      expect(find.text('Salvar'), findsNothing);
      expect(find.text('delete'), findsNothing);
      await fechar(tester);
    });
  });

  testWidgets('Mais: todo item do menu do Cashew continua lá', (tester) async {
    await abrirTela(tester,
        const Scaffold(body: SingleChildScrollView(child: PainelMais())));
    for (final item in [
      'accounts',
      'goals',
      'subscriptions',
      'loans',
      'Banco',
      'scheduled',
      'all-spending-summary',
      'budgets',
      'categories',
      'titles',
      'notifications',
      'settings',
      'about-app',
      'feedback',
      'Cashew Pro',
    ]) {
      expect(find.text(item), findsOneWidget, reason: item);
    }
    await fechar(tester);
  });

  testWidgets('barra: tocar avisa qual aba, e não há botão de lançar',
      (tester) async {
    final tocadas = <int>[];
    await abrirTela(
        tester,
        Scaffold(
            bottomNavigationBar: BarraPainel(
                indice: 0,
                aoTocar: (i, {bool allowReApply = true}) => tocadas.add(i))));
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await esperar(tester);
    expect(tocadas, [3]);
    expect(find.byIcon(Icons.add_rounded), findsNothing);
    await fechar(tester);
  });

  testWidgets('barra: Validar aparece com a fila e some junto com ela',
      (tester) async {
    final servico = BarraPainel.servicoDeTeste! as ServicoFalso;
    servico.pendentes.value = [pendente('a', 'Exemplo', -1)];
    addTearDown(() => servico.pendentes.value = const []);
    await abrirTela(
        tester,
        Scaffold(
            bottomNavigationBar: BarraPainel(
                indice: 2, aoTocar: (_, {allowReApply = false}) {})));
    final vidro = find.byType(BackdropFilter);
    final comBotao = tester.getSize(vidro).width;
    expect(find.text('1'), findsOneWidget);
    servico.pendentes.value = const [];
    await esperar(tester);
    expect(find.byTooltip('Validar'), findsNothing);
    expect(tester.getSize(vidro).width, comBotao + alturaBarra + 10);

    servico.pendentes.value = [pendente('a', 'Exemplo', -1)];
    await esperar(tester);
    await tester.tap(find.byTooltip('Validar'));
    await esperar(tester);
    expect(find.byType(TelaValidar), findsOneWidget);
    await fechar(tester);
  });

  testWidgets('barra: leitor de tela consegue trocar de aba', (tester) async {
    final leitor = tester.ensureSemantics();
    await abrirTela(
        tester,
        Scaffold(
            bottomNavigationBar: BarraPainel(
                indice: 0, aoTocar: (i, {bool allowReApply = true}) {})));
    expect(
        tester
            .getSemantics(find.byIcon(Icons.more_horiz_rounded))
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue);
    leitor.dispose();
    await fechar(tester);
  });

  testWidgets('leitor de tela: Validar abre e o + de Transações tem nome',
      (tester) async {
    final leitor = tester.ensureSemantics();
    final servico = BarraPainel.servicoDeTeste! as ServicoFalso;
    servico.pendentes.value = [pendente('a', 'Exemplo', -1)];
    addTearDown(() => servico.pendentes.value = const []);
    final filtros = SearchFilters();
    await abrirTela(
        tester,
        Scaffold(
            body: PaginaDias(
                controller: ScrollController(),
                physics: null,
                listID: 'teste',
                searchFilters: filtros,
                selectFilters: () {},
                clearSearchFilters: () {}),
            bottomNavigationBar: BarraPainel(
                indice: 1, aoTocar: (_, {allowReApply = false}) {})));
    final mais =
        tester.getSemantics(find.byIcon(Icons.add_rounded)).getSemanticsData();
    expect(mais.label, 'add-transaction');
    expect(mais.hasAction(SemanticsAction.tap), isTrue);
    expect(
        tester
            .getSemantics(find.byIcon(Icons.inbox_rounded))
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue);
    leitor.dispose();
    await fechar(tester);
  });

  testWidgets('com a barra lateral, Validar fica no topo do Início',
      (tester) async {
    final servico = BarraPainel.servicoDeTeste! as ServicoFalso;
    servico.pendentes.value = [pendente('a', 'Exemplo', -1)];
    addTearDown(() => servico.pendentes.value = const []);
    const topo = Scaffold(body: TopoInicio());
    await abrirTela(tester, topo);
    expect(find.byTooltip('Validar'), findsNothing);
    await fechar(tester);
    await abrirTela(tester, topo, tamanho: const Size(800, 1200));
    await tester.tap(find.byTooltip('Validar'));
    await esperar(tester);
    expect(find.byType(TelaValidar), findsOneWidget);
    await fechar(tester);
  });

  testWidgets('barra: não cobre o fim das páginas que montam o próprio corpo',
      (tester) async {
    await abrirTela(
      tester,
      Scaffold(
        extendBody: true,
        body: PageFramework(
          title: 'Página',
          bodyBuilder: (rolagem, _, __) => CustomScrollView(
            controller: rolagem,
            slivers: const [
              SliverToBoxAdapter(child: SizedBox(height: 2000)),
              SliverToBoxAdapter(child: Text('última linha')),
            ],
          ),
        ),
        bottomNavigationBar:
            BarraPainel(indice: 0, aoTocar: (_, {allowReApply = false}) {}),
      ),
      tamanho: const Size(412, 915),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await esperar(tester);
    expect(
        tester.getBottomLeft(find.text('última linha')).dy,
        lessThanOrEqualTo(tester
            .getTopLeft(find.descendant(
                of: find.byType(BarraPainel),
                matching: find.byType(BackdropFilter)))
            .dy));
    await fechar(tester);
  });

  testWidgets('barra: não cobre o botão próprio da página', (tester) async {
    var toques = 0;
    await abrirTela(
      tester,
      Scaffold(
        extendBody: true,
        body: PageFramework(
          title: 'Página',
          floatingActionButton: TextButton(
              onPressed: () => toques++, child: const Text('lançar')),
        ),
        bottomNavigationBar:
            BarraPainel(indice: 3, aoTocar: (_, {allowReApply = false}) {}),
      ),
      tamanho: const Size(412, 915),
    );
    await tester.tap(find.text('lançar'));
    expect(toques, 1);
    await fechar(tester);
  });

  testWidgets('Mais: com a barra lateral, não repete o botão da conta',
      (tester) async {
    await abrirTela(tester,
        const Scaffold(body: SingleChildScrollView(child: PainelMais())),
        tamanho: const Size(800, 1600));
    expect(find.byType(GoogleAccountLoginButton), findsNothing);
    await fechar(tester);
  });

  test('chave desligada continua visível nos dois temas', () {
    for (final brilho in Brightness.values) {
      final c = vestirEsquema(
          ColorScheme.fromSeed(seedColor: Colors.grey, brightness: brilho),
          Colors.grey);
      // O Switch do Material pinta a bolinha desligada com outline.
      final trilho = c.surfaceContainerHighest;
      final bolinha = Color.alphaBlend(c.outline, trilho);
      final (a, b) = (bolinha.computeLuminance(), trilho.computeLuminance());
      final contraste = ((a > b ? a : b) + 0.05) / ((a > b ? b : a) + 0.05);
      expect(contraste, greaterThan(3), reason: '$brilho');
    }
  });

  testWidgets('menos movimento zera as animações', (tester) async {
    late Duration normal, reduzida;
    await tester.pumpWidget(Builder(builder: (context) {
      normal = tempo(context, 220);
      return MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Builder(builder: (context) {
          reduzida = tempo(context, 220);
          return const SizedBox();
        }),
      );
    }));
    expect(normal, const Duration(milliseconds: 220));
    expect(reduzida, Duration.zero);
  });
}
