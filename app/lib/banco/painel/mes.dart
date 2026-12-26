/// Os números de um mês, somados das mesmas transações e regras do Cashew:
/// só pagas, na moeda principal, sem empréstimo nem correção de saldo.
library;

import 'package:banco_nucleo/banco_nucleo.dart' show categoriaAjuste;
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/budgetPage.dart' show determineBudgetPolarity;
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Entra no que entrou ou no que saiu.
bool contaNoMes(Transaction t) =>
    t.paid &&
    t.categoryFk != categoriaAjuste &&
    t.objectiveLoanFk == null &&
    t.type != TransactionSpecialType.credit &&
    t.type != TransactionSpecialType.debt;

/// O valor na moeda principal.
double naPrincipal(Transaction t, AllWallets carteiras) =>
    t.amount * amountRatioToPrimaryCurrencyGivenPk(carteiras, t.walletFk);

/// [categoria] nula: as compras sem subcategoria.
typedef Subcategoria = ({
  TransactionCategory? categoria,
  double valor,
  List<(Transaction, double)> compras,
});

class ResumoMes {
  ResumoMes(List<TransactionWithCategory> lista, AllWallets carteiras) {
    for (final item in lista) {
      final t = item.transaction;
      if (!contaNoMes(t)) continue;
      final valor = naPrincipal(t, carteiras);
      if (t.income) {
        entrou += valor;
      } else {
        saiu -= valor;
        final (_, antes) = _porCategoria[t.categoryFk] ?? (null, 0.0);
        _porCategoria[t.categoryFk] = (item.category, antes - valor);
        ((_compras[t.categoryFk] ??= {})[item.subCategory?.categoryPk] ??= [])
            .add((item, -valor));
      }
    }
  }

  double entrou = 0;
  double saiu = 0;
  final _porCategoria = <String, (TransactionCategory, double)>{};
  final _compras =
      <String, Map<String?, List<(TransactionWithCategory, double)>>>{};

  /// Do maior gasto para o menor.
  late final List<(TransactionCategory, double)> ondeFoi = [
    for (final c in _porCategoria.values)
      if (c.$2 > 0) c,
  ]..sort((a, b) => b.$2.compareTo(a.$2));

  /// As compras da categoria por subcategoria, da que mais gastou para a que menos;
  /// as sem subcategoria por último. Em cada uma, a compra mais nova antes.
  List<Subcategoria> subcategoriasDe(String categoria) => [
        for (final itens in (_compras[categoria] ?? const {}).values)
          (
            categoria: itens.first.$1.subCategory,
            valor: itens.fold(0.0, (soma, item) => soma + item.$2),
            compras: [
              for (final (item, valor) in itens) (item.transaction, valor)
            ]..sort((a, b) => b.$1.dateCreated.compareTo(a.$1.dateCreated)),
          )
      ]..sort((a, b) => a.categoria == null
          ? 1
          : b.categoria == null
              ? -1
              : b.valor.compareTo(a.valor));
}

DateTimeRange periodoDoMes(DateTime mes) => DateTimeRange(
    start: DateTime(mes.year, mes.month),
    end: DateTime(mes.year, mes.month + 1, 0));

/// Com [o], só as que contam nesse orçamento, pelas regras de [gastoDoOrcamento].
Stream<List<TransactionWithCategory>> transacoesDe(DateTimeRange? periodo,
        {Budget? o, SearchFilters? filtros}) =>
    database.getTransactionCategoryWithDay(
      periodo?.start,
      periodo?.end,
      categoryFks: o?.categoryFks,
      categoryFksExclude: o?.categoryFksExclude,
      walletFks: o?.walletFks ?? const [],
      budgetTransactionFilters: o?.budgetTransactionFilters,
      memberTransactionFilters: o?.memberTransactionFilters,
      budget: o,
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

/// O período do orçamento mensal [o] de [haMeses] meses atrás; zero é o que contém hoje. Conta para trás a partir
/// dele, para dois meses nunca caírem no mesmo período quando o orçamento não começa no dia 1.
DateTimeRange periodoDoOrcamento(Budget o, int haMeses) =>
    getBudgetDate(o, getDatePastToDetermineBudgetDate(haMeses, o));

/// Quantos meses atrás do de hoje; negativo no futuro.
int mesesAtras(DateTime mes) {
  final hoje = DateTime.now();
  return (hoje.year - mes.year) * 12 + hoje.month - mes.month;
}

/// O mês do orçamento pode começar noutro dia: a lista soma o mesmo que ele.
DateTimeRange periodoDoPainel(Budget? geral, DateTime mes) => geral == null
    ? periodoDoMes(mes)
    : periodoDoOrcamento(geral, mesesAtras(mes));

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

bool _gastoMensal(Budget o) =>
    !o.income &&
    !o.archived &&
    !o.addedTransactionsOnly &&
    o.sharedKey == null &&
    o.reoccurrence == BudgetReoccurence.monthly &&
    o.periodLength == 1 &&
    o.amount > 0;

/// O orçamento do mês que vale para tudo; sem ele, o primeiro de várias categorias.
Budget? orcamentoGeral(List<Budget> orcamentos) {
  int quantas(Budget o) => o.categoryFks?.length ?? 0;
  final gerais = orcamentos.where((o) => _gastoMensal(o) && quantas(o) != 1);
  return gerais.where((o) => quantas(o) == 0).firstOrNull ?? gerais.firstOrNull;
}

/// O orçamento mensal de uma categoria só, no mesmo [periodo].
Budget? orcamentoDaCategoria(
    List<Budget> orcamentos, String categoria, DateTimeRange periodo) {
  for (final o in orcamentos) {
    if (!_gastoMensal(o) ||
        (o.categoryFks ?? const []).length != 1 ||
        o.categoryFks!.single != categoria) continue;
    final p = getBudgetDate(o, periodo.end);
    if (p.start.justDay() == periodo.start.justDay()) return o;
  }
  return null;
}
