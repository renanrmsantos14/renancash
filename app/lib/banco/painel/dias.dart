/// Transações: o que conta no mês e a lista por dia.
library;

import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/mes.dart' show periodoDoMes;
import 'package:budget/banco/painel/o_que_conta.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/pages/transactionsSearchPage.dart';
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

class PaginaDias extends StatefulWidget {
  const PaginaDias({
    super.key,
    required this.controller,
    required this.physics,
    required this.listID,
    required this.searchFilters,
    required this.selectFilters,
    required this.clearSearchFilters,
  });

  final ScrollController controller;
  final ScrollPhysics? physics;
  final String listID;
  final SearchFilters searchFilters;
  final VoidCallback selectFilters;
  final VoidCallback clearSearchFilters;

  @override
  State<PaginaDias> createState() => _PaginaDiasState();
}

class _PaginaDiasState extends State<PaginaDias> {
  Destino? _escolhido;

  @override
  Widget build(BuildContext context) {
    final filtrada = !widget.searchFilters.isClear();
    return LerMes(
      filtros: widget.searchFilters,
      builder: (context, lido) {
        // Sem orçamento geral não há bloco Fora: a escolha dele não vale.
        final escolhido =
            _escolhido == Destino.fora && lido?.temOrcamento == false
                ? null
                : _escolhido;
        return CustomScrollView(
          controller: widget.controller,
          physics: widget.physics,
          slivers: [
            SliverSafeArea(
              bottom: false,
              sliver: SliverToBoxAdapter(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Topo(titulo: const TituloMes(), acoes: [
                        IconButton(
                          tooltip: 'filters'.tr(),
                          padding: const EdgeInsets.all(12),
                          onPressed: widget.selectFilters,
                          isSelected: filtrada,
                          icon: Icon(icone(Icons.filter_alt_outlined,
                              Icons.filter_alt_rounded)),
                        ),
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
                      if (lido != null) ...[
                        if (_periodo(lido.periodo) case final texto?)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                                margem, 0, margem, 10),
                            child: Letra(texto, tamanho: 13, fraca: true),
                          ),
                        BlocosDoMes(
                          lido,
                          escolhido: escolhido,
                          aoEscolher: (d) => setState(() => _escolhido = d),
                        ),
                      ],
                      if (filtrada)
                        AppliedFilterChips(
                          searchFilters: widget.searchFilters,
                          openFiltersSelection: widget.selectFilters,
                          clearSearchFilters: widget.clearSearchFilters,
                          padding: const EdgeInsetsDirectional.symmetric(
                              vertical: 5),
                        ),
                    ]),
              ),
            ),
            if (lido != null)
              OQueConta(
                lido,
                escolhido: escolhido,
                child: TransactionEntries(
                  key: ValueKey(lido.periodo),
                  lido.periodo.start,
                  lido.periodo.end,
                  listID: widget.listID,
                  searchFilters: widget.searchFilters,
                  renderType: TransactionEntriesRenderType.sliversNotSticky,
                  noResultsMessage: switch (escolhido) {
                    final d? => 'Nada em "${lido.nome(d)}" neste mês.',
                    null =>
                      '${'no-transactions-for'.tr()} ${nomeDoMes(mesDoPainel.value)}.',
                  },
                ),
              ),
            SliverToBoxAdapter(
              child:
                  SizedBox(height: MediaQuery.paddingOf(context).bottom + 20),
            ),
          ],
        );
      },
    );
  }

  /// O orçamento que não começa no dia 1 diz de quando a quando é o mês dele.
  String? _periodo(DateTimeRange p) => p == periodoDoMes(p.start)
      ? null
      : '${diaDoMes(p.start)} a ${diaDoMes(p.end)}';
}
