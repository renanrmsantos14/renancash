import 'package:budget/banco/tela_validar.dart';
import 'package:budget/widgets/button.dart';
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

  bool podeConfirmar(WidgetTester tester) => !tester
      .widgetList<Button>(find.byType(Button))
      .firstWhere((b) =>
          b.label.startsWith('Confirmar') || b.label == 'Escolha a categoria')
      .disabled;

  testWidgets('mostra uma por vez, a mais nova primeiro, e relê a fila',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);

    expect(servico.chamadas, ['atualizarPendentes']);
    expect(find.text('Mercado Exemplo'), findsOneWidget);
    expect(find.text('20/12 · Inter'), findsOneWidget);
    expect(find.text('faltam 3'), findsOneWidget);
    // As outras esperam em "A seguir", sem os botões.
    expect(find.text('A seguir'), findsOneWidget);
    expect(find.byKey(const ValueKey('seguir-mb:b')), findsOneWidget);
    expect(find.byKey(const ValueKey('validar-mb:a')), findsOneWidget);
    expect(find.text('Confirmar · Mercado'), findsOneWidget);
    expect(find.text('Tudo validado'), findsNothing);
  });

  testWidgets('confirmar passa para a próxima', (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);

    await tocar(tester, 'Confirmar · Mercado');

    expect(servico.chamadas.skip(1), ['validar mb:a sem dívida']);
    expect(find.byKey(const ValueKey('validar-mb:b')), findsOneWidget);
    expect(find.text('faltam 2'), findsOneWidget);
  });

  testWidgets('sem categoria: não confirma; atalho troca a categoria',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);
    await tocar(tester, 'Pular');

    expect(find.byKey(const ValueKey('validar-mb:b')), findsOneWidget);
    expect(podeConfirmar(tester), isFalse);
    await tocar(tester, 'Escolha a categoria');
    await tocar(tester, 'Almoço');

    expect(servico.chamadas.skip(1), ['categorizar mb:b almoco']);
  });

  testWidgets('não sei tira da fila e passa para a próxima', (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);

    await tocar(tester, 'Não sei');

    expect(servico.chamadas.skip(1), ['naoSei mb:a']);
    expect(find.byKey(const ValueKey('validar-mb:b')), findsOneWidget);
  });

  testWidgets('pular dá a volta e não grava nada', (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);

    await tocar(tester, 'Pular');
    await tocar(tester, 'Pular');
    expect(find.byKey(const ValueKey('validar-mb:c')), findsOneWidget);
    await tocar(tester, 'Pular');

    expect(find.byKey(const ValueKey('validar-mb:a')), findsOneWidget);
    expect(servico.chamadas, ['atualizarPendentes']);
  });

  testWidgets('tocar numa de "A seguir" traz ela para a vez', (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);

    await tester.tap(find.byKey(const ValueKey('seguir-mb:c')));
    await assentar(tester);

    expect(find.byKey(const ValueKey('validar-mb:c')), findsOneWidget);
    expect(find.byKey(const ValueKey('seguir-mb:a')), findsOneWidget);
    await tocar(tester, 'Confirmar · Recebi dívida');
    expect(servico.chamadas.skip(1), ['validar mb:c com dívida']);
    expect(find.byKey(const ValueKey('validar-mb:a')), findsOneWidget);
  });

  testWidgets('dívida sugerida: confirma ligada; desmarcada, pede categoria',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);
    await tocar(tester, 'Pular');
    await tocar(tester, 'Pular');

    expect(find.text('18/12 · Inter · João Exemplo'), findsOneWidget);
    expect(find.text('Confirmar · Recebi dívida'), findsOneWidget);
    await tocar(tester, 'Dívida: Pai');
    expect(find.text('Escolha a categoria'), findsOneWidget);
    expect(podeConfirmar(tester), isFalse);

    await tocar(tester, 'Dívida: Pai');
    await tocar(tester, 'Confirmar · Recebi dívida');
    expect(servico.chamadas.skip(1), ['validar mb:c com dívida']);
  });

  testWidgets('última: sem Pular; depois dela, tudo validado', (tester) async {
    final servico = ServicoFalso(estado())
      ..pendentes.value = [pendente('a', 'Mercado Exemplo', -1, em: mercado)];
    await abrirValidar(tester, servico);
    expect(find.text('falta 1'), findsOneWidget);
    expect(find.text('Pular'), findsNothing);

    await tocar(tester, 'Confirmar · Mercado');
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
