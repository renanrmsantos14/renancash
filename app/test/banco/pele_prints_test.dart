/// PNGs das telas do app inteiro, com dados de exemplo, para comparar a pele.
/// Só roda com PRINTS_PELE=<pasta>; no CI é pulado.
/// SO=<parte do nome> gera só algumas cenas.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:budget/banco/tela.dart';
import 'package:budget/banco/tela_validar.dart';
import 'package:budget/banco/validar.dart';
import 'package:budget/colors.dart';
import 'package:budget/database/initializeDefaultDatabase.dart';
import 'package:budget/database/tables.dart';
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
import 'package:budget/widgets/fab.dart';
import 'package:budget/widgets/navigationFramework.dart' show navigatorKey;
import 'package:budget/widgets/util/watchForDayChange.dart';
import 'package:budget/widgets/watchAllWallets.dart';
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
  final lista = [
    _t('t1', 'Mercado Exemplo', -184.90, '2', 0),
    _t('t2', 'Padaria', -18.50, '1', 0),
    _t('t3', 'Corrida de app', -27.40, '4', 1, carteira: '10'),
    _t('t4', 'Farmácia', -63.20, '8', 1, carteira: '10'),
    _t('t5', 'Salário', 5200, '11', 3),
    _t('t6', 'Conta de luz', -212.75, '6', 4),
    _t('t7', 'Cinema', -58, '5', 5, carteira: '10'),
    _t('t8', 'Restaurante', -96.30, '1', 6, carteira: '10'),
    _t('t9', 'Presente', -120, '7', 9),
    _t('t10', 'Internet', -99.90, '6', 12),
    _t('t11', 'Loja de roupas', -239.90, '3', 14, carteira: '10'),
    _t('t12', 'Mercado Exemplo', -312.45, '2', 17),
  ];
  for (final t in lista) {
    await database.createOrUpdateTransaction(t, updateSharedEntry: false);
  }
  await database.createOrUpdateBudget(
      _orcamento('1', 'Mês', 2500, '0xff42a5f5'),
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
    for (final f in ['Inter', 'DMSans']) {
      await _fonte(
          f, ['assets/fonts/$f-Regular.ttf', 'assets/fonts/$f-Bold.ttf']);
    }
    await _fonte('MaterialIcons', [
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    await _fonte('Icons', ['assets/icons/Icons.ttf']);
    await _dados();
  });

  final atalhos = [
    categoria('mercado', 'Mercado'),
    categoria('almoco', 'Almoço'),
    categoria('uber', 'Transporte'),
    categoria('casa', 'Casa'),
    categoria('presentes', 'Presentes'),
  ];
  final fila = <Pendente>[
    pendente('a', 'Mercado Exemplo', -84.9, em: atalhos[0], atalhos: atalhos),
    pendente('b', 'LOJA DESCONHECIDA 123', -35, dia: 19, atalhos: atalhos),
  ];

  final cenas = <String, (Widget Function(), int?)>{
    '1-inicial': (() => HomePage(), 0),
    '2-transacoes': (() => TransactionsListPage(), 1),
    '3-validar': (
      () =>
          TelaValidar(servico: ServicoFalso(estado())..pendentes.value = fila),
      null
    ),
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
        final sombras = debugDisableShadows;
        debugDisableShadows = false;
        appStateSettings['theme'] = escuro ? 'dark' : 'light';
        tester.view.physicalSize = const Size(412, 915) * 2;
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        final chave = GlobalKey();
        final pagina = aba == null
            ? tela()
            : Stack(children: [
                Scaffold(
                  resizeToAvoidBottomInset: false,
                  body: tela(),
                  bottomNavigationBar: BottomNavBar(
                      onChanged: (_) {}, currentNavigationStackedIndex: aba),
                ),
                if (aba < 3)
                  PositionedDirectional(
                    end: 15,
                    bottom: 95,
                    child: AddFAB(
                      tooltip: '',
                      openPage: const SizedBox(),
                    ),
                  ),
              ]);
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
                          builder: (_, child) => WatchForDayChange(
                              child: WatchSelectedWalletPk(
                                  child: WatchAllWallets(child: child!))),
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
          final area = chave.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
          final imagem = await area.toImage(pixelRatio: 2);
          final png = await imagem.toByteData(format: ui.ImageByteFormat.png);
          await File('$pasta/$nome-$tema.png')
              .writeAsBytes(png!.buffer.asUint8List());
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
