/// Dias: o mês em calendário. Tocar num dia mostra só o que saiu nele.
library;

import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/luz.dart';
import 'package:budget/banco/painel/mes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/pages/transactionsSearchPage.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/tappable.dart';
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
  });

  final ScrollController controller;
  final ScrollPhysics? physics;
  final String listID;
  final SearchFilters searchFilters;
  final VoidCallback selectFilters;
  final VoidCallback clearSearchFilters;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([mesDoPainel, diaDoPainel, luzDoMes]),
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
                  child: Column(children: [
                    Topo(titulo: const TituloMes(), acoes: [
                      IconButton(
                        tooltip: 'filters'.tr(),
                        padding: const EdgeInsets.all(8),
                        onPressed: selectFilters,
                        icon: SelectedIconForIconButton(
                          iconData: icone(Icons.filter_alt_outlined,
                              Icons.filter_alt_rounded),
                          isSelected: !searchFilters.isClear(),
                        ),
                      ),
                      IconButton(
                        tooltip: 'search-transactions'.tr(),
                        padding: const EdgeInsets.all(12),
                        onPressed: () =>
                            pushRoute(context, TransactionsSearchPage()),
                        icon: Icon(
                            icone(Icons.search_outlined, Icons.search_rounded)),
                      ),
                    ]),
                    AppliedFilterChips(
                      searchFilters: searchFilters,
                      openFiltersSelection: selectFilters,
                      clearSearchFilters: clearSearchFilters,
                      padding:
                          const EdgeInsetsDirectional.symmetric(vertical: 5),
                    ),
                    Calendario(
                      mes: mes,
                      escolhido: dia,
                      filtros: searchFilters,
                      chaveFiltros: searchFilters.getFilterString(),
                    ),
                    const SizedBox(height: 10),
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
}

class Calendario extends StatefulWidget {
  const Calendario({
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
  State<Calendario> createState() => _CalendarioState();
}

class _CalendarioState extends State<Calendario> {
  late Stream<List<TransactionWithCategory>> _transacoes = _ler();

  Stream<List<TransactionWithCategory>> _ler() =>
      transacoesDoMes(widget.mes, filtros: widget.filtros);

  @override
  void didUpdateWidget(Calendario antigo) {
    super.didUpdateWidget(antigo);
    if (antigo.mes != widget.mes ||
        antigo.chaveFiltros != widget.chaveFiltros) {
      _transacoes = _ler();
    }
  }

  @override
  Widget build(BuildContext context) {
    final carteiras = Provider.of<AllWallets>(context);
    return GestureDetector(
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() < 250) return;
        escolherMes(
            DateTime(widget.mes.year, widget.mes.month + (v < 0 ? 1 : -1)));
      },
      child: StreamBuilder<List<TransactionWithCategory>>(
        stream: _transacoes,
        builder: (context, lidas) => AnimatedSwitcher(
          duration: tempo(context, 180),
          child: KeyedSubtree(
            key: ValueKey(widget.mes),
            child:
                _grade(context, ResumoMes(lidas.data ?? const [], carteiras)),
          ),
        ),
      ),
    );
  }

  Widget _grade(BuildContext context, ResumoMes resumo) {
    final textos = MaterialLocalizations.of(context);
    final primeiro = _primeiroDiaDaSemana(textos);
    final vazios = (widget.mes.weekday % 7 - primeiro + 7) % 7;
    final dias = periodoDoMes(widget.mes).end.day;
    final maior =
        resumo.saiuNoDia.values.fold<double>(0, (a, b) => b > a ? b : a);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Column(children: [
          Row(children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Letra(
                  textos.narrowWeekdays[(primeiro + i) % 7],
                  tamanho: 12,
                  fraca: true,
                  alinhar: TextAlign.center,
                ),
              ),
          ]),
          const SizedBox(height: 6),
          for (var inicio = 0; inicio < vazios + dias; inicio += 7)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(children: [
                for (var i = inicio; i < inicio + 7; i++) ...[
                  if (i > inicio) const SizedBox(width: 5),
                  Expanded(
                    child: i < vazios || i >= vazios + dias
                        ? const SizedBox(height: 50)
                        : _dia(
                            context,
                            DateTime(widget.mes.year, widget.mes.month,
                                i - vazios + 1),
                            resumo,
                            maior),
                  ),
                ],
              ]),
            ),
        ]),
      ),
    );
  }

  Widget _dia(
      BuildContext context, DateTime dia, ResumoMes resumo, double maior) {
    final t = Tons.of(context);
    final gasto = resumo.saiuNoDia[dia] ?? 0;
    final entrada = resumo.entrouNoDia[dia] ?? 0;
    final escolhido = dia == widget.escolhido;
    final hoje = dia == DateTime.now().justDay();
    final temAlgo = gasto > 0 || entrada > 0;
    // Quanto mais saiu no dia, mais forte o fundo.
    final forca = gasto > 0 ? 0.1 + gasto / maior * 0.5 : 0.0;
    final cor = escolhido
        ? t.acento
        : gasto > 0
            ? luzDoMes.value.cor(context).withOpacity(forca)
            : entrada > 0
                ? Vidro.veu(context)
                : Colors.transparent;
    final corTexto = escolhido
        ? t.sobreAcento
        : temAlgo || hoje
            ? t.texto
            : t.fraco;
    final valor = gasto > 0
        ? _curto(gasto)
        : entrada > 0
            ? '+${_curto(entrada)}'
            : null;
    void tocar() => diaDoPainel.value = escolhido ? null : dia;
    return Semantics(
      button: true,
      selected: escolhido,
      onTap: tocar,
      label: [
        getWordedDate(dia),
        if (gasto > 0) 'saiu ${dinheiro(context, gasto)}',
        if (entrada > 0) 'entrou ${dinheiro(context, entrada)}',
      ].join(', '),
      excludeSemantics: true,
      child: Tappable(
        borderRadius: 16,
        color: cor,
        onTap: tocar,
        child: Container(
          height: 50,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                width: 1.5,
                color: hoje && !escolhido ? t.texto : Colors.transparent),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Letra('${dia.day}',
                  tamanho: 14, forte: escolhido || hoje, cor: corTexto),
              if (valor != null)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Letra(
                    valor,
                    tamanho: 11,
                    cor: escolhido || gasto > 0 ? corTexto : t.receita,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _curto(double v) => v >= 100000
      ? NumberFormat.compact(locale: Localizations.localeOf(context).toString())
          .format(v)
      : NumberFormat.decimalPattern(Localizations.localeOf(context).toString())
          .format(v < 1 ? 1 : v.round());
}

/// 0 é domingo. Vale a escolha das Configurações, se houver (-1 é a do idioma).
int _primeiroDiaDaSemana(MaterialLocalizations textos) {
  final escolha = int.tryParse('${appStateSettings['firstDayOfWeek']}') ?? -1;
  return escolha >= 0 ? escolha % 7 : textos.firstDayOfWeekIndex;
}
