import 'dart:io';

import 'package:banco_nucleo/banco_nucleo.dart';
import 'package:budget/banco/importar_backup.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

TransactionCategory _categoria(String pk, String nome,
        {String? principal, int ordem = 0}) =>
    TransactionCategory(
      categoryPk: pk,
      name: nome,
      dateCreated: DateTime(2026),
      order: ordem,
      income: false,
      mainCategoryPk: principal,
    );

TransactionAssociatedTitle _titulo(
        String titulo, String categoria, int ordem) =>
    TransactionAssociatedTitle(
      associatedTitlePk: '$titulo-$categoria',
      categoryFk: categoria,
      title: titulo,
      dateCreated: DateTime(2026),
      order: ordem,
      isExactMatch: false,
    );

Budget _orcamento(String nome, {String? compartilhado}) => Budget(
      budgetPk: 'orc-$nome',
      name: nome,
      amount: 1300,
      startDate: DateTime(2026, 6, 5),
      endDate: DateTime(2026, 7, 5),
      walletFks: const ['carteira-antiga'],
      categoryFks: null,
      categoryFksExclude: const ['trabalho', 'sumida'],
      income: false,
      archived: false,
      addedTransactionsOnly: false,
      periodLength: 1,
      reoccurrence: BudgetReoccurence.monthly,
      dateCreated: DateTime(2026),
      pinned: true,
      order: 0,
      walletFk: 'carteira-antiga',
      sharedKey: compartilhado,
      isAbsoluteSpendingLimit: false,
    );

void main() {
  late Directory pasta;
  late File backup;

  /// Um arquivo como o backup do Cashew: o banco local dele.
  Future<void> criarBackup(
      Future<void> Function(FinanceDatabase) preencher) async {
    final origem = FinanceDatabase(NativeDatabase(backup));
    await preencher(origem);
    await origem.close();
  }

  setUp(() async {
    database = FinanceDatabase(NativeDatabase.memory());
    pasta = await Directory.systemTemp.createTemp('backup_test');
    backup = File('${pasta.path}/cashew.sql');
    await criarBackup((o) async {
      for (final c in [
        _categoria('comida', 'Comida', ordem: 0),
        _categoria('mercado', 'Mercado', principal: 'comida', ordem: 1),
        _categoria('trabalho', 'Trabalho', ordem: 2),
        _categoria('transp-antiga', 'Transporte', ordem: 3),
        _categoria('uber', 'Uber', principal: 'transp-antiga', ordem: 4),
        _categoria(categoriaAClassificar, 'A classificar', ordem: 5),
      ]) {
        await o.createOrUpdateCategory(c, updateSharedEntry: false);
      }
      await o.createOrUpdateAssociatedTitle(_titulo('padaria', 'mercado', 0));
      await o.createOrUpdateAssociatedTitle(_titulo('99 corrida', 'uber', 1));
      await o.createOrUpdateAssociatedTitle(_titulo('solto', 'nao-existe', 2));
      await o.createOrUpdateBudget(_orcamento('Gasto Mensal'),
          updateSharedEntry: false);
      await o.createOrUpdateBudget(_orcamento('Dividido', compartilhado: 'k'),
          updateSharedEntry: false);
    });
  });
  tearDown(() async {
    await database.close();
    await pasta.delete(recursive: true);
  });

  Future<Map<String, TransactionCategory>> categorias() async => {
        for (final c in await database.getAllCategories(
            allCategories: true, includeSubCategories: true))
          c.categoryPk: c,
      };

  test('cria o que falta, com subcategoria, título e orçamento ligados',
      () async {
    final r = await importarDoBackup(backup, pasta);

    expect(r, (categorias: 5, titulos: 2, orcamentos: 1));
    final c = await categorias();
    expect(c['mercado']!.mainCategoryPk, 'comida');
    expect(c['uber']!.mainCategoryPk, 'transp-antiga');
    expect(c.containsKey(categoriaAClassificar), isFalse);
    final titulos = await database.getAllAssociatedTitles();
    expect({for (final t in titulos) t.title: t.categoryFk},
        {'padaria': 'mercado', '99 corrida': 'uber'});
    final orcamento = (await database.getAllBudgets()).single;
    expect((orcamento.name, orcamento.amount), ('Gasto Mensal', 1300));
    expect(orcamento.reoccurrence, BudgetReoccurence.monthly);
    expect(orcamento.startDate, DateTime(2026, 6, 5));
    // Carteira do backup não existe aqui; categoria que sumiu sai da lista.
    expect((orcamento.walletFks, orcamento.walletFk), (null, '0'));
    expect(orcamento.categoryFksExclude, ['trabalho']);
  });

  test('de novo: não cria nada', () async {
    await importarDoBackup(backup, pasta);
    final antes = (await categorias()).length;

    expect(await importarDoBackup(backup, pasta),
        (categorias: 0, titulos: 0, orcamentos: 0));
    expect((await categorias()).length, antes);
    expect(pasta.listSync().length, 1, reason: 'a cópia de trabalho sai');
  });

  test('categoria que já existe com o mesmo nome é aproveitada, não duplicada',
      () async {
    await database.createOrUpdateCategory(
        _categoria('transp-daqui', ' transporte '),
        updateSharedEntry: false);
    await database
        .createOrUpdateAssociatedTitle(_titulo('Padaria', 'outra', 0));

    final r = await importarDoBackup(backup, pasta);

    expect(r.categorias, 4);
    final c = await categorias();
    expect(c.containsKey('transp-antiga'), isFalse);
    expect(c['uber']!.mainCategoryPk, 'transp-daqui');
    expect(c['transp-daqui']!.name, 'transporte');
  });

  test('o que já existe aqui não muda, e transação nenhuma é criada', () async {
    await database.createOrUpdateCategory(
        _categoria('comida', 'Alimentação')
            .copyWith(colour: const Value('#111')),
        updateSharedEntry: false);

    await importarDoBackup(backup, pasta);

    final comida = (await categorias())['comida']!;
    expect((comida.name, comida.colour), ('Alimentação', '#111'));
    expect(await database.select(database.transactions).get(), isEmpty);
    expect(await database.select(database.wallets).get(), isEmpty);
  });

  test('arquivo que não é backup: erro, e nada muda', () async {
    final lixo = File('${pasta.path}/lixo.sql')..writeAsStringSync('nada');

    await expectLater(importarDoBackup(lixo, pasta), throwsA(anything));
    expect(await categorias(), isEmpty);
  });
}
