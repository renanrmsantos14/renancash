/// Fila de validação: o que chega do banco espera o usuário confirmar, trocar a categoria ou dizer que não sabe.
library;

import 'package:banco_nucleo/banco_nucleo.dart';
import 'package:budget/banco/cashew.dart';
import 'package:budget/banco/dados.dart';
import 'package:budget/banco/sugestao_divida.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pages/addTransactionPage.dart' show addAssociatedTitles;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:drift/drift.dart';

/// Com "Outra", duas linhas de quatro.
const quantosAtalhos = 7;

class Pendente {
  const Pendente({
    required this.transacao,
    required this.carteira,
    this.pessoa,
    this.categoria,
    this.subcategoria,
    this.divida,
    this.categoriaDaDivida,
    this.subcategoriaDaDivida,
    this.atalhos = const [],
  });

  final Transaction transacao;

  /// Nome da carteira.
  final String carteira;

  /// Quem pagou ou recebeu, quando o banco informa (Pix, transferência).
  final String? pessoa;

  /// Categoria da transação; nula enquanto está em "A classificar".
  final TransactionCategory? categoria;
  final TransactionCategory? subcategoria;

  /// Empréstimo sugerido: aquele a que o usuário ligou, por último, outra transação da mesma pessoa.
  final Objective? divida;

  /// A categoria que ele usou nesse empréstimo, no mesmo sentido. Só vale se a dívida for aceita.
  final TransactionCategory? categoriaDaDivida;
  final TransactionCategory? subcategoriaDaDivida;

  /// As categorias que ele mais usa, para escolher com um toque.
  final List<TransactionCategory> atalhos;

  String get chave => transacao.transactionPk;

  /// Dá para confirmar sem escolher categoria?
  bool pronta({required bool comDivida}) =>
      categoria != null ||
      comDivida && divida != null && categoriaDaDivida != null;
}

/// Quem pagou ou recebeu, por transação do app, quando o banco informa.
Map<String, String> pessoasDe(DadosBanco dados) => {
      for (final i in dados.registro.importadas)
        for (final v in i.vinculos)
          if (dados.contrapartes?[v.id] case final nome?) i.chave: nome,
    };

/// A fila acertada com o que está no app e as pendentes, das mais novas para as mais antigas.
///
/// Fila ainda não montada (app atualizado): entra só o que está em "A classificar". O resto já foi visto no app e
/// não volta como pendência antiga.
Future<(Set<String>, List<Pendente>)> lerPendentes(DadosBanco dados) async {
  final linhas = await (database.select(database.transactions)
        ..where((t) => t.transactionPk.like('$prefixoBanco%')))
      .get();
  final fila = {
    for (final t in linhas)
      if (dados.aValidar?.contains(t.transactionPk) ??
          t.categoryFk == categoriaAClassificar)
        t.transactionPk,
  };
  if (fila.isEmpty) return (fila, const <Pendente>[]);

  final emprestimos = {
    for (final o in await database.getAllObjectives(
        objectiveType: ObjectiveType.loan, isArchived: false))
      o.objectivePk: o,
  };
  final sugestoes = sugerirDividas(
    importadas: dados.registro.importadas,
    contrapartes: dados.contrapartes ?? const {},
    locais: [
      for (final t in linhas)
        (
          chave: t.transactionPk,
          centavos: (t.amount * 100).round(),
          data: diaDe(t.dateCreated),
          categoria: t.categoryFk,
          subcategoria: t.subCategoryFk,
          emprestimo: t.objectiveLoanFk,
        ),
    ],
    emprestimos: emprestimos.keys.toSet(),
    pendentes: fila,
  );
  final categorias = {
    for (final c in await database.getAllCategories(
        allCategories: true, includeSubCategories: true))
      c.categoryPk: c,
  };
  final usos = database.transactions.transactionPk.count();
  final maisUsadas = await (database.selectOnly(database.transactions)
        ..addColumns([database.transactions.categoryFk, usos])
        ..groupBy([database.transactions.categoryFk])
        ..orderBy([OrderingTerm.desc(usos)]))
      .map((l) => l.read(database.transactions.categoryFk))
      .get();
  final atalhos = [
    for (final pk in maisUsadas)
      if (pk != categoriaAClassificar &&
          pk != categoriaNaoSei &&
          pk != categoriaAjuste)
        if (categorias[pk] case final c?) c,
  ].take(quantosAtalhos).toList();
  final pessoas = pessoasDe(dados);
  final carteiras = {
    for (final w in await database.getAllWallets()) w.walletPk: w.name,
  };
  final pendentes = [
    for (final t in linhas)
      if (fila.contains(t.transactionPk))
        Pendente(
          transacao: t,
          carteira: carteiras[t.walletFk] ?? '',
          pessoa: pessoas[t.transactionPk],
          atalhos: atalhos,
          categoria: t.categoryFk == categoriaAClassificar
              ? null
              : categorias[t.categoryFk],
          subcategoria: categorias[t.subCategoryFk],
          divida: emprestimos[sugestoes[t.transactionPk]?.emprestimo],
          categoriaDaDivida: categorias[sugestoes[t.transactionPk]?.categoria],
          subcategoriaDaDivida:
              categorias[sugestoes[t.transactionPk]?.subcategoria],
        ),
  ]..sort((a, b) => b.transacao.dateCreated.compareTo(a.transacao.dateCreated));
  return (fila, pendentes);
}

Future<void> _gravar(Transaction t) async {
  await database.createOrUpdateTransaction(t,
      insert: false, updateSharedEntry: false);
}

/// Confirma como está. Com a dívida aceita, liga ao empréstimo e, se a transação ainda não tem categoria, usa a do
/// exemplo.
Future<void> gravarValidacao(Pendente p, {required bool comDivida}) async {
  final divida = comDivida ? p.divida : null;
  if (divida == null) return;
  final semCategoria = p.categoria == null && p.categoriaDaDivida != null;
  await _gravar(p.transacao.copyWith(
    objectiveLoanFk: Value(divida.objectivePk),
    categoryFk: semCategoria ? p.categoriaDaDivida!.categoryPk : null,
    subCategoryFk: semCategoria
        ? Value(p.subcategoriaDaDivida?.categoryPk)
        : const Value.absent(),
  ));
}

Future<void> gravarNaoSei(Pendente p) async {
  await garantirCategorias();
  await _gravar(p.transacao.copyWith(
    categoryFk: categoriaNaoSei,
    subCategoryFk: const Value(null),
  ));
}

/// Troca a categoria e ensina o título, como a tela de transação do Cashew: a próxima do mesmo lugar já chega nela.
/// Pix e transferência não ensinam: a descrição é a mesma para qualquer pessoa, e todo Pix passaria a chegar nela.
Future<void> gravarCategoria(Pendente p, TransactionCategory escolhida) async {
  final principal = escolhida.mainCategoryPk;
  await _gravar(p.transacao.copyWith(
    categoryFk: principal ?? escolhida.categoryPk,
    subCategoryFk: Value(principal == null ? null : escolhida.categoryPk),
  ));
  if (p.pessoa == null && p.transacao.name.trim().isNotEmpty) {
    await addAssociatedTitles(p.transacao.name, escolhida);
  }
}
