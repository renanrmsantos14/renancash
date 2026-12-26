/// Início: em quais categorias o dinheiro foi, em três gráficos e uma lista.
library;

import 'dart:async';

import 'package:budget/banco/banco.dart' as servico_global show banco;
import 'package:budget/banco/banco.dart' hide banco;
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/graficos.dart';
import 'package:budget/banco/painel/mes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/banco/tela_validar.dart';
import 'package:budget/banco/validar.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/editHomePage.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/pages/transactionsSearchPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/widgets/openPopup.dart' show RoutesToPopAfterDelete;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Período à esquerda; à direita, o que falta validar.
class TopoInicio extends StatelessWidget {
  const TopoInicio({super.key});

  @override
  Widget build(BuildContext context) {
    final servico = PainelInicio.servicoDeTeste ?? servico_global.banco;
    return ValueListenableBuilder<Janela>(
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
          ValueListenableBuilder<List<Pendente>>(
            valueListenable: servico.pendentes,
            builder: (context, pendentes, _) => pendentes.isEmpty
                ? const SizedBox.shrink()
                : _Validar(pendentes.length, servico),
          ),
        ],
      ),
    );
  }
}

class PainelInicio extends StatefulWidget {
  const PainelInicio({super.key});

  /// Só para os testes: a tela inicial é montada pelo Cashew, sem parâmetro.
  @visibleForTesting
  static ServicoBanco? servicoDeTeste;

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
      semana => DateTimeRange(start: diaMais(ultimo, -6), end: ultimo),
      Janela.mes => periodoDoMes(mes),
      tresMeses =>
        DateTimeRange(start: DateTime(mes.year, mes.month - 2), end: fim),
      ano => DateTimeRange(
          start: DateTime(mes.year), end: DateTime(mes.year, 12, 31)),
    };
  }
}

class _PainelInicioState extends State<PainelInicio> {
  /// Com quantos meses de antes o mês é comparado.
  static const _mesesDoNormal = 3;

  final _orcamentos = database.watchAllBudgets(hideArchived: true);

  /// O que está na tela. Só muda quando o período novo já foi lido: nunca
  /// mostra o número de um com o nome do outro. No mês, com os três de antes.
  ({
    Janela janela,
    DateTimeRange periodo,
    List<TransactionWithCategory> lista,
  })? _lido;
  StreamSubscription<void>? _leitura;

  @override
  void initState() {
    super.initState();
    _ler();
    mesDoPainel.addListener(_ler);
    janelaDoInicio.addListener(_ler);
  }

  @override
  void dispose() {
    mesDoPainel.removeListener(_ler);
    janelaDoInicio.removeListener(_ler);
    _leitura?.cancel();
    super.dispose();
  }

  void _ler() {
    final janela = janelaDoInicio.value;
    final periodo = janela.periodo(mesDoPainel.value);
    _leitura?.cancel();
    final desde = janela == Janela.mes
        ? DateTime(periodo.start.year, periodo.start.month - _mesesDoNormal)
        : periodo.start;
    _leitura = transacoesDe(DateTimeRange(start: desde, end: periodo.end))
        .listen((lista) => setState(
            () => _lido = (janela: janela, periodo: periodo, lista: lista)));
  }

  @override
  Widget build(BuildContext context) {
    final carteiras = Provider.of<AllWallets>(context);
    return StreamBuilder<List<Budget>>(
      stream: _orcamentos,
      builder: (context, orcamentos) {
        final lido = _lido;
        // Antes da primeira leitura não mostra zero: reserva o lugar.
        if (lido == null || !orcamentos.hasData) {
          return const SizedBox(height: 420);
        }
        final periodo = lido.periodo;
        List<TransactionWithCategory> doDia(DateTime de, DateTime ate) => [
              for (final i in lido.lista)
                if (!i.transaction.dateCreated.isBefore(de) &&
                    i.transaction.dateCreated.isBefore(ate))
                  i,
            ];
        final mes = periodo.start;
        final resumo =
            ResumoMes(doDia(mes, diaMais(periodo.end, 1)), carteiras);
        final doMes = lido.janela == Janela.mes;
        final antes = [
          if (doMes)
            for (var m = 1; m <= _mesesDoNormal; m++)
              ResumoMes(
                  doDia(DateTime(mes.year, mes.month - m),
                      DateTime(mes.year, mes.month - m + 1)),
                  carteiras),
        ];
        return _Categorias(
          resumo,
          periodo,
          orcamentos: doMes ? orcamentos.data! : const [],
          aMais: doMes ? resumo.acimaDoNormal(antes) : null,
        );
      },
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
        child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.1,
            child: Row(children: [
              for (final j in Janela.values)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: j == aberta,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => aoTrocar(j),
                      child: SizedBox(
                        height: 44,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 13, vertical: 6),
                            decoration: BoxDecoration(
                              color: j == aberta
                                  ? Tons.of(context).receita
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Letra(j.nome,
                                  tamanho: 14,
                                  forte: true,
                                  cor: j == aberta
                                      ? Tons.of(context).fundo
                                      : Tons.of(context).fraco),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ])),
      );
}

class _Validar extends StatelessWidget {
  const _Validar(this.quantas, this.servico);

  final int quantas;
  final ServicoBanco servico;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    final cor = t.sobreAcento;
    return Tooltip(
      message: 'Validar',
      child: Semantics(
        button: true,
        label: 'Validar, $quantas',
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => pushRoute(context, TelaValidar(servico: servico)),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(8, 6, margem - 8, 6),
            child: Container(
              height: 36,
              padding: const EdgeInsetsDirectional.only(start: 9, end: 13),
              decoration: BoxDecoration(
                  color: t.acento, borderRadius: BorderRadius.circular(18)),
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: Row(children: [
                  Icon(icone(Icons.inbox_outlined, Icons.inbox_rounded),
                      size: 20, color: cor),
                  const SizedBox(width: 5),
                  Letra('$quantas', forte: true, cor: cor),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Os gráficos, que deslizam, e a lista das categorias, que fica. Tocar numa
/// categoria acende ela no gráfico e abre as compras na lista.
class _Categorias extends StatefulWidget {
  const _Categorias(this.resumo, this.periodo,
      {required this.orcamentos, required this.aMais});

  final ResumoMes resumo;
  final DateTimeRange periodo;
  final List<Budget> orcamentos;

  /// Quanto cada categoria passou da média; nulo sem o que comparar.
  final Map<String, double>? aMais;

  @override
  State<_Categorias> createState() => _CategoriasState();
}

class _CategoriasState extends State<_Categorias> {
  /// O que passa disto fica num atalho para a lista inteira.
  static const _maxCompras = 8;

  String? _marcada;
  int _grafico = 0;

  void _marcar(String chave) =>
      setState(() => _marcada = _marcada == chave ? null : chave);

  @override
  Widget build(BuildContext context) {
    final resumo = widget.resumo;
    final categorias = resumo.ondeFoi;
    if (categorias.isEmpty) {
      return const SizedBox(
        height: 326,
        child: Center(child: Letra('Nenhum gasto', fraca: true)),
      );
    }
    final fatias = fatiar(categorias);
    final aMais = widget.aMais;
    // Quem sumiu com a troca de período não fica marcado.
    final marcada = fatias.any((f) => f.chave == _marcada) ? _marcada : null;
    final maisFora = [
      for (final (c, _) in categorias)
        if (aMais?[c.categoryPk] case final valor?) (c, valor),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final graficos = [
      Rosca(
          fatias: fatias,
          total: resumo.saiu,
          marcada: marcada,
          aoTocar: _marcar),
      Caminho(
          fatias: fatias,
          entrou: resumo.entrou,
          saiu: resumo.saiu,
          marcada: marcada,
          aoTocar: _marcar),
      if (aMais != null)
        ForaDoNormal(maisFora.firstOrNull?.$1, maisFora.firstOrNull?.$2 ?? 0),
    ];
    return Column(children: [
      SizedBox(
        height: 326,
        // A lista logo abaixo diz tudo em texto ao leitor de tela.
        child: ExcludeSemantics(
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.15,
            child: PageView(
              key: ValueKey(graficos.length),
              onPageChanged: (i) => setState(() => _grafico = i),
              children: [
                for (final g in graficos)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: margem, vertical: 12),
                    child: g,
                  ),
              ],
            ),
          ),
        ),
      ),
      _Pontos(graficos.length, _grafico),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: margem),
        child: Column(children: [
          for (final (c, valor) in categorias)
            KeyedSubtree(
              key: ValueKey(c.categoryPk),
              child: switch (orcamentoDaCategoria(
                  widget.orcamentos, c.categoryPk, widget.periodo)) {
                null => _categoria(c, valor),
                final limite => GastoDoOrcamento(
                    limite,
                    widget.periodo,
                    builder: (context, gasto, total) =>
                        _categoria(c, valor, resta: total - (gasto ?? valor)),
                  ),
              },
            ),
        ]),
      ),
    ]);
  }

  Widget _categoria(TransactionCategory c, double valor, {double? resta}) {
    final t = Tons.of(context);
    final aberta = _marcada == c.categoryPk;
    final fora = widget.aMais?[c.categoryPk];
    return AnimatedSize(
      duration: tempo(context, 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: Column(children: [
        Semantics(
          expanded: aberta,
          child: _linha(
            [
              SizedBox(
                  width: 34,
                  child: Center(child: IconeCategoria(c, tamanho: 34))),
              const SizedBox(width: 14),
              Expanded(
                child: Row(children: [
                  Flexible(child: Letra(c.name, tamanho: 17, forte: true)),
                  if (fora != null) ...[
                    const SizedBox(width: 10),
                    Semantics(
                      label: '${semCentavos(context, fora)} acima do normal',
                      excludeSemantics: true,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7),
                        decoration: BoxDecoration(
                            color: t.marca,
                            borderRadius: BorderRadius.circular(9)),
                        child: Letra('+${semCentavos(context, fora)}',
                            tamanho: 14, forte: true, cor: t.fundo),
                      ),
                    ),
                  ],
                ]),
              ),
              const SizedBox(width: 12),
              Letra(semCentavos(context, valor), tamanho: 19, forte: true),
            ],
            altura: 52,
            aoTocar: () => _marcar(c.categoryPk),
          ),
        ),
        if (aberta) _compras(c, resta),
      ]),
    );
  }

  Widget _compras(TransactionCategory c, double? resta) {
    final compras = widget.resumo.comprasDe(c.categoryPk);
    final resto = compras.length - _maxCompras;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 48, bottom: 10),
      child: Column(children: [
        if (resta != null)
          _linha([
            Expanded(
                child: Letra(resta < 0 ? 'Passou do limite' : 'Resta do limite',
                    fraca: true)),
            Letra(semCentavos(context, resta.abs()),
                forte: true,
                cor: resta < 0 ? Tons.estouro : Tons.of(context).receita),
          ]),
        for (final (t, valor) in compras.take(_maxCompras))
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
        if (resto > 0)
          _linha(
            [Letra('Mais $resto', forte: true)],
            aoTocar: () => pushRoute(
              context,
              TransactionsSearchPage(
                initialFilters: SearchFilters().copyWith(
                  dateTimeRange: widget.periodo,
                  categoryPks: [c.categoryPk],
                  expenseIncome: [ExpenseIncome.expense],
                ),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _linha(List<Widget> filhos,
          {double altura = 46, VoidCallback? aoTocar}) =>
      Semantics(
        button: aoTocar != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: aoTocar,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: altura),
            child: Row(children: filhos),
          ),
        ),
      );
}

class _Pontos extends StatelessWidget {
  const _Pontos(this.quantos, this.atual);

  final int quantos, atual;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 12),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < quantos; i++)
          AnimatedContainer(
            duration: tempo(context, 220),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == atual ? 22 : 7,
            height: 7,
            decoration: BoxDecoration(
                color: i == atual ? t.acento : t.trilho,
                borderRadius: BorderRadius.circular(4)),
          ),
      ]),
    );
  }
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
