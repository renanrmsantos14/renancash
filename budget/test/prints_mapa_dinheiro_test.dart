// Mapa do dinheiro: comportamento da tela (sempre roda) e prints + quadros da animação (só com PRINTS=1):
//   PRINTS=1 flutter test test/prints_mapa_dinheiro_test.dart --update-goldens
// Os PNGs vão para .verificacao/prints/ (fora do git). Dados fictícios, nunca reais.
import 'dart:io';

import 'package:budget/database/tables.dart';
import 'package:budget/pages/mapaDinheiroPage.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/mapaDinheiro.dart';
import 'package:budget/struct/mbSync/rachadas.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/temas.dart';
import 'package:budget/widgets/editorial/sankeyMapa.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

final _pular = Platform.environment['PRINTS'] != '1';

Future<void> _fonte(String familia, List<String> arquivos) async {
  final l = FontLoader(familia);
  for (final a in arquivos) {
    l.addFont(Future.value(ByteData.sublistView(File(a).readAsBytesSync())));
  }
  await l.load();
}

Map<String, dynamic> _padroes = {};
Map<String, dynamic> _ajustes(String modo) => {
      ..._padroes,
      'materialYou': false,
      'accentSystemColor': false,
      'batterySaver': false,
      'increaseTextContrast': false,
      'forceFullDarkBackground': false,
      'outlinedIcons': true,
      'font': 'Geist',
      'selectedWalletPk': '0',
      'customCurrencyAmounts': <String, dynamic>{},
      'customNumberFormat': true,
      'numberFormatDelimiter': '.',
      'numberFormatDecimal': ',',
      'locale': 'pt',
      'acento': 'verde',
      'temaPronto': modo == 'claro' ? 'padrao-claro' : 'padrao-escuro',
    };

// ---- dados fictícios ----
const _cores = {
  'mercado': Color(0xFF4CAF50),
  'casa': Color(0xFF5C6BC0),
  'transporte': Color(0xFFFFA726),
  'alimentacao': Color(0xFFEF5350),
  'saude': Color(0xFF26A69A),
  'lazer': Color(0xFFAB47BC),
  'assinaturas': Color(0xFF8D6E63),
  'educacao': Color(0xFF29B6F6),
};

MovimentoMapa _r(double v, String id, String nome, String titulo) =>
    MovimentoMapa(valor: v, receita: true, categoriaId: id, categoria: nome, titulo: titulo);
MovimentoMapa _d(double v, String id, String nome, {String? sub, String titulo = ''}) => MovimentoMapa(
    valor: v,
    receita: false,
    categoriaId: id,
    categoria: nome,
    cor: _cores[id],
    subcategoriaId: sub,
    subcategoria: sub,
    titulo: titulo);

final _novembro = [
  _r(6200, 'salario', 'Salário', 'Empresa Exemplo Ltda'),
  _r(850, 'freela', 'Freelas', 'Cliente Alfa'),
  _r(420, 'freela', 'Freelas', 'Cliente Beta'),
  _r(180, 'rend', 'Rendimentos', 'Conta remunerada'),
  _d(980, 'mercado', 'Mercado', sub: 'Supermercado'),
  _d(310, 'mercado', 'Mercado', sub: 'Feira'),
  _d(140, 'mercado', 'Mercado', sub: 'Padaria'),
  _d(1650, 'casa', 'Casa', sub: 'Aluguel'),
  _d(240, 'casa', 'Casa', sub: 'Luz'),
  _d(120, 'casa', 'Casa', sub: 'Internet'),
  _d(260, 'transporte', 'Transporte', titulo: 'Posto Avenida'),
  _d(190, 'transporte', 'Transporte', titulo: 'App de corrida'),
  _d(320, 'alimentacao', 'Alimentação fora', titulo: 'Restaurante Sabor'),
  _d(140, 'alimentacao', 'Alimentação fora', titulo: 'Café Central'),
  _d(95, 'alimentacao', 'Alimentação fora', titulo: 'Pizzaria Forno'),
  _d(230, 'saude', 'Saúde', titulo: 'Farmácia Bem'),
  _d(210, 'lazer', 'Lazer', titulo: 'Cinema Centro'),
  _d(120, 'assinaturas', 'Assinaturas', titulo: 'Streaming'),
  _d(60, 'educacao', 'Educação', titulo: 'Curso online'),
];

final _outubro = [
  _r(6200, 'salario', 'Salário', 'Empresa Exemplo Ltda'),
  _r(300, 'freela', 'Freelas', 'Cliente Alfa'),
  _d(1100, 'mercado', 'Mercado', sub: 'Supermercado'),
  _d(1650, 'casa', 'Casa', sub: 'Aluguel'),
  _d(2400, 'saude', 'Saúde', titulo: 'Clínica Exemplo'),
  _d(980, 'transporte', 'Transporte', titulo: 'Oficina Rápida'),
  _d(620, 'lazer', 'Lazer', titulo: 'Viagem curta'),
];

Future<List<MovimentoMapa>> _carregar(DateTime mes) async => switch (mes.month) {
      11 => _novembro,
      10 => _outubro,
      _ => const [],
    };

final _hoje = DateTime(2026, 11, 30);

Widget _app(String modo, Widget tela) {
  final b = modo == 'claro' ? Brightness.light : Brightness.dark;
  return Provider<AllWallets>.value(
    value: AllWallets(list: const [], indexedByPk: const {}),
    child: MaterialApp(debugShowCheckedModeBanner: false, theme: temaFlutter(temaAtivo(b)), home: tela),
  );
}

Future<void> _abrir(WidgetTester t, String modo, {double dpr = 2}) async {
  appStateSettings = _ajustes(modo);
  t.view.physicalSize = Size(390 * dpr, 844 * dpr);
  t.view.devicePixelRatio = dpr;
  addTearDown(t.view.reset);
  await t.pumpWidget(_app(modo, MapaDinheiroPage(carregar: _carregar, hoje: _hoje)));
}

SankeyMapa _sankey(WidgetTester t) => t.widget<SankeyMapa>(find.byType(SankeyMapa));

/// Centro de um nó na tela, pelo mesmo layout que o pintor usa.
Offset _centroDoNo(WidgetTester t, String id) {
  final caixa = t.getRect(find.byType(SankeyMapa));
  final s = _sankey(t);
  final l = calcularLayoutMapa(s.grafo, Size(caixa.width, s.altura - SankeyMapa.topo - 8));
  return caixa.topLeft + l.nos[id]!.center + const Offset(0, SankeyMapa.topo);
}

Future<void> _assentar(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 400));
  }
}

String _png(String nome) => '../../.verificacao/prints/$nome.png';

void main() {
  setUpAll(() async {
    _padroes = await getDefaultPreferences();
    if (_pular) return;
    const f = 'assets/fonts/';
    await _fonte('Geist', ['${f}Geist-Regular.ttf', '${f}Geist-Medium.ttf', '${f}Geist-SemiBold.ttf']);
    await _fonte('GeistMono', ['${f}GeistMono-Regular.ttf', '${f}GeistMono-SemiBold.ttf']);
    final sdk = Platform.environment['FLUTTER_ROOT'] ?? 'C:/Users/mendo/development/flutter-3.24.5';
    await _fonte('MaterialIcons', ['$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
  });

  group('tela', () {
    testWidgets('abre no mês atual com o resumo e a sobra', (t) async {
      await _abrir(t, 'claro');
      await _assentar(t);
      expect(find.text('Novembro de 2026'), findsOneWidget);
      expect(find.text('Sobrou'), findsOneWidget);
      expect(_sankey(t).grafo.no(idSobra), isNotNull);
      // Não dá para ir além do mês atual.
      final proximo = t.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_right_rounded));
      expect(proximo.onPressed, isNull);
    });

    testWidgets('tocar num nó mostra valor e percentual; tocar de novo abre o detalhe', (t) async {
      await _abrir(t, 'claro');
      await _assentar(t);
      await t.tapAt(_centroDoNo(t, 'sai:mercado'));
      await _assentar(t);
      expect(_sankey(t).selecionado, 'sai:mercado');
      expect(find.text('Ver subcategorias'), findsOneWidget);
      expect(find.textContaining('das saídas'), findsOneWidget);

      await t.tapAt(_centroDoNo(t, 'sai:mercado'));
      await _assentar(t);
      final g = _sankey(t).grafo;
      expect(g.foco, 'sai:mercado');
      expect(g.nos.where((n) => n.tipo == TipoNoMapa.detalhe).map((n) => n.rotulo),
          ['Supermercado', 'Feira', 'Padaria']);
      expect(find.text('Visão geral'), findsOneWidget);

      await t.tap(find.text('Visão geral'));
      await _assentar(t);
      expect(_sankey(t).grafo.foco, isNull);
    });

    testWidgets('categoria sem subcategoria abre por estabelecimento', (t) async {
      await _abrir(t, 'claro');
      await _assentar(t);
      _sankey(t).onToque('sai:alimentacao');
      await _assentar(t);
      expect(find.text('Ver estabelecimentos'), findsOneWidget);
      await t.tap(find.text('Ver estabelecimentos'));
      await _assentar(t);
      expect(
          _sankey(t).grafo.nos.where((n) => n.tipo == TipoNoMapa.detalhe).first.rotulo, 'Restaurante Sabor');
    });

    testWidgets('mês anterior com falta, e mês sem movimento', (t) async {
      await _abrir(t, 'claro');
      await _assentar(t);
      await t.tap(find.widgetWithIcon(IconButton, Icons.chevron_left_rounded));
      await _assentar(t);
      expect(find.text('Outubro de 2026'), findsOneWidget);
      expect(find.text('Faltou'), findsOneWidget);
      expect(_sankey(t).grafo.no(idFalta)!.valor, 250);

      await t.tap(find.widgetWithIcon(IconButton, Icons.chevron_left_rounded));
      await _assentar(t);
      expect(find.text('Nenhum movimento em setembro'), findsOneWidget);
      expect(find.byType(SankeyMapa), findsNothing);
    });

    testWidgets('tocar no vazio desmarca', (t) async {
      await _abrir(t, 'escuro');
      await _assentar(t);
      _sankey(t).onToque('ent:salario');
      await _assentar(t);
      expect(find.text('Ver origens'), findsOneWidget);
      _sankey(t).onToque(null);
      await _assentar(t);
      expect(_sankey(t).selecionado, isNull);
    });

    testWidgets('falha na leitura avisa; rachadas novas releem o mês', (t) async {
      var leituras = 0;
      var falhar = true;
      appStateSettings = _ajustes('claro');
      t.view.physicalSize = const Size(780, 1688);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(_app(
          'claro',
          MapaDinheiroPage(
              hoje: _hoje,
              carregar: (mes) async {
                leituras++;
                if (falhar) throw StateError('teste');
                return _carregar(mes);
              })));
      await _assentar(t);
      expect(find.text('Não deu para ler novembro'), findsOneWidget);

      falhar = false;
      meuBancoRachadas.value = const MbRachadas({}, {'qualquer'});
      addTearDown(() => meuBancoRachadas.value = const MbRachadas());
      await _assentar(t);
      expect(leituras, 2);
      expect(find.byType(SankeyMapa), findsOneWidget);
    });
  });

  group('prints', () {
    for (final modo in ['claro', 'escuro']) {
      testWidgets('print visão geral $modo', skip: _pular, (t) async {
        await _abrir(t, modo);
        await _assentar(t);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile(_png('mapa_geral_$modo')));
      });

      testWidgets('print fluxo selecionado $modo', skip: _pular, (t) async {
        await _abrir(t, modo);
        await _assentar(t);
        _sankey(t).onToque('ent:freela');
        await _assentar(t);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile(_png('mapa_selecao_$modo')));
      });

      testWidgets('print detalhe $modo', skip: _pular, (t) async {
        await _abrir(t, modo);
        await _assentar(t);
        _sankey(t).onToque('sai:casa');
        await t.pump();
        _sankey(t).onToque('sai:casa');
        await _assentar(t);
        _sankey(t).onToque(_sankey(t).grafo.nos.firstWhere((n) => n.tipo == TipoNoMapa.detalhe).id);
        await _assentar(t);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile(_png('mapa_detalhe_$modo')));
      });

      testWidgets('print mês com falta $modo', skip: _pular, (t) async {
        await _abrir(t, modo);
        await _assentar(t);
        await t.tap(find.widgetWithIcon(IconButton, Icons.chevron_left_rounded));
        await _assentar(t);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile(_png('mapa_falta_$modo')));
      });
    }

    // Quadros da animação (60 ms cada) para montar o GIF: entrada, seleção, troca de mês e detalhe.
    testWidgets('quadros da animação', skip: _pular, (t) async {
      await _abrir(t, 'escuro', dpr: 1.25);
      var n = 0;
      Future<void> quadros(int quantos) async {
        for (var i = 0; i < quantos; i++) {
          await t.pump(const Duration(milliseconds: 60));
          await expectLater(
              find.byType(MaterialApp), matchesGoldenFile(_png('anim/q${(n++).toString().padLeft(3, '0')}')));
        }
      }

      await quadros(24); // entrada
      _sankey(t).onToque('ent:freela');
      await quadros(14); // seleção + brilho
      _sankey(t).onToque('sai:mercado');
      await quadros(14);
      _sankey(t).onToque(null);
      await t.tap(find.widgetWithIcon(IconButton, Icons.chevron_left_rounded));
      await quadros(20); // novembro → outubro
      await t.tap(find.widgetWithIcon(IconButton, Icons.chevron_right_rounded));
      await quadros(20); // volta para novembro
      _sankey(t).onToque('sai:casa');
      await t.pump();
      _sankey(t).onToque('sai:casa');
      await quadros(20); // abre o detalhe
    });
  });
}
