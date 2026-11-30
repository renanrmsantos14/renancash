// Mapa do dinheiro: de onde entrou e para onde foi cada real do mês, num diagrama de fluxo.
// Só lê o banco local: nenhuma transação é criada, alterada ou apagada aqui.
import 'package:budget/database/tables.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/editorial.dart';
import 'package:budget/struct/mapaDinheiro.dart';
import 'package:budget/functions.dart' show CapExtension;
import 'package:budget/struct/mbSync/estadoInicio.dart' show brl;
import 'package:budget/struct/mbSync/extrasTransacao.dart' show mbMesesPt;
import 'package:budget/struct/mbSync/orcamentos.dart' show mbCarteirasDoOrcamento, mbOrcamentoGeralPk;
import 'package:budget/struct/mbSync/rachadas.dart' show meuBancoRachadas;
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/tipoMovimento.dart';
import 'package:budget/colors.dart' show HexColor;
import 'package:budget/widgets/editorial/movimento.dart';
import 'package:budget/widgets/editorial/sankeyMapa.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:flutter/material.dart';

/// Movimentos do mês do calendário, com as regras do Geral: carteiras e transações dele (sem as carteiras
/// arquivadas), só pagas, sem transferência, pagamento de fatura, investimento, empréstimo, dívida/crédito nem
/// ajuste de saldo. Gasto rachado conta só a minha parte, e os Pix de reembolso e troco ficam de fora (como
/// nas listas e no resumo da Início).
Future<List<MovimentoMapa>> mapaCarregarMes(DateTime mes) async {
  final inicio = DateTime(mes.year, mes.month);
  final fim = DateTime(mes.year, mes.month + 1, 0);
  Budget? geral;
  try {
    geral = await database.getBudgetInstance(mbOrcamentoGeralPk);
  } catch (_) {}
  final carteiras = mbCarteirasDoOrcamento(geral?.walletFks, carteirasArquivadas()) ?? const <String>[];
  final lista = await database
      .getTransactionCategoryWithDay(
        inicio,
        fim,
        walletFks: carteiras,
        budget: geral,
        budgetTransactionFilters: const [
          BudgetTransactionFilters.defaultBudgetTransactionFilters,
          BudgetTransactionFilters.includeIncome,
        ],
        memberTransactionFilters: null,
      )
      .first;
  final carteirasPorPk = await database.watchAllWalletsIndexed().first;
  final rachadas = meuBancoRachadas.value;
  final saida = <MovimentoMapa>[];
  for (final t in lista) {
    final x = t.transaction;
    // Empréstimo sai mesmo em "A classificar" (o tipo daria aClassificar e passaria).
    if (!x.paid || x.objectiveLoanFk != null || x.categoryFk == '0') continue;
    if (rachadas.ocultos.contains(x.transactionPk)) continue;
    final tipo = mbTipoDaTransacao(x, t.category.name);
    if (tipo != TipoMov.gasto && tipo != TipoMov.receita && tipo != TipoMov.aClassificar) continue;
    final valor =
        (rachadas.valorNaLista(x) * amountRatioToPrimaryCurrencyGivenPk(carteirasPorPk, x.walletFk)).abs();
    if (valor <= 0) continue;
    saida.add(MovimentoMapa(
      valor: valor,
      receita: x.income,
      categoriaId: t.category.categoryPk,
      categoria: t.category.name,
      cor: t.category.colour == null ? null : HexColor(t.category.colour),
      subcategoriaId: t.subCategory?.categoryPk,
      subcategoria: t.subCategory?.name,
      titulo: x.name.trim().isNotEmpty ? x.name : x.note,
    ));
  }
  return saida;
}

class MapaDinheiroPage extends StatefulWidget {
  const MapaDinheiroPage({super.key, this.carregar = mapaCarregarMes, this.hoje});

  /// Troca nos testes e nos prints por dados fictícios.
  final Future<List<MovimentoMapa>> Function(DateTime mes) carregar;
  final DateTime? hoje;

  @override
  State<MapaDinheiroPage> createState() => _MapaDinheiroPageState();
}

class _MapaDinheiroPageState extends State<MapaDinheiroPage> {
  late final DateTime _hoje = widget.hoje ?? DateTime.now();
  late DateTime _mes = DateTime(_hoje.year, _hoje.month);

  /// Mês pedido (pode estar carregando): toques seguidos nas setas andam a partir dele, não do mostrado.
  late DateTime _alvo = _mes;
  final Map<DateTime, List<MovimentoMapa>> _cache = {};
  GrafoMapa _grafo = GrafoMapa.vazio;
  String? _sel;
  bool _carregou = false, _falhou = false;
  int _direcao = 0;
  int _pedido = 0;

  bool get _ehMesAtual => _mes.year == _hoje.year && _mes.month == _hoje.month;

  @override
  void initState() {
    super.initState();
    meuBancoRachadas.addListener(_recarregar);
    _abrir(_mes);
  }

  @override
  void dispose() {
    meuBancoRachadas.removeListener(_recarregar);
    super.dispose();
  }

  /// As rachadas chegam depois de o app abrir: quando mudam, os meses lidos antes ficam com o valor cheio.
  void _recarregar() {
    _cache.clear();
    _abrir(_alvo);
  }

  Future<void> _abrir(DateTime mes) async {
    final pedido = ++_pedido;
    _alvo = mes;
    List<MovimentoMapa>? movs;
    try {
      movs = _cache[mes] ?? await widget.carregar(mes);
    } catch (_) {
      // Sem cache: tentar o mesmo mês de novo volta a ler.
    }
    if (!mounted || pedido != _pedido) return;
    if (movs != null) _cache[mes] = movs;
    setState(() {
      _mes = mes;
      _carregou = true;
      _falhou = movs == null;
      _sel = null;
      _grafo = montarGrafoMapa(movs ?? const []);
    });
  }

  void _trocarMes(int delta) {
    final novo = DateTime(_alvo.year, _alvo.month + delta);
    if (delta > 0 && !novo.isBefore(DateTime(_hoje.year, _hoje.month + 1))) return;
    _direcao = delta;
    _abrir(novo);
  }

  void _focar(String? foco) {
    final movs = _cache[_mes] ?? const [];
    setState(() {
      _sel = null;
      _grafo = montarGrafoMapa(movs, foco: foco);
    });
  }

  void _tocar(String? id) {
    // Durante a transição, nós do grafo anterior ainda aparecem (sumindo): toque neles conta como vazio.
    if (id == null || id == idCentro || _grafo.no(id) == null) {
      setState(() => _sel = null);
      return;
    }
    // No detalhe, tocar no ramo de origem volta para a visão geral.
    if (id == _grafo.foco) {
      _focar(null);
      return;
    }
    if (id == _sel && _grafo.no(id)?.abre != null) {
      _focar(id);
      return;
    }
    setState(() => _sel = id == _sel ? null : id);
  }

  @override
  Widget build(BuildContext context) {
    final e = cores(context);
    return PageFramework(
      title: 'Mapa do dinheiro',
      dragDownToDismiss: true,
      backgroundColor: fundoBento(context),
      appBarBackgroundColor: fundoBento(context),
      appBarBackgroundColorStart: fundoBento(context),
      horizontalPaddingConstrained: true,
      slivers: [
        SliverToBoxAdapter(
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(13, 0, 13, 32),
                child: GestureDetector(
                  // Deslizar para os lados troca de mês.
                  onHorizontalDragEnd: (d) {
                    final v = d.primaryVelocity ?? 0;
                    if (v.abs() < 250) return;
                    _trocarMes(v > 0 ? -1 : 1);
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _seletorMes(e),
                      const SizedBox(height: 14),
                      _resumo(e),
                      const SizedBox(height: 14),
                      _cartaoGrafico(e),
                      const SizedBox(height: 12),
                      _painelSelecao(e),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Duration _dur(int ms) =>
      semMovimento(context) || appStateSettings["appAnimations"] != AppAnimations.all.index
          ? Duration.zero
          : Duration(milliseconds: ms);

  Widget _seletorMes(EditorialCores e) {
    Widget seta(IconData i, String dica, VoidCallback? f) => IconButton(
          tooltip: dica,
          onPressed: f,
          icon: Icon(i, size: 22, color: f == null ? e.line : e.tx),
        );
    final nome = '${mbMesesPt[_mes.month - 1]} de ${_mes.year}'.capitalizeFirst;
    return Row(children: [
      seta(Icons.chevron_left_rounded, 'Mês anterior', () => _trocarMes(-1)),
      Expanded(
        child: AnimatedSwitcher(
          duration: _dur(320),
          switchInCurve: curvaEditorial,
          switchOutCurve: curvaEditorial,
          transitionBuilder: (w, a) {
            final entrando = w.key == ValueKey(nome);
            final dx = (entrando ? 1 : -1) * (_direcao >= 0 ? .25 : -.25);
            return FadeTransition(
              opacity: a,
              child: SlideTransition(
                position: Tween(begin: Offset(dx, 0), end: Offset.zero).animate(a),
                child: w,
              ),
            );
          },
          child: Text(
            nome,
            key: ValueKey(nome),
            textAlign: TextAlign.center,
            style: EdTexto.corpo(context).copyWith(fontWeight: FontWeight.w600, fontSize: 16),
          ),
        ),
      ),
      seta(Icons.chevron_right_rounded, 'Próximo mês', _ehMesAtual ? null : () => _trocarMes(1)),
    ]);
  }

  Widget _resumo(EditorialCores e) {
    final saldo = _grafo.saldo;
    final faltou = saldo < -0.004;
    Widget item(String rotulo, double v, Color cor) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 6, height: 6, decoration: BoxDecoration(color: cor, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text(rotulo, style: EdTexto.rotulo(context)),
            ]),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: ContagemValor(
                valor: v,
                formatar: brl,
                estilo: EdTexto.corpo(context).copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                    fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ),
          ]),
        );
    return CartaoBento(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 14),
      child: Row(children: [
        item('Entrou', _grafo.entrou, e.tReceita),
        item('Saiu', _grafo.saiu, e.tGasto),
        item(faltou ? 'Faltou' : 'Sobrou', saldo.abs() < 0.005 ? 0 : saldo.abs(), faltou ? e.warn : e.acc),
      ]),
    );
  }

  Widget _cartaoGrafico(EditorialCores e) {
    final altura = (_grafo.maxNosPorColuna * 58.0 + 60).clamp(320.0, 560.0);
    final foco = _grafo.no(_grafo.foco);
    return CartaoBento(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 32,
          child: Row(children: [
            Expanded(
              child: AnimatedSwitcher(
                duration: _dur(220),
                layoutBuilder: (atual, anteriores) => Stack(
                  alignment: AlignmentDirectional.centerStart,
                  children: [...anteriores, if (atual != null) atual],
                ),
                child: Text(
                  foco == null ? 'De onde veio · para onde foi' : foco.rotulo,
                  key: ValueKey(foco?.id),
                  style: EdTexto.rotulo(context),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            AnimatedOpacity(
              opacity: foco == null ? 0 : 1,
              duration: _dur(200),
              child: IgnorePointer(
                ignoring: foco == null,
                child: TextButton.icon(
                  onPressed: () => _focar(null),
                  icon: Icon(Icons.arrow_back_rounded, size: 16, color: e.acc),
                  label: Text('Visão geral', style: EdTexto.rotulo(context).copyWith(color: e.acc)),
                  style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
                ),
              ),
            ),
          ]),
        ),
        if (!_carregou)
          SizedBox(height: altura)
        else if (_grafo.semMovimento)
          SizedBox(
            height: 220,
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.water_rounded, size: 28, color: e.mu),
                const SizedBox(height: 10),
                Text(
                    _falhou
                        ? 'Não deu para ler ${mbMesesPt[_mes.month - 1]}'
                        : 'Nenhum movimento em ${mbMesesPt[_mes.month - 1]}',
                    style: EdTexto.corpo(context).copyWith(fontWeight: FontWeight.w500)),
                const SizedBox(height: 4),
                Text(
                    _falhou
                        ? 'Troque de mês e volte para tentar de novo.'
                        : 'Entradas e gastos pagos do mês aparecem aqui.',
                    style: EdTexto.rotulo(context)),
              ]),
            ),
          )
        else
          AnimatedSize(
            duration: _dur(420),
            curve: curvaEditorial,
            child: SankeyMapa(
              grafo: _grafo,
              formatar: brl,
              selecionado: _sel,
              onToque: _tocar,
              altura: altura,
            ),
          ),
      ]),
    );
  }

  Widget _painelSelecao(EditorialCores e) {
    final no = _grafo.no(_sel);
    final Widget filho;
    if (no == null) {
      filho = Padding(
        key: const ValueKey('dica'),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          _grafo.semMovimento
              ? ''
              : _grafo.foco == null
                  ? 'Toque num fluxo para seguir o caminho do dinheiro. Toque de novo para abrir o detalhe.'
                  : 'Toque no ramo da ${_grafo.foco!.startsWith('ent:') ? 'direita' : 'esquerda'} ou em "Visão geral" para voltar.',
          style: EdTexto.rotulo(context),
        ),
      );
    } else {
      final cor = corDoNoMapa(no, e, escuro: Theme.of(context).brightness == Brightness.dark);
      final rotuloBotao = switch (no.abre) {
        AberturaMapa.origens => 'Ver origens',
        AberturaMapa.categorias => 'Ver categorias',
        AberturaMapa.subcategorias => 'Ver subcategorias',
        AberturaMapa.estabelecimentos => 'Ver estabelecimentos',
        null => null,
      };
      filho = CartaoBento(
        key: ValueKey('sel:${no.id}'),
        padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 14),
        child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(width: 4, decoration: BoxDecoration(color: cor, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(no.rotulo, style: EdTexto.corpo(context).copyWith(fontWeight: FontWeight.w500)),
                  const SizedBox(height: 2),
                  Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    ContagemValor(
                      valor: no.valor,
                      formatar: brl,
                      estilo: EdTexto.corpo(context).copyWith(
                          fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                    Text(_grafo.textoFracao(no), style: EdTexto.rotulo(context)),
                  ]),
                  if (rotuloBotao != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: InkWell(
                        onTap: () => _focar(no.id),
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Flexible(
                              child: Text(rotuloBotao,
                                  overflow: TextOverflow.ellipsis,
                                  style: EdTexto.rotulo(context)
                                      .copyWith(color: e.acc, fontWeight: FontWeight.w500)),
                            ),
                            Icon(Icons.chevron_right_rounded, size: 16, color: e.acc),
                          ]),
                        ),
                      ),
                    ),
                ]),
          ),
        ])),
      );
    }
    return AnimatedSwitcher(
      duration: _dur(240),
      switchInCurve: curvaEditorial,
      transitionBuilder: (w, a) => FadeTransition(
        opacity: a,
        child: SizeTransition(sizeFactor: a, axisAlignment: -1, child: w),
      ),
      child: filho,
    );
  }
}
