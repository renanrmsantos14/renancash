import 'dart:async';

import 'package:budget/banco/tela_validar.dart';
import 'package:budget/banco/validar.dart' show Pendente;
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

  final principal = find.byWidgetPredicate((w) => w is Botao && w.principal);
  Future<void> confirmar(WidgetTester tester) async {
    await tester.tap(principal);
    await assentar(tester);
  }

  bool podeConfirmar(WidgetTester tester) =>
      tester.widget<Botao>(principal).aoTocar != null;

  testWidgets('mostra uma por vez, a mais nova primeiro, e relê a fila',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);

    expect(servico.chamadas, ['atualizarPendentes']);
    expect(find.text('Mercado Exemplo'), findsOneWidget);
    expect(find.text('20/12 · Inter'), findsOneWidget);
    expect(find.text('1 de 3'), findsOneWidget);
    expect(find.text('LOJA DESCONHECIDA'), findsNothing);
    expect(find.text('Mercado'), findsOneWidget);
    expect(find.text('Confirmar · Mercado'), findsOneWidget);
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
    expect(find.text('2 de 3'), findsOneWidget);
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
    await confirmar(tester);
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
    expect(find.text('1 de 3'), findsOneWidget);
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

    await confirmar(tester);

    expect(servico.chamadas.skip(1), ['validar mb:a']);
    expect(find.text('LOJA DESCONHECIDA'), findsOneWidget);
    expect(find.text('2 de 3'), findsOneWidget);
  });

  testWidgets('sem categoria: não há o que confirmar; tocar na categoria grava',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);
    await tocar(tester, 'Deixar para depois');

    expect(find.text('LOJA DESCONHECIDA'), findsOneWidget);
    expect(find.text('Gasto com o quê?'), findsOneWidget);
    expect(principal, findsNothing);
    await tocar(tester, 'Almoço');

    expect(servico.chamadas.skip(1), ['validar mb:b em almoco']);
    expect(find.text('PIX RECEBIDO'), findsOneWidget);
  });

  testWidgets('tocar na categoria que já veio grava sem trocar',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);
    await tocar(tester, 'Mercado');
    expect(servico.chamadas.skip(1), ['validar mb:a']);
  });

  testWidgets('empréstimo: escolhe a pessoa na hora, da lista ou a do Pix',
      (tester) async {
    Pendente pix(String id) => pendente(id, 'PIX ENVIADO', -200,
        pessoa: 'Carlos Teste', emprestimos: ['Mãe'], atalhos: atalhos);
    final servico = ServicoFalso(estado())
      ..pendentes.value = [pix('x'), pix('y')];
    await abrirValidar(tester, servico);
    expect(find.text('Com quem?'), findsNothing);

    await tocar(tester, 'Empréstimo');
    expect(find.text('Gasto com o quê?'), findsNothing);
    expect(find.text('novo'), findsOneWidget);
    expect(find.text('Outra pessoa'), findsOneWidget);
    expect(principal, findsNothing);
    await tocar(tester, 'Mãe');
    expect(servico.chamadas.skip(1), ['emprestar mb:x Mãe']);

    // A carta seguinte volta para a aba do gasto.
    expect(find.text('Gasto com o quê?'), findsOneWidget);
    await tocar(tester, 'Empréstimo');
    await tocar(tester, 'Carlos Teste');
    expect(servico.chamadas.last, 'emprestar mb:y novo: Carlos Teste');
    expect(find.text('Tudo validado'), findsOneWidget);
  });

  testWidgets('gravou: o aviso desfaz e a transação volta', (tester) async {
    final servico = comFila();
    await abrir(tester, servico,
        tamanho: const Size(412, 915),
        tela: (s) => Stack(children: [
              TelaValidar(servico: s),
              GlobalSnackbar(key: snackbarKey),
            ]));
    await confirmar(tester);
    expect(find.text('LOJA DESCONHECIDA'), findsOneWidget);

    await tester.tap(find.text('Toque para desfazer'));
    await assentar(tester);
    expect(servico.chamadas.skip(1), ['validar mb:a', 'desfazer mb:a']);
    expect(find.text('Mercado Exemplo'), findsOneWidget);
    expect(find.text('1 de 3'), findsOneWidget);
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  });

  testWidgets('chegou transação nova no meio: a carta da vez não troca',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);

    servico.pendentes.value = [
      pendente('nova', 'Chegou Agora', -1),
      ...servico.pendentes.value,
    ];
    await assentar(tester);
    expect(find.text('Mercado Exemplo'), findsOneWidget);

    await confirmar(tester);
    expect(servico.chamadas.last, 'validar mb:a');
  });

  testWidgets('não sei tira da fila e passa para a próxima', (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);

    await tocar(tester, 'Não sei');

    expect(servico.chamadas.skip(1), ['naoSei mb:a']);
    expect(find.text('LOJA DESCONHECIDA'), findsOneWidget);
  });

  testWidgets('não conta tira da fila; com devolução, pergunta das duas',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);
    expect(find.text('Reembolso'), findsNothing);
    await tocar(tester, 'Não conta');
    expect(find.text('Fica fora das contas'), findsOneWidget);
    expect(servico.chamadas, ['atualizarPendentes']);
    await confirmar(tester);
    expect(servico.chamadas.skip(1), ['naoConta mb:a']);

    servico.devolucao = servico.pendentes.value.last.transacao;
    await tocar(tester, 'Não conta');
    await confirmar(tester);
    expect(find.text('Um anula o outro?'), findsOneWidget);
    expect(servico.chamadas.length, 2);
    await tocar(tester, 'Os dois não contam');
    expect(servico.chamadas.last, 'naoConta mb:b e mb:c');
    expect(find.text('Tudo validado'), findsOneWidget);
  });

  testWidgets('devolução sugerida: dá para marcar só uma', (tester) async {
    final servico = comFila();
    servico.devolucao = servico.pendentes.value.last.transacao;
    await abrirValidar(tester, servico);
    await tocar(tester, 'Não conta');
    await confirmar(tester);
    await tocar(tester, 'Só este');
    expect(servico.chamadas.last, 'naoConta mb:a');
  });

  testWidgets('pular dá a volta e não grava nada', (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);

    await tocar(tester, 'Deixar para depois');
    await tocar(tester, 'Deixar para depois');
    expect(find.text('PIX RECEBIDO'), findsOneWidget);
    await tocar(tester, 'Deixar para depois');

    expect(find.text('Mercado Exemplo'), findsOneWidget);
    expect(servico.chamadas, ['atualizarPendentes']);
  });

  testWidgets('dar a volta traz outra carta, nunca a que acabou de sair',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);
    // Confirma a primeira e pula as outras duas: volta para a segunda.
    await confirmar(tester);
    await tocar(tester, 'Deixar para depois');
    expect(find.text('18/12 · Inter · João Exemplo'), findsOneWidget);

    await tocar(tester, 'Deixar para depois');
    expect(find.text('19/12 · Inter').hitTestable(), findsOneWidget);
    await tocar(tester, 'Deixar para depois');
    expect(find.text('18/12 · Inter · João Exemplo').hitTestable(),
        findsOneWidget);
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

  testWidgets('empréstimo sugerido: abre na aba dele, já com a pessoa',
      (tester) async {
    final servico = comFila();
    await abrirValidar(tester, servico);
    await tocar(tester, 'Deixar para depois');
    await tocar(tester, 'Deixar para depois');

    expect(find.text('18/12 · Inter · João Exemplo'), findsOneWidget);
    expect(find.text('Com quem?'), findsOneWidget);
    expect(find.text('Confirmar · Pai'), findsOneWidget);
    // Na outra aba a sugestão não vale: é preciso escolher a categoria.
    await tocar(tester, 'Ganho');
    expect(principal, findsNothing);

    await tocar(tester, 'Empréstimo');
    await confirmar(tester);
    expect(servico.chamadas.skip(1), ['emprestar mb:c Pai']);
  });

  testWidgets('última: sem deixar para depois; depois dela, tudo validado',
      (tester) async {
    final servico = ServicoFalso(estado())
      ..pendentes.value = [pendente('a', 'Mercado Exemplo', -1, em: mercado)];
    await abrirValidar(tester, servico);
    expect(find.text('1 de 1'), findsOneWidget);
    expect(find.text('Deixar para depois'), findsNothing);

    await confirmar(tester);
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
