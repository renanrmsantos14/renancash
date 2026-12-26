/// O mínimo para os componentes do Cashew renderizarem em teste, e um serviço do banco de mentira.
library;

import 'package:banco_nucleo/banco_nucleo.dart';
import 'package:budget/banco/banco.dart' hide banco;
import 'package:budget/banco/dados.dart';
import 'package:budget/banco/tela.dart';
import 'package:budget/banco/validar.dart';
import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/settings.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ServicoFalso implements ServicoBanco {
  ServicoFalso(EstadoBanco inicial) : estado = ValueNotifier(inicial);

  @override
  final ValueNotifier<EstadoBanco> estado;

  /// Nomes dos métodos chamados, na ordem.
  final chamadas = <String>[];
  String? erroDeParear;
  String? erroDeEscolher;
  String? erroDeDesconectar;
  ({String endereco, String senha, String nomeDoAparelho})? pareamento;
  List<EscolhaDeConta>? contas;
  DateTime? data;

  @override
  Future<String?> parear({
    required String endereco,
    required String senha,
    required String nomeDoAparelho,
  }) async {
    chamadas.add('parear');
    pareamento =
        (endereco: endereco, senha: senha, nomeDoAparelho: nomeDoAparelho);
    return erroDeParear;
  }

  /// Só conta as chamadas: a tela chama sempre ao abrir.
  int conferencias = 0;

  @override
  Future<String?> conferirCarteiras() async {
    conferencias++;
    return null;
  }

  /// O estado que o serviço de verdade publicaria depois de salvar. Sem ele, o estado não muda.
  EstadoBanco? depoisDeEscolher;

  @override
  Future<String?> escolherContas({
    required List<EscolhaDeConta> contas,
    required DateTime dataInicio,
  }) async {
    chamadas.add('escolherContas');
    this.contas = contas;
    data = dataInicio;
    if (erroDeEscolher == null && depoisDeEscolher != null) {
      estado.value = depoisDeEscolher!;
    }
    return erroDeEscolher;
  }

  @override
  Future<void> sincronizar() async => chamadas.add('sincronizar');

  @override
  Future<void> sincronizarAoVoltar() async => chamadas.add('aoVoltar');

  @override
  Future<String?> desconectar() async {
    chamadas.add('desconectar');
    return erroDeDesconectar;
  }

  @override
  Future<String?> esquecerTudo() async => null;

  @override
  final ValueNotifier<List<Pendente>> pendentes = ValueNotifier(const []);

  String? erroDeValidar;
  String? erroDeLer;

  /// Segura a leitura da fila, para ver a tela enquanto espera.
  Future<void>? leitura;

  /// Segura a gravação, como quando o banco ainda está lendo.
  Future<void>? gravacao;

  void _tirar(Pendente p) => pendentes.value = [...pendentes.value]..remove(p);

  @override
  Future<String?> atualizarPendentes() async {
    chamadas.add('atualizarPendentes');
    await leitura;
    return erroDeLer;
  }

  @override
  Future<String?> validar(Pendente p, {TransactionCategory? categoria}) async {
    chamadas.add(
        'validar ${p.chave}${categoria == null ? '' : ' em ${categoria.categoryPk}'}');
    await gravacao;
    if (erroDeValidar != null) return erroDeValidar;
    _tirar(p);
    return null;
  }

  @override
  Future<String?> emprestar(Pendente p,
      {Objective? emprestimo, String? nome}) async {
    chamadas.add(
        'emprestar ${p.chave} ${emprestimo?.objectivePk ?? 'novo: $nome'}');
    await gravacao;
    if (erroDeValidar != null) return erroDeValidar;
    _tirar(p);
    return null;
  }

  @override
  Future<String?> desfazer(Pendente p,
      {Transaction? par, bool parNaFila = false}) async {
    chamadas.add('desfazer ${p.chave}');
    pendentes.value = [p, ...pendentes.value];
    return null;
  }

  @override
  Future<String?> naoSei(Pendente p) async {
    chamadas.add('naoSei ${p.chave}');
    _tirar(p);
    return null;
  }

  /// O que o serviço sugere como a outra ponta de um Pix devolvido.
  Transaction? devolucao;

  @override
  Future<Transaction?> devolucaoProvavel(Transaction t) async => devolucao;

  void _tirarChaves(List<String?> chaves) => pendentes.value = [
        for (final p in pendentes.value)
          if (!chaves.contains(p.chave)) p,
      ];

  @override
  Future<String?> naoConta(String chave, {String? par}) async {
    chamadas.add('naoConta $chave${par == null ? '' : ' e $par'}');
    _tirarChaves([chave, par]);
    return null;
  }

  @override
  Future<String?> abater(String chave, String gasto) async {
    chamadas.add('abater $chave de $gasto');
    _tirarChaves([chave]);
    return null;
  }

  @override
  Future<String?> voltarAContar(String chave) async {
    chamadas.add('voltarAContar $chave');
    return null;
  }

  @override
  Future<String?> categorizar(Pendente p, TransactionCategory c) async {
    chamadas.add('categorizar ${p.chave} ${c.categoryPk}');
    return null;
  }
}

TransactionCategory categoria(String pk, String nome,
        {String? principal, String icone = 'groceries.png', String? cor}) =>
    TransactionCategory(
      categoryPk: pk,
      name: nome,
      dateCreated: DateTime(2026),
      order: 0,
      income: false,
      iconName: icone,
      colour: cor,
      mainCategoryPk: principal,
    );

Pendente pendente(
  String id,
  String nome,
  double valor, {
  int dia = 20,
  String carteira = 'Inter',
  TransactionCategory? em,
  String? divida,
  TransactionCategory? categoriaDaDivida,
  String? pessoa,
  List<TransactionCategory> atalhos = const [],
  List<String> emprestimos = const [],
}) =>
    Pendente(
      transacao: Transaction(
        transactionPk: 'mb:$id',
        name: nome,
        amount: valor,
        note: '',
        categoryFk: em?.categoryPk ?? categoriaAClassificar,
        walletFk: 'mb:conta',
        dateCreated: DateTime(2026, 12, dia, 12),
        income: valor > 0,
        paid: true,
        skipPaid: false,
      ),
      carteira: carteira,
      pessoa: pessoa,
      atalhos: atalhos,
      categoria: em,
      divida: divida == null ? null : emprestimo(divida),
      emprestimos: [
        if (divida != null) emprestimo(divida),
        for (final nome in emprestimos) emprestimo(nome),
      ],
      categoriaDaDivida: categoriaDaDivida,
    );

/// Empréstimo aberto com a pessoa; a chave é o próprio nome.
Objective emprestimo(String nome) => Objective(
      objectivePk: nome,
      type: ObjectiveType.loan,
      name: nome,
      amount: 0,
      order: 0,
      dateCreated: DateTime(2026),
      income: false,
      pinned: true,
      archived: false,
      walletFk: '0',
    );

Map<String, dynamic> contaJson(
  String id, {
  String? nome,
  String type = 'BANK',
  bool removida = false,
}) =>
    {
      'id': id,
      'type': type,
      'subtype': null,
      'name': nome,
      'bank': 'Banco Teste',
      'balance': 10,
      'removida': removida ? 1 : 0,
    };

ContaEscolhida escolhida(String id, String nome, {String type = 'BANK'}) =>
    ContaEscolhida(
      id: id,
      carteira: carteiraDaConta(id),
      type: type,
      name: nome,
      bank: 'Banco Teste',
    );

EstadoBanco estado({
  bool conectado = true,
  List<Map<String, dynamic>> contas = const [],
  List<ContaEscolhida> escolhidas = const [],
  Set<String> semCarteira = const {},
  String? dataInicio,
  DateTime? ultima,
  String? ultimoErro,
  bool reconectar = false,
  bool sincronizando = false,
}) =>
    EstadoBanco.deDados(
      DadosBanco(
        token: conectado ? 'mb_token-de-teste' : null,
        contas: contas,
        escolhidas: escolhidas,
        semCarteira: semCarteira,
        dataInicio: dataInicio,
        ultimaSincronizacao: ultima,
      ),
      ultimoErro: ultimoErro,
      reconectar: reconectar,
      sincronizando: sincronizando,
    );

Future<void> prepararApp() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  sharedPreferences = await SharedPreferences.getInstance();
  appStateSettings = await getDefaultPreferences();
  database = FinanceDatabase(NativeDatabase.memory());
  // Sem resposta de mentira, a pergunta do modelo do aparelho nunca volta dentro do relógio falso dos testes.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('dev.fluttercommunity.plus/device_info'),
    (_) async => null,
  );
}

TransactionWallet carteira(String pk, String nome, {String moeda = 'brl'}) =>
    TransactionWallet(
      walletPk: pk,
      name: nome,
      dateCreated: DateTime(2026),
      order: 0,
      currency: moeda,
      decimals: 2,
    );

/// A tela empurrada sobre uma rota inicial, como no app: tem botão de voltar.
Future<void> abrir(
  WidgetTester tester,
  ServicoFalso servico, {
  bool escuro = false,
  Size tamanho = const Size(412, 1600),
  double densidade = 1,
  List<TransactionWallet> carteiras = const [],
  Key? chave,
  Widget Function(ServicoFalso)? tela,
}) async {
  tester.view.physicalSize = tamanho * densidade;
  tester.view.devicePixelRatio = densidade;
  addTearDown(tester.view.reset);
  final navegador = GlobalKey<NavigatorState>();
  await tester.pumpWidget(RepaintBoundary(
    key: chave,
    child: MaterialApp(
      key: UniqueKey(),
      navigatorKey: navegador,
      debugShowCheckedModeBanner: false,
      theme: escuro ? getDarkTheme() : getLightTheme(),
      builder: (context, child) => Provider<AllWallets>.value(
        value: AllWallets(
          list: carteiras,
          indexedByPk: {for (final w in carteiras) w.walletPk: w},
        ),
        child: child,
      ),
      home: const Scaffold(body: Text('início')),
    ),
  ));
  navegador.currentState!.push(MaterialPageRoute(
      builder: (_) => tela?.call(servico) ?? TelaBanco(servico: servico)));
  await assentar(tester);
}

/// Sem `pumpAndSettle`: o indicador de "sincronizando" não para nunca.
Future<void> assentar(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
