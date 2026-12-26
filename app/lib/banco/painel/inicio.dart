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

  /// Dentro da categoria aberta; [_outros] são as compras sem subcategoria.
  String? _subAberta;
  static const _outros = '';
  bool _todas = false;

  @override
  void didUpdateWidget(_Categorias antes) {
    super.didUpdateWidget(antes);
    // Outro período pode ter uma subcategoria só: ela também já vem aberta.
    if (_aberta case final aberta? when antes.periodo != widget.periodo) {
      _subAberta = _unica(widget.resumo.subcategoriasDe(aberta)) ?? _subAberta;
      _todas = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final categorias = widget.resumo.ondeFoi;
    if (categorias.isEmpty) {
      return const SizedBox(
        height: 120,
        child: Center(child: Letra('Nenhum gasto', fraca: true)),
      );
    }
    return Column(children: [
      for (final (c, valor) in categorias)
        Padding(
          key: ValueKey(c.categoryPk),
          padding: const EdgeInsets.only(bottom: 8),
          child: _categoria(c, valor),
        ),
    ]);
  }

  Widget _categoria(TransactionCategory c, double valor) {
    final aberta = _aberta == c.categoryPk;
    final subs = widget.resumo.subcategoriasDe(c.categoryPk);
    return _caixa(
      Tons.of(context).sup,
      raio: 20,
      dentro: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      child: AnimatedSize(
        duration: tempo(context, 220),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(children: [
          _linha(
            [
              IconeCategoria(c, tamanho: 21, circulo: true),
              const SizedBox(width: 12),
              Expanded(
                  child: _duasLinhas(
                      c.name,
                      // Aberta, elas já aparecem logo abaixo.
                      aberta ? '' : _oQueTem(subs),
                      forte: true)),
              const SizedBox(width: 12),
              _valor(semCentavos(context, valor), 17),
              _seta(aberta),
            ],
            altura: 54,
            aberta: aberta,
            aoTocar: () => setState(() {
              _aberta = aberta ? null : c.categoryPk;
              _subAberta = _unica(subs);
              _todas = false;
            }),
          ),
          if (aberta) ...[
            if (orcamentoDaCategoria(
                    widget.orcamentos, c.categoryPk, widget.periodo)
                case final limite?)
              GastoDoOrcamento(limite, widget.periodo, builder: _restaDoLimite),
            if (subs.length == 1 && subs.single.categoria == null)
              ..._compras(subs.single)
            else
              for (final sub in subs) _subcategoria(sub),
          ],
        ]),
      ),
    );
  }

  Widget _subcategoria(Subcategoria sub) {
    final aberta = _subAberta == _chave(sub);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: _caixa(
        Tons.of(context).sup2,
        raio: 14,
        dentro: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(children: [
          _linha(
            [
              SizedBox(
                width: 28,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: sub.categoria == null
                      ? Icon(Icons.more_horiz,
                          size: 18, color: Tons.of(context).fraco)
                      : IconeCategoria(sub.categoria, tamanho: 18),
                ),
              ),
              Expanded(child: Letra(sub.categoria?.name ?? 'Outros')),
              const SizedBox(width: 12),
              _valor(semCentavos(context, sub.valor), 15),
              _seta(aberta),
            ],
            aberta: aberta,
            aoTocar: () => setState(() {
              _subAberta = aberta ? null : _chave(sub);
              _todas = false;
            }),
          ),
          if (aberta)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 28),
              child: Column(children: _compras(sub)),
            ),
        ]),
      ),
    );
  }

  List<Widget> _compras(Subcategoria sub) {
    final resto = sub.compras.length - _maxCompras;
    return [
      for (final (t, valor)
          in sub.compras.take(_todas ? sub.compras.length : _maxCompras))
        _linha(
          [
            Expanded(
              child: switch (nomeDaCompra(t.name)) {
                ('', _) => Letra(diaCurto(t.dateCreated)),
                (final nome, final como) => _duasLinhas(
                    nome,
                    [if (como != null) como, diaCurto(t.dateCreated)]
                        .join(' · ')),
              },
            ),
            const SizedBox(width: 12),
            Letra(dinheiro(context, valor)),
          ],
          altura: 50,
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
    ];
  }

  /// Uma só já vem aberta, sem pedir outro toque.
  String? _unica(List<Subcategoria> subs) =>
      subs.length == 1 ? _chave(subs.single) : null;

  String _chave(Subcategoria sub) => sub.categoria?.categoryPk ?? _outros;

  /// As subcategorias; sem nenhuma, as lojas. Quem devolveu dinheiro não é loja.
  String _oQueTem(List<Subcategoria> subs) {
    final nomes = {
      for (final s in subs)
        if (s.categoria case final c?) c.name
    };
    return (nomes.isNotEmpty
            ? nomes
            : {
                for (final s in subs)
                  for (final (t, valor) in s.compras)
                    if (valor > 0 && t.name.isNotEmpty) nomeDaCompra(t.name).$1
              })
        .join(', ');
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

  Widget _duasLinhas(String nome, String sob, {bool forte = false}) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Letra(nome, forte: forte),
          if (sob.isNotEmpty) Letra(sob, tamanho: 12, fraca: true),
        ],
      );

  Widget _valor(String texto, double tamanho) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 140),
        child: Numero(texto, tamanho: tamanho),
      );

  Widget _seta(bool aberta) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 4),
        child: Icon(
          aberta
              ? icone(Icons.expand_less_outlined, Icons.expand_less_rounded)
              : icone(Icons.expand_more_outlined, Icons.expand_more_rounded),
          size: 20,
          color: Tons.of(context).fraco,
        ),
      );

  Widget _caixa(Color cor,
          {required double raio,
          required EdgeInsets dentro,
          required Widget child}) =>
      Container(
        padding: dentro,
        decoration: BoxDecoration(
            color: cor, borderRadius: BorderRadius.circular(raio)),
        child: child,
      );

  Widget _linha(List<Widget> filhos,
          {double altura = 46, bool? aberta, VoidCallback? aoTocar}) =>
      Semantics(
        button: aoTocar != null,
        expanded: aberta,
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

/// Fim do Início: o que era o menu de três pontos.
class EditarInicio extends StatelessWidget {
  const EditarInicio({super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: TextButton(
          onPressed: () => pushRoute(context, EditHomePage()),
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          child: const Letra('Editar início', fraca: true),
        ),
      );
}
