/// Os números de um mês, somados das mesmas transações e regras do Cashew:
/// só pagas, na moeda principal, sem empréstimo nem correção de saldo.
library;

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
      final dia = t.dateCreated.justDay();
      if (t.income) {
        entrou += valor;
        entrouNoDia[dia] = (entrouNoDia[dia] ?? 0) + valor;
      } else {
        saiu -= valor;
        saiuNoDia[dia] = (saiuNoDia[dia] ?? 0) - valor;
        final (_, antes) = _porCategoria[t.categoryFk] ?? (null, 0.0);
        _porCategoria[t.categoryFk] = (item.category, antes - valor);
        final noDia = _categoriaNoDia[t.categoryFk] ??= {};
        noDia[dia] = (noDia[dia] ?? 0) - valor;
      }
    }
  }

  double entrou = 0;
  double saiu = 0;
  final entrouNoDia = <DateTime, double>{};
  final saiuNoDia = <DateTime, double>{};
  final _porCategoria = <String, (TransactionCategory, double)>{};
  final _categoriaNoDia = <String, Map<DateTime, double>>{};

  /// Quanto já tinha saído ao fim de cada dia de [periodo]; com [categoria],
  /// só nela.
  List<double> acumulado(DateTimeRange periodo, {String? categoria}) {
    final noDia =
        categoria == null ? saiuNoDia : _categoriaNoDia[categoria] ?? const {};
    var soma = 0.0;
    return [
      for (var i = 0; i < diasEntre(periodo.start, periodo.end); i++)
        soma += noDia[diaMais(periodo.start, i)] ?? 0,
    ];
  }

  /// Do maior gasto para o menor.
  late final List<(TransactionCategory, double)> ondeFoi = [
    for (final c in _porCategoria.values)
      if (c.$2 > 0) c,
  ]..sort((a, b) => b.$2.compareTo(a.$2));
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

/// O orçamento do mês inteiro: mensal, de gasto e sem recorte de categoria.
Budget? orcamentoDoMes(List<Budget> orcamentos) {
  for (final o in orcamentos) {
    if (!o.income &&
        !o.archived &&
        !o.addedTransactionsOnly &&
        o.sharedKey == null &&
        (o.categoryFks ?? const []).isEmpty &&
        (o.categoryFksExclude ?? const []).isEmpty &&
        o.reoccurrence == BudgetReoccurence.monthly &&
        o.periodLength == 1 &&
        o.amount > 0) return o;
  }
  return null;
}
