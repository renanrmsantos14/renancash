/// Os números de um mês, somados das mesmas transações e regras do Cashew:
/// só pagas, na moeda principal, sem empréstimo nem correção de saldo.
library;

import 'dart:math';

import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/budgetPage.dart' show determineBudgetPolarity;
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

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
      if (t.income) {
        entrou += valor;
      } else {
        saiu -= valor;
        final (_, antes) = _porCategoria[t.categoryFk] ?? (null, 0.0);
        _porCategoria[t.categoryFk] = (item.category, antes - valor);
        (_compras[t.categoryFk] ??= []).add((t, -valor));
      }
    }
  }

  double entrou = 0;
  double saiu = 0;
  final _porCategoria = <String, (TransactionCategory, double)>{};
  final _compras = <String, List<(Transaction, double)>>{};

  /// Do maior gasto para o menor.
  late final List<(TransactionCategory, double)> ondeFoi = [
    for (final c in _porCategoria.values)
      if (c.$2 > 0) c,
  ]..sort((a, b) => b.$2.compareTo(a.$2));

  /// Quanto cada categoria passou da média dos meses [antes]. Nulo se faltar
  /// gasto em algum deles: sem histórico não há normal. Pouca coisa não conta:
  /// precisa passar 20% da média e pesar 5% do que saiu.
  Map<String, double>? acimaDoNormal(List<ResumoMes> antes) {
    if (antes.any((m) => m.saiu <= 0)) return null;
    final acima = <String, double>{};
    for (final (c, valor) in ondeFoi) {
      final soma = antes.fold<double>(
          0, (s, m) => s + max(0, m._porCategoria[c.categoryPk]?.$2 ?? 0));
      final media = soma / antes.length;
      final aMais = valor - media;
      if (aMais > media * 0.2 && aMais >= saiu * 0.05) {
        acima[c.categoryPk] = aMais;
      }
    }
    return acima;
  }

  /// As compras da categoria, com o valor na moeda principal; a mais nova antes.
  List<(Transaction, double)> comprasDe(String categoria) => [
        ...?_compras[categoria]
      ]..sort((a, b) => b.$1.dateCreated.compareTo(a.$1.dateCreated));
}

DateTimeRange periodoDoMes(DateTime mes) => DateTimeRange(
    start: DateTime(mes.year, mes.month),
    end: DateTime(mes.year, mes.month + 1, 0));

DateTime diaMais(DateTime dia, int quantos) =>
    DateTime(dia.year, dia.month, dia.day + quantos);

Stream<List<TransactionWithCategory>> transacoesDe(DateTimeRange periodo,
        {SearchFilters? filtros}) =>
    database.getTransactionCategoryWithDay(
      periodo.start,
      periodo.end,
      budgetTransactionFilters: null,
      memberTransactionFilters: null,
      searchFilters: filtros,
      limit: 100000,
    );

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

/// Dias de [inicio] a [fim], contando os dois.
int diasEntre(DateTime inicio, DateTime fim) =>
    DateTime.utc(fim.year, fim.month, fim.day)
        .difference(DateTime.utc(inicio.year, inicio.month, inicio.day))
        .inDays +
    1;

/// Lê o gasto do orçamento uma vez por período; [builder] recebe nulo até a
/// primeira leitura, e o limite na moeda principal.
class GastoDoOrcamento extends StatefulWidget {
  const GastoDoOrcamento(this.orcamento, this.periodo,
      {super.key, required this.builder});

  final Budget orcamento;
  final DateTimeRange periodo;
  final Widget Function(BuildContext context, double? gasto, double limite)
      builder;

  @override
  State<GastoDoOrcamento> createState() => _GastoDoOrcamentoState();
}

class _GastoDoOrcamentoState extends State<GastoDoOrcamento> {
  late Stream<double> _gasto;
  late AllWallets _carteiras;

  void _ler() =>
      _gasto = gastoDoOrcamento(widget.orcamento, widget.periodo, _carteiras);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _carteiras = Provider.of<AllWallets>(context);
    _ler();
  }

  @override
  void didUpdateWidget(GastoDoOrcamento antes) {
    super.didUpdateWidget(antes);
    if (antes.orcamento != widget.orcamento ||
        antes.periodo != widget.periodo) {
      _ler();
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<double>(
        stream: _gasto,
        builder: (context, lido) => widget.builder(context, lido.data,
            budgetAmountToPrimaryCurrency(_carteiras, widget.orcamento)),
      );
}

/// O orçamento mensal de uma categoria só, no mesmo [periodo].
Budget? orcamentoDaCategoria(
    List<Budget> orcamentos, String categoria, DateTimeRange periodo) {
  for (final o in orcamentos) {
    if (o.income ||
        o.archived ||
        o.addedTransactionsOnly ||
        o.sharedKey != null ||
        o.reoccurrence != BudgetReoccurence.monthly ||
        o.periodLength != 1 ||
        o.amount <= 0 ||
        (o.categoryFks ?? const []).length != 1 ||
        o.categoryFks!.single != categoria) continue;
    final p = getBudgetDate(o, periodo.end);
    if (p.start.justDay() == periodo.start.justDay()) return o;
  }
  return null;
}
