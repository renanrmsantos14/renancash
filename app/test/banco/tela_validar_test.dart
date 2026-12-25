import 'package:budget/banco/tela_validar.dart';
import 'package:budget/widgets/button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'arnes_tela.dart';

void main() {
  setUpAll(prepararApp);

  final mercado = categoria('mercado', 'Mercado');
  final recebi = categoria('recebi', 'Recebi dívida');
  ServicoFalso comFila() => ServicoFalso(estado())
    ..pendentes.value = [
      pendente('a', 'Mercado Exemplo', -84.9, em: mercado),
      pendente('b', 'LOJA DESCONHECIDA', -35, dia: 19),
      pendente('c', 'PIX RECEBIDO', 50,
          dia: 18, divida: 'Pai', categoriaDaDivida: recebi),
    ];
  Future<void> abrirValidar(WidgetTester tester, ServicoFalso servico) =>
      abrir(tester, servico, tela: (s) => TelaValidar(servico: s));
  Finder noCartao(String id, Finder dentro) => find.descendant(
      of: find.byKey(ValueKey('validar-mb:$id')), matching: dentro);
  bool podeConfirmar(WidgetTester tester, String id) => !tester
      .widget<Button>(noCartao(id, find.widgetWithText(Button, 'Confirmar')))
      .disabled;

  testWidgets('mostra cada pendente e relê a fila ao abrir', (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);

    expect(servico.chamadas, ['atualizarPendentes']);
    expect(find.text('20/12 · Inter · Mercado'), findsOneWidget);
    expect(find.text('19/12 · Inter · Sem categoria'), findsOneWidget);
    expect(find.text('18/12 · Inter · Recebi dívida'), findsOneWidget);
    expect(find.text('Dívida: Pai'), findsOneWidget);
    expect(find.text('Tudo validado'), findsNothing);
  });

  testWidgets('confirmar: só com categoria; sem categoria o botão não age',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);

    expect(podeConfirmar(tester, 'a'), isTrue);
    expect(podeConfirmar(tester, 'b'), isFalse);
    await tester.tap(noCartao('b', find.text('Confirmar')));
    await tester.tap(noCartao('a', find.text('Confirmar')));
    await assentar(tester);

    expect(servico.chamadas.skip(1), ['validar mb:a sem dívida']);
    expect(find.text('Mercado Exemplo'), findsNothing);
  });

  testWidgets('não sei tira da fila', (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);

    await tester.tap(noCartao('b', find.text('Não sei')));
    await assentar(tester);

    expect(servico.chamadas.skip(1), ['naoSei mb:b']);
    expect(find.text('LOJA DESCONHECIDA'), findsNothing);
  });

  testWidgets('dívida sugerida: confirma ligada; desmarcada, pede categoria',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);
    expect(podeConfirmar(tester, 'c'), isTrue);

    await tester.tap(find.text('Dívida: Pai'));
    await assentar(tester);
    expect(find.text('18/12 · Inter · Sem categoria'), findsOneWidget);
    expect(podeConfirmar(tester, 'c'), isFalse);

    await tester.tap(find.text('Dívida: Pai'));
    await assentar(tester);
    await tester.tap(noCartao('c', find.text('Confirmar')));
    await assentar(tester);
    expect(servico.chamadas.skip(1), ['validar mb:c com dívida']);
  });

  testWidgets('Configurações › Banco mostra a entrada com pendência',
      (tester) async {
    await abrir(tester, comFila());
    expect(find.text('3 transações para validar'), findsOneWidget);
  });

  testWidgets('fila vazia', (tester) async {
    await abrirValidar(tester, ServicoFalso(estado()));
    expect(find.text('Tudo validado'), findsOneWidget);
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
