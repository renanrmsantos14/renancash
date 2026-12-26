/// PNGs das telas do app inteiro, com dados de exemplo, para comparar a pele.
/// Só roda com PRINTS_PELE=<pasta>; no CI é pulado.
/// SO=<parte do nome> gera só algumas cenas; TELA=320 e FONTE=1.5 mudam largura e letra;
/// ENTROU=900 muda o salário; LIMITE=1200 muda o orçamento do mês; MES=1 mostra o mês passado; JANELA=Ano troca o período do Início;
/// ABERTA=497 toca na categoria com esse valor;
/// TOQUES="Reembolso>Não conta" toca nos textos, em ordem;
/// VAZIO=1 abre sem dados; QUADROS=1 grava a animação da cena, quadro a quadro.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:budget/banco/cashew.dart' show garantirCategorias;
import 'package:budget/banco/painel/barra.dart';
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/inicio.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/banco/tela.dart';
import 'package:budget/banco/tela_validar.dart';
import 'package:budget/banco/validar.dart';
import 'package:budget/colors.dart';
import 'package:budget/database/initializeDefaultDatabase.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/pages/transactionsSearchPage.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/budgetsListPage.dart';
import 'package:budget/pages/homePage/homePage.dart';
import 'package:budget/pages/settingsPage.dart';
import 'package:budget/pages/transactionsListPage.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/bottomNavBar.dart';
import 'package:budget/widgets/navigationFramework.dart' show navigatorKey;
import 'package:budget/widgets/util/watchForDayChange.dart';
import 'package:budget/widgets/watchAllWallets.dart';
import 'package:drift/drift.dart' show Value;
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'arnes_tela.dart';

Future<void> _fonte(String familia, List<String> arquivos) async {
  final fonte = FontLoader(familia);
  for (final a in arquivos) {
    fonte.addFont(File(a).readAsBytes().then((b) => ByteData.sublistView(b)));
  }
  await fonte.load();
}

class _Textos extends AssetLoader {
  const _Textos();
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      json.decode(
              File('assets/translations/generated/pt.json').readAsStringSync())
          as Map<String, dynamic>;
}

Transaction _t(String pk, String nome, double valor, String cat, int diasAtras,
        {String carteira = '0'}) =>
    Transaction(
      transactionPk: pk,
      name: nome,
      amount: valor,
      note: '',
      categoryFk: cat,
      walletFk: carteira,
      dateCreated: DateTime.now().subtract(Duration(days: diasAtras)),
      income: valor > 0,
      paid: true,
      skipPaid: false,
    );

final _jantar = _t('r1', 'Restaurante Exemplo', -200, '1', 1);
final _abatido = _t('r2', 'Pix recebido', 80, '1', 0)
    .copyWith(income: false, pairedTransactionFk: const Value('r1'));

Widget _edicao(Transaction t) => AddTransactionPage(
    transaction: t, routesToPopAfterDelete: RoutesToPopAfterDelete.One);

Budget _orcamento(String pk, String nome, double valor, String cor,
        {List<String>? categorias, int ordem = 0}) =>
    Budget(
      budgetPk: pk,
      name: nome,
      amount: valor,
      colour: cor,
      startDate: DateTime(2026, 1, 1),
      endDate: DateTime(2026, 1, 31),
      categoryFks: categorias,
      budgetTransactionFilters: const [
        BudgetTransactionFilters.defaultBudgetTransactionFilters
      ],
      income: false,
      archived: false,
      addedTransactionsOnly: false,
      periodLength: 1,
      reoccurrence: BudgetReoccurence.monthly,
      dateCreated: DateTime(2026),
      pinned: true,
      order: ordem,
      walletFk: '0',
      isAbsoluteSpendingLimit: false,
    );

Future<void> _dados() async {
  await initializeDefaultDatabase();
  await database.createOrUpdateWallet(carteira('0', 'Conta'));
  await database
      .createOrUpdateWallet(carteira('10', 'Cartão').copyWith(order: 1));
  // As categorias nascem antes dos textos: aqui ganham o nome em português.
  final textos = await const _Textos().load('', const Locale('pt'));
  for (final c in await database.getAllCategories()) {
    await database.createOrUpdateCategory(
        c.copyWith(name: textos[c.name] as String? ?? c.name));
  }
  await garantirCategorias();
  if (Platform.environment['VAZIO'] != null) return;
  for (final (pk, nome, mae, icone) in [
    ('s1', 'Supermercado', '2', 'groceries.png'),
    ('s2', 'Padaria', '2', 'bread.png'),
    ('s3', 'Feira', '2', 'flower.png'),
    ('s4', 'Luz', '6', 'lightning-bolt.png'),
    ('s5', 'Internet', '6', 'wifi.png'),
    ('s6', 'Roupas', '3', 'tshirt.png'),
  ]) {
    await database.createOrUpdateCategory(
        TransactionCategory(
            categoryPk: pk,
            name: nome,
            iconName: icone,
            dateCreated: DateTime.now(),
            order: 0,
            income: false,
            mainCategoryPk: mae),
        updateSharedEntry: false);
  }
  final lista = [
    _t('t1', 'Compra no débito - Mercado Exemplo', -184.90, '2', 0)
        .copyWith(subCategoryFk: const Value('s1')),
    _t('t2', 'Padaria', -18.50, '1', 0),
    _t('t3', 'Corrida de app', -27.40, '4', 1, carteira: '10'),
    _t('t4', 'Farmácia', -63.20, '8', 1, carteira: '10'),
    _t('t5', 'Salário', double.parse(Platform.environment['ENTROU'] ?? '5200'),
        '11', 3),
    _t('t6', 'Conta de luz', -212.75, '6', 4)
        .copyWith(subCategoryFk: const Value('s4')),
    _t('t7', 'Cinema', -58, '5', 5, carteira: '10'),
    _t('t8', 'Restaurante', -96.30, '1', 6, carteira: '10'),
    _t('t9', 'Presente', -120, '7', 9),
    _t('t10', 'Internet', -99.90, '6', 12)
        .copyWith(subCategoryFk: const Value('s5')),
    _t('t11', 'Loja de roupas', -239.90, '3', 14, carteira: '10')
        .copyWith(subCategoryFk: const Value('s6')),
    _t('t12', 'Pix enviado - Feira Exemplo', -212.45, '2', 17)
        .copyWith(subCategoryFk: const Value('s3')),
    _t('t13', 'Compra no crédito - Padaria Exemplo', -58, '2', 8)
        .copyWith(subCategoryFk: const Value('s2')),
    _t('t14', 'Compra no débito - Atacado Exemplo', -42, '2', 11)
        .copyWith(subCategoryFk: const Value('s1')),
    _t('t15', 'Compra no débito - Loja Exemplo', -23, '2', 13),
    // Fora do orçamento e o que não conta em nada.
    _t('p1', 'Compra no crédito - Hotel Exemplo', -300, '10', 1)
        .copyWith(budgetFksExclude: const Value(['1'])),
    _t('p2', 'Pix enviado - Pessoa Exemplo', -80, '0', 0),
    _t('p3', 'Pix recebido - Pessoa Exemplo', 80, '0', 0),
    _t('p4', 'Assinatura Exemplo', -45, '5', 2).copyWith(
        paid: false, type: const Value(TransactionSpecialType.upcoming)),
    _t('a1', 'Mercado Exemplo', -420.30, '2', 28),
    _t('a2', 'Restaurante', -138, '1', 33),
    _t('a3', 'Conta de luz', -198.40, '6', 36),
    _t('a4', 'Farmácia', -87.60, '8', 40),
    _t('a5', 'Mercado Exemplo', -389.90, '2', 45),
    _t('a6', 'Loja de roupas', -96, '3', 50),
    _t('a7', 'Mercado Exemplo', -540, '2', 66),
    _t('a8', 'Conta de luz', -290, '6', 70),
    _t('a9', 'Restaurante', -190, '1', 72),
    _t('a10', 'Loja de roupas', -80, '3', 75),
    _t('a11', 'Mercado Exemplo', -480, '2', 96),
    _t('a12', 'Conta de luz', -305, '6', 100),
    _t('a13', 'Farmácia', -70, '8', 102),
  ];
  final pix = Platform.environment['SO']?.startsWith('pix') ?? false;
  if (pix) {
    await database.createOrUpdateWallet(carteira('mb:conta', 'Inter'));
  }
  for (final t in [
    ...lista,
    if (pix) ...[_jantar, _abatido]
  ]) {
    await database.createOrUpdateTransaction(t, updateSharedEntry: false);
  }
  await database.createOrUpdateBudget(
      _orcamento('1', 'Mês',
          double.parse(Platform.environment['LIMITE'] ?? '2500'), '0xff42a5f5'),
      updateSharedEntry: false);
  await database.createOrUpdateBudget(
      _orcamento('2', 'Mercado', 800, '0xff66bb6a',
          categorias: ['2'], ordem: 1),
      updateSharedEntry: false);
}

void main() {
  final pasta = Platform.environment['PRINTS_PELE'];
  final so = Platform.environment['SO'];

  setUpAll(() async {
    if (pasta == null) return;
    await prepararApp();
    packageInfoGlobal = PackageInfo(
        appName: 'RenanCash 2',
        packageName: 'br.renan.renancash2',
        version: '5.4.3',
        buildNumber: '1011');
    appStateSettings['hasOnboarded'] = true;
    appStateSettings['username'] = 'Renan';
    appStateSettings['locale'] = 'pt';
    appStateSettings['cachedCurrencyExchange'] = {'brl': 1.0, 'usd': 0.18};
    // Formato brasileiro: o aparelho dá isso pelo idioma, o teste não.
    appStateSettings['customNumberFormat'] = true;
    appStateSettings['numberFormatDelimiter'] = '.';
    appStateSettings['numberFormatDecimal'] = ',';
    await initializeDateFormatting('pt');
    await loadCurrencyJSON();
    await EasyLocalization.ensureInitialized();
    await _fonte('Avenir', [
      'assets/fonts/AvenirLTStd-Roman.otf',
      'assets/fonts/AvenirLTStd-Black.otf',
    ]);
    await _fonte('Inter', [
      'assets/fonts/Inter-Regular.ttf',
      'assets/fonts/Inter-SemiBold.ttf',
    ]);
    await _fonte('DMSans', [
      'assets/fonts/DMSans-Regular.ttf',
      'assets/fonts/DMSans-Bold.ttf',
    ]);
    await _fonte('MaterialIcons', [
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    await _fonte('Icons', ['assets/icons/Icons.ttf']);
    await _dados();
  });

  final atalhos = [
    categoria('mercado', 'Mercado', cor: '0xff66bb6a'),
    categoria('almoco', 'Almoço', icone: 'cutlery.png', cor: '0xff78909c'),
    categoria('uber', 'Transporte', icone: 'car(1).png', cor: '0xffffca28'),
    categoria('casa', 'Casa', icone: 'house.png', cor: '0xff42a5f5'),
    categoria('presentes', 'Presentes', icone: 'gift.png', cor: '0xffef5350'),
  ];
  final vazio = Platform.environment['VAZIO'] != null;
  final largura = double.parse(Platform.environment['TELA'] ?? '412');
  final fonte = double.parse(Platform.environment['FONTE'] ?? '1');
  final quadros = Platform.environment['QUADROS'] != null;
  final fila = <Pendente>[
    if (!vazio) ...[
      pendente('a', 'Mercado Exemplo', -84.9, em: atalhos[0], atalhos: atalhos),
      pendente('b', 'LOJA DESCONHECIDA 123', -35, dia: 19, atalhos: atalhos),
    ],
  ];

  final cenas = <String, (Widget Function(), int?)>{
    '1-inicial': (() => HomePage(), 0),
    '2-transacoes': (() => TransactionsListPage(), 1),
    // Duas da lista ainda por validar: o ponto azul e a troca de categoria.
    '2-transacoes-validar': (
      () {
        BarraPainel.servicoDeTeste = ServicoFalso(estado())
          ..pendentes.value = [
            Pendente(
                transacao: _t('t2', 'Padaria', -18.50, '1', 0),
                carteira: 'Inter',
                categoria: categoria('1', 'Jantar'),
                atalhos: atalhos),
            Pendente(
                transacao: _t('t4', 'Farmácia', -63.20, '8', 1),
                carteira: 'Inter',
                atalhos: atalhos),
          ];
        return TransactionsListPage();
      },
      1
    ),
    '3-validar': (
      () =>
          TelaValidar(servico: ServicoFalso(estado())..pendentes.value = fila),
      null
    ),
    'pix-validar': (
      () => TelaValidar(
          servico: ServicoFalso(estado())
            ..devolucao = _t('r3', 'Pix enviado', -55, '2', 0)
            ..pendentes.value = [
              pendente('p', 'Pix recebido', 55,
                  dia: DateTime.now().day,
                  pessoa: 'Ana Exemplo',
                  atalhos: atalhos),
              ...fila,
            ]),
      null
    ),
    'busca': (
      () => TransactionsSearchPage(
          initialFilters: SearchFilters(searchQuery: 'Exemplo')),
      null
    ),
    'pix-abate': (() => _edicao(_abatido), null),
    'pix-gasto': (() => _edicao(_jantar), null),
    'pix-lista': (() => TransactionsListPage(), 1),
    '4-orcamentos': (() => BudgetsListPage(enableBackButton: false), 2),
    '5-mais': (() => MoreActionsPage(), 3),
    '6-configuracoes': (() => SettingsPageFramework(), null),
    '7-edicao': (
      () => AddTransactionPage(
            transaction: _t('t1', 'Mercado Exemplo', -184.90, '2', 0),
            routesToPopAfterDelete: RoutesToPopAfterDelete.One,
          ),
      null
    ),
    '9-novo': (
      () => AddTransactionPage(
            startInitialAddTransactionSequence: false,
            routesToPopAfterDelete: RoutesToPopAfterDelete.None,
          ),
      null
    ),
    '8-banco': (
      () => TelaBanco(
              servico: ServicoFalso(estado(
            contas: [
              contaJson('a', nome: 'Conta corrente'),
              contaJson('b', nome: 'Cartão final 1234', type: 'CREDIT'),
            ],
            escolhidas: [
              escolhida('a', 'Conta corrente'),
              escolhida('b', 'Cartão final 1234', type: 'CREDIT'),
            ],
            dataInicio: '2026-12-01',
            ultima: DateTime(2026, 12, 24, 10, 32),
          ))),
      null
    ),
  };

  for (final escuro in [true, false]) {
    final tema = escuro ? 'escuro' : 'claro';
    for (final MapEntry(key: nome, value: (tela, aba)) in cenas.entries) {
      testWidgets('$nome $tema', (tester) async {
        if (pasta != null) {
          BarraPainel.servicoDeTeste = ServicoFalso(estado())
            ..pendentes.value = fila;
        }
        final sombras = debugDisableShadows;
        debugDisableShadows = false;
        appStateSettings['theme'] = escuro ? 'dark' : 'light';
        vestirPreferencias(appStateSettings);
        tester.view.physicalSize =
            Size(largura, largura == 320 ? 700 : 915) * 2;
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        final chave = GlobalKey();
        final naBarra = ValueNotifier(aba ?? 0);
        final pagina = aba == null
            ? tela()
            : Scaffold(
                resizeToAvoidBottomInset: false,
                extendBody: true,
                body: tela(),
                bottomNavigationBar: ValueListenableBuilder<int>(
                  valueListenable: naBarra,
                  builder: (_, i, __) => BottomNavBar(
                      onChanged: (novo) => naBarra.value = novo,
                      currentNavigationStackedIndex: i),
                ),
              );
        await tester.runAsync(() async {
          await tester.pumpWidget(RepaintBoundary(
            key: chave,
            child: EasyLocalization(
                supportedLocales: const [Locale('pt')],
                path: 'x',
                startLocale: const Locale('pt'),
                assetLoader: const _Textos(),
                child: Builder(
                    builder: (context) => MaterialApp(
                          navigatorKey: navigatorKey,
                          localizationsDelegates: context.localizationDelegates,
                          supportedLocales: context.supportedLocales,
                          locale: context.locale,
                          debugShowCheckedModeBanner: false,
                          theme: escuro ? getDarkTheme() : getLightTheme(),
                          builder: (contexto, child) => MediaQuery(
                              data: MediaQuery.of(contexto).copyWith(
                                  textScaler: TextScaler.linear(fonte)),
                              child: WatchForDayChange(
                                  child: WatchSelectedWalletPk(
                                      child: WatchAllWallets(child: child!)))),
                          home: aba == null ? const Scaffold() : pagina,
                        ))),
          ));
          // Os textos carregam antes da primeira tela.
          for (var i = 0; navigatorKey.currentState == null && i < 50; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await tester.pump();
          }
          if (aba == null) {
            await tester.pump(const Duration(milliseconds: 50));
            navigatorKey.currentState!.push(PageRouteBuilder<void>(
                transitionDuration: Duration.zero,
                pageBuilder: (_, __, ___) => pagina));
          }
          // O banco local responde fora do relógio falso: alterna espera real e quadros.
          for (var i = 0; i < 40; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
            await tester.pump(const Duration(milliseconds: 100));
          }
          for (final e in find.byType(Image).evaluate()) {
            await precacheImage((e.widget as Image).image, e);
          }
          for (var i = 0; i < 10; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await tester.pump(const Duration(milliseconds: 200));
          }
          Future<void> foto(String arquivo) async {
            final area = chave.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
            final imagem = await area.toImage(pixelRatio: 2);
            final png = await imagem.toByteData(format: ui.ImageByteFormat.png);
            await File('$pasta/$arquivo.png')
                .writeAsBytes(png!.buffer.asUint8List());
          }

          final janela = Platform.environment['JANELA'];
          final mes = Platform.environment['MES'];
          if (janela != null || mes != null) {
            janelaDoInicio.value = Janela.values
                .firstWhere((j) => j.nome == janela, orElse: () => Janela.mes);
            final hoje = DateTime.now();
            escolherMes(
                DateTime(hoje.year, hoje.month - int.parse(mes ?? '0')));
            for (var i = 0; i < 10; i++) {
              await Future<void>.delayed(const Duration(milliseconds: 20));
              await tester.pump(const Duration(milliseconds: 100));
            }
          }
          for (final texto in (Platform.environment['TOQUES'] ?? '')
              .split('>')
              .where((t) => t.isNotEmpty)) {
            await tester.tap(find.text(texto).last);
            for (var i = 0; i < 12; i++) {
              await Future<void>.delayed(const Duration(milliseconds: 20));
              await tester.pump(const Duration(milliseconds: 100));
            }
          }
          if (Platform.environment['ABERTA'] case final valor?) {
            await tester.tap(find.text(valor));
            for (var i = 0; i < 10; i++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
          }
          if (quadros) {
            // No Início, antes do toque, a passagem entre os gráficos.
            if (nome == '1-inicial') {
              final dedo = await tester
                  .startGesture(tester.getCenter(find.byType(PageView).last));
              for (var i = 0; i < 24; i++) {
                if (i < 10) await dedo.moveBy(const Offset(-32, 0));
                if (i == 10) await dedo.up();
                await tester.pump(const Duration(milliseconds: 33));
                await foto('$nome-$tema-p${'$i'.padLeft(2, '0')}');
              }
              await tester.fling(
                  find.byType(PageView).last, const Offset(300, 0), 1200);
              for (var i = 0; i < 12; i++) {
                await tester.pump(const Duration(milliseconds: 100));
              }
            }
            await tester.tap(nome == '3-validar'
                ? find.text('Confirmar · Mercado')
                : nome == '1-inicial'
                    ? find.text('240').last
                    : find.byIcon(Icons.more_horiz_rounded));
            for (var i = 0; i < 14; i++) {
              await tester.pump(Duration(milliseconds: i == 0 ? 0 : 33));
              await foto('$nome-$tema-q${'$i'.padLeft(2, '0')}');
            }
          } else {
            await foto('$nome-$tema');
          }
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 6));
        });
        debugDisableShadows = sombras;
        // Estouro de layout em fonte de teste não interessa ao print; o erro sai no log.
        tester.takeException();
      }, skip: pasta == null || (so != null && !'$nome $tema'.contains(so)));
    }
  }
}
