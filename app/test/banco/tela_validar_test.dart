import 'dart:async';

import 'package:budget/banco/tela_validar.dart';
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/navigationFramework.dart' show snackbarKey;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'arnes_tela.dart';

void main() {
  setUpAll(prepararApp);

  final mercado = categoria('mercado', 'Mercado');
  final almoco = categoria('almoco', 'Almoço');
  final recebi = categoria('recebi', 'Recebi dívida');
  final atalhos = [mercado, almoco];
  ServicoFalso comFila() => ServicoFalso(estado())
    ..pendentes.value = [
      pendente('a', 'Mercado Exemplo', -84.9, em: mercado, atalhos: atalhos),
      pendente('b', 'LOJA DESCONHECIDA', -35, dia: 19, atalhos: atalhos),
      pendente('c', 'PIX RECEBIDO', 50,
          dia: 18,
          divida: 'Pai',
          categoriaDaDivida: recebi,
          pessoa: 'João Exemplo',
          atalhos: atalhos),
    ];
  Future<void> abrirValidar(WidgetTester tester, ServicoFalso servico) =>
      abrir(tester, servico,
          tamanho: const Size(412, 915), tela: (s) => TelaValidar(servico: s));
  Future<void> tocar(WidgetTester tester, String texto) async {
    await tester.tap(find.text(texto));
    await assentar(tester);
  }

  bool podeConfirmar(WidgetTester tester) =>
      tester
          .widgetList<Botao>(find.byType(Botao))
          .firstWhere((b) => b.texto == 'Confirmar')
          .aoTocar !=
      null;

  testWidgets('mostra uma por vez, a mais nova primeiro, e relê a fila',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);

    expect(servico.chamadas, ['atualizarPendentes']);
    expect(find.text('Mercado Exemplo'), findsOneWidget);
    expect(find.text('20/12 · Inter'), findsOneWidget);
    expect(find.text('faltam 3'), findsOneWidget);
    // As outras só em "A seguir", sem nada da carta.
    expect(find.text('A seguir'), findsOneWidget);
    expect(find.text('LOJA DESCONHECIDA'), findsOneWidget);
    expect(find.text('19/12 · Inter'), findsNothing);
    // Na carta e marcada na grade.
    expect(find.text('Mercado'), findsNWidgets(2));
    expect(podeConfirmar(tester), isTrue);
    expect(find.text('Tudo validado'), findsNothing);
  });

  Future<void> arrastar(WidgetTester tester, double dx) async {
    await tester.drag(find.text('Mercado Exemplo'), Offset(dx, 0));
    await assentar(tester);
  }

  testWidgets('arrastar para a direita confirma', (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);
    await arrastar(tester, 250);
    expect(servico.chamadas.last, startsWith('validar '));
    expect(find.text('19/12 · Inter'), findsOneWidget);
  });

  testWidgets('arrastar para a esquerda pula sem gravar', (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);
    await arrastar(tester, -250);
    expect(servico.chamadas, ['atualizarPendentes']);
    expect(find.text('19/12 · Inter'), findsOneWidget);
    expect(find.text('faltam 3'), findsOneWidget);
  });

  testWidgets('tocar em "A seguir" traz para a vez, e confirmar volta à ordem',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);
    await tocar(tester, 'PIX RECEBIDO');
    expect(find.text('18/12 · Inter · João Exemplo'), findsOneWidget);
    expect(find.text('faltam 3'), findsOneWidget);
    await tocar(tester, 'Confirmar');
    expect(find.text('20/12 · Inter'), findsOneWidget);
  });

  testWidgets('arrastar pouco devolve a carta', (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);
    final antes = tester.getTopLeft(find.text('Mercado Exemplo'));
    await arrastar(tester, 60);
    expect(servico.chamadas, ['atualizarPendentes']);
    expect(tester.getTopLeft(find.text('Mercado Exemplo')), antes);
  });

  testWidgets('sem categoria, arrastar para a direita não grava',
      (tester) async {
    final servico = comFila()
      ..pendentes.value = [
        pendente('b', 'Mercado Exemplo', -35, atalhos: atalhos)
      ];
    await abrirValidar(tester, servico);
    await arrastar(tester, 250);
    expect(servico.chamadas, ['atualizarPendentes']);
    expect(find.text('Mercado Exemplo'), findsOneWidget);
  });

  testWidgets('gravação que demora avisa em vez de deixar um buraco',
      (tester) async {
    final gravacao = Completer<void>();
    final servico = comFila()..gravacao = gravacao.future;
    await abrirValidar(tester, servico);
    await tocar(tester, 'Confirmar');
    expect(find.text('Gravando…'), findsOneWidget);
    gravacao.complete();
    await assentar(tester);
    expect(find.text('Gravando…'), findsNothing);
    expect(find.text('19/12 · Inter'), findsOneWidget);
  });

  testWidgets('erro ao gravar traz a carta de volta', (tester) async {
    final servico = comFila()..erroDeValidar = 'Sem espaço';
    await abrir(tester, servico,
        tamanho: const Size(412, 915),
        tela: (s) => Stack(children: [
              TelaValidar(servico: s),
              GlobalSnackbar(key: snackbarKey),
            ]));
    final antes = tester.getTopLeft(find.text('Mercado Exemplo'));
    await arrastar(tester, 250);
    expect(tester.getTopLeft(find.text('Mercado Exemplo')), antes);
    expect(find.text('faltam 3'), findsOneWidget);
    // O aviso do Cashew some sozinho; sem esperar, a animação dele sobra no teste.
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  });

  testWidgets('lendo e erro de leitura têm texto próprio', (tester) async {
    final leitura = Completer<void>();
    final servico = ServicoFalso(estado())
      ..leitura = leitura.future
      ..erroDeLer = 'Banco local fechado';
    await abrirValidar(tester, servico);
    expect(find.text('Procurando…'), findsOneWidget);
    expect(find.text('Tudo validado'), findsNothing);
    leitura.complete();
    await assentar(tester);
    expect(find.text('Não deu para ler a fila'), findsOneWidget);
    expect(find.text('Banco local fechado'), findsOneWidget);

    servico.erroDeLer = null;
    await tocar(tester, 'Tentar de novo');
    expect(find.text('Tudo validado'), findsOneWidget);
  });

  testWidgets('confirmar passa para a próxima', (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);

    await tocar(tester, 'Confirmar');

    expect(servico.chamadas.skip(1), ['validar mb:a sem dívida']);
    expect(find.text('LOJA DESCONHECIDA'), findsOneWidget);
    expect(find.text('faltam 2'), findsOneWidget);
  });

  testWidgets('sem categoria: não confirma; atalho troca a categoria',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);
    await tocar(tester, 'Pular');

    expect(find.text('LOJA DESCONHECIDA'), findsOneWidget);
    expect(podeConfirmar(tester), isFalse);
    expect(find.text('Escolha a categoria'), findsOneWidget);
    await tocar(tester, 'Confirmar');
    await tocar(tester, 'Almoço');

    expect(servico.chamadas.skip(1), ['categorizar mb:b almoco']);
  });

  testWidgets('não sei tira da fila e passa para a próxima', (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);

    await tocar(tester, 'Não sei');

    expect(servico.chamadas.skip(1), ['naoSei mb:a']);
    expect(find.text('LOJA DESCONHECIDA'), findsOneWidget);
  });

  testWidgets('pular dá a volta e não grava nada', (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);

    await tocar(tester, 'Pular');
    await tocar(tester, 'Pular');
    expect(find.text('PIX RECEBIDO'), findsOneWidget);
    await tocar(tester, 'Pular');

    expect(find.text('Mercado Exemplo'), findsOneWidget);
    expect(servico.chamadas, ['atualizarPendentes']);
  });

  testWidgets('dar a volta traz outra carta, nunca a que acabou de sair',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);
    // Pula a segunda, confirma a terceira: a primeira fica sozinha com uma pulada.
    await tocar(tester, 'LOJA DESCONHECIDA');
    await tocar(tester, 'Pular');
    await tocar(tester, 'PIX RECEBIDO');
    await tocar(tester, 'Confirmar');
    expect(find.text('20/12 · Inter'), findsOneWidget);

    await tocar(tester, 'Pular');
    expect(find.text('19/12 · Inter').hitTestable(), findsOneWidget);
    await tocar(tester, 'Pular');
    expect(find.text('20/12 · Inter').hitTestable(), findsOneWidget);
  });

  testWidgets('pegar a carta enquanto ela volta não a solta do dedo',
      (tester) async {
    await abrirValidar(tester, comFila());
    final carta = find.text('Mercado Exemplo');
    final antes = tester.getTopLeft(carta).dx;
    await tester.drag(carta, const Offset(90, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final dedo = await tester.startGesture(tester.getCenter(carta));
    await dedo.moveBy(const Offset(60, 0));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getTopLeft(carta).dx, greaterThan(antes + 30));
    await dedo.up();
    await assentar(tester);
  });

  testWidgets('dívida sugerida: confirma ligada; desmarcada, pede categoria',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);
    await tocar(tester, 'Pular');
    await tocar(tester, 'Pular');

    expect(find.text('18/12 · Inter · João Exemplo'), findsOneWidget);
    expect(find.text('Recebi dívida'), findsNWidgets(2));
    await tocar(tester, 'Dívida: Pai');
    expect(find.text('Escolha a categoria'), findsOneWidget);
    expect(podeConfirmar(tester), isFalse);

    await tocar(tester, 'Dívida: Pai');
    await tocar(tester, 'Confirmar');
    expect(servico.chamadas.skip(1), ['validar mb:c com dívida']);
  });

  testWidgets('última: sem Pular; depois dela, tudo validado', (tester) async {
    final servico = ServicoFalso(estado())
      ..pendentes.value = [pendente('a', 'Mercado Exemplo', -1, em: mercado)];
    await abrirValidar(tester, servico);
    expect(find.text('falta 1'), findsOneWidget);
    expect(find.text('Pular'), findsNothing);

    await tocar(tester, 'Confirmar');
    expect(find.text('Tudo validado'), findsOneWidget);
    expect(find.text('Não sei'), findsNothing);
  });

  testWidgets('Configurações › Banco mostra a entrada com pendência',
      (tester) async {
    await abrir(tester, comFila());
    expect(find.text('3 transações para validar'), findsOneWidget);
  });

  testWidgets('entrada: some sem pendência e conta as que esperam',
      (tester) async {
    final servico = ServicoFalso(estado());
    await abrir(tester, servico,
        tela: (s) => Scaffold(body: EntradaValidar(servico: s)));
    expect(find.text('Validar'), findsNothing);

    servico.pendentes.value = [pendente('a', 'X', -1)];
    await assentar(tester);
    expect(find.text('1 transação para validar'), findsOneWidget);

    servico.pendentes.value = comFila().pendentes.value;
    await assentar(tester);
    expect(find.text('3 transações para validar'), findsOneWidget);
    await tester.tap(find.text('Validar'));
    await assentar(tester);
    expect(find.text('Mercado Exemplo'), findsOneWidget);
  });
}
