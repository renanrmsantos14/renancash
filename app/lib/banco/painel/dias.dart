/// Transações: o mês em barras e a lista por dia. Tocar numa barra mostra só
/// aquele dia.
library;

import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/editar.dart';
import 'package:budget/banco/painel/mes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/pages/transactionsSearchPage.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/transactionEntries.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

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
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([mesDoPainel, diaDoPainel]),
        builder: (context, _) {
          final mes = mesDoPainel.value;
          final dia = diaDoPainel.value;
          final periodo = dia == null
              ? periodoDoMes(mes)
              : DateTimeRange(start: dia, end: dia);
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
                        ]),
                        _chips(dia),
                        if (_outrosFiltros)
                          AppliedFilterChips(
                            searchFilters: searchFilters,
                            openFiltersSelection: selectFilters,
                            clearSearchFilters: clearSearchFilters,
                            padding: const EdgeInsetsDirectional.symmetric(
                                vertical: 5),
                          ),
                        BarrasDoMes(
                          mes: mes,
                          escolhido: dia,
                          filtros: searchFilters,
                          chaveFiltros: searchFilters.getFilterString(),
                        ),
                        const SizedBox(height: 8),
                      ]),
                ),
              ),
              TransactionEntries(
                key: ValueKey((mes, dia)),
                periodo.start,
                periodo.end,
                listID: listID,
                searchFilters: searchFilters,
                renderType: TransactionEntriesRenderType.sliversNotSticky,
                noResultsMessage: dia == null
                    ? '${'no-transactions-for'.tr()} ${nomeDoMes(mes)}.'
                    : 'Nada neste dia.',
                showTotalCashFlow: dia == null,
                enableSpendingSummary: dia == null,
                showSpendingSummary: dia == null &&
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

  Widget _chips(DateTime? dia) {
    final tipos = searchFilters.expenseIncome;
    Widget lado(String nome, List<ExpenseIncome> valor) => Pilula(
          nome,
          baixa: true,
          marcada: tipos.length == valor.length && tipos.every(valor.contains),
          aoTocar: () {
            searchFilters.expenseIncome = valor;
            aoFiltrar();
          },
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: margem),
      child: Row(children: [
        for (final (i, chip) in [
          if (dia != null)
            Pilula(
              getWordedDateShort(dia),
              baixa: true,
              marcada: true,
              depois: Icons.close_rounded,
              aoTocar: () => diaDoPainel.value = null,
            ),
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

class BarrasDoMes extends StatefulWidget {
  const BarrasDoMes({
    super.key,
    required this.mes,
    required this.escolhido,
    this.filtros,
    this.chaveFiltros,
  });

  final DateTime mes;
  final DateTime? escolhido;
  final SearchFilters? filtros;

  /// O objeto de filtros é o mesmo depois de editado; o texto dele não.
  final String? chaveFiltros;

  @override
  State<BarrasDoMes> createState() => _BarrasState();
}

class _BarrasState extends State<BarrasDoMes> {
  late Stream<List<TransactionWithCategory>> _transacoes = _ler();

  Stream<List<TransactionWithCategory>> _ler() =>
      transacoesDe(periodoDoMes(widget.mes), filtros: widget.filtros);

  @override
  void didUpdateWidget(BarrasDoMes antigo) {
    super.didUpdateWidget(antigo);
    if (antigo.mes != widget.mes ||
        antigo.chaveFiltros != widget.chaveFiltros) {
      _transacoes = _ler();
    }
  }

  @override
  Widget build(BuildContext context) {
    final carteiras = Provider.of<AllWallets>(context);
    return StreamBuilder<List<TransactionWithCategory>>(
      stream: _transacoes,
      builder: (context, lidas) =>
          _barras(context, ResumoMes(lidas.data ?? const [], carteiras)),
    );
  }

  Widget _barras(BuildContext context, ResumoMes resumo) {
    final t = Tons.of(context);
    final hoje = DateTime.now().justDay();
    final dias = [
      for (var d = 1; d <= periodoDoMes(widget.mes).end.day; d++)
        DateTime(widget.mes.year, widget.mes.month, d),
    ];
    // Só entradas no filtro: as barras viram o que entrou.
    final entradas = resumo.saiu == 0 && resumo.entrou > 0;
    final noDia = entradas ? resumo.entrouNoDia : resumo.saiuNoDia;
    final maior = noDia.values.fold<double>(1, (a, b) => b > a ? b : a);
    return Padding(
      padding: const EdgeInsets.fromLTRB(margem, 18, margem, 0),
      child: Column(children: [
        SizedBox(
          height: 84,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final dia in dias)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: dia == widget.escolhido,
                  label: '${getWordedDate(dia)}, '
                      '${entradas ? 'entrou' : 'saiu'} '
                      '${dinheiro(context, noDia[dia] ?? 0)}',
                  child: GestureDetector(
                    key: ValueKey('dia-${dia.day}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => diaDoPainel.value =
                        dia == widget.escolhido ? null : dia,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(
                            begin: 3,
                            end: 3 + 69 * ((noDia[dia] ?? 0) / maior)),
                        duration: tempo(context, 260),
                        curve: Curves.easeOutCubic,
                        builder: (context, altura, _) => Container(
                          height: altura,
                          margin: const EdgeInsets.symmetric(horizontal: 1.5),
                          decoration: BoxDecoration(
                            color: switch (widget.escolhido) {
                              final escolhido? when escolhido != dia =>
                                t.trilho,
                              _ when dia == hoje => t.receita,
                              _ when dia.isAfter(hoje) => t.trilho,
                              _ => t.texto,
                            },
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.2,
            child: Row(children: [
              for (final dia in dias)
                Expanded(
                  child: SizedBox(
                    height: 18,
                    child: dia.day % 7 == 1 && dia.day < 29 || dia == dias.last
                        ? OverflowBox(
                            maxWidth: 40,
                            child:
                                Letra('${dia.day}', tamanho: 12, fraca: true),
                          )
                        : null,
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}
