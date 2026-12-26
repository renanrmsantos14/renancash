import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:banco_nucleo/banco_nucleo.dart';
import 'package:budget/banco/banco.dart' hide banco;
import 'package:budget/banco/validar.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _senha = 'senha-de-teste';
const _token = 'mb_token-de-teste';

/// Servidor de mentira em loopback, com o mesmo contrato do Worker.
class Servidor {
  Servidor(this._http) {
    _http.listen(_atender);
  }

  static Future<Servidor> subir() async =>
      Servidor(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _http;
  late final endereco = 'http://127.0.0.1:${_http.port}';

  List<Map<String, dynamic>> contas = [
    conta('corrente', 'BANK', 'Conta corrente'),
    conta('cartao', 'CREDIT', 'Cartão'),
  ];
  List<Map<String, dynamic>> transacoes = [];
  List<String> removidas = [];

  /// Resposta no lugar da normal.
  int? status;
  String? corpoCru;

  /// Responde à próxima leitura mandando o app para outro endereço.
  String? redirecionar;

  /// Roda no meio da leitura, com a resposta ainda por sair.
  Future<void> Function()? durante;

  /// `desde` de cada leitura recebida.
  final leituras = <String?>[];

  /// Fim da última sincronização do servidor que deu certo; as contas de `conta` foram gravadas antes dela.
  String? sincronizadoEm = '2026-12-24T11:00:30.000Z';

  Future<void> _atender(HttpRequest r) async {
    final corpo = await utf8.decodeStream(r);
    var saida = status ?? 200;
    Object resposta;
    if (r.uri.path == '/api/app/parear') {
      final certa = (jsonDecode(corpo) as Map)['senha'] == _senha;
      saida = certa ? 201 : 401;
      resposta = certa
          ? {'token': _token, 'url': endereco}
          : {'erro': 'Senha incorreta'};
    } else {
      final desde = r.uri.queryParameters['desde'];
      leituras.add(desde);
      await durante?.call();
      if (redirecionar case final destino?) {
        redirecionar = null;
        saida = 302;
        r.response.headers.set(HttpHeaders.locationHeader, destino);
      }
      if (r.headers.value('authorization') != 'Bearer $_token') saida = 401;
      resposta = {
        'agora': '2026-12-24T12:00:0${leituras.length % 10}.000Z',
        'completo': desde == null,
        'contas': contas,
        'transacoes': transacoes,
        'removidas': removidas,
        'config': {},
        'sincronizado_em': sincronizadoEm,
      };
    }
    r.response.statusCode = saida;
    r.response.headers.contentType = ContentType.json;
    r.response.write(corpoCru ?? jsonEncode(resposta));
    await r.response.close();
  }

  Future<void> desligar() => _http.close(force: true);
}

Map<String, dynamic> conta(
  String id,
  String type,
  String name, {
  int removida = 0,
  num? saldo,
}) =>
    {
      'id': id,
      'type': type,
      'subtype': null,
      'name': name,
      'bank': 'Banco Teste',
      'balance': saldo,
      'updated_at': '2026-12-24T11:00:00.000Z',
      'removida': removida,
    };

Map<String, dynamic> compra(
  String id, {
  String conta = 'cartao',
  String data = '2026-12-20',
  num valor = 35.9,
  String descricao = 'PADARIA EXEMPLO',
  String status = 'POSTED',
}) =>
    {
      'id': id,
      'account_id': conta,
      'date': data,
      'description': descricao,
      'amount': valor,
      'status': status,
      'category': null,
      'scheduled': 0,
      'entre_minhas': 0,
    };

void main() {
  late Servidor servidor;
  late Directory pasta;
  late ServicoBanco banco;

  // O mesmo que fechar e abrir o app: nada em memória, só o arquivo e o banco local.
  void reabrir() => banco = ServicoBanco(() async => pasta);

  setUpAll(() async {
    // O Cashew guarda nas preferências as últimas transações apagadas.
    SharedPreferences.setMockInitialValues({});
    sharedPreferences = await SharedPreferences.getInstance();
  });
  setUp(() async {
    database = FinanceDatabase(NativeDatabase.memory());
    servidor = await Servidor.subir();
    pasta = await Directory.systemTemp.createTemp('banco_test');
    reabrir();
  });
  tearDown(() async {
    await servidor.desligar();
    await database.close();
    await pasta.delete(recursive: true);
  });

  Future<void> parear() async => expect(
        await banco.parear(
          endereco: servidor.endereco,
          senha: _senha,
          nomeDoAparelho: 'Celular',
        ),
        isNull,
      );
  Future<void> escolher({
    List<EscolhaDeConta> contas = const [
      (conta: 'corrente', carteira: null),
      (conta: 'cartao', carteira: null),
    ],
    DateTime? inicio,
  }) async =>
      expect(
        await banco.escolherContas(
          contas: contas,
          dataInicio: inicio ?? DateTime(2026, 12, 1),
        ),
        isNull,
      );
  Future<void> configurar() async {
    await parear();
    await escolher();
    servidor.leituras.clear();
  }

  Future<void> sincronizar() async {
    await banco.sincronizar();
    expect(banco.estado.value.ultimoErro, isNull);
  }

  Future<List<Transaction>> todas() =>
      database.select(database.transactions).get();
  Future<Transaction> uma(String id) =>
      database.getTransactionFromPk(chaveDaTransacao(id));
  Future<void> salvar(Transaction t) async =>
      database.createOrUpdateTransaction(t, updateSharedEntry: false);
  Future<Iterable<String>> chaves() async =>
      (await todas()).map((t) => t.transactionPk);
  Future<void> apagarCarteira(String chave) async => database.deleteWallet(
      chave, (await database.getWalletInstance(chave)).order);
  Future<void> criarCarteiraEmReal(String chave) =>
      database.createOrUpdateWallet(TransactionWallet(
        walletPk: chave,
        name: 'Carteira',
        dateCreated: DateTime(2026),
        order: 0,
        currency: 'brl',
        decimals: 2,
      ));
  // O que foi apagado até aqui passa a ter sido apagado há uma hora, e não junto com o que vier depois.
  Future<void> envelhecerExclusoes() =>
      database.update(database.deleteLogs).write(DeleteLogsCompanion(
            dateTimeModified:
                Value(DateTime.now().subtract(const Duration(hours: 1))),
          ));

  Future<void> criarCategoria(String chave, {String? principal}) async {
    await database.createOrUpdateCategory(
      TransactionCategory(
        categoryPk: chave,
        name: chave,
        dateCreated: DateTime(2026),
        order: 5,
        income: false,
        mainCategoryPk: principal,
      ),
      updateSharedEntry: false,
    );
  }

  Future<void> ensinar(String titulo, String categoria, int ordem) =>
      database.createOrUpdateAssociatedTitle(TransactionAssociatedTitle(
        associatedTitlePk: titulo + categoria,
        categoryFk: categoria,
        title: titulo,
        dateCreated: DateTime(2026),
        order: ordem,
        isExactMatch: false,
      ));

  Map<String, dynamic> arquivo() =>
      jsonDecode(File('${pasta.path}/banco.json').readAsStringSync())
          as Map<String, dynamic>;

  Future<Map<String, String>> onde() async =>
      {for (final t in await todas()) t.transactionPk: t.walletFk};
  Iterable<String> paradas() =>
      banco.estado.value.contasSemCarteira.map((c) => c.id);
  // Com a menor ordem, é a carteira que assume a chave da principal quando ela é apagada.
  Future<void> primeiraDaFila(String chave) =>
      (database.update(database.wallets)
            ..where((w) => w.walletPk.equals(chave)))
          .write(const WalletsCompanion(order: Value(-1)));
  Future<void> moedaDaCarteira(String chave, String moeda) async =>
      database.createOrUpdateWallet((await database.getWalletInstance(chave))
          .copyWith(currency: Value(moeda)));
  Map<String, dynamic> lanca(String id, num valor, {String conta = 'cartao'}) =>
      compra(id, conta: conta, valor: valor, descricao: 'LOJA $valor');
  final corrente = conta('corrente', 'BANK', 'Conta corrente');
  List<Map<String, dynamic>> cartaoReconectado() => [
        corrente,
        conta('cartao', 'CREDIT', 'Cartão', removida: 1),
        conta('cartao-2', 'CREDIT', 'Cartão'),
      ];

  group('conexão', () {
    test('senha certa guarda o token e lista as contas', () async {
      await parear();
      expect(arquivo()['token'], _token);
      final estado = banco.estado.value;
      expect(estado.conectado, isTrue);
      expect(estado.contasNovas.map((c) => c.id), ['corrente', 'cartao']);
      expect(await todas(), isEmpty);
    });

    test('senha errada devolve o erro e não guarda nada', () async {
      final erro = await banco.parear(
        endereco: servidor.endereco,
        senha: 'outra',
        nomeDoAparelho: 'Celular',
      );
      expect(erro, 'Senha incorreta');
      expect(banco.estado.value.conectado, isFalse);
      expect(pasta.listSync(), isEmpty);
    });

    test('não manda a senha por http para outro endereço', () async {
      final erro = await banco.parear(
        endereco: 'http://exemplo.com',
        senha: _senha,
        nomeDoAparelho: 'Celular',
      );
      expect(erro, 'Endereço do servidor inválido.');
    });

    test('sem conexão configurada, sincronizar não faz nada', () async {
      await banco.sincronizar();
      expect(banco.estado.value.ultimoErro, isNull);
      expect(servidor.leituras, isEmpty);
      expect(pasta.listSync(), isEmpty);
    });

    test('não segue redirecionamento: o token não vai para outro endereço',
        () async {
      await configurar();
      servidor.redirecionar = '${servidor.endereco}/api/outro';
      await banco.sincronizar();
      expect(banco.estado.value.ultimoErro, contains('302'));
      expect(servidor.leituras, hasLength(1));
    });

    test('token recusado pede reconexão e preserva tudo', () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      servidor.status = 401;
      await banco.sincronizar();
      expect(banco.estado.value.reconectar, isTrue);
      expect(arquivo()['token'], _token);
      expect(await todas(), hasLength(1));

      servidor.status = 500;
      await banco.sincronizar();
      expect(banco.estado.value.reconectar, isTrue);
      await escolher();
      expect(banco.estado.value.reconectar, isTrue);

      servidor.status = null;
      await parear();
      expect(banco.estado.value.reconectar, isFalse);
      expect(await todas(), hasLength(1));
    });

    test('desconectar apaga o token e mantém transações e contas', () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      expect(await banco.desconectar(), isNull);
      expect(arquivo()['token'], isNull);
      expect(banco.estado.value.conectado, isFalse);
      expect(banco.estado.value.escolhidas, hasLength(2));
      expect(await todas(), hasLength(1));
    });

    test('apagar todos os dados do app esquece token, contas e registro',
        () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      expect(servidor.leituras, hasLength(1));

      // O que o "Apagar todos os dados" do Cashew faz, na mesma ordem.
      expect(await banco.esquecerTudo(), isNull);
      await database.deleteEverything();
      expect(pasta.listSync(), isEmpty);
      expect(banco.estado.value.conectado, isFalse);
      expect(banco.estado.value.escolhidas, isEmpty);
      await banco.sincronizar();
      expect(servidor.leituras, hasLength(1));

      // Conectar de novo começa do zero: o que estava no app volta a entrar.
      await configurar();
      await sincronizar();
      expect(await chaves(), ['mb:a']);
    });
  });

  group('importação', () {
    test('C4: entra na carteira certa, com data, valor e sinal', () async {
      servidor.transacoes = [
        compra('a', descricao: ' PADARIA EXEMPLO '),
        compra('b', conta: 'corrente', valor: 100.1, descricao: 'PIX RECEBIDO'),
      ];
      await configurar();
      await sincronizar();

      final a = await uma('a');
      expect(a.walletFk, 'mb:cartao');
      expect(a.amount, -35.9);
      expect(a.income, isFalse);
      expect(a.paid, isTrue);
      expect(a.name, 'PADARIA EXEMPLO');
      expect(a.categoryFk, categoriaAClassificar);
      expect(a.dateCreated, DateTime(2026, 12, 20, 12));
      final b = await uma('b');
      expect(b.walletFk, 'mb:corrente');
      expect(b.amount, 100.1);
      expect(b.income, isTrue);

      final carteira = await database.getWalletInstance('mb:cartao');
      expect((carteira.name, carteira.currency), ('Cartão', 'brl'));
      expect(await database.getCategoryInstanceOrNull('0'), isNotNull);
    });

    test('título associado dá a categoria; o mais recente vence', () async {
      await criarCategoria('antiga');
      await criarCategoria('comida');
      await criarCategoria('padoca', principal: 'comida');
      await ensinar('mercado', 'antiga', 0);
      await ensinar('mercado', 'comida', 1);
      await ensinar('padaria', 'padoca', 2);
      await ensinar('farmacia', 'categoria-apagada', 3);
      servidor.transacoes = [
        compra('a', descricao: 'Mercado Exemplo'),
        compra('b'),
        compra('c', descricao: 'Farmácia Exemplo'),
      ];
      await configurar();
      await sincronizar();
      expect((await uma('a')).categoryFk, 'comida');
      final b = await uma('b');
      expect((b.categoryFk, b.subCategoryFk), ('comida', 'padoca'));
      expect((await uma('c')).categoryFk, categoriaAClassificar);

      // Lançada em subcategoria continua contando como intocada.
      servidor
        ..transacoes = []
        ..removidas = ['b'];
      await sincronizar();
      expect(await chaves(), ['mb:a', 'mb:c']);
    });

    test('C5: a mesma resposta três vezes dá uma transação', () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      for (var i = 0; i < 3; i++) {
        reabrir();
        await sincronizar();
      }
      expect(await todas(), hasLength(1));
      expect(servidor.leituras.first, isNull);
      expect(servidor.leituras.skip(1), everyElement(isNotNull));
    });

    test('C6: a edição do usuário não é desfeita', () async {
      await criarCategoria('comida');
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      await salvar((await uma('a')).copyWith(
        name: 'Café',
        amount: -30,
        categoryFk: 'comida',
      ));
      servidor.transacoes = [compra('a', descricao: 'PADARIA EXEMPLO SA')];
      await sincronizar();
      final a = await uma('a');
      expect((a.name, a.amount, a.categoryFk), ('Café', -30, 'comida'));
      expect(await todas(), hasLength(1));
    });

    test('C7: a apagada pelo usuário não volta', () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      await database.deleteTransaction('mb:a', updateSharedEntry: false);
      await sincronizar();
      reabrir();
      await escolher();
      await sincronizar();
      expect(servidor.leituras.last, isNull);
      expect(await todas(), isEmpty);
    });

    test('C8: reconexão com contas e ids novos não duplica', () async {
      servidor.transacoes = [compra('a'), compra('a2')];
      await configurar();
      await sincronizar();
      servidor
        ..contas = [
          conta('corrente', 'BANK', 'Conta corrente', removida: 1),
          conta('cartao', 'CREDIT', 'Cartão', removida: 1),
          conta('corrente-2', 'BANK', 'Conta corrente'),
          conta('cartao-2', 'CREDIT', 'Cartão'),
        ]
        ..transacoes = [
          compra('a'),
          compra('a2'),
          compra('x', conta: 'cartao-2'),
          compra('x2', conta: 'cartao-2'),
          compra('nova', conta: 'cartao-2', data: '2026-12-22'),
        ];
      await sincronizar();
      expect(await chaves(), ['mb:a', 'mb:a2', 'mb:nova']);
      expect((await uma('nova')).walletFk, 'mb:cartao');
      expect(banco.estado.value.contasNovas, isEmpty);
      // A conta sucessora pede leitura completa, feita na mesma sincronização.
      expect(servidor.leituras.last, isNull);
      expect(arquivo()['cursor'], isNotNull);
    });

    test('C9: pendente não entra; efetivada entra uma vez', () async {
      servidor.transacoes = [compra('p', status: 'PENDING')];
      await configurar();
      await sincronizar();
      expect(await todas(), isEmpty);
      servidor
        ..transacoes = [compra('e')]
        ..removidas = ['p'];
      await sincronizar();
      await sincronizar();
      expect(await chaves(), ['mb:e']);
    });

    test('a que o banco apagou sai só se estiver intocada', () async {
      servidor.transacoes = [
        compra('a'),
        compra('b', valor: 5, descricao: 'OUTRA'),
      ];
      await configurar();
      await sincronizar();
      await salvar((await uma('b')).copyWith(note: 'minha nota'));
      servidor
        ..transacoes = []
        ..removidas = ['a', 'b'];
      await sincronizar();
      expect(await chaves(), ['mb:b']);
    });

    for (final (nome, editar) in <(String, Transaction Function(Transaction))>[
      (
        'tipo especial',
        (t) => t.copyWith(type: const Value(TransactionSpecialType.upcoming))
      ),
      ('não paga', (t) => t.copyWith(paid: false)),
      ('meta', (t) => t.copyWith(objectiveFk: const Value('meta'))),
      (
        'fora de um orçamento',
        (t) => t.copyWith(budgetFksExclude: const Value(['1']))
      ),
      ('subcategoria', (t) => t.copyWith(subCategoryFk: const Value('sub'))),
    ]) {
      test('edição de $nome conta como mexida pelo usuário', () async {
        await criarCategoria('sub', principal: categoriaAClassificar);
        servidor.transacoes = [compra('a')];
        await configurar();
        await sincronizar();
        await salvar(editar(await uma('a')));
        servidor
          ..transacoes = []
          ..removidas = ['a'];
        await sincronizar();
        expect(await todas(), hasLength(1));
      });
    }
  });

  group('falhas', () {
    test('C13: servidor fora guarda o erro e não mexe em nada', () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      final antes = arquivo();
      await servidor.desligar();
      await banco.sincronizar();
      final estado = banco.estado.value;
      expect(estado.ultimoErro, 'Sem conexão com o servidor do banco.');
      expect(estado.sincronizando, isFalse);
      expect(estado.ultimaSincronizacao, isNotNull);
      expect(await todas(), hasLength(1));
      expect(arquivo(), antes);

      // Aberto de novo sem internet, a tela ainda sabe quando foi a última leitura boa.
      reabrir();
      await banco.sincronizar();
      expect(banco.estado.value.ultimaSincronizacao, isNotNull);
    });

    for (final cru in ['<html>', '[]', '{"agora": 1}']) {
      test('resposta inválida ($cru) não mexe em nada', () async {
        servidor.transacoes = [compra('a')];
        await configurar();
        await sincronizar();
        final antes = arquivo();
        servidor.corpoCru = cru;
        await banco.sincronizar();
        expect(banco.estado.value.ultimoErro,
            'O servidor mandou uma resposta inválida.');
        expect(await todas(), hasLength(1));
        expect(arquivo(), antes);
      });
    }

    test('falha no meio da gravação desfaz tudo e tenta de novo', () async {
      await configurar();
      await database.customStatement(
          "CREATE TRIGGER falha BEFORE INSERT ON transactions WHEN NEW.transaction_pk = 'mb:b' "
          "BEGIN SELECT RAISE(ABORT, 'disco'); END");
      servidor.transacoes = [compra('a'), compra('b', data: '2026-12-21')];
      final antes = arquivo();
      await banco.sincronizar();
      expect(banco.estado.value.ultimoErro, contains('gravar'));
      expect(await todas(), isEmpty);
      expect(arquivo(), antes);

      await database.customStatement('DROP TRIGGER falha');
      await sincronizar();
      expect(await todas(), hasLength(2));
    });

    test('arquivo não gravado: a leitura inteira é desfeita e refeita depois',
        () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      // O banco tira uma transação. Gravada só no app, a exclusão passaria por feita pelo usuário, e a transação que
      // a substitui nunca entraria.
      servidor
        ..transacoes = []
        ..removidas = ['a'];
      final bloqueio = Directory('${pasta.path}/banco.json.novo')..createSync();
      await banco.sincronizar();
      expect(banco.estado.value.ultimoErro, contains('gravar'));
      expect(await chaves(), ['mb:a']);
      bloqueio.deleteSync();
      reabrir();
      servidor.transacoes = [compra('a2')];
      await sincronizar();
      expect(await todas(), hasLength(1));
    });

    test('arquivo ilegível: volta a desconectado em vez de travar', () async {
      await configurar();
      File('${pasta.path}/banco.json').writeAsBytesSync([0x7b, 0xff, 0xfe]);
      reabrir();
      expect(await banco.conferirCarteiras(), isNull);
      expect(banco.estado.value.conectado, isFalse);
      await parear();
      expect(banco.estado.value.conectado, isTrue);
    });

    test('carteira apagada: a conta para, as outras seguem', () async {
      servidor.transacoes = [compra('a'), compra('b', conta: 'corrente')];
      await configurar();
      await sincronizar();
      // Apagada com a leitura já em andamento.
      servidor
        ..transacoes = [
          compra('a'),
          compra('b', conta: 'corrente'),
          compra('c', data: '2026-12-22'),
          compra('d', conta: 'corrente', data: '2026-12-22'),
        ]
        ..durante = () => apagarCarteira('mb:cartao');
      await sincronizar();
      servidor.durante = null;
      expect(banco.estado.value.contasSemCarteira.map((c) => c.id), ['cartao']);
      expect(banco.estado.value.contasNovas, isEmpty);
      expect((await chaves()).toSet(), {'mb:b', 'mb:d'});
      expect(await database.getWalletInstanceOrNull('mb:cartao'), isNull);
      expect(jsonEncode(arquivo()['registro']), isNot(contains('mb:c"')));

      // Marcar de novo na tela refaz a carteira e traz as transações dela.
      await escolher();
      await sincronizar();
      expect(banco.estado.value.contasSemCarteira, isEmpty);
      expect((await chaves()).toSet(), {'mb:a', 'mb:b', 'mb:c', 'mb:d'});
    });

    test('falha ao gravar a escolha desfaz a carteira refeita', () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      await apagarCarteira('mb:cartao');
      await sincronizar();

      final bloqueio = Directory('${pasta.path}/banco.json.novo')..createSync();
      expect(
        await banco.escolherContas(
          contas: [(conta: 'cartao', carteira: null)],
          dataInicio: DateTime(2026, 12, 1),
        ),
        contains('gravar'),
      );
      expect(await database.getWalletInstanceOrNull('mb:cartao'), isNull);
      bloqueio.deleteSync();
      reabrir();
      await escolher();
      await sincronizar();
      expect(await chaves(), ['mb:a']);
    });

    test('carteira que volta sem passar pela tela pede leitura completa',
        () async {
      servidor.transacoes = [compra('b', conta: 'corrente')];
      await configurar();
      await sincronizar();
      final carteira = await database.getWalletInstance('mb:cartao');
      await apagarCarteira('mb:cartao');
      await sincronizar();
      expect(servidor.leituras.last, isNotNull);

      // Backup restaurado com a carteira dentro.
      await database.createOrUpdateWallet(carteira);
      servidor.transacoes = [compra('b', conta: 'corrente'), compra('c')];
      await sincronizar();
      expect(servidor.leituras.last, isNull);
      expect((await chaves()).toSet(), {'mb:b', 'mb:c'});
    });

    test('carteira apagada: salvar outra mudança não a recria', () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      await apagarCarteira('mb:cartao');

      // A tela ainda mostrava o cartão marcado, sem aviso: o usuário só mudou a data.
      await escolher(inicio: DateTime(2026, 11, 1));
      expect(await database.getWalletInstanceOrNull('mb:cartao'), isNull);
      expect(banco.estado.value.contasSemCarteira.map((c) => c.id), ['cartao']);
      await sincronizar();
      expect(await todas(), isEmpty);

      // Com o aviso na tela, marcar de novo refaz a carteira e traz as transações dela.
      await escolher();
      await sincronizar();
      expect(banco.estado.value.contasSemCarteira, isEmpty);
      expect(await chaves(), ['mb:a']);
    });

    test('conta parada: salvar outra mudança não a tira da lista', () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      await apagarCarteira('mb:cartao');
      await sincronizar();
      expect(paradas(), ['cartao']);

      // A tela mostra o cartão desmarcado, com o aviso: o usuário só mudou a data.
      await escolher(
        contas: [(conta: 'corrente', carteira: null)],
        inicio: DateTime(2026, 11, 1),
      );
      expect(paradas(), ['cartao']);
      expect(banco.estado.value.contasNovas, isEmpty);
      expect(await database.getWalletInstanceOrNull('mb:cartao'), isNull);

      await escolher();
      await sincronizar();
      expect(paradas(), isEmpty);
      expect(await chaves(), ['mb:a']);
    });

    test('erro do banco local: a tela não recebe os dados da transação',
        () async {
      servidor.transacoes = [compra('a', descricao: 'FARMACIA EXEMPLO')];
      await configurar();
      await database
          .customStatement("CREATE TRIGGER falha BEFORE INSERT ON transactions "
              "BEGIN SELECT RAISE(ABORT, 'falha de teste'); END");
      await banco.sincronizar();
      final erro = banco.estado.value.ultimoErro!;
      expect(erro, startsWith('Não foi possível gravar no app ('));
      expect(erro, isNot(contains('FARMACIA')));
      expect(erro, isNot(contains('35.9')));
      expect(erro, isNot(contains('INSERT')));
    });

    test('carteira apagada: a tela fica sabendo ao abrir, sem o servidor',
        () async {
      await configurar();
      await sincronizar();
      await apagarCarteira('mb:cartao');
      reabrir();
      expect(await banco.conferirCarteiras(), isNull);
      expect(banco.estado.value.contasSemCarteira.map((c) => c.id), ['cartao']);
      expect(servidor.leituras, hasLength(1));
    });

    test('carteira apagada: a leitura que falha também avisa', () async {
      await configurar();
      await sincronizar();
      await apagarCarteira('mb:cartao');
      servidor.status = 500;
      await banco.sincronizar();
      expect(banco.estado.value.ultimoErro, isNotNull);
      expect(banco.estado.value.contasSemCarteira.map((c) => c.id), ['cartao']);
    });

    test('duas chamadas ao mesmo tempo fazem uma leitura', () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await Future.wait([banco.sincronizar(), banco.sincronizar()]);
      expect(servidor.leituras, hasLength(1));
      expect(await todas(), hasLength(1));
      await sincronizar();
      expect(servidor.leituras, hasLength(2));
    });

    test('desconectar durante a leitura não é desfeito por ela', () async {
      await configurar();
      late Future<String?> desconexao;
      servidor.durante = () async {
        desconexao = banco.desconectar();
      };
      await banco.sincronizar();
      expect(await desconexao, isNull);
      expect(banco.estado.value.conectado, isFalse);
      expect(arquivo()['token'], isNull);
    });
  });

  group('releitura completa', () {
    test('backup restaurado: volta o que faltou, não o que o usuário apagou',
        () async {
      servidor.transacoes = [
        compra('a'),
        compra('b', data: '2026-12-21'),
        compra('c', data: '2026-12-22'),
      ];
      await configurar();
      await sincronizar();
      await database.deleteTransaction('mb:a', updateSharedEntry: false);
      // O backup é de antes da "b": ela some sem exclusão registrada no Cashew.
      await (database.delete(database.transactions)
            ..where((t) => t.transactionPk.equals('mb:b')))
          .go();
      servidor.leituras.clear();
      await sincronizar();
      expect(servidor.leituras, [isNotNull, null]);
      expect((await chaves()).toSet(), {'mb:b', 'mb:c'});

      // O resto do registro continua valendo: a "c", intocada, sai quando o banco a apaga.
      servidor
        ..transacoes = [compra('b', data: '2026-12-21')]
        ..removidas = ['c'];
      await sincronizar();
      expect(await chaves(), ['mb:b']);
    });

    test('ao voltar para o app, só lê de novo depois do intervalo ou de falha',
        () async {
      await configurar();
      await banco.sincronizarAoVoltar();
      expect(servidor.leituras, isEmpty);

      reabrir();
      await banco.sincronizarAoVoltar();
      await banco.sincronizarAoVoltar();
      expect(servidor.leituras, hasLength(1));

      servidor.status = 500;
      await banco.sincronizar();
      servidor.status = null;
      await banco.sincronizarAoVoltar();
      expect(servidor.leituras, hasLength(3));
      expect(banco.estado.value.ultimoErro, isNull);
    });

    test('mudar a data de início ou as contas lê tudo de novo', () async {
      servidor.transacoes = [
        compra('velha', data: '2026-11-10'),
        compra('a'),
        compra('b', conta: 'corrente'),
      ];
      await parear();
      await escolher(contas: [(conta: 'cartao', carteira: null)]);
      await sincronizar();
      expect(await chaves(), ['mb:a']);

      servidor.leituras.clear();
      await escolher(
        contas: [(conta: 'cartao', carteira: null)],
        inicio: DateTime(2026, 11, 1),
      );
      await sincronizar();
      expect(servidor.leituras, [null]);
      expect(await todas(), hasLength(2));

      servidor.leituras.clear();
      await escolher(inicio: DateTime(2026, 11, 1));
      await sincronizar();
      expect(servidor.leituras, [null]);
      expect(await todas(), hasLength(3));
    });
  });

  group('conta que continua uma carteira', () {
    test('conta nova diferente assume a carteira sem duplicar', () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      servidor
        ..contas = [
          conta('corrente', 'BANK', 'Conta corrente'),
          conta('cartao', 'CREDIT', 'Cartão', removida: 1),
          conta('novo', 'CREDIT', 'Cartão com outro nome'),
        ]
        ..transacoes = [compra('a'), compra('x', conta: 'novo')];
      await sincronizar();
      expect(banco.estado.value.contasNovas.map((c) => c.id), ['novo']);
      expect(await todas(), hasLength(1));

      await escolher(contas: [
        (conta: 'corrente', carteira: null),
        (conta: 'novo', carteira: 'mb:cartao'),
      ]);
      await sincronizar();
      expect(await todas(), hasLength(1));
      expect(banco.estado.value.escolhidas.map((e) => e.ids), [
        ['corrente'],
        ['novo', 'cartao']
      ]);
    });

    test('apagar a carteira principal do Cashew: a conta segue na que assumiu',
        () async {
      // O Cashew passa para a chave "0" a carteira seguinte, com as transações dela.
      await criarCarteiraEmReal('0');
      servidor.transacoes = [
        compra('a', conta: 'corrente'),
        compra('b', conta: 'corrente'),
      ];
      await configurar();
      await sincronizar();
      await database.deleteTransaction('mb:a', updateSharedEntry: false);
      await envelhecerExclusoes();
      await apagarCarteira('0');
      expect(await database.getWalletInstanceOrNull('mb:corrente'), isNull);
      expect((await uma('b')).walletFk, '0');

      // A tela salva de novo antes de qualquer leitura: nada de carteira refeita nem de apagada voltando.
      await escolher();
      expect(await database.getWalletInstanceOrNull('mb:corrente'), isNull);
      servidor.transacoes = [
        compra('a', conta: 'corrente'),
        compra('b', conta: 'corrente'),
        compra('c', conta: 'corrente', data: '2026-12-22'),
      ];
      await sincronizar();
      expect(banco.estado.value.contasSemCarteira, isEmpty);
      expect(
        {for (final t in await todas()) t.transactionPk: t.walletFk},
        {'mb:b': '0', 'mb:c': '0'},
      );

      // Reconexão do banco: a conta nova igual continua a carteira "0" sem duplicar.
      servidor
        ..contas = [
          conta('corrente', 'BANK', 'Conta corrente', removida: 1),
          conta('corrente-2', 'BANK', 'Conta corrente'),
          conta('cartao', 'CREDIT', 'Cartão'),
        ]
        ..transacoes = [
          compra('b', conta: 'corrente'),
          compra('x', conta: 'corrente-2'),
          compra('y', conta: 'corrente-2', data: '2026-12-22'),
        ];
      await sincronizar();
      expect((await chaves()).toSet(), {'mb:b', 'mb:c'});
    });

    test('carteira principal apagada com as transações da conta: a conta para',
        () async {
      await criarCarteiraEmReal('0');
      await parear();
      await escolher(contas: [
        (conta: 'corrente', carteira: '0'),
        (conta: 'cartao', carteira: null),
      ]);
      servidor.transacoes = [
        compra('a', conta: 'corrente'),
        compra('m', conta: 'corrente', valor: 10),
        compra('x'),
      ];
      await sincronizar();
      // Uma transação da conta levada para a carteira do cartão; a principal apagada com a outra dentro. O Cashew passa
      // a carteira do cartão para a chave da principal.
      await salvar((await uma('m')).copyWith(walletFk: 'mb:cartao'));
      await apagarCarteira('0');
      expect(await database.getWalletInstanceOrNull('mb:cartao'), isNull);
      expect((await uma('x')).walletFk, '0');

      servidor.transacoes = [
        compra('a', conta: 'corrente'),
        compra('m', conta: 'corrente', valor: 10),
        compra('n', conta: 'corrente', data: '2026-12-22'),
        compra('x'),
        compra('y', data: '2026-12-22'),
      ];
      // Na segunda leitura a conta continua parada: não vai atrás da transação que ficou na outra carteira.
      for (var leitura = 0; leitura < 2; leitura++) {
        await sincronizar();
        expect(banco.estado.value.contasSemCarteira.map((c) => c.id),
            ['corrente']);
        expect(
          {for (final t in await todas()) t.transactionPk: t.walletFk},
          {'mb:m': '0', 'mb:x': '0', 'mb:y': '0'},
        );
      }

      // Marcada de novo, ganha carteira própria e traz o que saiu com a principal.
      await escolher();
      await sincronizar();
      expect(banco.estado.value.contasSemCarteira, isEmpty);
      expect(
        {for (final t in await todas()) t.transactionPk: t.walletFk},
        {
          'mb:m': '0',
          'mb:x': '0',
          'mb:y': '0',
          'mb:a': 'mb:corrente',
          'mb:n': 'mb:corrente',
        },
      );
    });

    test('arquivo de versão anterior: exclusão antiga da principal não para',
        () async {
      await criarCarteiraEmReal('0');
      await criarCarteiraEmReal('outra');
      await apagarCarteira('0');
      await parear();
      await escolher(contas: [(conta: 'corrente', carteira: '0')]);
      final antigo = arquivo()..remove('exclusoesDaPrincipal');
      File('${pasta.path}/banco.json').writeAsStringSync(jsonEncode(antigo));
      reabrir();
      servidor.transacoes = [compra('a', conta: 'corrente')];
      await sincronizar();
      expect(banco.estado.value.contasSemCarteira, isEmpty);
      expect((await uma('a')).walletFk, '0');
    });

    test('conta desmarcada e marcada de novo: a reconexão do banco não duplica',
        () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      servidor
        ..contas = [
          conta('corrente', 'BANK', 'Conta corrente'),
          conta('cartao', 'CREDIT', 'Cartão', removida: 1),
          conta('novo', 'CREDIT', 'Cartão com outro nome'),
        ]
        ..transacoes = [compra('a'), compra('x', conta: 'novo')];
      await sincronizar();
      await escolher(contas: [
        (conta: 'corrente', carteira: null),
        (conta: 'novo', carteira: 'mb:cartao'),
      ]);
      await sincronizar();

      // Desmarcada, salva, e marcada de novo como a tela mostra: carteira nova.
      await escolher(contas: [(conta: 'corrente', carteira: null)]);
      await escolher(contas: [
        (conta: 'corrente', carteira: null),
        (conta: 'novo', carteira: null),
      ]);
      final novo = banco.estado.value.escolhidas.last;
      expect(novo.carteira, 'mb:novo');
      expect(novo.ids, ['novo', 'cartao']);
      await sincronizar();

      // O banco reconecta outra vez e manda o histórico com ids novos.
      servidor
        ..contas = [
          conta('corrente', 'BANK', 'Conta corrente'),
          conta('novo', 'CREDIT', 'Cartão com outro nome', removida: 1),
          conta('novo-2', 'CREDIT', 'Cartão com outro nome'),
        ]
        ..transacoes = [
          compra('z', conta: 'novo-2'),
          compra('w', conta: 'novo-2', data: '2026-12-22'),
        ];
      await sincronizar();
      expect(
        {for (final t in await todas()) t.transactionPk: t.walletFk},
        {'mb:a': 'mb:cartao', 'mb:w': 'mb:novo'},
      );
    });

    test('conta desconectada no banco continua valendo até a carteira sumir',
        () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      servidor.contas = [
        conta('corrente', 'BANK', 'Conta corrente'),
        conta('cartao', 'CREDIT', 'Cartão', removida: 1),
      ];
      await sincronizar();

      // A tela só manda as contas que dá para marcar.
      await escolher(contas: [(conta: 'corrente', carteira: null)]);
      expect(banco.estado.value.escolhidas.map((e) => e.id),
          ['corrente', 'cartao']);

      await apagarCarteira('mb:cartao');
      await sincronizar();
      await escolher(contas: [(conta: 'corrente', carteira: null)]);
      expect(banco.estado.value.escolhidas.map((e) => e.id), ['corrente']);
      expect(await database.getWalletInstanceOrNull('mb:cartao'), isNull);
    });

    test('carteiras juntadas: a conta segue as transações; sem elas, para',
        () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      // Juntar a carteira do cartão com a da conta corrente e apagar a do cartão.
      await database.transferTransactionsOnly('mb:cartao', 'mb:corrente');
      await apagarCarteira('mb:cartao');
      servidor.transacoes = [compra('a'), compra('c', data: '2026-12-22')];
      await sincronizar();
      expect(banco.estado.value.contasSemCarteira, isEmpty);
      expect(
        {for (final t in await todas()) t.transactionPk: t.walletFk},
        {'mb:a': 'mb:corrente', 'mb:c': 'mb:corrente'},
      );

      // Carteira apagada com as transações: não há o que seguir.
      await apagarCarteira('mb:corrente');
      await sincronizar();
      expect(banco.estado.value.contasSemCarteira, hasLength(2));
      expect(await todas(), isEmpty);
    });

    test(
        'carteira apagada com transações: a conta não segue a que ficou noutra',
        () async {
      // Valores diferentes: iguais, a que o banco apaga adiante passaria por trocada de id.
      final z = compra('z', valor: 20);
      final a = compra('a', valor: 30);
      servidor.transacoes = [compra('m', valor: 10), z, a];
      await configurar();
      await sincronizar();
      // Uma levada para outra carteira, uma apagada antes, e a carteira apagada com o resto.
      await salvar((await uma('m')).copyWith(walletFk: 'mb:corrente'));
      await database.deleteTransaction('mb:z', updateSharedEntry: false);
      await envelhecerExclusoes();
      await apagarCarteira('mb:cartao');
      servidor
        ..transacoes = [z, a, compra('n', data: '2026-12-22')]
        ..removidas = ['m'];
      await sincronizar();
      expect(banco.estado.value.contasSemCarteira.map((c) => c.id), ['cartao']);
      expect(await chaves(), ['mb:m']);

      // Marcar de novo traz o que saiu com a carteira; não o que foi apagado antes, nem outra vez o que está noutra.
      await escolher();
      await sincronizar();
      expect(
        {for (final t in await todas()) t.transactionPk: t.walletFk},
        {'mb:m': 'mb:corrente', 'mb:a': 'mb:cartao', 'mb:n': 'mb:cartao'},
      );
    });

    test('carteira trocada na tela e depois apagada: a conta não volta sozinha',
        () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      await criarCarteiraEmReal('outra');
      await escolher(contas: [(conta: 'cartao', carteira: 'outra')]);
      servidor.transacoes = [compra('a'), compra('n', data: '2026-12-22')];
      await sincronizar();
      expect((await uma('n')).walletFk, 'outra');

      await apagarCarteira('outra');
      servidor.transacoes = [
        compra('a'),
        compra('n', data: '2026-12-22'),
        compra('o', data: '2026-12-23'),
      ];
      await sincronizar();
      expect(banco.estado.value.contasSemCarteira.map((c) => c.id), ['cartao']);
      expect(await chaves(), ['mb:a']);
    });

    test('conta ativa não vira anterior de outra na mesma carteira', () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      // As duas marcadas na mesma carteira.
      await escolher(contas: [
        (conta: 'corrente', carteira: 'mb:cartao'),
        (conta: 'cartao', carteira: null),
      ]);
      expect(banco.estado.value.escolhidas.map((e) => e.ids), [
        ['corrente'],
        ['cartao']
      ]);
      // O cartão desconectado no banco e ainda marcado: continua sendo ele mesmo.
      servidor.contas = [
        conta('corrente', 'BANK', 'Conta corrente'),
        conta('cartao', 'CREDIT', 'Cartão', removida: 1),
      ];
      await sincronizar();
      // Desconectado, a tela não o manda mais: as duas contas só dividem a carteira, uma não continua a outra.
      await escolher(contas: [(conta: 'corrente', carteira: null)]);
      expect(banco.estado.value.escolhidas.map((e) => e.ids), [
        ['corrente'],
        ['cartao']
      ]);
      servidor.contas = [
        conta('corrente', 'BANK', 'Conta corrente'),
        conta('cartao', 'CREDIT', 'Cartão'),
      ];
      await sincronizar();
      // O cartão desmarcado, ainda ativo no banco: a outra conta não herda o id dele.
      await escolher(contas: [(conta: 'corrente', carteira: 'mb:cartao')]);
      expect(banco.estado.value.escolhidas.single.ids, ['corrente']);
    });

    test(
        'contas que dividem a carteira: marcada de novo, uma não herda a outra',
        () async {
      await parear();
      await escolher(contas: [
        (conta: 'corrente', carteira: null),
        (conta: 'cartao', carteira: 'mb:corrente'),
      ]);
      // A mesma compra chega pelas duas contas e entra uma vez (no cartão o banco manda a compra positiva).
      servidor.transacoes = [
        compra('a'),
        compra('b', conta: 'corrente', valor: -35.9),
      ];
      await sincronizar();
      expect(await todas(), hasLength(1));

      await escolher(contas: [(conta: 'corrente', carteira: null)]);
      await escolher(contas: [
        (conta: 'corrente', carteira: null),
        (conta: 'cartao', carteira: 'mb:corrente'),
      ]);
      expect(banco.estado.value.escolhidas.map((e) => e.ids), [
        ['corrente'],
        ['cartao']
      ]);
    });

    test('recusa carteira que não existe ou noutra moeda', () async {
      await parear();
      Future<String?> com(String carteira) => banco.escolherContas(
            contas: [(conta: 'cartao', carteira: carteira)],
            dataInicio: DateTime(2026, 12, 1),
          );
      expect(await com('sumiu'), 'A carteira escolhida não existe mais.');
      await database.createOrUpdateWallet(TransactionWallet(
        walletPk: 'dolar',
        name: 'Viagem',
        dateCreated: DateTime(2026),
        order: 0,
        currency: 'usd',
        decimals: 2,
      ));
      expect(await com('dolar'), 'A carteira "Viagem" não está em real.');
      expect(banco.estado.value.escolhidas, isEmpty);
    });
  });

  group('carteira mexida mais de uma vez, noutra moeda ou restaurada', () {
    test('principal apagada duas vezes sem conferência: a conta para e volta',
        () async {
      await criarCarteiraEmReal('0');
      await criarCarteiraEmReal('w1');
      await criarCarteiraEmReal('w2');
      await parear();
      await escolher(contas: [(conta: 'corrente', carteira: '0')]);
      servidor.transacoes = [
        lanca('a', 1, conta: 'corrente'),
        lanca('m', 2, conta: 'corrente'),
      ];
      await sincronizar();

      await apagarCarteira('0');
      await envelhecerExclusoes();
      await apagarCarteira('0');
      await sincronizar();
      expect(paradas(), ['corrente']);
      expect(await todas(), isEmpty);

      // O que saiu com a primeira exclusão também volta.
      await escolher(contas: [(conta: 'corrente', carteira: null)]);
      await sincronizar();
      expect(await onde(), {'mb:a': 'mb:corrente', 'mb:m': 'mb:corrente'});
    });

    test('carteira juntada e a de destino apagada depois: a conta para',
        () async {
      servidor.transacoes = [lanca('a', 1), lanca('m', 2)];
      await configurar();
      await criarCarteiraEmReal('x');
      await criarCarteiraEmReal('y');
      await sincronizar();
      await salvar((await uma('m')).copyWith(walletFk: 'x'));

      await database.transferTransactionsOnly('mb:cartao', 'y');
      await apagarCarteira('mb:cartao');
      await envelhecerExclusoes();
      await apagarCarteira('y');
      servidor.transacoes = [...servidor.transacoes, lanca('n', 3)];
      await sincronizar();
      // Não vai atrás da que o usuário tinha levado para outra carteira.
      expect(paradas(), ['cartao']);
      expect(await onde(), {'mb:m': 'x'});

      await escolher();
      await sincronizar();
      expect(await onde(),
          {'mb:m': 'x', 'mb:a': 'mb:cartao', 'mb:n': 'mb:cartao'});
    });

    test(
        'carteira que assume a principal: o que saiu com a principal não a para',
        () async {
      await criarCarteiraEmReal('0');
      servidor.transacoes = [lanca('a', 1), lanca('m', 2)];
      await configurar();
      await sincronizar();
      await salvar((await uma('m')).copyWith(walletFk: '0'));

      await primeiraDaFila('mb:cartao');
      await apagarCarteira('0');
      await sincronizar();
      expect(paradas(), isEmpty);
      expect(await onde(), {'mb:a': '0'});
    });

    test(
        'conta desmarcada: o registro segue as transações para a carteira juntada',
        () async {
      await criarCarteiraEmReal('0');
      servidor.transacoes = [lanca('a', 1)];
      await configurar();
      await sincronizar();
      await escolher(contas: [(conta: 'corrente', carteira: null)]);
      await database.transferTransactionsOnly('mb:cartao', '0');
      await apagarCarteira('mb:cartao');
      await sincronizar();

      servidor
        ..contas = cartaoReconectado()
        ..transacoes = [lanca('a', 1), lanca('a2', 1, conta: 'cartao-2')];
      await sincronizar();
      await escolher(contas: [
        (conta: 'corrente', carteira: null),
        (conta: 'cartao-2', carteira: '0'),
      ]);
      await sincronizar();
      expect(await onde(), {'mb:a': '0'});
    });

    test('conta que troca de carteira: a que o banco substitui ainda sai',
        () async {
      servidor.transacoes = [lanca('a', 1)];
      await configurar();
      await criarCarteiraEmReal('outra');
      await sincronizar();
      await escolher(contas: [(conta: 'corrente', carteira: null)]);
      await escolher(contas: [
        (conta: 'corrente', carteira: null),
        (conta: 'cartao', carteira: 'outra'),
      ]);
      await sincronizar();
      expect(await onde(), {'mb:a': 'mb:cartao'});

      servidor
        ..transacoes = [compra('a2', valor: 1.1, descricao: 'LOJA 1')]
        ..removidas = ['a'];
      await sincronizar();
      expect(await onde(), {'mb:a2': 'outra'});
    });

    test('conta parada não vai atrás da transação levada para outra carteira',
        () async {
      servidor.transacoes = [lanca('a', 1), lanca('m', 2)];
      await configurar();
      await criarCarteiraEmReal('x');
      await sincronizar();
      await salvar((await uma('m')).copyWith(walletFk: 'x'));
      await apagarCarteira('mb:cartao');
      // Salvar tira do registro o que saiu com a carteira: sobra a que foi levada para outra.
      await escolher();
      expect(paradas(), ['cartao']);

      servidor.transacoes = [...servidor.transacoes, lanca('n', 3)];
      await sincronizar();
      expect(paradas(), ['cartao']);
      expect(await onde(), {'mb:m': 'x'});
    });

    test('principal apagada: a conta parada não vai atrás da que foi levada',
        () async {
      await criarCarteiraEmReal('0');
      await criarCarteiraEmReal('x');
      await parear();
      await escolher(contas: [(conta: 'corrente', carteira: '0')]);
      servidor.transacoes = [
        lanca('a', 1, conta: 'corrente'),
        lanca('m', 2, conta: 'corrente'),
      ];
      await sincronizar();
      await salvar((await uma('m')).copyWith(walletFk: 'x'));
      // A carteira `x` assume a chave da principal, com a transação que tinha sido levada para ela.
      await apagarCarteira('0');

      servidor.transacoes = [
        ...servidor.transacoes,
        lanca('n', 3, conta: 'corrente'),
      ];
      for (var leitura = 0; leitura < 2; leitura++) {
        await sincronizar();
        expect(paradas(), ['corrente']);
        expect(await onde(), {'mb:m': '0'});
      }
    });

    test('carteira da conta noutra moeda: a conta para até voltar para real',
        () async {
      servidor.transacoes = [lanca('a', 1)];
      await configurar();
      await sincronizar();
      await moedaDaCarteira('mb:cartao', 'usd');
      servidor.transacoes = [...servidor.transacoes, lanca('n', 3)];
      await sincronizar();
      expect(paradas(), ['cartao']);
      expect(await onde(), {'mb:a': 'mb:cartao'});

      // Marcada de novo sem escolher outra carteira: recusa em vez de lançar em dólar.
      expect(
        await banco.escolherContas(
          contas: [(conta: 'cartao', carteira: null)],
          dataInicio: DateTime(2026, 12, 1),
        ),
        'A carteira "Cartão" não está em real.',
      );

      await moedaDaCarteira('mb:cartao', 'brl');
      await sincronizar();
      expect(paradas(), isEmpty);
      expect(await onde(), {'mb:a': 'mb:cartao', 'mb:n': 'mb:cartao'});
    });

    test('carteira noutra moeda: salvar outra mudança não impede a retomada',
        () async {
      servidor.transacoes = [lanca('a', 1)];
      await configurar();
      await sincronizar();
      await moedaDaCarteira('mb:cartao', 'usd');
      await sincronizar();
      expect(paradas(), ['cartao']);

      await escolher(
        contas: [(conta: 'corrente', carteira: null)],
        inicio: DateTime(2026, 11, 1),
      );
      expect(paradas(), ['cartao']);

      await moedaDaCarteira('mb:cartao', 'brl');
      servidor.transacoes = [...servidor.transacoes, lanca('n', 3)];
      await sincronizar();
      expect(paradas(), isEmpty);
      expect(await onde(), {'mb:a': 'mb:cartao', 'mb:n': 'mb:cartao'});
    });

    test(
        'carteira noutra moeda: marcada de novo com outra carteira, a conta lança nela',
        () async {
      servidor.transacoes = [lanca('a', 1)];
      await configurar();
      await sincronizar();
      await moedaDaCarteira('mb:cartao', 'usd');
      await sincronizar();
      await criarCarteiraEmReal('casa');

      await escolher(contas: [
        (conta: 'corrente', carteira: null),
        (conta: 'cartao', carteira: 'casa'),
      ]);
      servidor.transacoes = [...servidor.transacoes, lanca('n', 3)];
      await sincronizar();
      expect(paradas(), isEmpty);
      // O que já tinha entrado fica onde está e não entra outra vez.
      expect(await onde(), {'mb:a': 'mb:cartao', 'mb:n': 'casa'});
    });

    test('principal juntada numa carteira noutra moeda: a conta para',
        () async {
      await criarCarteiraEmReal('0');
      await criarCarteiraEmReal('viagem');
      await moedaDaCarteira('viagem', 'usd');
      await parear();
      await escolher(contas: [(conta: 'corrente', carteira: '0')]);
      servidor.transacoes = [lanca('a', 1, conta: 'corrente')];
      await sincronizar();

      await database.transferTransactionsOnly('0', 'viagem');
      await database
          .convertToPrimaryWallet(await database.getWalletInstance('viagem'));
      servidor.transacoes = [
        ...servidor.transacoes,
        lanca('n', 3, conta: 'corrente'),
      ];
      await sincronizar();
      expect(paradas(), ['corrente']);
      expect(await onde(), {'mb:a': '0'});

      // Não foi apagada: de volta ao real, a conta retoma sozinha.
      await moedaDaCarteira('0', 'brl');
      await sincronizar();
      expect(paradas(), isEmpty);
      expect(await onde(), {'mb:a': '0', 'mb:n': '0'});
    });

    test(
        'carteira escolhida noutra moeda: marcada de novo, a conta ganha a dela',
        () async {
      await criarCarteiraEmReal('outra');
      await parear();
      await escolher(contas: [(conta: 'cartao', carteira: 'outra')]);
      await moedaDaCarteira('outra', 'usd');
      await sincronizar();
      expect(paradas(), ['cartao']);

      await escolher(contas: [(conta: 'cartao', carteira: null)]);
      expect(banco.estado.value.escolhidas.single.carteira, 'mb:cartao');
      expect(paradas(), isEmpty);
    });

    test('carteiras juntadas: a que o banco substitui ainda sai', () async {
      servidor.transacoes = [lanca('a', 1)];
      await configurar();
      await criarCarteiraEmReal('x');
      await sincronizar();
      await database.transferTransactionsOnly('mb:cartao', 'x');
      await apagarCarteira('mb:cartao');
      await sincronizar();

      servidor
        ..transacoes = [compra('a2', valor: 1.1, descricao: 'LOJA 1')]
        ..removidas = ['a'];
      await sincronizar();
      expect(await onde(), {'mb:a2': 'x'});
    });

    test(
        'arquivo perdido, contas marcadas uma de cada vez: a reconexão não duplica',
        () async {
      servidor.transacoes = [lanca('a', 1), lanca('m', 2)];
      await configurar();
      await sincronizar();
      await salvar((await uma('m')).copyWith(walletFk: 'mb:corrente'));
      File('${pasta.path}/banco.json').deleteSync();
      reabrir();
      await parear();
      await escolher(contas: [(conta: 'corrente', carteira: null)]);
      await sincronizar();
      await escolher();
      await sincronizar();

      servidor
        ..contas = cartaoReconectado()
        ..transacoes = [
          ...servidor.transacoes,
          lanca('a2', 1, conta: 'cartao-2'),
          lanca('m2', 2, conta: 'cartao-2'),
        ];
      await sincronizar();
      expect(await onde(), {'mb:a': 'mb:cartao', 'mb:m': 'mb:corrente'});
    });

    test('contas que dividiam a carteira: separadas, a reconexão não duplica',
        () async {
      await parear();
      await escolher(contas: [
        (conta: 'corrente', carteira: null),
        (conta: 'cartao', carteira: 'mb:corrente'),
      ]);
      // A mesma compra chega pelas duas contas e entra uma vez.
      servidor.transacoes = [
        lanca('a', 5),
        lanca('b', -5, conta: 'corrente'),
      ];
      servidor.transacoes[1]['description'] = 'LOJA 5';
      await sincronizar();
      expect(await todas(), hasLength(1));
      await escolher(contas: [(conta: 'corrente', carteira: null)]);
      await escolher();
      await sincronizar();

      servidor
        ..contas = [
          conta('corrente', 'BANK', 'Conta corrente', removida: 1),
          conta('corrente-2', 'BANK', 'Conta corrente'),
          conta('cartao', 'CREDIT', 'Cartão'),
        ]
        ..transacoes = [
          ...servidor.transacoes,
          compra('b2', conta: 'corrente-2', valor: -5, descricao: 'LOJA 5'),
        ];
      await sincronizar();
      expect(await todas(), hasLength(1));
    });

    test(
        'dois cartões iguais, um parado: a sucessora dele não vai para o outro',
        () async {
      servidor
        ..contas = [
          conta('A', 'CREDIT', 'Cartão'),
          conta('B', 'CREDIT', 'Cartão'),
        ]
        ..transacoes = [lanca('a', 1, conta: 'A'), lanca('b', 2, conta: 'B')];
      await parear();
      await escolher(contas: [
        (conta: 'A', carteira: null),
        (conta: 'B', carteira: null),
      ]);
      await sincronizar();
      await apagarCarteira('mb:A');
      await sincronizar();

      // O banco derruba os dois, e nesta leitura só a nova conta do parado chegou.
      servidor
        ..contas = [
          conta('A', 'CREDIT', 'Cartão', removida: 1),
          conta('B', 'CREDIT', 'Cartão', removida: 1),
          conta('A2', 'CREDIT', 'Cartão'),
        ]
        ..transacoes = [
          ...servidor.transacoes,
          lanca('a2', 1, conta: 'A2'),
        ];
      await sincronizar();
      expect(await onde(), {'mb:b': 'mb:B'});
    });
  });

  group('saldo inicial', () {
    const chave = 'mb:saldo-inicial:corrente:2026-12-01';
    void comSaldo(num saldo) => servidor.contas = [
          conta('corrente', 'BANK', 'Conta corrente', saldo: saldo),
          conta('cartao', 'CREDIT', 'Cartão', saldo: 99),
        ];
    // Como o Cashew soma o total da carteira: só o que está pago.
    Future<double> totalDa(String carteira) async => [
          for (final t in await todas())
            if (t.walletFk == carteira && t.paid) t.amount,
        ].fold<double>(0, (soma, valor) => soma + valor);
    Future<Iterable<String>> saldos() async =>
        (await chaves()).where((c) => c.startsWith('mb:saldo-inicial:'));

    test('C16: a carteira da conta corrente começa no saldo do banco',
        () async {
      comSaldo(1000);
      servidor.transacoes = [
        compra('a', conta: 'corrente', valor: -200),
        compra('b', conta: 'corrente', valor: 50.5),
        compra('k'),
      ];
      await configurar();
      await sincronizar();
      final saldo = await database.getTransactionFromPk(chave);
      expect(
        (saldo.name, saldo.amount, saldo.categoryFk, saldo.walletFk),
        ('Saldo inicial', 1149.5, '0', 'mb:corrente'),
      );
      expect(saldo.dateCreated.toIso8601String(), startsWith('2026-12-01T12:'));
      expect(await totalDa('mb:corrente'), closeTo(1000, 0.001));
      // Só a conta corrente; e não é refeito quando o saldo do banco muda.
      comSaldo(5000);
      await sincronizar();
      reabrir();
      await sincronizar();
      expect(await saldos(), [chave]);
      expect(await totalDa('mb:corrente'), closeTo(1000, 0.001));
    });

    test('app que já lançava: ganha na leitura seguinte, que vira completa',
        () async {
      servidor.transacoes = [compra('a', conta: 'corrente', valor: -200)];
      await configurar();
      await sincronizar();
      expect(await saldos(), isEmpty);

      comSaldo(1000);
      servidor.leituras.clear();
      await sincronizar();
      expect(servidor.leituras, [isNotNull, isNull]);
      expect((await database.getTransactionFromPk(chave)).amount, 1200);
      // Lançado, a leitura parcial volta a bastar.
      servidor.leituras.clear();
      await sincronizar();
      expect(servidor.leituras, [isNotNull]);
      expect(await saldos(), [chave]);
    });

    test('conta tudo o que está pago na carteira, também o lançado à mão',
        () async {
      servidor.transacoes = [compra('a', conta: 'corrente', valor: -200)];
      await configurar();
      await sincronizar();
      final a = await uma('a');
      await salvar(a.copyWith(transactionPk: 'manual', amount: 300));
      await salvar(
          a.copyWith(transactionPk: 'futura', amount: -50, paid: false));
      await salvar(a.copyWith(
          transactionPk: 'alheia', amount: 70, walletFk: 'mb:cartao'));

      comSaldo(1000);
      await sincronizar();
      expect((await database.getTransactionFromPk(chave)).amount, 900);
      expect(await totalDa('mb:corrente'), closeTo(1000, 0.001));
    });

    test('servidor no meio de uma sincronização: espera ela terminar',
        () async {
      // O servidor grava o saldo das contas antes de importar as transações delas.
      servidor.sincronizadoEm = '2026-12-24T10:59:00.000Z';
      comSaldo(1000);
      await configurar();
      await sincronizar();
      expect(await saldos(), isEmpty);
      servidor.leituras.clear();
      await sincronizar();
      expect(servidor.leituras, [isNotNull]);
      servidor.sincronizadoEm = '2026-12-24T11:00:30.000Z';
      servidor.transacoes = [
        compra('a', conta: 'corrente', valor: -200),
        compra('s', conta: 'corrente', valor: 5000),
      ];
      await sincronizar();
      expect(await saldos(), [chave]);
      expect(await totalDa('mb:corrente'), closeTo(1000, 0.001));
    });

    test('carteira que já bate com o banco: entra zerado e não é refeito',
        () async {
      comSaldo(0);
      await configurar();
      await sincronizar();
      comSaldo(500);
      await sincronizar();
      reabrir();
      await sincronizar();
      expect((await todas()).map((t) => (t.transactionPk, t.amount)),
          [(chave, 0)]);
    });

    test('carteira apagada só com o saldo inicial: a conta para e ele volta',
        () async {
      comSaldo(1000);
      await configurar();
      await sincronizar();
      await apagarCarteira('mb:corrente');
      await sincronizar();
      expect(paradas(), ['corrente']);
      expect(await saldos(), isEmpty);

      await escolher();
      await sincronizar();
      expect(paradas(), isEmpty);
      expect(await onde(), {chave: 'mb:corrente'});
    });

    test('apagado à mão não volta', () async {
      comSaldo(1000);
      await configurar();
      await sincronizar();
      await database.deleteTransaction(chave, updateSharedEntry: false);
      servidor.leituras.clear();
      await sincronizar();
      reabrir();
      await sincronizar();
      expect(await todas(), isEmpty);
      expect(servidor.leituras, [isNotNull, isNotNull]);
    });

    test('levado para outra carteira: fica lá, e a da conta ganha outro',
        () async {
      comSaldo(1000);
      servidor.transacoes = [compra('a', conta: 'corrente', valor: -200)];
      await configurar();
      await sincronizar();
      await salvar((await database.getTransactionFromPk(chave))
          .copyWith(walletFk: 'mb:cartao'));
      await sincronizar();
      reabrir();
      await sincronizar();
      expect(await onde(), {
        chave: 'mb:cartao',
        'mb:a': 'mb:corrente',
        '$chave:2': 'mb:corrente',
      });
      expect(await totalDa('mb:corrente'), closeTo(1000, 0.001));
    });

    test('conta desmarcada e marcada de novo: continua com o mesmo', () async {
      comSaldo(1000);
      servidor.transacoes = [compra('a', conta: 'corrente', valor: -200)];
      await configurar();
      await sincronizar();
      await escolher(contas: [(conta: 'cartao', carteira: null)]);
      await sincronizar();
      await escolher();
      await sincronizar();
      expect(await saldos(), [chave]);
      expect(await totalDa('mb:corrente'), closeTo(1000, 0.001));
    });

    test('carteira juntada noutra: o saldo inicial vai junto e não é repetido',
        () async {
      comSaldo(1000);
      servidor.transacoes = [compra('a', conta: 'corrente', valor: -200)];
      await configurar();
      await sincronizar();
      await database.transferTransactionsOnly('mb:corrente', 'mb:cartao');
      await apagarCarteira('mb:corrente');
      servidor.transacoes = [
        compra('a', conta: 'corrente', valor: -200),
        compra('c', conta: 'corrente', valor: -100, data: '2026-12-22'),
      ];
      await sincronizar();
      expect(paradas(), isEmpty);
      expect(await saldos(), [chave]);
      expect(await totalDa('mb:cartao'), closeTo(900, 0.001));
    });

    test('carteira principal apagada: segue na que assumiu, sem repetir',
        () async {
      await criarCarteiraEmReal('0');
      comSaldo(1000);
      servidor.transacoes = [compra('a', conta: 'corrente', valor: -200)];
      await configurar();
      await sincronizar();
      await apagarCarteira('0');
      expect((await database.getTransactionFromPk(chave)).walletFk, '0');
      await sincronizar();
      reabrir();
      await sincronizar();
      expect(paradas(), isEmpty);
      expect(await saldos(), [chave]);
      expect(await totalDa('0'), closeTo(1000, 0.001));
    });

    test('banco reconectado: a conta nova igual não ganha outro', () async {
      comSaldo(1000);
      servidor.transacoes = [compra('a', conta: 'corrente', valor: -200)];
      await configurar();
      await sincronizar();
      servidor
        ..contas = [
          conta('corrente', 'BANK', 'Conta corrente', removida: 1, saldo: 1000),
          conta('corrente-2', 'BANK', 'Conta corrente', saldo: 700),
          conta('cartao', 'CREDIT', 'Cartão'),
        ]
        ..transacoes = [
          compra('a', conta: 'corrente', valor: -200),
          compra('x', conta: 'corrente-2', valor: -200),
          compra('y', conta: 'corrente-2', valor: -300, data: '2026-12-22'),
        ];
      await sincronizar();
      expect(await saldos(), [chave]);
      expect(await totalDa('mb:corrente'), closeTo(700, 0.001));
    });

    test('data de início recuada: vai para a data nova, o total não muda',
        () async {
      comSaldo(1000);
      servidor.transacoes = [
        compra('a', conta: 'corrente', valor: -200),
        compra('v', conta: 'corrente', valor: -80, data: '2026-11-20'),
      ];
      await configurar();
      await sincronizar();
      expect(await totalDa('mb:corrente'), closeTo(1000, 0.001));
      await escolher(inicio: DateTime(2026, 11, 1));
      await sincronizar();
      expect(await saldos(), ['mb:saldo-inicial:corrente:2026-11-01']);
      expect((await chaves()).toSet(), containsAll(['mb:a', 'mb:v']));
      expect(await totalDa('mb:corrente'), closeTo(1000, 0.001));
    });
  });

  // Os defeitos mais difíceis da regra conta ↔ carteira só apareceram com passos embaralhados. Cada semente é uma
  // sequência fixa de 20 passos; quando falha, a saída traz os passos dados até ali.
  group('sequências aleatórias de carteiras', () {
    for (var semente = 0; semente < 400; semente++) {
      test('semente $semente', () async {
        final sorte = Random(semente);

        // Compra k: a conta ("corrente" ou "cartao") e a conexão do banco em que nasceu. O valor k + 1 a identifica.
        final contaDe = <int, String>{};
        final nasceuEm = <int, int>{};
        // Cada reconexão do banco troca os ids: "cartao", "cartao-1", "cartao-2"...
        var conexao = 0;
        String idDa(String conta, int c) => c == 0 ? conta : '$conta-$c';
        String contaDoId(String id) => id.split('-').first;
        bool ehSaldo(Transaction t) =>
            t.transactionPk.startsWith('mb:saldo-inicial:');
        int numero(Transaction t) =>
            ehSaldo(t) ? -1 : t.amount.abs().round() - 1;
        // Saldo inicial: o que se espera sem olhar o código. Ao nascer, a carteira dele bate com o banco; apagado à
        // mão, nenhum outro nasce; e a carteira em que a conta corrente lança tem o dela.
        const saldoDoBanco = 1000;
        var saldosVistos = <String>{};
        // Carteira de onde o usuário apagou o saldo inicial; deixa de valer quando as carteiras mudam.
        String? semSaldo;
        var mexeuNoSaldo = false;
        var juntou = false;
        void publicar() {
          servidor.contas = [
            for (var c = 0; c <= conexao; c++) ...[
              conta(idDa('corrente', c), 'BANK', 'Conta corrente',
                  removida: c < conexao ? 1 : 0, saldo: saldoDoBanco),
              conta(idDa('cartao', c), 'CREDIT', 'Cartão',
                  removida: c < conexao ? 1 : 0),
            ],
          ];
          servidor.transacoes = [
            for (var c = 0; c <= conexao; c++)
              for (final k in contaDe.keys)
                if (c == conexao || nasceuEm[k]! <= c)
                  lanca('t$k-$c', k + 1, conta: idDa(contaDe[k]!, c)),
          ];
        }

        Future<void> marcarAsDuas() => escolher(contas: [
              (conta: idDa('corrente', conexao), carteira: null),
              (conta: idDa('cartao', conexao), carteira: null),
            ]);
        // Mantém a distância entre as exclusões: só as do mesmo passo contam como feitas juntas.
        Future<void> passarUmaHora() => database.customStatement(
            'UPDATE delete_logs SET date_time_modified = date_time_modified - 3600');
        List<ContaEscolhida> ativas() => [
              for (final e in banco.estado.value.escolhidas)
                if (!paradas().contains(e.id)) e,
            ];

        // O que se espera sem olhar o código: apagadas à mão não voltam; as que saíram com a carteira só voltam
        // quando a conta parada é marcada de novo.
        final apagadasAMao = <int>{};
        final sairamComACarteira = <int>{};
        final levadasDa = <String, Set<int>>{};
        // Onde cada conta deve lançar: a carteira, `morta` (apagada com transações da conta) ou nulo (não se sabe).
        const morta = '(apagada)';
        final casa = <String, String?>{};
        // Contas cuja previsão vem de uma mudança de carteira que o app ainda não conferiu.
        final pendentes = <String>{};
        void lerCasas() {
          pendentes.clear();
          casa
            ..clear()
            ..addAll({for (final e in ativas()) contaDoId(e.id): e.carteira});
        }

        // Mexer numa transação antes de o app conferir as carteiras muda para onde a conta vai.
        void esquecerPendentes() {
          for (final conta in pendentes) {
            if (casa[conta] != morta) casa[conta] = null;
          }
          pendentes.clear();
        }

        // Só depois de uma leitura: é ela que confere as carteiras.
        Future<void> conferir() async {
          pendentes.clear();
          final moedas = {
            for (final w in await database.getAllWallets())
              w.walletPk: w.currency,
          };
          for (final e in ativas()) {
            if (moedas[e.carteira] != 'brl') {
              fail('${e.id} lança em ${e.carteira}, que não existe em real');
            }
            final esperada = casa[contaDoId(e.id)];
            if (esperada == morta) {
              fail('${e.id} lança em ${e.carteira}, e devia ter parado');
            }
            if (esperada != null && esperada != e.carteira) {
              fail('${e.id} lança em ${e.carteira}, e devia ser $esperada');
            }
          }
          final noApp = <int, List<String>>{};
          final tudo = await todas();
          final saldosNoApp = {
            for (final t in tudo)
              if (ehSaldo(t)) t.transactionPk: t.walletFk,
          };
          for (final MapEntry(key: chave, value: carteira)
              in saldosNoApp.entries) {
            if (saldosVistos.contains(chave)) continue;
            if (carteira == semSaldo) {
              fail('saldo inicial apagado à mão de $carteira, e nasceu $chave');
            }
            final total = [
              for (final t in tudo)
                if (t.walletFk == carteira && t.paid) t.amount,
            ].fold<double>(0, (soma, valor) => soma + valor);
            if ((total - saldoDoBanco).abs() > 0.001) {
              fail('$chave nasceu em $carteira, que ficou com $total');
            }
          }
          saldosVistos = saldosNoApp.keys.toSet();
          final porCarteira = <String, int>{};
          for (final carteira in saldosNoApp.values) {
            porCarteira[carteira] = (porCarteira[carteira] ?? 0) + 1;
          }
          if (!juntou &&
              !mexeuNoSaldo &&
              porCarteira.values.any((n) => n > 1)) {
            fail('saldo inicial repetido: $saldosNoApp');
          }
          for (final e in ativas()) {
            if (contaDoId(e.id) == 'corrente' &&
                !mexeuNoSaldo &&
                !porCarteira.containsKey(e.carteira)) {
              fail('${e.id} lança em ${e.carteira}, sem saldo inicial: '
                  '$saldosNoApp');
            }
          }
          for (final t in tudo.where((t) => !ehSaldo(t))) {
            if (!moedas.containsKey(t.walletFk)) {
              fail('${t.transactionPk} está em ${t.walletFk}, que não existe');
            }
            (noApp[numero(t)] ??= [])
                .add('${t.transactionPk} em ${t.walletFk}');
          }
          for (final MapEntry(key: k, value: copias) in noApp.entries) {
            if (copias.length > 1) fail('compra $k duplicada: $copias');
          }
          for (final k in apagadasAMao) {
            if (noApp.containsKey(k)) fail('compra $k, apagada à mão, voltou');
          }
          final contasAtivas = {for (final e in ativas()) contaDoId(e.id)};
          for (final MapEntry(key: k, value: conta) in contaDe.entries) {
            if (contasAtivas.contains(conta) &&
                !apagadasAMao.contains(k) &&
                !sairamComACarteira.contains(k) &&
                !noApp.containsKey(k)) {
              fail('falta a compra $k');
            }
          }
        }

        await criarCarteiraEmReal('0');
        await criarCarteiraEmReal('x');
        publicar();
        await parear();
        if (sorte.nextBool()) {
          await escolher(contas: [
            (conta: 'corrente', carteira: '0'),
            (conta: 'cartao', carteira: null),
          ]);
        } else {
          await marcarAsDuas();
        }
        await sincronizar();
        lerCasas();
        await conferir();

        for (var passo = 0; passo < 20; passo++) {
          printOnFailure('  no app: ${await onde()}; contas '
              '${banco.estado.value.escolhidas.map((e) => (
                    e.id,
                    e.carteira
                  ))}; '
              'paradas ${paradas()}');
          // Em ordem fixa antes de embaralhar: a do banco local não é garantida.
          final carteiras = [
            for (final w in await database.getAllWallets()) w.walletPk,
          ]
            ..sort()
            ..shuffle(sorte);
          final doBanco = (await todas())
            ..sort((a, b) => a.transactionPk.compareTo(b.transactionPk))
            ..shuffle(sorte);
          // Só dá para prever o destino da conta que tem transação na carteira: sem nenhuma, ela segue a que estiver
          // noutra carteira, ou para.
          bool temTransacaoEm(String conta, String carteira) => doBanco.any(
              (t) => t.walletFk == carteira && contaDe[numero(t)] == conta);
          switch (sorte.nextInt(14)) {
            case 0 || 1:
              for (var i = 0; i < 2; i++) {
                nasceuEm[contaDe.length] = conexao;
                contaDe[contaDe.length] =
                    sorte.nextBool() ? 'corrente' : 'cartao';
              }
              printOnFailure('$passo: compras novas, $contaDe');
              publicar();
              await sincronizar();
              await conferir();
            case 2 || 3 when carteiras.length > 1:
              final apagada = carteiras.first;
              printOnFailure('$passo: apaga a carteira $apagada');
              semSaldo = null;
              sairamComACarteira.addAll([
                for (final t in doBanco)
                  if (t.walletFk == apagada) numero(t),
              ]);
              // Apagada a principal, o Cashew passa a chave dela à carteira de menor ordem.
              final herdeira = (await (database.select(database.wallets)
                        ..where((w) => w.walletPk.isNotValue('0'))
                        ..orderBy([(w) => OrderingTerm.asc(w.order)]))
                      .get())
                  .first
                  .walletPk;
              for (final conta in casa.keys.toList()) {
                if (casa[conta] == apagada) {
                  final dela = {
                    for (final t in doBanco)
                      if (t.walletFk == apagada && contaDe[numero(t)] == conta)
                        numero(t),
                  };
                  casa[conta] = dela.isEmpty ? null : morta;
                  (levadasDa[conta] ??= {}).addAll(dela);
                } else if (apagada == '0' && casa[conta] == herdeira) {
                  casa[conta] = temTransacaoEm(conta, herdeira) ? '0' : null;
                  pendentes.add(conta);
                }
              }
              await apagarCarteira(apagada);
            case 4 || 5 when carteiras.length > 1:
              final [origem, destino, ...] = carteiras;
              printOnFailure('$passo: junta a carteira $origem em $destino');
              juntou = true;
              semSaldo = null;
              // Juntar a principal noutra faz dessa outra a principal.
              final some = origem == '0' ? destino : origem;
              final fica = origem == '0' ? '0' : destino;
              for (final MapEntry(key: conta, value: antes)
                  in casa.entries.toList()) {
                if (antes == origem || antes == some) {
                  casa[conta] = temTransacaoEm(conta, antes!) ? fica : null;
                  pendentes.add(conta);
                }
              }
              await database.transferTransactionsOnly(origem, destino);
              if (origem == '0') {
                await database.convertToPrimaryWallet(
                    await database.getWalletInstance(destino));
              } else {
                await apagarCarteira(origem);
              }
            case 6 when doBanco.isNotEmpty:
              printOnFailure('$passo: move ${doBanco.first.transactionPk} '
                  'para ${carteiras.first}');
              esquecerPendentes();
              if (ehSaldo(doBanco.first)) mexeuNoSaldo = true;
              await salvar(doBanco.first.copyWith(walletFk: carteiras.first));
            case 7 when doBanco.isNotEmpty:
              printOnFailure('$passo: apaga ${doBanco.first.transactionPk}');
              esquecerPendentes();
              apagadasAMao.add(numero(doBanco.first));
              if (ehSaldo(doBanco.first)) {
                semSaldo = doBanco.first.walletFk;
                mexeuNoSaldo = true;
              }
              await database.deleteTransaction(doBanco.first.transactionPk,
                  updateSharedEntry: false);
            case 8 || 9:
              expect(await banco.conferirCarteiras(), isNull);
              final uma = sorte.nextBool() ? 'corrente' : 'cartao';
              printOnFailure('$passo: salva só a conta $uma');
              // Marcada de novo, a conta parada traz de volta o que saiu com a carteira dela.
              final voltam = paradas().map(contaDoId).contains(uma)
                  ? {...?levadasDa.remove(uma)}
                  : <int>{};
              final outra =
                  idDa(uma == 'corrente' ? 'cartao' : 'corrente', conexao);
              final outraParada = paradas().contains(outra);
              await escolher(
                  contas: [(conta: idDa(uma, conexao), carteira: null)]);
              await sincronizar();
              // A outra não foi marcada: a parada continua com o aviso, a ativa deixa de ser escolhida.
              expect(paradas().contains(outra), outraParada);
              expect(ativas().map((e) => e.id), isNot(contains(outra)));
              sairamComACarteira.removeAll(voltam);
              lerCasas();
              await conferir();
            case 10:
              expect(await banco.conferirCarteiras(), isNull);
              printOnFailure('$passo: marca as duas contas');
              final voltam = {
                for (final MapEntry(key: conta, value: levadas)
                    in levadasDa.entries)
                  if (paradas().map(contaDoId).contains(conta)) ...levadas,
              };
              await marcarAsDuas();
              await sincronizar();
              sairamComACarteira.removeAll(voltam);
              levadasDa.clear();
              lerCasas();
              await conferir();
            case 11 || 12:
              printOnFailure('$passo: sincroniza');
              await sincronizar();
              await conferir();
              if (paradas().isEmpty &&
                  banco.estado.value.escolhidas.length == 2) {
                conexao++;
                printOnFailure('$passo: banco reconectado ($conexao)');
                publicar();
                await sincronizar();
                await conferir();
              }
            case 13:
              printOnFailure('$passo: fecha e abre o app');
              reabrir();
              expect(await banco.conferirCarteiras(), isNull);
              pendentes.clear();
          }
          await passarUmaHora();
        }
        printOnFailure('última leitura');
        await sincronizar();
        await conferir();
      });
    }
  });

  group('fila de validação', () {
    Iterable<String> fila() => banco.pendentes.value.map((p) => p.chave);
    // Datas contadas de hoje: o que entra com categoria só pede validação se for recente.
    String ha(int dias) => DateTime.now()
        .subtract(Duration(days: dias))
        .toIso8601String()
        .substring(0, 10);
    Pendente pendente(String id) => banco.pendentes.value
        .singleWhere((p) => p.chave == chaveDaTransacao(id));
    Map<String, dynamic> pix(String id, num valor, String? de,
            {String data = '2026-12-20'}) =>
        {
          ...compra(id,
              conta: 'corrente', valor: valor, descricao: 'PIX', data: data),
          'contraparte': de,
        };
    Future<void> criarEmprestimo(String chave, {bool arquivado = false}) =>
        database.createOrUpdateObjective(
          Objective(
            objectivePk: chave,
            type: ObjectiveType.loan,
            name: chave,
            amount: 0,
            order: 0,
            dateCreated: DateTime(2026),
            income: false,
            pinned: true,
            archived: arquivado,
            walletFk: '0',
          ),
        );

    test('o que chega espera na fila, mais nova primeiro; ajuste de saldo não',
        () async {
      await criarCategoria('comida');
      await ensinar('mercado', 'comida', 0);
      servidor.transacoes = [
        compra('a', data: ha(3)),
        compra('b', descricao: 'Mercado Exemplo', data: ha(1)),
        compra('velha', descricao: 'Mercado Exemplo', data: '2020-06-02'),
        compra('velha-sem', data: '2020-06-01'),
        {...compra('c', conta: 'corrente', valor: 50), 'entre_minhas': 1},
      ];
      await parear();
      await escolher(inicio: DateTime(2020));
      await sincronizar();

      // A antiga que já chegou com categoria não vira pendência; a antiga sem categoria, sim.
      expect(fila(), ['mb:b', 'mb:a', 'mb:velha-sem']);
      expect((await uma('velha')).categoryFk, 'comida');
      expect(pendente('b').categoria!.categoryPk, 'comida');
      expect(pendente('b').carteira, 'Cartão');
      expect(pendente('b').pronta, isTrue);
      // Atalhos: as categorias de verdade mais usadas; "A classificar" e ajuste de saldo ficam de fora.
      expect(pendente('a').atalhos.map((c) => c.categoryPk), ['comida']);
      expect(pendente('a').categoria, isNull);
      expect(pendente('a').pronta, isFalse);
      expect(arquivo()['aValidar'],
          unorderedEquals(['mb:a', 'mb:b', 'mb:velha-sem']));
    });

    test('reembolso sai da fila, a leitura seguinte não mexe, desfazer volta',
        () async {
      await criarCategoria('comida');
      await ensinar('padaria', 'comida', 0);
      servidor.transacoes = [
        pix('veio', 55, 'Ana Exemplo', data: ha(2)),
        pix('foi', -55, 'Ana Exemplo', data: ha(1)),
        pix('parte', 40, 'Bia Exemplo', data: ha(1)),
        pix('jantar', -80, 'Bar Exemplo', data: ha(1)),
      ];
      await configurar();
      await sincronizar();
      expect(fila().length, 4);

      final outra = await banco.devolucaoProvavel(pendente('foi').transacao);
      expect(outra!.transactionPk, 'mb:veio');
      expect(await banco.naoConta('mb:foi', par: 'mb:veio'), isNull);
      expect(await banco.abater('mb:parte', 'mb:jantar'), isNull);
      expect(fila(), ['mb:jantar']);
      // O gasto ganha categoria depois, em Validar: o abatimento vai junto.
      final comida = await database.getCategoryInstance('comida');
      expect(await banco.categorizar(pendente('jantar'), comida), isNull);
      expect((await uma('parte')).categoryFk, 'comida');

      final antes = [
        for (final id in ['foi', 'veio', 'parte']) await uma(id)
      ];
      await sincronizar();
      expect([
        for (final id in ['foi', 'veio', 'parte']) await uma(id)
      ], antes);
      expect(fila(), ['mb:jantar']);

      expect(await banco.voltarAContar('mb:foi'), isNull);
      expect(fila(), unorderedEquals(['mb:jantar', 'mb:foi']));
      // Sem o gasto, o recebido volta a contar e a esperar.
      await database
          .deleteTransactions(['mb:jantar'], updateSharedEntry: false);
      expect(await banco.atualizarPendentes(), isNull);
      expect(fila(), unorderedEquals(['mb:foi', 'mb:parte']));
      expect((await uma('parte')).income, isTrue);
    });

    test('voltar a contar sem conseguir gravar a fila não muda a transação',
        () async {
      servidor.transacoes = [pix('veio', 55, 'Ana Exemplo', data: ha(1))];
      await configurar();
      await sincronizar();
      expect(await banco.naoConta('mb:veio'), isNull);

      // Uma pasta no lugar do arquivo temporário: a gravação falha.
      final trava = Directory('${pasta.path}/banco.json.novo');
      await trava.create();
      expect(await banco.voltarAContar('mb:veio'), isNotNull);
      expect((await uma('veio')).categoryFk, categoriaAjuste);

      await trava.delete();
      expect(await banco.voltarAContar('mb:veio'), isNull);
      expect(fila(), ['mb:veio']);
    });

    test('confirmar tira da fila e não volta, nem depois de reabrir', () async {
      await criarCategoria('comida');
      await ensinar('padaria', 'comida', 0);
      servidor.transacoes = [
        compra('a', data: ha(1)),
        compra('b', data: ha(1))
      ];
      await configurar();
      await sincronizar();
      final antes = await uma('a');

      expect(await banco.validar(pendente('a')), isNull);

      expect(fila(), ['mb:b']);
      expect(await uma('a'), antes);
      reabrir();
      servidor.transacoes = [
        for (final id in ['a', 'b', 'c']) compra(id, data: ha(1)),
      ];
      await sincronizar();
      expect(fila(), unorderedEquals(['mb:b', 'mb:c']));
      expect(await chaves(), unorderedEquals(['mb:a', 'mb:b', 'mb:c']));
    });

    test('não sei: vai para a categoria própria, sai da fila e não ensina',
        () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();

      expect(await banco.naoSei(pendente('a')), isNull);

      expect(fila(), isEmpty);
      expect((await uma('a')).categoryFk, categoriaNaoSei);
      expect((await database.getCategoryInstanceOrNull(categoriaNaoSei))!.name,
          'Não sei');
      // Nem um título apontado para ela à mão pelo Cashew ensina alguma coisa.
      await ensinar('padaria', categoriaNaoSei, 0);
      servidor.transacoes = [compra('a'), compra('b')];
      await sincronizar();
      expect((await uma('b')).categoryFk, categoriaAClassificar);
      expect((await uma('a')).categoryFk, categoriaNaoSei);
    });

    test(
        'trocar a categoria: continua na fila, pronta, e a próxima já chega nela',
        () async {
      appStateSettings['autoAddAssociatedTitles'] = true;
      addTearDown(() => appStateSettings.remove('autoAddAssociatedTitles'));
      await criarCategoria('comida');
      await criarCategoria('padoca', principal: 'comida');
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();

      final sub = (await database.getCategoryInstanceOrNull('padoca'))!;
      expect(await banco.categorizar(pendente('a'), sub), isNull);

      final a = await uma('a');
      expect((a.categoryFk, a.subCategoryFk), ('comida', 'padoca'));
      expect(fila(), ['mb:a']);
      expect(pendente('a').categoria!.categoryPk, 'comida');
      expect(pendente('a').subcategoria!.categoryPk, 'padoca');
      expect(pendente('a').pronta, isTrue);

      servidor.transacoes = [compra('a'), compra('b')];
      await sincronizar();
      final b = await uma('b');
      expect((b.categoryFk, b.subCategoryFk), ('comida', 'padoca'));
      expect((await uma('a')).subCategoryFk, 'padoca');
    });

    test('apagada no app sai da fila', () async {
      servidor.transacoes = [compra('a'), compra('b')];
      await configurar();
      await sincronizar();

      await database.deleteTransactions(['mb:a'], updateSharedEntry: false);
      expect(await banco.atualizarPendentes(), isNull);

      expect(fila(), ['mb:b']);
      expect(arquivo()['aValidar'], ['mb:b']);
    });

    test('dívida: Pix de quem já foi ligado a um empréstimo vira sugestão',
        () async {
      await criarCategoria('recebi');
      await criarEmprestimo('pai');
      servidor.transacoes = [pix('a', 50, 'João Exemplo')];
      await configurar();
      await sincronizar();
      expect(pendente('a').divida, isNull);
      // O usuário liga pelo Cashew: empréstimo e categoria.
      await salvar((await uma('a'))
          .copyWith(categoryFk: 'recebi', objectiveLoanFk: const Value('pai')));
      expect(await banco.validar(pendente('a')), isNull);

      servidor.transacoes = [
        pix('a', 50, 'João Exemplo'),
        pix('b', 30, 'JOAO EXEMPLO'),
        pix('c', 20, 'Maria Exemplo'),
        pix('d', -10, 'Joao Exemplo'),
      ];
      await sincronizar();

      expect(pendente('b').divida!.objectivePk, 'pai');
      expect(pendente('b').categoriaDaDivida!.categoryPk, 'recebi');
      expect(pendente('c').divida, isNull);
      // Emprestou de novo: a pessoa é a mesma, mas não há exemplo de saída para copiar a categoria.
      expect(pendente('d').divida!.objectivePk, 'pai');
      expect(pendente('d').categoriaDaDivida, isNull);
      expect((await uma('b')).objectiveLoanFk, isNull);

      expect(
          await banco.emprestar(pendente('b'),
              emprestimo: pendente('b').divida),
          isNull);

      final b = await uma('b');
      expect(
          (b.objectiveLoanFk, b.categoryFk, b.amount), ('pai', 'recebi', 30));
      expect(fila(), unorderedEquals(['mb:c', 'mb:d']));
      // A próxima leitura não mexe no que foi confirmado.
      reabrir();
      await sincronizar();
      expect(await uma('b'), b);
      expect((await todas()).length, 4);
    });

    test('dívida recusada: confirma sem ligar ao empréstimo', () async {
      await criarCategoria('recebi');
      await criarCategoria('outra');
      await criarEmprestimo('pai');
      servidor.transacoes = [
        pix('a', 50, 'João Exemplo'),
        pix('b', 30, 'João Exemplo'),
      ];
      await configurar();
      await sincronizar();
      await salvar((await uma('a'))
          .copyWith(categoryFk: 'recebi', objectiveLoanFk: const Value('pai')));
      await salvar((await uma('b')).copyWith(categoryFk: 'outra'));
      await banco.atualizarPendentes();
      expect(pendente('b').divida, isNotNull);

      expect(await banco.validar(pendente('b')), isNull);

      final b = await uma('b');
      expect((b.objectiveLoanFk, b.categoryFk), (null, 'outra'));
    });

    test('empréstimo escolhido na hora: liga, sai da fila e dá para desfazer',
        () async {
      await criarEmprestimo('pai');
      servidor.transacoes = [pix('a', 50, 'João Exemplo')];
      await configurar();
      await sincronizar();
      final p = pendente('a');
      expect(p.divida, isNull);
      expect(p.emprestimos.map((o) => o.objectivePk), ['pai']);

      expect(
          await banco.emprestar(p, emprestimo: p.emprestimos.single), isNull);

      // Sem categoria e sem exemplo: sai de "A classificar", que é só de quem espera na fila.
      var a = await uma('a');
      expect((a.objectiveLoanFk, a.categoryFk), ('pai', categoriaNaoSei));
      expect(fila(), isEmpty);

      expect(await banco.desfazer(p), isNull);

      a = await uma('a');
      expect((a.objectiveLoanFk, a.categoryFk), (null, categoriaAClassificar));
      expect(fila(), ['mb:a']);
    });

    test(
        'pessoa nova: o sentido do empréstimo segue o do dinheiro, e desfazer apaga o que ficou vazio',
        () async {
      servidor.transacoes = [
        pix('veio', 50, 'João Exemplo'),
        pix('foi', -30, 'Bia Exemplo'),
      ];
      await configurar();
      await sincronizar();
      final veio = pendente('veio');

      expect(await banco.emprestar(veio, nome: 'João'), isNull);
      expect(await banco.emprestar(pendente('foi'), nome: 'Bia'), isNull);
      Future<List<Objective>> abertos() => database.getAllObjectives(
          objectiveType: ObjectiveType.loan, isArchived: false);
      // Recebi: peguei emprestado. Mandei: emprestei.
      expect({for (final o in await abertos()) o.name: o.income},
          {'João': false, 'Bia': true});

      expect(await banco.desfazer(veio), isNull);
      expect((await abertos()).map((o) => o.name), ['Bia']);
      expect((await uma('veio')).objectiveLoanFk, isNull);
      expect(fila(), ['mb:veio']);
    });

    test('desfazer "os dois não contam" devolve os dois, como estavam',
        () async {
      servidor.transacoes = [
        pix('veio', 55, 'Ana Exemplo', data: ha(2)),
        pix('foi', -55, 'Ana Exemplo', data: ha(1)),
      ];
      await configurar();
      await sincronizar();
      final p = pendente('foi');
      final par = await banco.devolucaoProvavel(p.transacao);
      final antes = [await uma('foi'), await uma('veio')];

      expect(await banco.naoConta('mb:foi', par: 'mb:veio'), isNull);
      expect(fila(), isEmpty);
      expect(await banco.desfazer(p, par: par, parNaFila: true), isNull);

      expect([await uma('foi'), await uma('veio')], antes);
      expect(fila().toSet(), {'mb:foi', 'mb:veio'});
    });

    test('escolher o gasto tira do empréstimo em que estava', () async {
      await criarEmprestimo('pai');
      await criarCategoria('comida');
      servidor.transacoes = [pix('a', -50, 'João Exemplo')];
      await configurar();
      await sincronizar();
      final p = pendente('a');
      // Ligada pela tela de edição do Cashew, ainda na fila.
      await database.createOrUpdateTransaction(
          p.transacao.copyWith(objectiveLoanFk: const Value('pai')),
          insert: false,
          updateSharedEntry: false);

      expect(
          await banco.validar(p,
              categoria: await database.getCategoryInstance('comida')),
          isNull);
      final a = await uma('a');
      expect((a.objectiveLoanFk, a.categoryFk), (null, 'comida'));
    });

    test('pessoa nova: cria o empréstimo uma vez só, com o nome dela',
        () async {
      servidor.transacoes = [
        pix('a', 50, 'João Exemplo'),
        pix('b', 30, 'João Exemplo'),
      ];
      await configurar();
      await sincronizar();

      expect(
          await banco.emprestar(pendente('a'), nome: 'João Exemplo'), isNull);
      // A segunda já vem sugerida, pela pessoa; pedir de novo pelo nome não cria outro.
      expect(pendente('b').divida!.name, 'João Exemplo');
      expect(
          await banco.emprestar(pendente('b'), nome: 'joão exemplo'), isNull);

      final criados = await database.getAllObjectives(
          objectiveType: ObjectiveType.loan, isArchived: false);
      expect(criados.map((o) => (o.name, o.amount, o.type)),
          [('João Exemplo', 0, ObjectiveType.loan)]);
      expect((await uma('b')).objectiveLoanFk, criados.single.objectivePk);
      expect(fila(), isEmpty);
    });

    test('validar com categoria: grava a categoria e tira da fila', () async {
      appStateSettings['autoAddAssociatedTitles'] = true;
      await criarCategoria('outra');
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      final outra = (await database.getCategoryInstanceOrNull('outra'))!;

      expect(await banco.validar(pendente('a'), categoria: outra), isNull);

      expect((await uma('a')).categoryFk, 'outra');
      expect(fila(), isEmpty);
    });

    test('dívida aceita não troca a categoria que a transação já tem',
        () async {
      await criarCategoria('recebi');
      await criarCategoria('outra');
      await criarEmprestimo('pai');
      servidor.transacoes = [
        pix('a', 50, 'João Exemplo'),
        pix('b', 30, 'João Exemplo'),
      ];
      await configurar();
      await sincronizar();
      await salvar((await uma('a'))
          .copyWith(categoryFk: 'recebi', objectiveLoanFk: const Value('pai')));
      await salvar((await uma('b')).copyWith(categoryFk: 'outra'));
      await banco.atualizarPendentes();

      expect(
          await banco.emprestar(pendente('b'),
              emprestimo: pendente('b').divida),
          isNull);

      final b = await uma('b');
      expect((b.objectiveLoanFk, b.categoryFk), ('pai', 'outra'));
    });

    test('empréstimo arquivado não é sugerido', () async {
      await criarEmprestimo('pai', arquivado: true);
      servidor.transacoes = [
        pix('a', 50, 'João Exemplo'),
        pix('b', 30, 'João Exemplo'),
      ];
      await configurar();
      await sincronizar();
      await salvar(
          (await uma('a')).copyWith(objectiveLoanFk: const Value('pai')));
      await banco.atualizarPendentes();

      expect(pendente('b').divida, isNull);
    });

    test(
        'app atualizado: lê tudo de novo para ter os nomes, sem duplicar; '
        'a fila começa só com o que está sem categoria', () async {
      await criarCategoria('comida');
      await criarCategoria('recebi');
      await criarEmprestimo('pai');
      await ensinar('mercado', 'comida', 0);
      servidor.transacoes = [
        compra('a'),
        compra('b', descricao: 'Mercado Exemplo'),
        pix('c', 50, 'João Exemplo'),
        pix('d', 30, 'João Exemplo'),
      ];
      await configurar();
      await sincronizar();
      await salvar((await uma('c'))
          .copyWith(categoryFk: 'recebi', objectiveLoanFk: const Value('pai')));
      final antes = await todas();
      // O arquivo como a versão anterior do app o gravava.
      final antigo = arquivo()
        ..remove('aValidar')
        ..remove('contrapartes');
      expect(antigo['cursor'], isNotNull);
      File('${pasta.path}/banco.json').writeAsStringSync(jsonEncode(antigo));
      reabrir();
      servidor.leituras.clear();

      await sincronizar();

      expect(servidor.leituras, [null]);
      expect(await todas(), antes);
      expect(fila(), unorderedEquals(['mb:a', 'mb:d']));
      expect(pendente('d').divida!.objectivePk, 'pai');
      expect(arquivo()['contrapartes'],
          {'c': 'João Exemplo', 'd': 'João Exemplo'});
      // Daí em diante, só o que mudou.
      await sincronizar();
      expect(servidor.leituras.last, isNotNull);
    });

    test('sem internet a fila aparece do mesmo jeito', () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      reabrir();
      expect(fila(), isEmpty);
      servidor.status = 500;

      await banco.sincronizar();

      expect(banco.estado.value.ultimoErro, isNotNull);
      expect(fila(), ['mb:a']);
    });

    test('toque durante a leitura: vale a transação como ficou, sem duplicar',
        () async {
      servidor.transacoes = [compra('a', data: '2026-12-10')];
      await configurar();
      await sincronizar();
      final velha = pendente('a');
      // O banco troca a transação por outra enquanto o toque espera a leitura.
      servidor.transacoes = [compra('a2', data: '2026-12-11')];
      servidor.removidas = ['a'];
      Future<String?>? toque;
      // Sem esperar: o toque só anda depois que a leitura sai da fila.
      servidor.durante = () async {
        toque ??= banco.naoSei(velha);
      };

      await sincronizar();
      expect(await toque, isNull);

      expect(await chaves(), ['mb:a2']);
      expect((await uma('a2')).categoryFk, categoriaAClassificar);
      expect(fila(), ['mb:a2']);
    });

    test('cópia velha da tela não desfaz edição nem traz de volta a apagada',
        () async {
      servidor.transacoes = [compra('a'), compra('b')];
      await configurar();
      await sincronizar();
      final (a, b) = (pendente('a'), pendente('b'));
      await salvar((await uma('a')).copyWith(amount: -1.23, note: 'nota'));
      await database.deleteTransactions(['mb:b'], updateSharedEntry: false);

      expect(await banco.naoSei(a), isNull);
      expect(await banco.naoSei(b), isNull);

      final gravada = await uma('a');
      expect((gravada.amount, gravada.note, gravada.categoryFk),
          (-1.23, 'nota', categoriaNaoSei));
      expect(await chaves(), ['mb:a']);
      expect(fila(), isEmpty);
    });

    test(
        'categoria escolhida vale mesmo confirmando com a dívida de uma cópia velha',
        () async {
      await criarCategoria('recebi');
      await criarCategoria('outra');
      await criarEmprestimo('pai');
      servidor.transacoes = [
        pix('a', 50, 'João Exemplo'),
        pix('b', 30, 'João Exemplo'),
      ];
      await configurar();
      await sincronizar();
      await salvar((await uma('a'))
          .copyWith(categoryFk: 'recebi', objectiveLoanFk: const Value('pai')));
      await banco.atualizarPendentes();
      final velha = pendente('b');
      expect(velha.categoria, isNull);

      final outra = (await database.getCategoryInstanceOrNull('outra'))!;
      expect(await banco.categorizar(velha, outra), isNull);
      expect(await banco.emprestar(velha, emprestimo: velha.divida), isNull);

      final b = await uma('b');
      expect((b.objectiveLoanFk, b.categoryFk), ('pai', 'outra'));
    });

    test(
        'Pix e nome vazio não ensinam título: o próximo Pix chega sem categoria',
        () async {
      appStateSettings['autoAddAssociatedTitles'] = true;
      addTearDown(() => appStateSettings.remove('autoAddAssociatedTitles'));
      await criarCategoria('comida');
      servidor.transacoes = [
        pix('a', -50, 'João Exemplo'),
        compra('v', descricao: ' '),
      ];
      await configurar();
      await sincronizar();
      expect(pendente('a').pessoa, 'João Exemplo');
      expect(pendente('v').pessoa, isNull);

      final comida = (await database.getCategoryInstanceOrNull('comida'))!;
      expect(await banco.categorizar(pendente('a'), comida), isNull);
      expect(await banco.categorizar(pendente('v'), comida), isNull);

      expect((await uma('a')).categoryFk, 'comida');
      expect(await database.select(database.associatedTitles).get(), isEmpty);
      servidor.transacoes = [
        pix('a', -50, 'João Exemplo'),
        compra('v', descricao: ' '),
        pix('b', 500, 'Maria Exemplo'),
      ];
      await sincronizar();
      expect((await uma('b')).categoryFk, categoriaAClassificar);
    });

    test('apagar todos os dados esvazia a fila', () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      expect(fila(), ['mb:a']);

      expect(await banco.esquecerTudo(), isNull);

      expect(fila(), isEmpty);
    });

    test('desconectar esvazia a fila na tela e guarda para a volta', () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();

      expect(await banco.desconectar(), isNull);
      expect(fila(), isEmpty);

      await parear();
      await sincronizar();
      expect(fila(), ['mb:a']);
    });
  });
}
