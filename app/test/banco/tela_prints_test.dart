/// PNGs da tela Banco para conferir o visual. Só roda com PRINTS_BANCO=<pasta>; no CI é pulado.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:budget/struct/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:budget/banco/tela_validar.dart';
import 'package:budget/banco/validar.dart';

import 'arnes_tela.dart';

Future<void> _fonte(String familia, List<String> arquivos) async {
  final fonte = FontLoader(familia);
  for (final arquivo in arquivos) {
    fonte.addFont(
        File(arquivo).readAsBytes().then((b) => ByteData.sublistView(b)));
  }
  await fonte.load();
}

void main() {
  final pasta = Platform.environment['PRINTS_BANCO'];

  setUpAll(() async {
    if (pasta == null) return;
    await prepararApp();
    packageInfoGlobal = PackageInfo(
        appName: 'RenanCash 2',
        packageName: 'br.renan.renancash2',
        version: '5.4.3',
        buildNumber: '1011');
    await _fonte('Avenir', [
      'assets/fonts/AvenirLTStd-Roman.otf',
      'assets/fonts/AvenirLTStd-Black.otf',
    ]);
    await _fonte('Inter', [
      'assets/fonts/Inter-Regular.ttf',
      'assets/fonts/Inter-Bold.ttf',
    ]);
    await _fonte('MaterialIcons', [
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
  });

  final corrente = contaJson('a', nome: 'Conta corrente');
  final cartao = contaJson('b', nome: 'Cartão final 1234', type: 'CREDIT');
  final ultima = DateTime(2026, 12, 24, 10, 32);
  final guardadas = [
    escolhida('a', 'Conta corrente'),
    escolhida('b', 'Cartão final 1234', type: 'CREDIT'),
  ];

  final cenas = <String, (ServicoFalso Function(), List<String>)>{
    '1-sem-conexao': (
      () => ServicoFalso(estado(conectado: false))
        ..erroDeParear = 'Senha incorreta',
      ['Avançado', 'Conectar'],
    ),
    '2-nada-escolhido': (
      () => ServicoFalso(estado(
            contas: [corrente, cartao, contaJson('c')],
            ultima: ultima,
          )),
      ['Conta corrente', 'Cartão final 1234'],
    ),
    '3-conectado-com-erro': (
      () => ServicoFalso(estado(
            contas: [corrente, cartao],
            escolhidas: guardadas,
            dataInicio: '2026-12-01',
            ultima: ultima,
            ultimoErro:
                'Não foi possível falar com o servidor. Confira a internet e tente de novo.',
          )),
      [],
    ),
    '4e5-sem-carteira-e-nova': (
      () => ServicoFalso(estado(
            contas: [
              corrente,
              cartao,
              contaJson('n',
                  nome: 'Conta de investimentos com um nome bem comprido'),
            ],
            escolhidas: [
              ...guardadas,
              escolhida('v', 'Conta antiga'),
            ],
            semCarteira: {'b'},
            dataInicio: '2026-12-01',
            ultima: ultima,
          )),
      ['Conta de investimentos com um nome bem comprido'],
    ),
    '4-parada-marcada-de-novo': (
      () => ServicoFalso(estado(
            contas: [corrente, cartao],
            escolhidas: guardadas,
            semCarteira: {'b'},
            dataInicio: '2026-12-01',
            ultima: ultima,
          )),
      ['Cartão final 1234'],
    ),
    '7-sincronizando': (
      () => ServicoFalso(estado(
            contas: [corrente, cartao],
            escolhidas: guardadas,
            dataInicio: '2026-12-01',
            ultima: ultima,
            sincronizando: true,
          )),
      [],
    ),
    '6-reconectar': (
      () => ServicoFalso(estado(
            contas: [corrente, cartao],
            escolhidas: guardadas,
            ultima: ultima,
            reconectar: true,
          )),
      [],
    ),
  };

  for (final escuro in [false, true]) {
    final tema = escuro ? 'escuro' : 'claro';
    for (final MapEntry(key: nome, value: (servico, toques)) in cenas.entries) {
      testWidgets('$nome $tema', (tester) async {
        final sombras = debugDisableShadows;
        debugDisableShadows = false;
        appStateSettings['theme'] = escuro ? 'dark' : 'light';
        final chave = GlobalKey();
        await abrir(tester, servico(),
            escuro: escuro,
            tamanho: const Size(412, 915),
            densidade: 2,
            chave: chave);
        for (final texto in toques) {
          if (texto == 'Conectar') {
            await tester.enterText(find.byType(TextField).first, 'segredo');
            await tester.pump();
          }
          await tester.tap(find.text(texto));
          await assentar(tester);
        }
        FocusManager.instance.primaryFocus?.unfocus();
        await assentar(tester);
        await tester.runAsync(() async {
          final area = chave.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
          final imagem = await area.toImage(pixelRatio: 2);
          final png = await imagem.toByteData(format: ui.ImageByteFormat.png);
          await File('$pasta/$nome-$tema.png')
              .writeAsBytes(png!.buffer.asUint8List());
        });
        debugDisableShadows = sombras;
      }, skip: pasta == null);
    }
  }

  final mercado = categoria('mercado', 'Mercado');
  final recebi = categoria('recebi', 'Recebi dívida');
  final atalhos = [
    mercado,
    categoria('almoco', 'Almoço'),
    categoria('uber', 'Uber'),
    categoria('casa', 'Casa'),
    categoria('presentes', 'Presentes'),
    categoria('farmacia', 'Farmácia'),
    categoria('lazer', 'Lazer'),
    categoria('assinaturas', 'Assinaturas'),
  ];
  final resto = [
    pendente('x', 'Posto Exemplo', -150, dia: 17, atalhos: atalhos),
    pendente('y', 'Farmácia Exemplo', -42.3, dia: 17, atalhos: atalhos),
    pendente('z', 'PIX RECEBIDO', 20, dia: 16, atalhos: atalhos),
  ];
  final filas = {
    'validar-com-categoria': [
      pendente('a', 'Mercado Exemplo', -84.9, em: mercado, atalhos: atalhos),
      pendente('b', 'LOJA DESCONHECIDA 123', -35, dia: 19, atalhos: atalhos),
      ...resto,
    ],
    'validar-sem-categoria': [
      pendente('b', 'LOJA DESCONHECIDA 123', -35,
          dia: 19, carteira: 'Cartão', atalhos: atalhos),
      pendente('a', 'Mercado Exemplo', -84.9, em: mercado, atalhos: atalhos),
      ...resto,
    ],
    'validar-divida': [
      pendente('c', 'PIX RECEBIDO', 50,
          dia: 18,
          divida: 'Pai',
          categoriaDaDivida: recebi,
          pessoa: 'João Exemplo',
          atalhos: atalhos),
      pendente('a', 'Mercado Exemplo', -84.9, em: mercado, atalhos: atalhos),
      ...resto,
    ],
    'validar-emprestimo': [
      pendente('d', 'PIX ENVIADO', -200,
          dia: 18,
          pessoa: 'Carlos Teste',
          emprestimos: ['Pai', 'Mãe'],
          atalhos: atalhos),
      ...resto,
    ],
    'validar-nao-conta': [
      pendente('e', 'PIX ENVIADO', -500, dia: 18, atalhos: atalhos),
      ...resto,
    ],
    'validar-vazia': <Pendente>[],
  };
  // Cenários que só aparecem depois de trocar de aba.
  const abas = {
    'validar-emprestimo': 'Empréstimo',
    'validar-nao-conta': 'Não conta',
  };
  for (final escuro in [false, true]) {
    final tema = escuro ? 'escuro' : 'claro';
    for (final MapEntry(key: nome, value: fila) in filas.entries) {
      testWidgets('$nome $tema', (tester) async {
        appStateSettings['theme'] = escuro ? 'dark' : 'light';
        final chave = GlobalKey();
        await abrir(tester, ServicoFalso(estado())..pendentes.value = fila,
            escuro: escuro,
            tamanho: const Size(412, 915),
            densidade: 2,
            chave: chave,
            tela: (s) => TelaValidar(servico: s));
        if (abas[nome] case final aba?) {
          await tester.tap(find.text(aba));
          await assentar(tester);
        }
        await tester.runAsync(() async {
          final area = chave.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
          final imagem = await area.toImage(pixelRatio: 2);
          final png = await imagem.toByteData(format: ui.ImageByteFormat.png);
          await File('$pasta/$nome-$tema.png')
              .writeAsBytes(png!.buffer.asUint8List());
        });
      }, skip: pasta == null);
    }
  }
}
