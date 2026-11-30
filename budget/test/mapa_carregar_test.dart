// Mapa do dinheiro: o que o carregador lê do banco (regras do Geral). Banco em memória, dados fictícios.
import 'dart:ffi' show DynamicLibrary;
import 'dart:io';

import 'package:budget/database/tables.dart';
import 'package:budget/pages/mapaDinheiroPage.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/mbSync/armazem.dart';
import 'package:budget/struct/mbSync/orcamentos.dart';
import 'package:budget/struct/mbSync/rachadas.dart';
import 'package:budget/struct/settings.dart';
import 'package:drift/drift.dart' hide Column, isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/open.dart';

TransactionCategory _cat(String pk, String nome, {bool receita = false}) => TransactionCategory(
    categoryPk: pk,
    name: nome,
    colour: '0xff4caf50',
    iconName: 'coin.png',
    dateCreated: DateTime(2026),
    order: int.parse(pk.replaceAll(RegExp(r'\D'), '')),
    income: receita,
    methodAdded: null);

Transaction _tx(String pk, double valor, String cat,
        {bool pago = true, DateTime? dia, TransactionSpecialType? tipo}) =>
    Transaction(
      transactionPk: pk,
      name: 'Teste $pk',
      amount: valor,
      note: '',
      categoryFk: cat,
      walletFk: '0',
      dateCreated: dia ?? DateTime(2026, 11, 10, 12),
      income: valor > 0,
      paid: pago,
      skipPaid: true,
      type: tipo,
    );

void main() {
  setUpAll(() async {
    if (Platform.isLinux) {
      open.overrideFor(OperatingSystem.linux, () => DynamicLibrary.open('libsqlite3.so.0'));
    }
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    sharedPreferences = await SharedPreferences.getInstance();
    appStateSettings = {...await getDefaultPreferences(), 'selectedWalletPk': '0'};
    await loadCurrencyJSON();
  });

  tearDown(() => meuBancoRachadas.value = const MbRachadas());

  test('lê só gastos e receitas pagos do mês, sem crédito, transferência nem Pix oculto', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    database = FinanceDatabase(NativeDatabase.memory());
    await mbCriarTabelas();
    await mbGravarEstado({});
    await database.into(database.wallets).insert(TransactionWallet(
        walletPk: '0',
        name: 'CONTA TESTE',
        colour: '0xff4caf50',
        currency: 'brl',
        dateCreated: DateTime(2026),
        order: 0,
        decimals: 2));
    for (final c in [
      _cat('c1', 'Mercado'),
      _cat('c2', 'Salário', receita: true),
      _cat('c3', 'Transferência'),
    ]) {
      await database.into(database.categories).insert(c);
    }
    await mbGarantirOrcamentoGeral(agora: DateTime(2026, 11, 10, 12));
    for (final t in [
      _tx('gasto', -50, 'c1'),
      _tx('receita', 3000, 'c2'),
      _tx('credito', -85, 'c1', tipo: TransactionSpecialType.credit),
      _tx('naoPago', -40, 'c1', pago: false),
      _tx('transf', -200, 'c3'),
      _tx('pixOculto', 25, 'c2'),
      _tx('outroMes', -70, 'c1', dia: DateTime(2026, 10, 20, 12)),
    ]) {
      await database.into(database.transactions).insert(t);
    }
    meuBancoRachadas.value = const MbRachadas({}, {'pixOculto'});

    final movs = await mapaCarregarMes(DateTime(2026, 11));
    expect(movs.map((m) => (m.categoria, m.valor, m.receita)).toList(),
        unorderedEquals([('Mercado', 50.0, false), ('Salário', 3000.0, true)]));
  });
}
