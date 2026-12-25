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

Future<bool> carteiraEmReal(String chave) async =>
    (await database.getWalletInstanceOrNull(chave))?.currency == 'brl';

/// O banco manda valores em real: noutra moeda o app os converteria errado.
Future<void> conferirCarteira(String chave) async {
  final carteira = await database.getWalletInstanceOrNull(chave);
  if (carteira == null) {
    throw const FalhaBanco('A carteira escolhida não existe mais.');
  }
  if (carteira.currency != 'brl') {
    throw FalhaBanco('A carteira "${carteira.name}" não está em real.');
  }
}

Future<void> criarCarteira(String chave, String? nome) async {
  await database.createOrUpdateWallet(TransactionWallet(
    walletPk: chave,
    name: nome ?? 'Conta do banco',
    dateCreated: DateTime.now(),
    order: (await database.getTotalCountOfWallets()).first ?? 0,
    currency: 'brl',
    decimals: 2,
    homePageWidgetDisplay: defaultWalletHomePageWidgetDisplay,
  ));
}

Future<void> garantirCategorias() async {
  await initializeBalanceCorrectionCategory();
  if (await database.getCategoryInstanceOrNull(categoriaAClassificar) != null) {
    return;
  }
  await database.createOrUpdateCategory(
    TransactionCategory(
      categoryPk: categoriaAClassificar,
      name: 'A classificar',
      colour: toHexString(Colors.blueGrey),
      iconName: 'magnifying-glass.png',
      dateCreated: DateTime.now(),
      order: (await database.getTotalCountOfCategories()).first ?? 0,
      income: false,
    ),
    updateSharedEntry: false,
  );
}

Future<List<TransacaoLocal>> transacoesDoBanco() async {
  final linhas = await (database.select(database.transactions)
        ..where((t) => t.transactionPk.like('$prefixoBanco%')))
      .get();
  return [for (final t in linhas) _local(t)];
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

/// Chaves das transações do banco que saíram do app na mesma hora em que a carteira foi apagada.
Future<Set<String>> apagadasComACarteira(String carteira) async {
  final exclusao = await (database.select(database.deleteLogs)
        ..where((l) =>
            l.type.equals(DeleteLogType.TransactionWallet.index) &
            l.entryPk.equals(carteira))
        ..orderBy([(l) => OrderingTerm.desc(l.dateTimeModified)])
        ..limit(1))
      .getSingleOrNull();
  if (exclusao == null) return {};
  final quando = exclusao.dateTimeModified;
  final linhas = await (database.select(database.deleteLogs)
        ..where((l) =>
            l.type.equals(DeleteLogType.Transaction.index) &
            l.entryPk.like('$prefixoBanco%') &
            l.dateTimeModified
                .isBetweenValues(quando.subtract(_juntoComACarteira), quando)))
      .get();
  return {for (final l in linhas) l.entryPk};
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
