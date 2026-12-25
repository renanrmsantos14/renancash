import 'package:budget/banco/banco.dart' hide banco;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'arnes_tela.dart';

const _avisoSemCarteira =
    'A carteira desta conta foi apagada ou deixou de estar em real. Marque de novo para criar a carteira e trazer as transações de volta.';
const _avisoReconectar =
    'O servidor recusou este aparelho. Digite a senha do servidor.';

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

    await tester.enterText(find.byType(TextField).first, 'segredo');
    expect(tester.widget<TextField>(find.byType(TextField).first).obscureText,
        isTrue);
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

  testWidgets('2: marca duas contas, salva as marcadas e sincroniza',
      (tester) async {
    final contas = [
      contaJson('a', nome: 'Conta corrente'),
      contaJson('b', nome: 'Cartão', type: 'CREDIT'),
      contaJson('c', nome: 'Poupança'),
      contaJson('d', nome: 'Antiga', removida: true),
    ];
    final salvas = [
      escolhida('a', 'Conta corrente'),
      escolhida('b', 'Cartão', type: 'CREDIT'),
    ];
    final servico = ServicoFalso(estado(
      contas: contas,
      ultima: DateTime(2026, 12, 24, 10, 32),
    ))
      ..depoisDeEscolher = estado(contas: contas, escolhidas: salvas);
    await abrir(tester, servico);
    expect(servico.conferencias, 1);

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
    expect(find.text('Salvar contas'), findsNothing);

    // Salvo, o que vale é o estado: a marca feita na tela não segura a conta que ficou sem carteira.
    servico.estado.value =
        estado(contas: contas, escolhidas: salvas, semCarteira: {'b'});
    await assentar(tester);
    expect(marcada(tester, 'b'), isFalse);
    expect(find.text(_avisoSemCarteira), findsOneWidget);
  });

  testWidgets('2: a data escolhida é a que vai', (tester) async {
    final servico = ServicoFalso(estado(
      contas: [contaJson('a', nome: 'Conta corrente')],
      escolhidas: [escolhida('a', 'Conta corrente')],
      dataInicio: '2026-11-15',
    ));
    await abrir(tester, servico);

    await tocar(tester, 'Começar em');
    await tocar(tester, '20');
    await tocar(tester, 'OK');
    expect(find.text('Entram as transações a partir de 20/11/2026.'),
        findsOneWidget);
    await tocar(tester, 'Salvar contas');
    expect(servico.data, DateTime(2026, 11, 20));
  });

  testWidgets('2: durante a leitura não dá para salvar', (tester) async {
    final servico = ServicoFalso(estado(
      contas: [contaJson('a', nome: 'Conta corrente')],
      sincronizando: true,
    ));
    await abrir(tester, servico);

    await tocar(tester, 'Conta corrente');
    await tocar(tester, 'Salvar contas');
    expect(servico.chamadas, isEmpty);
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
    expect(find.text('Nenhuma leitura ainda'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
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
    expect(find.text(_avisoSemCarteira), findsNothing);
    // A própria carteira é o padrão. Dá para escolher outra: a dela pode ter ido para outra moeda.
    expect(find.text('Carteira nova'), findsOneWidget);
    await tocar(tester, 'Salvar contas');
    expect(servico.contas,
        [(conta: 'a', carteira: null), (conta: 'b', carteira: null)]);
  });

  testWidgets('4: conta sem carteira não vai na lista ao salvar outra mudança',
      (tester) async {
    final servico = ServicoFalso(estado(
      contas: [
        contaJson('a', nome: 'Conta corrente'),
        contaJson('b', nome: 'Cartão'),
        contaJson('n', nome: 'Poupança'),
      ],
      escolhidas: [
        escolhida('a', 'Conta corrente'),
        escolhida('b', 'Cartão'),
      ],
      semCarteira: {'b'},
    ));
    await abrir(tester, servico);

    await tocar(tester, 'Poupança');
    await tocar(tester, 'Salvar contas');
    // O serviço mantém a parada sozinho: mandá-la seria pedir a carteira de volta.
    expect(servico.contas,
        [(conta: 'a', carteira: null), (conta: 'n', carteira: null)]);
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

    // Voltar atrás desfaz a escolha.
    await tocar(tester, 'Continua a carteira Casa');
    await tocar(tester, 'Carteira nova');
    expect(find.text('Continua a carteira Casa'), findsNothing);
    await tocar(tester, 'Carteira nova');
    await tocar(tester, 'Continua a carteira…');
    await tocar(tester, 'Casa');

    await tocar(tester, 'Salvar contas');
    expect(servico.contas,
        [(conta: 'a', carteira: null), (conta: 'n', carteira: 'w-casa')]);

    // Fecha as consultas do seletor de carteira antes de o teste acabar.
    await tester.pumpWidget(const SizedBox());
    await assentar(tester);
  });

  testWidgets('conta desconectada aparece sem caixa e não vai na lista',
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
    // O serviço a mantém sozinho.
    expect(servico.contas, [(conta: 'n', carteira: null)]);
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
    expect(find.text('Senha do servidor'), findsOneWidget);
    expect(find.text('Conta corrente'), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
    expect(find.text('Sincronizar agora'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'segredo');
    await tester.pump();
    await tocar(tester, 'Conectar');
    expect(servico.chamadas, ['parear']);
  });

  testWidgets('7: desconectar só depois de confirmar', (tester) async {
    final servico = ServicoFalso(estado());
    await abrir(tester, servico);

    await tocar(tester, 'Desconectar');
    expect(
      find.text(
          'As transações que já entraram continuam no app. No servidor, o acesso deste aparelho vale até ser revogado no painel.'),
      findsOneWidget,
    );
    await tocar(tester, 'Cancelar');
    expect(servico.chamadas, isEmpty);

    // Tocar fora também não desconecta.
    await tocar(tester, 'Desconectar');
    await tester.tapAt(const Offset(5, 5));
    await assentar(tester);
    expect(servico.chamadas, isEmpty);

    servico.erroDeDesconectar = 'Não deu para gravar no aparelho.';
    await tocar(tester, 'Desconectar');
    await tester.tap(find.text('Desconectar').last);
    await assentar(tester);
    expect(servico.chamadas, ['desconectar']);
    // Sem contas na tela, o erro aparece do mesmo jeito.
    expect(find.text('Não deu para gravar no aparelho.'), findsOneWidget);
  });

  testWidgets('voltar com alteração não salva pergunta antes', (tester) async {
    final servico =
        ServicoFalso(estado(contas: [contaJson('a', nome: 'Conta corrente')]));
    await abrir(tester, servico);
    await tocar(tester, 'Conta corrente');

    await tester.binding.handlePopRoute();
    await assentar(tester);
    // O aviso é o do Cashew; sem as traduções carregadas, o teste vê as chaves dos textos.
    expect(find.text('discard-changes'), findsOneWidget);
    await tocar(tester, 'cancel');
    expect(marcada(tester, 'a'), isTrue);

    await tester.binding.handlePopRoute();
    await assentar(tester);
    await tocar(tester, 'discard');
    expect(find.text('início'), findsOneWidget);
    expect(servico.chamadas, isEmpty);
  });

  testWidgets('voltar sem alteração sai direto', (tester) async {
    await abrir(tester, ServicoFalso(estado()));
    await tester.binding.handlePopRoute();
    await assentar(tester);
    expect(find.text('início'), findsOneWidget);
  });

  testWidgets('procurar atualização: conectado ou não, com a versão instalada',
      (tester) async {
    packageInfoGlobal = PackageInfo(
        appName: 'RenanCash 2',
        packageName: 'br.renan.renancash2',
        version: '5.4.3',
        buildNumber: '1011');
    addTearDown(() => packageInfoGlobal = null);
    for (final conectado in [false, true]) {
      await abrir(tester, ServicoFalso(estado(conectado: conectado)));
      expect(find.text('Procurar atualização'), findsOneWidget);
      expect(find.text('Importar do backup do Cashew'), findsOneWidget);
      expect(find.text('Versão 5.4.3 (1011)'), findsOneWidget);
    }
  });

  testWidgets('lista vazia do servidor', (tester) async {
    await abrir(tester, ServicoFalso(estado()));
    expect(find.text('Sem contas no servidor'), findsOneWidget);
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
