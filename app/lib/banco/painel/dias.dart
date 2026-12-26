/// Transações: a lista por dia em cartões, com as abas do que mostrar.
library;

import 'package:budget/banco/painel/barra.dart' show servicoDoBanco;
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/mes.dart' show periodoDoMes;
import 'package:budget/banco/painel/o_que_conta.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/banco/validar.dart' show Pendente;
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/pages/transactionsSearchPage.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart' show RoutesToPopAfterDelete;
import 'package:budget/widgets/transactionEntries.dart';
import 'package:budget/widgets/transactionEntry/transactionEntry.dart'
    show globalSelectedID;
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

/// O que a lista mostra.
enum Aba {
  tudo('Tudo'),
  validar('Validar'),
  entradas('Entradas'),
  fora('Fora'),
  naoConta('Não conta');

  const Aba(this.nome);

  final String nome;

  /// As transações da aba; nulo é todas.
  Set<String>? de(LeituraDoMes lido, Map<String, Pendente> pendentes) {
    Set<String> com(Destino d) => {for (final t in lido.de(d)) t.transactionPk};
    return switch (this) {
      tudo => null,
      validar => {
          for (final t in lido.lista)
            if (pendentes.containsKey(t.transactionPk)) t.transactionPk
        },
      entradas => com(Destino.entrou),
      fora => com(Destino.fora),
      naoConta => com(Destino.naoConta),
    };
  }
}

/// As abas de texto: a escolhida ganha o traço; Validar e Fora dizem quantas têm.
class Abas extends StatelessWidget {
  const Abas({
    super.key,
    required this.abas,
    required this.escolhida,
    required this.contagens,
    required this.escolher,
  });

  final List<Aba> abas;
  final Aba escolhida;
  final Map<Aba, int> contagens;
  final ValueChanged<Aba> escolher;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    return Container(
      width: double.infinity,
      decoration:
          BoxDecoration(border: Border(bottom: BorderSide(color: t.fio))),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: margem - 10),
        child: Row(children: [
          for (final aba in abas)
            Semantics(
              button: true,
              selected: aba == escolhida,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => escolher(aba),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          width: 2,
                          color:
                              aba == escolhida ? t.texto : Colors.transparent,
                        ),
                      ),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Letra(aba.nome,
                          tamanho: 14.5,
                          forte: aba == escolhida,
                          cor: aba == escolhida ? t.texto : t.fraco),
                      if ((contagens[aba] ?? 0) > 0) ...[
                        const SizedBox(width: 6),
                        _Contagem(contagens[aba]!,
                            cor: aba == Aba.validar
                                ? corDeValidar(context)
                                : t.marca),
                      ],
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class _Contagem extends StatelessWidget {
  const _Contagem(this.quantas, {required this.cor});

  final int quantas;
  final Color cor;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
        padding: const EdgeInsets.symmetric(horizontal: 5),
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: cor.withOpacity(0.18),
            borderRadius: BorderRadius.circular(9)),
        child: Letra('$quantas', tamanho: 11.5, forte: true, cor: cor),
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
  final VoidCallback selectFilters, clearSearchFilters;

  @override
  State<PaginaDias> createState() => _PaginaDiasState();
}

class _PaginaDiasState extends State<PaginaDias> {
  var _aba = Aba.tudo;

  @override
  Widget build(BuildContext context) {
    final filtrada = !widget.searchFilters.isClear();
    return LerMes(
      filtros: widget.searchFilters,
      builder: (context, lido) => ValueListenableBuilder(
        valueListenable: servicoDoBanco.pendentes,
        builder: (context, fila, _) {
          final pendentes = {for (final p in fila) p.chave: p};
          // Sem orçamento geral nada fica fora dele.
          final abas = [
            for (final aba in Aba.values)
              if (aba != Aba.fora || (lido?.temOrcamento ?? true)) aba
          ];
          final aba = abas.contains(_aba) ? _aba : Aba.tudo;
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
                          tooltip: 'search-transactions'.tr(),
                          padding: const EdgeInsets.all(12),
                          onPressed: () =>
                              pushRoute(context, TransactionsSearchPage()),
                          icon: Icon(icone(
                              Icons.search_outlined, Icons.search_rounded)),
                        ),
                        if (!getIsFullScreen(context)) const _Lancar(),
                      ]),
                      if (lido != null)
                        if (_periodo(lido.periodo) case final texto?)
                          Padding(
                            padding:
                                const EdgeInsets.fromLTRB(margem, 0, margem, 6),
                            child: Letra(texto, tamanho: 13, fraca: true),
                          ),
                      if (lido != null)
                        Abas(
                          abas: abas,
                          escolhida: aba,
                          contagens: {
                            for (final a in const [Aba.validar, Aba.fora])
                              a: a.de(lido, pendentes)!.length
                          },
                          escolher: (a) {
                            // Seleção de linha que a aba esconde não pode ser apagada em lote.
                            globalSelectedID.value[widget.listID] = [];
                            globalSelectedID.notifyListeners();
                            setState(() => _aba = a);
                          },
                        ),
                      if (filtrada)
                        AppliedFilterChips(
                          searchFilters: widget.searchFilters,
                          openFiltersSelection: widget.selectFilters,
                          clearSearchFilters: widget.clearSearchFilters,
                          padding: const EdgeInsetsDirectional.symmetric(
                              vertical: 5),
                        ),
                    ],
                  ),
                ),
              ),
              if (lido != null)
                OQueConta(
                  lido,
                  so: aba.de(lido, pendentes),
                  pendentes: pendentes,
                  child: TransactionEntries(
                    key: ValueKey(lido.periodo),
                    lido.periodo.start,
                    lido.periodo.end,
                    listID: widget.listID,
                    searchFilters: widget.searchFilters,
                    renderType: TransactionEntriesRenderType.sliversNotSticky,
                    noResultsMessage: aba == Aba.tudo
                        ? '${'no-transactions-for'.tr()} ${nomeDoMes(mesDoPainel.value)}.'
                        : 'Nada em "${aba.nome}" em ${nomeDoMes(mesDoPainel.value)}.',
                  ),
                ),
              SliverToBoxAdapter(
                  child: SizedBox(
                      height: MediaQuery.paddingOf(context).bottom + 20)),
            ],
          );
        },
      ),
    );
  }

  String? _periodo(DateTimeRange p) => p == periodoDoMes(p.start)
      ? null
      : '${diaDoMes(p.start)} a ${diaDoMes(p.end)}';
}
