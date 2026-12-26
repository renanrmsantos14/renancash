/// Reembolso: o que não conta e o que abate, conferido nas somas do Cashew e do Painel.
library;

import 'package:banco_nucleo/banco_nucleo.dart';
import 'package:budget/banco/cliente.dart';
import 'package:budget/banco/painel/mes.dart';
import 'package:budget/banco/reembolso.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'arnes_tela.dart';

final dia = DateTime(2026, 12, 20, 12);
final dezembro = periodoDoMes(dia);
final contas = [
  carteira('0', 'Conta'),
  carteira('cartao', 'Cartão'),
  carteira('dolar', 'Dólar', moeda: 'usd'),
];
final carteiras = AllWallets(
    list: contas, indexedByPk: {for (final c in contas) c.walletPk: c});

Transaction t(String pk, double valor,
        {String cat = 'comida', int antes = 0, String conta = '0'}) =>
    Transaction(
      transactionPk: pk,
      name: 'Exemplo $pk',
      amount: valor,
      note: '',
      categoryFk: cat,
      walletFk: conta,
      dateCreated: DateTime(dia.year, dia.month, dia.day - antes, 12),
      income: valor > 0,
      paid: true,
      skipPaid: false,
    );

Future<void> gravar(List<Transaction> lista) async {
  for (final x in lista) {
    await database.createOrUpdateTransaction(x, updateSharedEntry: false);
  }
}

Future<Transaction> uma(String pk) => database.getTransactionFromPk(pk);

/// (entrou, saiu, gasto do orçamento, saldo de todas as contas em real)
Future<(double, double, double, double)> numeros() async {
  final lista = await transacoesDe(dezembro).first;
  final resumo = ResumoMes(lista, carteiras);
  Future<double> doCashew(bool renda) async =>
      (await database
              .watchTotalWithCountOfWallet(
                isIncome: renda,
                allWallets: carteiras,
                onlyIncomeAndExpense: true,
                forcedDateTimeRange: dezembro,
              )
              .first)
          ?.total ??
      0;
  expect(await doCashew(true), closeTo(resumo.entrou, 0.001));
  expect(-await doCashew(false), closeTo(resumo.saiu, 0.001));
  final orcamento = Budget(
    budgetPk: 'o',
    name: 'Exemplo',
    amount: 1000,
    startDate: DateTime(2026),
    endDate: DateTime(2026, 1, 31),
    budgetTransactionFilters: const [
      BudgetTransactionFilters.defaultBudgetTransactionFilters
    ],
    income: false,
    archived: false,
    addedTransactionsOnly: false,
    periodLength: 1,
    reoccurrence: BudgetReoccurence.monthly,
    dateCreated: DateTime(2026),
    pinned: true,
    order: 0,
    walletFk: '0',
    isAbsoluteSpendingLimit: false,
  );
  final gasto = await gastoDoOrcamento(orcamento, dezembro, carteiras).first;
  final saldo = lista.fold<double>(0, (s, x) => s + x.transaction.amount);
  return (resumo.entrou, resumo.saiu, gasto, saldo);
}

void main() {
  setUpAll(() async {
    await prepararApp();
    appStateSettings['cachedCurrencyExchange'] = {'brl': 5.0, 'usd': 1.0};
  });
  setUp(() async {
    database = FinanceDatabase(NativeDatabase.memory());
    for (final c in contas) {
      await database.createOrUpdateWallet(c);
    }
    for (final c in [
      categoria('0', 'Correção'),
      categoria('comida', 'Comida'),
      categoria('lazer', 'Lazer'),
      categoria('bar', 'Bar', principal: 'lazer'),
      categoria('salario', 'Salário').copyWith(income: true),
    ]) {
      await database.createOrUpdateCategory(c);
    }
  });

  test('Pix recebido e devolvido: não conta em nada, e o saldo fica', () async {
    await gravar([t('mercado', -100), t('veio', 55), t('foi', -55)]);
    expect(await numeros(), (55.0, 155.0, 155.0, -100.0));

    await gravarNaoConta('veio');
    await gravarNaoConta('foi');
    expect(await numeros(), (0.0, 100.0, 100.0, -100.0));

    await gravarQueConta('foi');
    expect((await uma('foi')).categoryFk, categoriaAClassificar);
    expect(await numeros(), (0.0, 155.0, 155.0, -100.0));
  });

  test('abater: o gasto custa só a minha parte, e desfazer volta tudo',
      () async {
    await gravar([
      t('jantar', -200, conta: 'cartao', antes: 1),
      t('pix', 80, cat: 'salario'),
    ]);
    expect(await numeros(), (80.0, 200.0, 200.0, -120.0));

    await gravarAbatimento('pix', 'jantar');
    expect(await numeros(), (0.0, 120.0, 120.0, -120.0));
    final pix = await uma('pix');
    expect(ehAbatimento(pix), isTrue);
    expect(pix.walletFk, '0');
    expect((await gastoAbatidoPor(pix))!.transactionPk, 'jantar');
    expect((await abatimentosDe('jantar')).single.transactionPk, 'pix');

    await gravarQueConta('pix');
    expect(await numeros(), (80.0, 200.0, 200.0, -120.0));
    expect((await uma('pix')).pairedTransactionFk, isNull);

    await gravarAbatimento('pix', 'jantar');
    await gravarNaoConta('pix');
    expect(await numeros(), (0.0, 200.0, 200.0, -120.0));
    expect((await uma('pix')).income, isTrue);
  });

  test('gastos oferecidos: cabem no valor; o que divide certo vem antes',
      () async {
    await gravar([
      t('novo', -95),
      t('metade', -160, antes: 3),
      t('igual', -80, antes: 9),
      t('pequeno', -79),
      t('depois', -160, antes: -1),
      t('velho', -160, antes: 61),
      t('dolar', -160, conta: 'dolar'),
      t('transferencia', -160, cat: '0'),
      t('pix', 80, cat: 'salario'),
      t('pix2', 81, cat: 'salario'),
    ]);
    Future<List<String>> para(String pk) async => [
          for (final g in await gastosParaAbater(await uma(pk)))
            g.transacao.transactionPk
        ];
    expect(await para('pix'), ['metade', 'igual', 'novo']);

    await gravarAbatimento('pix2', 'metade');
    // Faltam 79 do "metade": não cabe mais. O próprio, para trocar de gasto, cabe.
    expect(await para('pix'), ['igual', 'novo']);
    expect(await para('pix2'), ['novo', 'metade']);
    await expectLater(
        gravarAbatimento('pix', 'metade'), throwsA(isA<FalhaBanco>()));
    expect(ehAbatimento(await uma('pix')), isFalse);
  });

  test('o abatimento acompanha o gasto; sem gasto, volta a contar', () async {
    await gravar([t('jantar', -200), t('pix', 80, cat: 'salario')]);
    await gravarAbatimento('pix', 'jantar');
    expect(await acertarAbatimentos(), isEmpty);

    await gravar([
      (await uma('jantar')).copyWith(
          categoryFk: 'lazer',
          subCategoryFk: const Value('bar'),
          budgetFksExclude: const Value(['o']))
    ]);
    expect(await acertarAbatimentos(), isEmpty);
    final pix = await uma('pix');
    expect((pix.categoryFk, pix.subCategoryFk, pix.budgetFksExclude!.single),
        ('lazer', 'bar', 'o'));
    // Fora do orçamento, os dois saem dele.
    expect(await numeros(), (0.0, 120.0, 0.0, -120.0));

    await database.deleteTransactions(['jantar'], updateSharedEntry: false);
    expect(await acertarAbatimentos(), {'pix'});
    expect(await numeros(), (80.0, 0.0, 0.0, 80.0));

    await gravar([t('outro', -90)]);
    await gravarAbatimento('pix', 'outro');
    await gravarNaoConta('outro');
    expect(await acertarAbatimentos(), {'pix'});
    expect((await uma('pix')).categoryFk, categoriaAClassificar);
  });

  test('gasto que encolhe, vira empréstimo ou sai solta o que não cabe',
      () async {
    await gravar([
      t('jantar', -200, antes: 3),
      t('ana', 80, cat: 'salario', antes: 1),
      t('bia', 60, cat: 'salario'),
    ]);
    await gravarAbatimento('ana', 'jantar');
    await gravarAbatimento('bia', 'jantar');
    await gravar([(await uma('jantar')).copyWith(amount: -100)]);
    expect(await acertarAbatimentos(), {'bia'});
    expect(await numeros(), (60.0, 20.0, 20.0, 40.0));

    await gravar([
      (await uma('jantar'))
          .copyWith(type: const Value(TransactionSpecialType.credit))
    ]);
    expect(await acertarAbatimentos(), {'ana'});
    expect((await uma('ana')).income, isTrue);
  });

  test('mudar ou apagar o gasto por qualquer tela avisa; sem abatimento, não',
      () async {
    await gravar([t('jantar', -200), t('pix', 80, cat: 'salario')]);
    var avisos = 0;
    final vigia = mudouComAbatimento().listen((_) => avisos++);
    await gravar([t('outro', -10)]);
    await pumpEventQueue();
    expect(avisos, 0);

    await gravarAbatimento('pix', 'jantar');
    await pumpEventQueue();
    var antes = avisos;
    await gravar([(await uma('jantar')).copyWith(categoryFk: 'lazer')]);
    await pumpEventQueue();
    expect(avisos, greaterThan(antes));

    antes = avisos;
    await database.deleteTransactions(['jantar'], updateSharedEntry: false);
    await pumpEventQueue();
    expect(avisos, greaterThan(antes));
    await vigia.cancel();
  });

  test('"não conta" não vira par da fatura do mesmo dia', () async {
    await gravar([
      t('mb:fatura', -900, cat: '0'),
      t('mb:veio', 55),
      t('mb:foi', -80),
    ]);
    await gravarNaoConta('mb:veio');
    await gravarNaoConta('mb:foi');
    for (final pk in ['mb:veio', 'mb:foi', 'mb:fatura']) {
      expect(
          await database
              .getCloselyRelatedBalanceCorrectionTransaction(await uma(pk)),
          isNull);
      expect((await uma(pk)).dateCreated.justDay(), dia.justDay());
    }
  });

  test('só valor recebido abate', () async {
    await gravar([t('jantar', -200), t('saiu', -80)]);
    await expectLater(
        gravarAbatimento('saiu', 'jantar'), throwsA(isA<FalhaBanco>()));
    expect((await uma('saiu')).pairedTransactionFk, isNull);
  });

  test('"não conta" num abatimento larga a meta herdada do gasto', () async {
    await gravar([
      t('jantar', -200).copyWith(objectiveFk: const Value('viagem')),
      t('pix', 80, cat: 'salario'),
    ]);
    await gravarAbatimento('pix', 'jantar');
    expect((await uma('pix')).objectiveFk, 'viagem');
    await gravarNaoConta('pix');
    expect((await uma('pix')).objectiveFk, isNull);
  });

  test('os dois lados de uma transferência do Cashew são reconhecidos',
      () async {
    await gravar([
      t('entra', 50, cat: '0'),
      t('sai', -50, cat: '0')
          .copyWith(pairedTransactionFk: const Value('entra')),
      t('pix', 55),
    ]);
    await gravarNaoConta('pix');
    expect(await ehTransferencia(await uma('entra')), isTrue);
    expect(await ehTransferencia(await uma('sai')), isTrue);
    expect(await ehTransferencia(await uma('pix')), isFalse);
  });

  test('outra ponta do Pix: mesmo valor, sentido contrário, mesma pessoa',
      () async {
    await gravar([
      t('foi', -55),
      t('de-outro', 55),
      t('veio', 55, antes: 2),
      t('longe', 55, antes: 8),
      t('quase', 55.01),
    ]);
    Future<String?> par(Map<String, String> pessoas) async =>
        (await devolucaoDe(await uma('foi'), pessoas))?.transactionPk;
    expect(await par({}), 'de-outro');
    const pessoas = {'foi': 'Ana', 'veio': 'Ana', 'de-outro': 'Bia'};
    expect(await par(pessoas), 'veio');
    await gravarNaoConta('veio');
    expect(await par(pessoas), isNull);
  });

  test('duplicar um abatimento cria um recebido solto, sem descontar de novo',
      () async {
    await gravar([t('jantar', -200), t('pix', 80, cat: 'salario')]);
    await gravarAbatimento('pix', 'jantar');
    final copia = semVinculo(await uma('pix'));
    expect((copia.income, copia.amount, copia.pairedTransactionFk),
        (true, 80, null));
    expect(copia.categoryFk, categoriaAClassificar);
    final jantar = await uma('jantar');
    expect(semVinculo(jantar), jantar);
  });
}
