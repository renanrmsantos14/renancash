/// Os números de um mês, somados das mesmas transações e regras do Cashew:
/// só pagas, na moeda principal, sem empréstimo nem correção de saldo.
library;

import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/budgetPage.dart' show determineBudgetPolarity;
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:flutter/material.dart' show DateTimeRange;

class ResumoMes {
  ResumoMes(List<TransactionWithCategory> lista, AllWallets carteiras) {
    for (final item in lista) {
      final t = item.transaction;
      if (!t.paid ||
          t.categoryFk == '0' ||
          t.objectiveLoanFk != null ||
          t.type == TransactionSpecialType.credit ||
          t.type == TransactionSpecialType.debt) continue;
      final valor =
          t.amount * amountRatioToPrimaryCurrencyGivenPk(carteiras, t.walletFk);
      final dia = t.dateCreated.justDay();
      if (t.income) {
        entrou += valor;
        entrouNoDia[dia] = (entrouNoDia[dia] ?? 0) + valor;
      } else {
        saiu -= valor;
        saiuNoDia[dia] = (saiuNoDia[dia] ?? 0) - valor;
        categorias[t.categoryFk] = item.category;
        _porCategoria[t.categoryFk] =
            (_porCategoria[t.categoryFk] ?? 0) - valor;
      }
    }
  }

  double entrou = 0;
  double saiu = 0;
  final entrouNoDia = <DateTime, double>{};
  final saiuNoDia = <DateTime, double>{};
  final categorias = <String, TransactionCategory>{};
  final _porCategoria = <String, double>{};

  /// Do maior gasto para o menor.
  late final List<(TransactionCategory, double)> ondeFoi = [
    for (final e in _porCategoria.entries)
      if (e.value > 0) (categorias[e.key]!, e.value),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
}

DateTimeRange periodoDoMes(DateTime mes) => DateTimeRange(
    start: DateTime(mes.year, mes.month),
    end: DateTime(mes.year, mes.month + 1, 0));

Stream<List<TransactionWithCategory>> transacoesDoMes(DateTime mes,
    {SearchFilters? filtros}) {
  final periodo = periodoDoMes(mes);
  return database.getTransactionCategoryWithDay(
    periodo.start,
    periodo.end,
    budgetTransactionFilters: null,
    memberTransactionFilters: null,
    searchFilters: filtros,
    limit: 100000,
  );
}

/// Gasto de um orçamento no período, com a mesma consulta do cartão do Cashew.
Stream<double> gastoDoOrcamento(
        Budget o, DateTimeRange periodo, AllWallets carteiras) =>
    database
        .watchTotalSpentInEachCategoryInTimeRangeFromCategories(
          allWallets: carteiras,
          start: periodo.start,
          end: periodo.end,
          categoryFks: o.categoryFks,
          categoryFksExclude: o.categoryFksExclude,
          budgetTransactionFilters: o.budgetTransactionFilters,
          memberTransactionFilters: o.memberTransactionFilters,
          onlyShowTransactionsBelongingToBudgetPk:
              o.sharedKey != null || o.addedTransactionsOnly
                  ? o.budgetPk
                  : null,
          budget: o,
        )
        .map((lista) =>
            lista.fold<double>(0, (soma, c) => soma + c.total) *
            determineBudgetPolarity(o));

/// O orçamento do mês inteiro: mensal, de gasto e sem recorte de categoria.
Budget? orcamentoDoMes(List<Budget> orcamentos) {
  for (final o in orcamentos) {
    if (!o.income &&
        !o.archived &&
        !o.addedTransactionsOnly &&
        o.sharedKey == null &&
        (o.categoryFks ?? const []).isEmpty &&
        o.reoccurrence == BudgetReoccurence.monthly &&
        o.periodLength == 1 &&
        o.amount > 0) return o;
  }
  return null;
}
