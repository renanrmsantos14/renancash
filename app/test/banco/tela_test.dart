import 'package:budget/banco/banco.dart' hide banco;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'arnes_tela.dart';

const _avisoSemCarteira =
    'A carteira desta conta foi apagada no app. Marque de novo para criar a carteira e trazer as transações de volta.';
const _avisoReconectar =
    'O servidor recusou este aparelho. Digite a senha para conectar de novo.';

void main() {
  setUpAll(prepararApp);

  Future<void> tocar(WidgetTester tester, String texto) async {
    await tester.tap(find.text(texto));
    await assentar(tester);
  }

  bool marcada(WidgetTester tester, String id) => tester
      .widget<Checkbox>(find.descendant(
          of: find.byKey(ValueKey('conta-$id')),
          matching: find.byType(Checkbox)))
      .value!;

  testWidgets('1: sem conexão, conecta com a senha e mostra o erro',
      (tester) async {
    final servico = ServicoFalso(estado(conectado: false))
      ..erroDeParear = 'Senha incorreta';
    await abrir(tester, servico);

    await tocar(tester, 'Conectar');
    expect(servico.chamadas, isEmpty);

    await tester.enterText(find.byType(TextField), 'segredo');
    expect(
        tester.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
    await tester.pump();
    await tocar(tester, 'Conectar');

    expect(servico.pareamento, (
      endereco: enderecoPadrao,
      senha: 'segredo',
      nomeDoAparelho: 'Celular'
    ));
    expect(find.text('Senha incorreta'), findsOneWidget);
    expect(find.text('segredo'), findsOneWidget);

    servico.erroDeParear = null;
    await tocar(tester, 'Avançado');
    await tester.enterText(
        find.byType(TextField).last, 'https://outro.exemplo');
    await tocar(tester, 'Conectar');
    expect(servico.pareamento!.endereco, 'https://outro.exemplo');
    expect(find.text('segredo'), findsNothing);
    expect(find.text('Senha incorreta'), findsNothing);
  });

  testWidgets('2: marca duas contas, salva a lista completa e sincroniza',
      (tester) async {
    final servico = ServicoFalso(estado(
      contas: [
        contaJson('a', nome: 'Conta corrente'),
        contaJson('b', nome: 'Cartão', type: 'CREDIT'),
        contaJson('c', nome: 'Poupança'),
        contaJson('d', nome: 'Antiga', removida: true),
      ],
      ultima: DateTime(2026, 12, 24, 10, 32),
    ));
    await abrir(tester, servico);

    expect(find.text('Antiga'), findsNothing);
    expect(find.text('Nova'), findsNothing);
    final hoje = DateTime.now();
    final mes = hoje.month.toString().padLeft(2, '0');
    expect(find.text('Entram as transações a partir de 01/$mes/${hoje.year}.'),
        findsOneWidget);

    await tocar(tester, 'Salvar contas');
    expect(servico.chamadas, isEmpty);

    await tocar(tester, 'Conta corrente');
    await tocar(tester, 'Cartão');
    await tocar(tester, 'Salvar contas');

    expect(servico.chamadas, ['escolherContas', 'sincronizar']);
    expect(servico.contas,
        [(conta: 'a', carteira: null), (conta: 'b', carteira: null)]);
    expect(servico.data, DateTime(hoje.year, hoje.month));
  });

  testWidgets('2: erro ao salvar aparece e não sincroniza', (tester) async {
    final servico =
        ServicoFalso(estado(contas: [contaJson('a', nome: 'Conta corrente')]))
          ..erroDeEscolher = 'Conta desconhecida.';
    await abrir(tester, servico);

    await tocar(tester, 'Conta corrente');
    await tocar(tester, 'Salvar contas');

    expect(find.text('Conta desconhecida.'), findsOneWidget);
    expect(servico.chamadas, ['escolherContas']);
    expect(marcada(tester, 'a'), isTrue);
  });

  testWidgets('3: última leitura, sincronizar agora e último erro',
      (tester) async {
    final servico = ServicoFalso(estado(
      contas: [contaJson('a', nome: 'Conta corrente')],
      escolhidas: [escolhida('a', 'Conta corrente')],
      dataInicio: '2026-11-15',
      ultima: DateTime(2026, 12, 24, 10, 32),
      ultimoErro: 'Sem conexão com o servidor.',
    ));
    await abrir(tester, servico);

    expect(find.text('Última leitura: 24/12/2026 às 10:32'), findsOneWidget);
    expect(find.text('Sem conexão com o servidor.'), findsOneWidget);
    expect(find.text('Entram as transações a partir de 15/11/2026.'),
        findsOneWidget);
    expect(marcada(tester, 'a'), isTrue);
    expect(find.text('Salvar contas'), findsNothing);

    await tocar(tester, 'Sincronizar agora');
    expect(servico.chamadas, ['sincronizar']);

    servico.estado.value = estado(sincronizando: true);
    await assentar(tester);
    expect(find.text('Ainda não leu'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tocar(tester, 'Sincronizando…');
    expect(servico.chamadas, ['sincronizar']);
  });

  testWidgets('4: conta sem carteira fica desmarcada, com o aviso',
      (tester) async {
    final servico = ServicoFalso(estado(
      contas: [
        contaJson('a', nome: 'Conta corrente'),
        contaJson('b', nome: 'Cartão'),
      ],
      escolhidas: [
        escolhida('a', 'Conta corrente'),
        escolhida('b', 'Cartão'),
      ],
      semCarteira: {'b'},
    ));
    await abrir(tester, servico);

    expect(marcada(tester, 'a'), isTrue);
    expect(marcada(tester, 'b'), isFalse);
    expect(find.text(_avisoSemCarteira), findsOneWidget);

    await tocar(tester, 'Cartão');
    // Já era escolhida: volta para a própria carteira, sem perguntar.
    expect(find.text('Carteira nova'), findsNothing);
    await tocar(tester, 'Salvar contas');
    expect(servico.contas,
        [(conta: 'a', carteira: null), (conta: 'b', carteira: null)]);
  });

  testWidgets('5: conta nova continua uma carteira em real que já existe',
      (tester) async {
    final servico = ServicoFalso(estado(
      contas: [
        contaJson('a', nome: 'Conta corrente'),
        contaJson('n', nome: 'Cartão novo'),
      ],
      escolhidas: [escolhida('a', 'Conta corrente')],
    ));
    await database.createOrUpdateWallet(carteira('w-casa', 'Casa'));
    await database
        .createOrUpdateWallet(carteira('w-usd', 'Dólar', moeda: 'usd'));
    await abrir(tester, servico, carteiras: [
      carteira('w-casa', 'Casa'),
      carteira('w-usd', 'Dólar', moeda: 'usd'),
    ]);

    expect(find.text('Nova'), findsOneWidget);
    expect(marcada(tester, 'n'), isFalse);
    await tocar(tester, 'Cartão novo');
    expect(find.text('Carteira nova'), findsOneWidget);

    await tocar(tester, 'Carteira nova');
    await tocar(tester, 'Continua a carteira…');
    expect(find.text('Dólar'), findsNothing);
    await tocar(tester, 'Casa');
    expect(find.text('Continua a carteira Casa'), findsOneWidget);

    await tocar(tester, 'Salvar contas');
    expect(servico.contas,
        [(conta: 'a', carteira: null), (conta: 'n', carteira: 'w-casa')]);

    // Fecha as consultas do seletor de carteira antes de o teste acabar.
    await tester.pumpWidget(const SizedBox());
    await assentar(tester);
  });

  testWidgets('conta desconectada continua na lista enviada, sem caixa',
      (tester) async {
    final servico = ServicoFalso(estado(
      contas: [
        contaJson('velha', nome: 'Conta antiga', removida: true),
        contaJson('n', nome: 'Conta religada'),
      ],
      escolhidas: [escolhida('velha', 'Conta antiga')],
    ));
    await abrir(tester, servico);

    expect(find.text('Desconectada no banco'), findsOneWidget);
    expect(find.byType(Checkbox), findsOneWidget);
    await tocar(tester, 'Conta religada');
    await tocar(tester, 'Salvar contas');
    expect(servico.contas,
        [(conta: 'n', carteira: null), (conta: 'velha', carteira: null)]);
  });

  testWidgets('6: reconectar pede a senha e mantém as contas visíveis',
      (tester) async {
    final servico = ServicoFalso(estado(
      contas: [contaJson('a', nome: 'Conta corrente')],
      escolhidas: [escolhida('a', 'Conta corrente')],
      reconectar: true,
      ultimoErro: 'O servidor recusou o token.',
    ));
    await abrir(tester, servico);

    expect(find.text(_avisoReconectar), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Conta corrente'), findsOneWidget);
    expect(find.text('Sincronizar agora'), findsNothing);

    await tester.enterText(find.byType(TextField), 'segredo');
    await tester.pump();
    await tocar(tester, 'Conectar');
    expect(servico.chamadas, ['parear']);
  });

  testWidgets('7: desconectar só depois de confirmar', (tester) async {
    final servico = ServicoFalso(estado());
    await abrir(tester, servico);

    await tocar(tester, 'Desconectar');
    expect(find.text('As transações que já entraram continuam no app.'),
        findsOneWidget);
    await tocar(tester, 'Cancelar');
    expect(servico.chamadas, isEmpty);

    // Tocar fora também não desconecta.
    await tocar(tester, 'Desconectar');
    await tester.tapAt(const Offset(5, 5));
    await assentar(tester);
    expect(servico.chamadas, isEmpty);

    await tocar(tester, 'Desconectar');
    await tester.tap(find.text('Desconectar').last);
    await assentar(tester);
    expect(servico.chamadas, ['desconectar']);
  });

  testWidgets('voltar com alteração não salva pergunta antes', (tester) async {
    final servico =
        ServicoFalso(estado(contas: [contaJson('a', nome: 'Conta corrente')]));
    await abrir(tester, servico);
    await tocar(tester, 'Conta corrente');

    await tester.binding.handlePopRoute();
    await assentar(tester);
    expect(find.text('Descartar alterações?'), findsOneWidget);
    await tocar(tester, 'Cancelar');
    expect(marcada(tester, 'a'), isTrue);

    await tester.binding.handlePopRoute();
    await assentar(tester);
    await tocar(tester, 'Descartar');
    expect(find.text('início'), findsOneWidget);
    expect(servico.chamadas, isEmpty);
  });

  testWidgets('voltar sem alteração sai direto', (tester) async {
    await abrir(tester, ServicoFalso(estado()));
    await tester.binding.handlePopRoute();
    await assentar(tester);
    expect(find.text('início'), findsOneWidget);
  });

  testWidgets('lista vazia do servidor', (tester) async {
    await abrir(tester, ServicoFalso(estado()));
    expect(
        find.text(
            'O servidor não tem contas. Conecte o banco no painel do servidor.'),
        findsOneWidget);
    expect(find.text('Salvar contas'), findsNothing);
  });

  for (final escuro in [false, true]) {
    testWidgets(
        'nome nulo e nome de 60 caracteres não estouram (${escuro ? 'escuro' : 'claro'})',
        (tester) async {
      final longo = 'Conta corrente de movimentação ${'X' * 29}';
      expect(longo.length, 60);
      await abrir(
        tester,
        ServicoFalso(estado(
          contas: [contaJson('a'), contaJson('b', nome: longo)],
          escolhidas: [escolhida('z', 'Outra')],
        )),
        escuro: escuro,
        tamanho: const Size(320, 1600),
      );
      expect(find.text('Conta sem nome'), findsOneWidget);
      expect(find.text(longo), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
