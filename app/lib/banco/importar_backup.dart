/// Traz de um backup do Cashew (o arquivo do banco local dele) as categorias, os títulos ensinados e os orçamentos
/// que ainda não existem aqui. Não toca em transação, carteira nem no que já existe; pode rodar mais de uma vez.
library;

import 'dart:io';

import 'package:banco_nucleo/banco_nucleo.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';

typedef Importado = ({int categorias, int titulos, int orcamentos});

/// `pasta`: onde fica a cópia de trabalho. O backup é aberto numa cópia: abrir pode migrar o esquema, e o arquivo do
/// usuário não é alterado.
Future<Importado> importarDoBackup(File backup, Directory pasta) async {
  final copia = await backup.copy('${pasta.path}/backup-a-importar.sqlite');
  final origem = FinanceDatabase(NativeDatabase(copia));
  try {
    final categorias = await (origem.select(origem.categories)
          ..orderBy([(c) => OrderingTerm.asc(c.order)]))
        .get();
    final titulos = await (origem.select(origem.associatedTitles)
          ..orderBy([(t) => OrderingTerm.asc(t.order)]))
        .get();
    final orcamentos = await origem.select(origem.budgets).get();
    return await database
        .transaction(() => _gravar(categorias, titulos, orcamentos));
  } finally {
    await origem.close();
    if (await copia.exists()) await copia.delete();
  }
}

String _mesma(String nome, String? principal) =>
    '${principal ?? ''}|${normalizar(nome)}';

Future<Importado> _gravar(
  List<TransactionCategory> categorias,
  List<TransactionAssociatedTitle> titulos,
  List<Budget> orcamentos,
) async {
  final aqui = await database.getAllCategories(
      allCategories: true, includeSubCategories: true);
  // Chave do backup → chave aqui. Existe aqui com a mesma chave ou com o mesmo nome no mesmo lugar: é a mesma.
  final chaveAqui = <String, String>{};
  final porChave = {for (final c in aqui) c.categoryPk};
  final porNome = {
    for (final c in aqui) _mesma(c.name, c.mainCategoryPk): c.categoryPk,
  };
  var ordem = aqui.length;
  var criadas = 0;
  // Principais antes das subcategorias, que apontam para elas.
  for (final sub in [false, true]) {
    for (final c in categorias) {
      if ((c.mainCategoryPk != null) != sub) continue;
      // As do importador ("A classificar", "Não sei") e o ajuste de saldo já existem aqui com chave fixa.
      if (c.categoryPk == categoriaAjuste ||
          c.categoryPk.startsWith(prefixoBanco)) {
        continue;
      }
      final principal = sub ? chaveAqui[c.mainCategoryPk] : null;
      if (sub && principal == null) continue;
      final existente = porChave.contains(c.categoryPk)
          ? c.categoryPk
          : porNome[_mesma(c.name, principal)];
      if (existente != null) {
        chaveAqui[c.categoryPk] = existente;
        continue;
      }
      await database.createOrUpdateCategory(
        c.copyWith(order: ordem++, mainCategoryPk: Value(principal)),
        updateSharedEntry: false,
      );
      chaveAqui[c.categoryPk] = c.categoryPk;
      porNome[_mesma(c.name, principal)] = c.categoryPk;
      criadas++;
    }
  }

  final titulosAqui = await database.getAllAssociatedTitles();
  final jaEnsinados = {
    for (final t in titulosAqui) '${t.categoryFk}|${normalizar(t.title)}',
  };
  var ordemDoTitulo = titulosAqui.length;
  var ensinados = 0;
  for (final t in titulos) {
    final categoria = chaveAqui[t.categoryFk];
    if (categoria == null || t.title.trim().isEmpty) continue;
    if (!jaEnsinados.add('$categoria|${normalizar(t.title)}')) continue;
    await database.createOrUpdateAssociatedTitle(
      t.copyWith(categoryFk: categoria, order: ordemDoTitulo++),
      insert: true,
    );
    ensinados++;
  }

  final orcamentosAqui = await database.getAllBudgets();
  final nomes = {for (final b in orcamentosAqui) normalizar(b.name)};
  var ordemDoOrcamento = orcamentosAqui.length;
  var recriados = 0;
  List<String>? daqui(List<String>? chaves) => chaves == null
      ? null
      : [
          for (final c in chaves)
            if (chaveAqui[c] case final chave?) chave,
        ];
  for (final b in orcamentos) {
    // Orçamento compartilhado depende de uma conta que este app não tem.
    if (b.sharedKey != null || !nomes.add(normalizar(b.name))) continue;
    await database.createOrUpdateBudget(
      b.copyWith(
        order: ordemDoOrcamento++,
        // As carteiras do backup não existem aqui: vale para todas.
        walletFks: const Value(null),
        walletFk: '0',
        categoryFks: Value(daqui(b.categoryFks)),
        categoryFksExclude: Value(daqui(b.categoryFksExclude)),
      ),
      updateSharedEntry: false,
    );
    recriados++;
  }
  return (categorias: criadas, titulos: ensinados, orcamentos: recriados);
}
