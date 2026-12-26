/// Transações: filtros rápidos e a lista do mês por dia.
library;

import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/editar.dart';
import 'package:budget/banco/painel/mes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/pages/transactionsSearchPage.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart' show RoutesToPopAfterDelete;
import 'package:budget/widgets/transactionEntries.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Lançar à mão; segurar mostra o resto que dá para criar.
class _Lancar extends StatelessWidget {
  const _Lancar();

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Semantics(
          label: 'add-transaction'.tr(),
          child: GestureDetector(
            onLongPress: () => openBottomSheet(
                context, PopupFramework(child: AddMoreThingsPopup())),
            child: IconButton(
              padding: const EdgeInsets.all(12),
              onPressed: () => pushRoute(
                context,
                AddTransactionPage(
                    routesToPopAfterDelete: RoutesToPopAfterDelete.None),
              ),
              icon: Icon(icone(Icons.add_outlined, Icons.add_rounded)),
            ),
          ),
        ),
      );
}

class PaginaDias extends StatelessWidget {
  const PaginaDias({
    super.key,
    required this.controller,
    required this.physics,
    required this.listID,
    required this.searchFilters,
    required this.selectFilters,
    required this.clearSearchFilters,
    required this.aoFiltrar,
  });

  final ScrollController controller;
  final ScrollPhysics? physics;
  final String listID;
  final SearchFilters searchFilters;
  final VoidCallback selectFilters;
  final VoidCallback clearSearchFilters;

  /// Guarda os filtros mudados aqui e refaz a tela.
  final VoidCallback aoFiltrar;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<DateTime>(
        valueListenable: mesDoPainel,
        builder: (context, mes, _) {
          final periodo = periodoDoMes(mes);
          return CustomScrollView(
            controller: controller,
            physics: physics,
            slivers: [
              SliverSafeArea(
                bottom: false,
                sliver: SliverToBoxAdapter(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Topo(titulo: const TituloMes(), acoes: [
                          IconButton(
                            tooltip: 'search-transactions'.tr(),
                            padding: const EdgeInsets.all(12),
                            onPressed: () =>
                                pushRoute(context, TransactionsSearchPage()),
                            icon: Icon(icone(
                                Icons.search_outlined, Icons.search_rounded)),
                          ),
                          // Com a barra lateral há o + flutuante.
                          if (!getIsFullScreen(context)) const _Lancar(),
                        ]),
                        _chips(),
                        if (_outrosFiltros)
                          AppliedFilterChips(
                            searchFilters: searchFilters,
                            openFiltersSelection: selectFilters,
                            clearSearchFilters: clearSearchFilters,
                            padding: const EdgeInsetsDirectional.symmetric(
                                vertical: 5),
                          ),
                        const SizedBox(height: 8),
                      ]),
                ),
              ),
              TransactionEntries(
                key: ValueKey(mes),
                periodo.start,
                periodo.end,
                listID: listID,
                searchFilters: searchFilters,
                renderType: TransactionEntriesRenderType.sliversNotSticky,
                noResultsMessage:
                    '${'no-transactions-for'.tr()} ${nomeDoMes(mes)}.',
                showTotalCashFlow: true,
                enableSpendingSummary: true,
                showSpendingSummary:
                    appStateSettings['showTransactionsMonthlySpendingSummary'],
              ),
              SliverToBoxAdapter(
                child:
                    SizedBox(height: MediaQuery.paddingOf(context).bottom + 20),
              ),
            ],
          );
        },
      );

  bool get _outrosFiltros =>
      !(searchFilters.copyWith()..expenseIncome = []).isClear();

  Widget _chips() {
    final tipos = searchFilters.expenseIncome;
    Widget lado(String nome, List<ExpenseIncome> valor) => Pilula(
          nome,
          baixa: true,
          marcada: tipos.length == valor.length && tipos.every(valor.contains),
          aoTocar: () {
            // Cópia: a folha de filtros mexe nesta mesma lista.
            searchFilters.expenseIncome = [...valor];
            aoFiltrar();
          },
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: margem),
      child: Row(children: [
        for (final (i, chip) in [
          lado('Todas', const []),
          lado('Saiu', const [ExpenseIncome.expense]),
          lado('Entrou', const [ExpenseIncome.income]),
          Pilula(
            'filters'.tr(),
            baixa: true,
            marcada: _outrosFiltros,
            depois:
                icone(Icons.expand_more_outlined, Icons.expand_more_rounded),
            aoTocar: selectFilters,
          ),
        ].indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          chip,
        ],
      ]),
    );
  }
}
