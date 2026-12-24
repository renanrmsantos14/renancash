import 'dart:convert';
import 'dart:io';

import 'package:banco_nucleo/banco_nucleo.dart';
import 'package:budget/banco/banco.dart' hide banco;
import 'package:budget/banco/banco.dart' as app show banco;
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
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

  /// Roda no meio da leitura, com a resposta ainda por sair.
  Future<void> Function()? durante;

  /// `desde` de cada leitura recebida.
  final leituras = <String?>[];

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
      if (r.headers.value('authorization') != 'Bearer $_token') saida = 401;
      resposta = {
        'agora': '2026-12-24T12:00:0${leituras.length % 10}.000Z',
        'completo': desde == null,
        'contas': contas,
        'transacoes': transacoes,
        'removidas': removidas,
        'config': {},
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
}) =>
    {
      'id': id,
      'type': type,
      'subtype': null,
      'name': name,
      'bank': 'Banco Teste',
      'balance': 10.5,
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

class PastaDoApp extends PathProviderPlatform {
  PastaDoApp(this.pasta);

  final Directory pasta;

  @override
  Future<String?> getApplicationSupportPath() async => pasta.path;
}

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
  Future<void> apagarCarteira(String chave) async {
    await database.deleteWalletsTransactions(chave);
    await (database.delete(database.wallets)
          ..where((w) => w.walletPk.equals(chave)))
        .go();
  }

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
      expect(
        (a.dateCreated.year, a.dateCreated.month, a.dateCreated.day),
        (2026, 12, 20),
      );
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
      expect((await todas()).map((t) => t.transactionPk), ['mb:a', 'mb:c']);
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
      expect((await todas()).map((t) => t.transactionPk),
          ['mb:a', 'mb:a2', 'mb:nova']);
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
      expect((await todas()).map((t) => t.transactionPk), ['mb:e']);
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
      expect((await todas()).map((t) => t.transactionPk), ['mb:b']);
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

    test('arquivo não gravado: a próxima leitura não duplica', () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      final bloqueio = Directory('${pasta.path}/banco.json.novo')..createSync();
      await banco.sincronizar();
      expect(banco.estado.value.ultimoErro, contains('gravar'));
      expect(await todas(), hasLength(1));
      bloqueio.deleteSync();
      reabrir();
      await sincronizar();
      expect(await todas(), hasLength(1));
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
      expect((await todas()).map((t) => t.transactionPk).toSet(),
          {'mb:b', 'mb:d'});
      expect(await database.getWalletInstanceOrNull('mb:cartao'), isNull);
      expect(jsonEncode(arquivo()['registro']), isNot(contains('mb:c"')));

      // Marcar de novo na tela refaz a carteira e traz as transações dela.
      await escolher();
      await sincronizar();
      expect(banco.estado.value.contasSemCarteira, isEmpty);
      expect((await todas()).map((t) => t.transactionPk).toSet(),
          {'mb:a', 'mb:b', 'mb:c', 'mb:d'});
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
    test('backup restaurado descarta registro e cursor', () async {
      servidor.transacoes = [compra('a'), compra('b', data: '2026-12-21')];
      await configurar();
      await sincronizar();
      // O backup é de antes da "b": a falta dela não é do usuário.
      await (database.delete(database.transactions)
            ..where((t) => t.transactionPk.equals('mb:b')))
          .go();
      reabrir();
      await banco.esquecerImportadas();
      expect(arquivo()['cursor'], isNull);
      expect((arquivo()['registro'] as Map)['importadas'], isEmpty);
      servidor.leituras.clear();
      await sincronizar();
      expect(servidor.leituras, [null]);
      expect((await todas()).map((t) => t.transactionPk), ['mb:a', 'mb:b']);
    });

    test('os ganchos do app só descartam depois de restaurar', () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      PathProviderPlatform.instance = PastaDoApp(pasta);
      addTearDown(() => isDatabaseImportedOnThisSession = false);

      appStateSettings['hasOnboarded'] = true;
      await prepararBanco();
      expect(arquivo()['cursor'], isNotNull);

      isDatabaseImportedOnThisSession = true;
      await prepararBanco();
      expect(arquivo()['cursor'], isNull);

      servidor.leituras.clear();
      sincronizarBanco();
      await app.banco.sincronizar();
      expect(servidor.leituras, [null]);
      expect(await todas(), hasLength(1));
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
      expect((await todas()).map((t) => t.transactionPk), ['mb:a']);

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
      expect(banco.estado.value.escolhidas.last.ids, ['novo', 'cartao']);
    });

    test('carteira que virou a principal do Cashew segue reconhecendo',
        () async {
      servidor.transacoes = [compra('a')];
      await configurar();
      await sincronizar();
      // O mesmo que apagar a carteira "0": o Cashew passa esta para a chave "0".
      final carteira = await database.getWalletInstance('mb:cartao');
      await database.createOrUpdateWallet(carteira.copyWith(walletPk: '0'));
      await salvar((await uma('a')).copyWith(walletFk: '0'));
      await apagarCarteira('mb:cartao');
      await sincronizar();
      expect(banco.estado.value.contasSemCarteira, hasLength(1));

      await escolher(contas: [
        (conta: 'corrente', carteira: null),
        (conta: 'cartao', carteira: '0'),
      ]);
      servidor
        ..contas = [
          conta('corrente', 'BANK', 'Conta corrente'),
          conta('cartao', 'CREDIT', 'Cartão', removida: 1),
          conta('cartao-2', 'CREDIT', 'Cartão'),
        ]
        ..transacoes = [compra('a'), compra('x', conta: 'cartao-2')];
      await sincronizar();
      expect((await todas()).map((t) => t.transactionPk), ['mb:a']);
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
}
