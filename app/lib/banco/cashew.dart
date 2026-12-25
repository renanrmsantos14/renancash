import 'package:banco_nucleo/banco_nucleo.dart';
import 'package:budget/banco/cliente.dart' show FalhaBanco;
import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pages/addWalletPage.dart'
    show initializeBalanceCorrectionCategory;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:drift/drift.dart';
import 'package:flutter/material.dart' show Colors;

/// `AAAA-MM-DD` no calendário do aparelho.
String diaDe(DateTime data) => data.toIso8601String().substring(0, 10);

Future<Set<String>> chavesDasCarteiras() async => {
      for (final w in await database.getAllWallets()) w.walletPk,
    };

Future<Set<String>> chavesDasCarteirasEmReal() async => {
      for (final w in await database.getAllWallets())
        if (w.currency == moedaDoBanco) w.walletPk,
    };

/// O banco manda valores em real: noutra moeda o app os converteria errado.
const moedaDoBanco = 'brl';

/// A carteira principal do Cashew. A chave nunca some: apagada, outra carteira assume a chave.
const carteiraPrincipal = '0';

Future<bool> carteiraEmReal(String chave) async =>
    (await database.getWalletInstanceOrNull(chave))?.currency == moedaDoBanco;

Future<void> conferirCarteira(String chave) async {
  final carteira = await database.getWalletInstanceOrNull(chave);
  if (carteira == null) {
    throw const FalhaBanco('A carteira escolhida não existe mais.');
  }
  if (carteira.currency != moedaDoBanco) {
    throw FalhaBanco('A carteira "${carteira.name}" não está em real.');
  }
}

Future<void> criarCarteira(String chave, String? nome) async {
  await database.createOrUpdateWallet(TransactionWallet(
    walletPk: chave,
    name: nome ?? 'Conta do banco',
    dateCreated: DateTime.now(),
    order: (await database.getTotalCountOfWallets()).first ?? 0,
    currency: moedaDoBanco,
    decimals: 2,
    homePageWidgetDisplay: defaultWalletHomePageWidgetDisplay,
  ));
}

Future<void> garantirCategorias() async {
  await initializeBalanceCorrectionCategory();
  for (final (chave, nome, icone) in const [
    (categoriaAClassificar, 'A classificar', 'magnifying-glass.png'),
    (categoriaNaoSei, 'Não sei', 'magic-box.png'),
  ]) {
    if (await database.getCategoryInstanceOrNull(chave) != null) continue;
    await database.createOrUpdateCategory(
      TransactionCategory(
        categoryPk: chave,
        name: nome,
        colour: toHexString(Colors.blueGrey),
        iconName: icone,
        dateCreated: DateTime.now(),
        order: (await database.getTotalCountOfCategories()).first ?? 0,
        income: false,
      ),
      updateSharedEntry: false,
    );
  }
}

Future<List<TransacaoLocal>> transacoesDoBanco() async {
  final linhas = await (database.select(database.transactions)
        ..where((t) => t.transactionPk.like('$prefixoBanco%')))
      .get();
  return [for (final t in linhas) _local(t)];
}

/// Total de cada carteira, em centavos, como o Cashew soma em "Corrigir saldo total": tudo o que está pago nela.
Future<Map<String, int>> totaisDasCarteiras() async {
  final t = database.transactions;
  final total = t.amount.sum();
  final linhas = await (database.selectOnly(t)
        ..addColumns([t.walletFk, total])
        ..where(t.paid.equals(true))
        ..groupBy([t.walletFk]))
      .get();
  return {
    for (final l in linhas)
      l.read(t.walletFk)!: ((l.read(total) ?? 0) * 100).round(),
  };
}

/// Chaves das transações do banco apagadas no app, pelo usuário ou pelo importador: o Cashew registra toda exclusão.
Future<Set<String>> transacoesApagadas() async {
  final linhas = await (database.select(database.deleteLogs)
        ..where((l) =>
            l.type.equals(DeleteLogType.Transaction.index) &
            l.entryPk.like('$prefixoBanco%')))
      .get();
  return {for (final l in linhas) l.entryPk};
}

// Ao apagar uma carteira, o Cashew registra a exclusão das transações dela e, em seguida, a da carteira; ao juntar
// carteiras ou trocar a principal, só a da carteira. O intervalo cobre uma carteira de milhares de transações.
const _juntoComACarteira = Duration(minutes: 1);

typedef _Exclusao = ({String carteira, Set<String> transacoes});

/// As carteiras apagadas, na ordem, cada uma com as transações do banco que saíram do app com ela: as registradas entre
/// a exclusão da carteira anterior e a dela.
Future<List<_Exclusao>> _exclusoes() async {
  final linhas = await (database.select(database.deleteLogs)
        ..where((l) =>
            l.type.equals(DeleteLogType.TransactionWallet.index) |
            (l.type.equals(DeleteLogType.Transaction.index) &
                l.entryPk.like('$prefixoBanco%')))
        ..orderBy([(l) => OrderingTerm.asc(l.rowId)]))
      .get();
  final exclusoes = <_Exclusao>[];
  var antes = <DeleteLog>[];
  for (final l in linhas) {
    if (l.type == DeleteLogType.Transaction) {
      antes.add(l);
      continue;
    }
    final desde = l.dateTimeModified.subtract(_juntoComACarteira);
    exclusoes.add((
      carteira: l.entryPk,
      transacoes: {
        for (final t in antes)
          if (!t.dateTimeModified.isBefore(desde)) t.entryPk,
      },
    ));
    antes = [];
  }
  return exclusoes;
}

/// Quantas vezes a carteira foi apagada no app. Juntar carteiras e trocar a principal registram a exclusão da carteira que
/// sai, nunca a da principal: a da principal só existe quando o usuário a apagou.
Future<int> exclusoesDaCarteira(String carteira) async =>
    (await _exclusoes()).where((e) => e.carteira == carteira).length;

/// Chaves das transações do banco que saíram do app com a carteira, ou com outra apagada depois dela: juntada ou
/// promovida a principal, as transações dela passam a morar noutra. `vezes`: quantas das últimas exclusões da carteira
/// contam.
Future<Set<String>> apagadasComACarteira(String carteira,
    {int vezes = 1}) async {
  final exclusoes = await _exclusoes();
  final dela = [
    for (final (i, e) in exclusoes.indexed)
      if (e.carteira == carteira) i,
  ];
  if (dela.isEmpty || vezes < 1) return {};
  final primeira = dela[dela.length > vezes ? dela.length - vezes : 0];
  return {for (final e in exclusoes.skip(primeira)) ...e.transacoes};
}

/// Mais recentes primeiro, só os de categoria que ainda existe.
Future<List<TituloAssociado>> titulosAssociados() async {
  final categorias = {
    for (final c in await database.getAllCategories(includeSubCategories: true))
      c.categoryPk,
  };
  return [
    for (final t in await database.getAllAssociatedTitles())
      if (categorias.contains(t.categoryFk))
        TituloAssociado(t.title, t.categoryFk),
  ];
}

Future<void> aplicarPlano(PlanoImportacao plano) async {
  if (plano.remover.isNotEmpty) {
    await database.deleteTransactions(plano.remover, updateSharedEntry: false);
  }
  for (final l in plano.inserir) {
    await database.createOrUpdateTransaction(
      _transacao(l),
      insert: false,
      updateSharedEntry: false,
    );
  }
}

Transaction _transacao(Lancamento l) {
  final dia = DateTime.parse(l.data);
  // Meio-dia: numa viagem para um fuso até doze horas distante a transação continua no mesmo dia.
  final data = DateTime(dia.year, dia.month, dia.day, 12);
  return Transaction(
    transactionPk: l.chave,
    name: l.nome,
    amount: l.valor,
    note: '',
    categoryFk: l.categoria,
    walletFk: l.carteira,
    dateCreated: data,
    originalDateDue: data,
    income: l.receita,
    upcomingTransactionNotification: true,
    paid: true,
    createdAnotherFutureTransaction: false,
    skipPaid: false,
  );
}

TransacaoLocal _local(Transaction t) {
  // Título ensinado numa subcategoria: o Cashew guarda a principal em categoryFk e a ensinada em subCategoryFk.
  final categoria = t.subCategoryFk ?? t.categoryFk;
  final centavos = (t.amount * 100).round();
  final data = diaDe(t.dateCreated);
  final comoLancada = _transacao(Lancamento(
    chave: t.transactionPk,
    carteira: t.walletFk,
    nome: t.name,
    centavos: centavos,
    data: data,
    categoria: t.categoryFk,
  ));
  return TransacaoLocal(
    chave: t.transactionPk,
    carteira: t.walletFk,
    nome: t.name,
    centavos: centavos,
    data: data,
    categoria: categoria,
    // Compara a linha inteira: o que o importador não grava e está diferente foi o usuário que mudou.
    outraEdicao: t !=
        comoLancada.copyWith(
          amount: t.amount,
          subCategoryFk: Value(t.subCategoryFk),
          dateCreated: t.dateCreated,
          dateTimeModified: Value(t.dateTimeModified),
          originalDateDue: Value(t.originalDateDue),
        ),
  );
}
