/// Telas do Painel com o banco de verdade em memória: números, mês, dias, edição e menu.
library;

import 'dart:io';

import 'package:budget/banco/painel/barra.dart';
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/curva.dart';
import 'package:budget/banco/painel/editar.dart';
import 'package:budget/banco/painel/icones.dart';
import 'package:budget/banco/painel/inicio.dart';
import 'package:budget/banco/painel/luz.dart';
import 'package:budget/banco/painel/mais.dart';
import 'package:budget/banco/painel/mes.dart';
import 'package:budget/banco/painel/orcamentos.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/transactionsListPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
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
}) =>
    Transaction(
      transactionPk: pk,
      name: 'Exemplo $pk',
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
    vestirPreferencias(appStateSettings);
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
      categoria('salario', 'Salário').copyWith(income: true),
    ].indexed) {
      await database.createOrUpdateCategory(c.copyWith(order: i));
    }
    mesDoPainel.value = esteMes;
    diaDoPainel.value = null;
    PainelInicio.servicoDeTeste = ServicoFalso(estado());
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
      final resumo = ResumoMes(await transacoesDoMes(esteMes).first, carteiras);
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

    test('orçamento do mês: só o mensal de gasto sem recorte', () {
      final certo = orcamento('certo');
      expect(
          orcamentoDoMes([
            orcamento('categoria', categorias: ['mercado']),
            orcamento('menos', menos: ['almoco']),
            orcamento('renda', renda: true),
            orcamento('semanal', repete: BudgetReoccurence.weekly),
            certo,
          ]),
          certo);
      expect(orcamentoDoMes([orcamento('zero', valor: 0)]), isNull);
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

  test('luz: verde no ritmo, laranja apertado, vermelho estourado', () {
    Luz luz(double gasto, int faltam) => luzDoOrcamento(
        gasto: gasto, limite: 3000, diasRestantes: faltam, diasTotais: 30);
    expect(luz(1000, 20), Luz.sobrando);
    // Aluguel de um terço do orçamento no dia 1 ainda não aperta.
    expect(luz(1000, 30), Luz.sobrando);
    expect(luz(2500, 15), Luz.apertado);
    expect(luz(3000, 0), Luz.sobrando);
    expect(luz(3001, 10), Luz.estourado);
    expect(luzDoSaldo(0, 50), Luz.neutra);
    expect(luzDoSaldo(100, 50), Luz.sobrando);
    expect(luzDoSaldo(100, 150), Luz.estourado);
  });

  // O número grande é um widget por algarismo: vale o texto inteiro dele.
  Finder destaque(String parte) => find
      .byWidgetPredicate((w) => w is NumeroRolante && w.texto.contains(parte));
  Finder acao(int quantas) => find.byWidgetPredicate(
      (w) => w is AcaoRedonda && w.nome == 'Validar' && w.quantas == quantas);

  group('Início', () {
    const inicio = Scaffold(
        body: SingleChildScrollView(
            child: Column(children: [TopoInicio(), PainelInicio()])));

    testWidgets('com orçamento mostra o que sobra; trocar o mês troca tudo',
        (tester) async {
      await tester.runAsync(() async {
        await gravar([
          t('a', -250),
          t('b', -400, em: DateTime(mesPassado.year, mesPassado.month, 10)),
        ]);
        await database.createOrUpdateBudget(orcamento('1'),
            updateSharedEntry: false);
      });
      await abrirTela(tester, inicio);
      expect(find.text('Livre no mês'), findsOneWidget);
      expect(destaque('750'), findsOneWidget);
      expect(luzDoMes.value, Luz.sobrando);
      expect(find.text('Hoje'), findsOneWidget);

      escolherMes(mesPassado);
      await esperar(tester);
      expect(find.text('Sobrou no mês'), findsOneWidget);
      expect(destaque('600'), findsOneWidget);
      expect(find.text('Hoje'), findsNothing);

      // Mês que ainda não acabou não "sobrou".
      escolherMes(DateTime(hoje.year, hoje.month + 1));
      await esperar(tester);
      expect(find.text('Livre no mês'), findsOneWidget);
      expect(find.textContaining('por dia'), findsNothing);
      await fechar(tester);
    });

    testWidgets('sem orçamento nem transação explica em vez de zerar',
        (tester) async {
      await abrirTela(tester, inicio);
      expect(find.text('Entrou menos saiu'), findsOneWidget);
      expect(find.text('Nenhuma transação neste mês'), findsOneWidget);
      expect(luzDoMes.value, Luz.neutra);
      expect(tester.takeException(), isNull);
      await fechar(tester);
    });

    testWidgets('a curva compara com o mês anterior e mostra o dia tocado',
        (tester) async {
      await abrirTela(
          tester,
          Center(
            child: CurvaMes(
              mes: DateTime(2026, 3),
              dias: [for (var d = 1; d <= 31; d++) d * 10.0],
              // Fevereiro é mais curto: depois do dia 28 vale o total dele.
              anterior: [for (var d = 1; d <= 28; d++) d * 5.0],
            ),
          ));
      expect(find.textContaining('Saiu'), findsOneWidget);
      expect(
          find.textContaining(RegExp(r'^170\b.* a mais que')), findsOneWidget);

      final area = tester.getRect(find.descendant(
          of: find.byType(CurvaMes), matching: find.byType(CustomPaint)));
      final dedo = await tester.startGesture(area.center);
      await dedo.moveBy(const Offset(30, 0));
      await dedo.moveTo(Offset(area.left, area.center.dy));
      await tester.pump();
      expect(find.textContaining('Até dia 1 saiu'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^5\b.* a mais que')), findsOneWidget);
      await dedo.up();
      await tester.pump();
      expect(find.textContaining('Até dia'), findsNothing);
      await fechar(tester);
    });

    testWidgets('a fila do banco aparece e some junto com as pendentes',
        (tester) async {
      final servico = PainelInicio.servicoDeTeste! as ServicoFalso;
      servico.pendentes.value = [pendente('a', 'Exemplo', -1)];
      await abrirTela(tester, inicio);
      expect(acao(1), findsOneWidget);
      servico.pendentes.value = const [];
      await esperar(tester);
      expect(acao(1), findsNothing);
      expect(acao(0), findsOneWidget);
      await fechar(tester);
    });
  });

  test('todo ícone de categoria do Cashew tem o traço novo', () {
    final sem = [
      for (final f in Directory('assets/categories').listSync())
        if (f.path.endsWith('.png') &&
            desenhoDaCategoria(f.uri.pathSegments.last) == null)
          f.path,
    ];
    expect(sem, isEmpty);
  });

  testWidgets('Dias: tocar num dia mostra só as transações dele',
      (tester) async {
    final dia = DateTime(mesPassado.year, mesPassado.month, 10, 12);
    await tester.runAsync(() => gravar([
          t('dez', -11, em: dia),
          t('doze', -22, em: dia.add(const Duration(days: 2))),
        ]));
    mesDoPainel.value = mesPassado;
    await abrirTela(tester, const TransactionsListPage());
    expect(find.text('Exemplo dez'), findsOneWidget);
    expect(find.text('Exemplo doze'), findsOneWidget);

    await tester.tap(find.text('10'));
    await esperar(tester);
    expect(find.text('Exemplo dez'), findsOneWidget);
    expect(find.text('Exemplo doze'), findsNothing);
    expect(tester.takeException(), isNull);
    await fechar(tester);
    // O PageFramework do Cashew descarta o ScrollController que recebeu, e a
    // página descarta de novo. Só acontece ao fechar o app.
    expect('${tester.takeException()}', contains('ScrollController'));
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

  testWidgets('barra: nome só na aba ativa, e tocar avisa qual',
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
    expect(find.text('Dias'), findsNothing);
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
                of: find.byType(BarraPainel), matching: find.byType(ClipRRect)))
            .dy));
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
