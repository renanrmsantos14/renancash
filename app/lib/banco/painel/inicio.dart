/// Início: quanto resta do orçamento do mês e em quais categorias o dinheiro foi.
library;

import 'dart:async';

import 'package:budget/banco/painel/barra.dart' show BotaoValidar;
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/editar.dart' show Pilula;
import 'package:budget/banco/painel/mes.dart';
import 'package:budget/banco/painel/movimento.dart';
import 'package:budget/banco/painel/orcamentos.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/editHomePage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/widgets/openBottomSheet.dart' show getIsFullScreen;
import 'package:budget/widgets/openPopup.dart' show RoutesToPopAfterDelete;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// O período, que se troca ao tocar; com a barra lateral, também o Validar.
class TopoInicio extends StatelessWidget {
  const TopoInicio({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Janela>(
        valueListenable: janelaDoInicio,
        builder: (context, janela, _) => Topo(
          titulo: TituloMes(
            texto: janela.titulo,
            acima: _Abas(janela, (nova) {
              janelaDoInicio.value = nova;
              popRoute(context);
            }),
          ),
          acoes: [
            if (getIsFullScreen(context))
              const Padding(
                padding: EdgeInsetsDirectional.only(top: 6, end: margem - 8),
                child: BotaoValidar(),
              ),
          ],
        ),
      );
}

class PainelInicio extends StatefulWidget {
  const PainelInicio({super.key});

  @override
  State<PainelInicio> createState() => _PainelInicioState();
}

/// De quanto tempo é a soma do Início; o mês vem de [mesDoPainel].
final janelaDoInicio = ValueNotifier(Janela.mes);

enum Janela {
  semana('Semana'),
  mes('Mês'),
  tresMeses('3 meses'),
  ano('Ano');

  const Janela(this.nome);

  final String nome;

  String titulo(DateTime mes) => switch (this) {
        Janela.mes => nomeDoMes(mes),
        ano => '${mes.year}',
        _ => ehMesAtual(mes) ? nome : '$nome, ${nomeDoMes(mes)}',
      };

  /// [mes] é o dia 1. A semana são os 7 dias até hoje, ou até o fim do mês.
  DateTimeRange periodo(DateTime mes) {
    final fim = periodoDoMes(mes).end;
    final ultimo = ehMesAtual(mes) ? DateTime.now().justDay() : fim;
    return switch (this) {
      semana =>
        DateTimeRange(start: ultimo.justDay(dayOffset: -6), end: ultimo),
      Janela.mes => periodoDoMes(mes),
      tresMeses =>
        DateTimeRange(start: DateTime(mes.year, mes.month - 2), end: fim),
      ano => DateTimeRange(
          start: DateTime(mes.year), end: DateTime(mes.year, 12, 31)),
    };
  }
}

class _PainelInicioState extends State<PainelInicio> {
  /// O que está na tela. Só muda quando o período novo já foi lido: nunca mostra o número de um com o nome do outro.
  ({
    Janela janela,
    DateTime hoje,
    int haMeses,
    DateTimeRange periodo,
    Budget? geral,
    List<TransactionWithCategory> lista,
  })? _lido;
  List<Budget>? _orcamentos;
  late final StreamSubscription<void> _leituraOrcamentos;
  StreamSubscription<void>? _leitura;

  @override
  void initState() {
    super.initState();
    _leituraOrcamentos =
        database.watchAllBudgets(hideArchived: true).listen((lista) {
      _orcamentos = lista;
      _ler();
    });
    mesDoPainel.addListener(_ler);
    janelaDoInicio.addListener(_ler);
  }

  @override
  void dispose() {
    mesDoPainel.removeListener(_ler);
    janelaDoInicio.removeListener(_ler);
    _leituraOrcamentos.cancel();
    _leitura?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(PainelInicio antes) {
    super.didUpdateWidget(antes);
    // Virada do dia: a semana e o "por dia" andam junto.
    if (_lido case final lido? when lido.hoje != DateTime.now().justDay()) {
      _ler();
    }
  }

  void _ler() {
    final orcamentos = _orcamentos;
    if (orcamentos == null) return;
    final (janela, mes) = (janelaDoInicio.value, mesDoPainel.value);
    final hoje = DateTime.now().justDay();
    final haMeses = (hoje.year - mes.year) * 12 + hoje.month - mes.month;
    final geral = janela == Janela.mes ? orcamentoGeral(orcamentos) : null;
    // O mês do orçamento pode começar noutro dia: a lista soma o mesmo que ele.
    final periodo = geral == null
        ? janela.periodo(mes)
        : periodoDoOrcamento(geral, haMeses);
    _leitura?.cancel();
    _leitura =
        transacoesDe(periodo, geral).listen((lista) => setState(() => _lido = (
              janela: janela,
              hoje: hoje,
              haMeses: haMeses,
              periodo: periodo,
              geral: geral,
              lista: lista,
            )));
  }

  @override
  Widget build(BuildContext context) {
    final carteiras = Provider.of<AllWallets>(context);
    final lido = _lido;
    // Antes da primeira leitura não mostra zero: reserva o lugar.
    if (lido == null) return const SizedBox(height: 420);
    final (:janela, hoje: _, :haMeses, :periodo, :geral, :lista) = lido;
    final resumo = ResumoMes(lista, carteiras);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: margem),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (geral != null)
          OrcamentoDoInicio(geral, periodo, haMeses: haMeses)
        else ...[
          const Letra('Gastei', fraca: true),
          NumeroRolante(semCentavos(context, resumo.saiu), tamanho: 40),
          const SizedBox(height: 18),
          if (janela == Janela.mes) const NovoOrcamento(),
        ],
        const SizedBox(height: 10),
        _Categorias(
          resumo,
          periodo,
          orcamentos: janela == Janela.mes ? _orcamentos! : const [],
        ),
      ]),
    );
  }
}

class _Abas extends StatelessWidget {
  const _Abas(this.aberta, this.aoTrocar);

  final Janela aberta;
  final ValueChanged<Janela> aoTrocar;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
          for (final j in Janela.values)
            Pilula(j.nome,
                baixa: true, marcada: j == aberta, aoTocar: () => aoTrocar(j)),
        ]),
      );
}

/// Da categoria que mais gastou para a que menos. Tocar abre as compras ali.
class _Categorias extends StatefulWidget {
  const _Categorias(this.resumo, this.periodo, {required this.orcamentos});

  final ResumoMes resumo;
  final DateTimeRange periodo;
  final List<Budget> orcamentos;

  @override
  State<_Categorias> createState() => _CategoriasState();
}

class _CategoriasState extends State<_Categorias> {
  /// O que passa disto espera um toque em "Mais".
  static const _maxCompras = 8;

  String? _aberta;
  bool _todas = false;

  @override
  Widget build(BuildContext context) {
    final categorias = widget.resumo.ondeFoi;
    if (categorias.isEmpty) {
      return const SizedBox(
        height: 120,
        child: Center(child: Letra('Nenhum gasto', fraca: true)),
      );
    }
    final soma = categorias.fold(0.0, (s, x) => s + x.$2);
    return Column(children: [
      for (final (c, valor) in categorias)
        KeyedSubtree(
          key: ValueKey(c.categoryPk),
          child: _categoria(c, valor, soma),
        ),
    ]);
  }

  Widget _categoria(TransactionCategory c, double valor, double soma) {
    final aberta = _aberta == c.categoryPk;
    return AnimatedSize(
      duration: tempo(context, 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: Column(children: [
        Semantics(
          expanded: aberta,
          child: _linha(
            [
              IconeCategoria(c, tamanho: 26),
              const SizedBox(width: 14),
              Expanded(child: Letra(c.name)),
              const SizedBox(width: 12),
              Letra('${(valor / soma * 100).round()}%',
                  tamanho: 13, fraca: true),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 60, maxWidth: 140),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  widthFactor: 1,
                  child: Numero(semCentavos(context, valor), tamanho: 15),
                ),
              ),
            ],
            aoTocar: () => setState(() {
              _aberta = aberta ? null : c.categoryPk;
              _todas = false;
            }),
          ),
        ),
        if (aberta) _compras(c),
      ]),
    );
  }

  Widget _compras(TransactionCategory c) {
    final compras = widget.resumo.comprasDe(c.categoryPk);
    final resto = compras.length - _maxCompras;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 40, bottom: 10),
      child: Column(children: [
        if (orcamentoDaCategoria(
                widget.orcamentos, c.categoryPk, widget.periodo)
            case final limite?)
          GastoDoOrcamento(limite, widget.periodo, builder: _restaDoLimite),
        for (final (t, valor)
            in compras.take(_todas ? compras.length : _maxCompras))
          _linha(
            [
              Expanded(
                  child: Letra(t.name.isEmpty
                      ? getWordedDateShort(t.dateCreated)
                      : t.name)),
              if (t.name.isNotEmpty) ...[
                const SizedBox(width: 8),
                Letra(getWordedDateShort(t.dateCreated),
                    tamanho: 13, fraca: true),
              ],
              const SizedBox(width: 12),
              Letra(dinheiro(context, valor), forte: true),
            ],
            aoTocar: () => pushRoute(
              context,
              AddTransactionPage(
                transaction: t,
                routesToPopAfterDelete: RoutesToPopAfterDelete.One,
              ),
            ),
          ),
        if (resto > 0 && !_todas)
          _linha(
            [Letra('Mais $resto', forte: true)],
            aoTocar: () => setState(() => _todas = true),
          ),
      ]),
    );
  }

  Widget _restaDoLimite(BuildContext context, double? gasto, double limite) {
    final resta = limite - (gasto ?? 0);
    final passou = resta < 0;
    return _linha([
      Expanded(
          child: Letra(passou ? 'Passou do limite' : 'Resta do limite',
              fraca: true)),
      Letra(gasto == null ? ' ' : semCentavos(context, resta.abs()),
          forte: true,
          cor: passou ? Tons.of(context).estouro : Tons.of(context).receita),
    ]);
  }

  Widget _linha(List<Widget> filhos, {VoidCallback? aoTocar}) => Semantics(
        button: aoTocar != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: aoTocar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 46),
            child: Row(children: filhos),
          ),
        ),
      );
}

/// Fim do Início: o que era o menu de três pontos.
class EditarInicio extends StatelessWidget {
  const EditarInicio({super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: TextButton(
          onPressed: () => pushRoute(context, EditHomePage()),
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          child: Letra('edit-home'.tr(), fraca: true),
        ),
      );
}
