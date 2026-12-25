/// Orçamentos: um cartão por orçamento, com quanto resta e a marca de hoje.
library;

import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/mes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addBudgetPage.dart';
import 'package:budget/pages/budgetPage.dart';
import 'package:budget/pages/pastBudgetsPage.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class CartaoOrcamento extends StatefulWidget {
  const CartaoOrcamento(this.orcamento, {super.key});

  final Budget orcamento;

  @override
  State<CartaoOrcamento> createState() => _CartaoOrcamentoState();
}

class _CartaoOrcamentoState extends State<CartaoOrcamento> {
  late final Stream<List<TransactionCategory>> _categorias =
      database.watchAllCategories();
  Stream<double>? _gasto;
  (Budget, DateTimeRange, AllWallets)? _de;

  @override
  Widget build(BuildContext context) {
    final o = widget.orcamento;
    final carteiras = Provider.of<AllWallets>(context);
    final periodo = getBudgetDate(o, DateTime.now());
    if (_de?.$1 != o || _de?.$2 != periodo || !identical(_de?.$3, carteiras)) {
      _de = (o, periodo, carteiras);
      _gasto = gastoDoOrcamento(o, periodo, carteiras);
    }
    final limite = budgetAmountToPrimaryCurrency(carteiras, o);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: StreamBuilder<double>(
        stream: _gasto,
        builder: (context, lido) => Bloco(
          dentro: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 14),
          aoTocar: () => pushRoute(context,
              BudgetPage(budgetPk: o.budgetPk, dateForRange: DateTime.now())),
          aoSegurar: () => pushRoute(
            context,
            AddBudgetPage(
              budget: o,
              routesToPopAfterDelete: RoutesToPopAfterDelete.One,
            ),
          ),
          child: _conteudo(context, o, periodo, limite, lido.data),
        ),
      ),
    );
  }

  Widget _conteudo(BuildContext context, Budget o, DateTimeRange periodo,
      double limite, double? lido) {
    final gasto = lido ?? 0;
    final resta = limite - gasto;
    final passou = resta < 0;
    final mostrarGasto = appStateSettings['showTotalSpentForBudget'] == true;
    final categorias = o.categoryFks ?? const <String>[];
    final hoje = DateTime.now().justDay();
    final dentro =
        !hoje.isBefore(periodo.start.justDay()) && !hoje.isAfter(periodo.end);
    final dias = periodo.end.justDay().difference(hoje).inDays + 1;
    final total =
        periodo.end.justDay().difference(periodo.start.justDay()).inDays + 1;
    final valor = mostrarGasto ? gasto : resta.abs();
    final de = dinheiro(context, limite);
    final legenda = mostrarGasto
        ? (o.income ? 'recebidos de $de' : 'gastos de $de')
        : passou
            ? 'acima de $de'
            : o.income
                ? 'faltam para $de'
                : 'restam de $de';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          if (categorias.length == 1) ...[
            StreamBuilder<List<TransactionCategory>>(
              stream: _categorias,
              builder: (context, lidas) => IconeCategoria(
                  (lidas.data ?? const [])
                      .where((c) => c.categoryPk == categorias.first)
                      .firstOrNull),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(child: Letra(o.name, tamanho: 18, forte: true)),
          const SizedBox(width: 8),
          Letra(_ate(context, periodo.end), tamanho: 13, fraca: true),
          if (o.reoccurrence != BudgetReoccurence.custom)
            IconButton(
              tooltip: 'history'.tr(),
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              onPressed: () =>
                  pushRoute(context, PastBudgetsPage(budgetPk: o.budgetPk)),
              icon: Icon(icone(Icons.history_outlined, Icons.history_rounded),
                  size: 20, color: Tons.of(context).fraco),
            )
          else
            const SizedBox(height: 44),
        ]),
        Numero(
          lido == null ? ' ' : dinheiro(context, valor, simbolo: true),
          tamanho: categorias.isEmpty ? 46 : 30,
        ),
        Letra(legenda, fraca: true),
        const SizedBox(height: 10),
        Trilho(
          limite == 0 ? 0 : gasto / limite,
          passou: passou && !o.income,
          hoje: dentro && total > 1 ? (total - dias + 0.5) / total : null,
        ),
        const SizedBox(height: 4),
        Pontas(
          '${limite == 0 ? 0 : (gasto / limite * 100).round()}% usado',
          dentro && resta > 0
              ? '${dinheiro(context, resta / dias)} por dia'
              : null,
        ),
      ],
    );
  }

  String _ate(BuildContext context, DateTime fim) {
    final hoje = DateTime.now();
    return fim.year == hoje.year && fim.month == hoje.month
        ? 'até dia ${fim.day}'
        : 'até ${DateFormat.MMMd(Localizations.localeOf(context).toString()).format(fim)}';
  }
}

class NovoOrcamento extends StatelessWidget {
  const NovoOrcamento({super.key});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          border: Border.all(color: Tons.of(context).trilho),
          borderRadius: BorderRadius.circular(raioBloco),
        ),
        child: Bloco(
          cor: Colors.transparent,
          aoTocar: () => pushRoute(
            context,
            AddBudgetPage(
                routesToPopAfterDelete: RoutesToPopAfterDelete.PreventDelete),
          ),
          child: Row(children: [
            Icon(icone(Icons.add_outlined, Icons.add_rounded)),
            const SizedBox(width: 10),
            const Expanded(child: Letra('Novo orçamento')),
          ]),
        ),
      );
}
