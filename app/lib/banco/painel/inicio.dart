/// Início: quanto está livre, o gráfico do período e para onde foi o dinheiro.
library;

import 'dart:async';
import 'dart:math';

import 'package:budget/banco/banco.dart' as servico_global show banco;
import 'package:budget/banco/banco.dart' hide banco;
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/curva.dart';
import 'package:budget/banco/painel/mes.dart';
import 'package:budget/banco/painel/movimento.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/banco/tela_validar.dart';
import 'package:budget/banco/validar.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/main.dart' show pageNavigationFrameworkKey;
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/budgetPage.dart';
import 'package:budget/pages/editHomePage.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/pages/transactionsSearchPage.dart';
import 'package:budget/pages/walletDetailsPage.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/widgets/openPopup.dart' show RoutesToPopAfterDelete;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class TopoInicio extends StatelessWidget {
  const TopoInicio({super.key});

  @override
  Widget build(BuildContext context) => Topo(
        titulo: const TituloMes(),
        acoes: [
          IconButton(
            tooltip: 'search-transactions'.tr(),
            padding: const EdgeInsets.all(12),
            onPressed: () => pushRoute(context, TransactionsSearchPage()),
            icon: Icon(icone(Icons.search_outlined, Icons.search_rounded)),
          ),
        ],
      );
}

class PainelInicio extends StatefulWidget {
  const PainelInicio({super.key});

  /// Só para os testes: a tela inicial é montada pelo Cashew, sem parâmetro.
  @visibleForTesting
  static ServicoBanco? servicoDeTeste;

  @override
  State<PainelInicio> createState() => _PainelInicioState();
}

/// Quanto tempo o gráfico mostra; o mês vem de [mesDoPainel].
enum Janela {
  semana('Semana', 'na semana', 'a semana anterior'),
  mes('Mês', 'no mês', 'o mês anterior'),
  tresMeses('3 meses', 'em 3 meses', 'os 3 meses anteriores'),
  ano('Ano', 'no ano', 'o ano anterior');

  const Janela(this.nome, this.quando, this.anterior);

  final String nome, quando, anterior;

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

  DateTimeRange antes(DateTime mes) => switch (this) {
        semana => DateTimeRange(
            start: diaMais(periodo(mes).start, -7),
            end: diaMais(periodo(mes).start, -1)),
        Janela.mes => periodoDoMes(DateTime(mes.year, mes.month - 1)),
        tresMeses => periodo(DateTime(mes.year, mes.month - 3)),
        ano => periodo(DateTime(mes.year - 1)),
      };
}

class _PainelInicioState extends State<PainelInicio> {
  final _orcamentos = database.watchAllBudgets(hideArchived: true);
  Janela _janela = Janela.mes;

  /// O que está na tela. Só muda quando o período novo e o anterior a ele já
  /// foram lidos: nunca mostra o número de um com o nome do outro.
  ({
    Janela janela,
    DateTimeRange periodo,
    DateTimeRange antes,
    List<TransactionWithCategory> lista,
    List<TransactionWithCategory> anteriores,
  })? _lido;
  final _leituras = <StreamSubscription<void>>[];

  @override
  void initState() {
    super.initState();
    _ler();
    mesDoPainel.addListener(_ler);
  }

  @override
  void dispose() {
    mesDoPainel.removeListener(_ler);
    _parar();
    super.dispose();
  }

  void _parar() {
    for (final l in _leituras) {
      l.cancel();
    }
    _leituras.clear();
  }

  void _ler() {
    _parar();
    final janela = _janela;
    final periodo = janela.periodo(mesDoPainel.value);
    final antes = janela.antes(mesDoPainel.value);
    List<TransactionWithCategory>? lista, anteriores;
    void chegou() {
      final l = lista, a = anteriores;
      if (l == null || a == null) return;
      setState(() => _lido = (
            janela: janela,
            periodo: periodo,
            antes: antes,
            lista: l,
            anteriores: a,
          ));
    }

    _leituras.addAll([
      transacoesDe(periodo).listen((l) {
        lista = l;
        chegou();
      }),
      transacoesDe(antes).listen((l) {
        anteriores = l;
        chegou();
      }),
    ]);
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
        final resumo = ResumoMes(lido.lista, carteiras);
        final doMes =
            lido.janela == Janela.mes ? orcamentos.data! : const <Budget>[];
        final servico = PainelInicio.servicoDeTeste ?? servico_global.banco;
        return Column(children: [
          _Destaque(
            janela: lido.janela,
            aba: _janela,
            periodo: periodo,
            resumo: resumo,
            anterior:
                ResumoMes(lido.anteriores, carteiras).acumulado(lido.antes),
            orcamento: orcamentoDoMes(doMes),
            aoTrocar: (nova) {
              setState(() => _janela = nova);
              _ler();
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: margem),
            child: Column(children: [
              ValueListenableBuilder<List<Pendente>>(
                valueListenable: servico.pendentes,
                builder: (context, pendentes, _) => pendentes.isEmpty
                    ? const SizedBox.shrink()
                    : _ParaValidar(pendentes, servico),
              ),
              if (resumo.ondeFoi.isNotEmpty) _OndeFoi(resumo, periodo, doMes),
              if (resumo.entrou > 0 || resumo.saiu > 0)
                _movimento(resumo, periodo),
              if (lido.lista.isNotEmpty) _Ultimas(lido.lista),
            ]),
          ),
        ]);
      },
    );
  }

  Widget _movimento(ResumoMes resumo, DateTimeRange periodo) => Padding(
        padding: const EdgeInsets.only(top: 18),
        child: BlocoLista([
          _total('Entrou', resumo.entrou, ExpenseIncome.income, periodo,
              cor: resumo.entrou > 0 ? Tons.of(context).receita : null),
          _total('Saiu', resumo.saiu, ExpenseIncome.expense, periodo),
        ]),
      );

  Widget _total(
          String nome, double valor, ExpenseIncome tipo, DateTimeRange periodo,
          {Color? cor}) =>
      Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => pushRoute(
            context,
            TransactionsSearchPage(
              initialFilters: SearchFilters()
                  .copyWith(dateTimeRange: periodo, expenseIncome: [tipo]),
            ),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Row(children: [
              Expanded(child: Letra(nome)),
              Letra(dinheiro(context, valor),
                  tamanho: 16, forte: true, cor: cor),
            ]),
          ),
        ),
      );
}

/// Número, frase do ritmo, gráfico e abas de período.
class _Destaque extends StatefulWidget {
  const _Destaque({
    required this.janela,
    required this.aba,
    required this.periodo,
    required this.resumo,
    required this.anterior,
    required this.orcamento,
    required this.aoTrocar,
  });

  final Janela janela;

  /// A tocada agora; a leitura dela pode ainda estar chegando.
  final Janela aba;
  final DateTimeRange periodo;
  final ResumoMes resumo;
  final List<double> anterior;
  final Budget? orcamento;
  final ValueChanged<Janela> aoTrocar;

  @override
  State<_Destaque> createState() => _DestaqueState();
}

class _DestaqueState extends State<_Destaque> {
  int? _tocado;

  @override
  Widget build(BuildContext context) {
    final o = widget.orcamento;
    if (o == null) return _montar(context);
    // Mês fechado: o período do orçamento que começa dentro dele.
    final data = _emCurso ? DateTime.now() : widget.periodo.end;
    final periodo = getBudgetDate(o, data);
    return GastoDoOrcamento(
      o,
      periodo,
      builder: (context, gasto, limite) => _montar(
        context,
        gasto: gasto,
        limite: limite,
        fim: periodo.end,
        // O ritmo do gráfico só vale se o orçamento começa no dia 1.
        noRitmo: periodo.start.justDay() == widget.periodo.start,
        abrir: () => pushRoute(
            context, BudgetPage(budgetPk: o.budgetPk, dateForRange: data)),
      ),
    );
  }

  DateTime get _hoje => DateTime.now().justDay();
  bool get _emCurso =>
      !_hoje.isBefore(widget.periodo.start) &&
      !_hoje.isAfter(widget.periodo.end);

  Widget _montar(BuildContext context,
      {double? gasto,
      double? limite,
      DateTime? fim,
      bool noRitmo = false,
      VoidCallback? abrir}) {
    final t = Tons.of(context);
    final p = widget.periodo;
    final total = diasEntre(p.start, p.end);
    final futuro = _hoje.isBefore(p.start);
    final ate = futuro
        ? 0
        : _emCurso
            ? diasEntre(p.start, _hoje)
            : total;
    final valores = widget.resumo.acumulado(p).take(ate).toList();
    final guia = noRitmo
        ? [for (var i = 1; i <= total; i++) limite! * i / total]
        : widget.anterior;
    final temGuia = guia.isNotEmpty && guia.last > 0;

    final ultimo = valores.length - 1;
    final dia = min(_tocado ?? ultimo, ultimo);
    final saiu = valores.isEmpty ? 0.0 : valores[dia];
    // Positivo: gastou menos que a guia até o mesmo dia.
    final folga = temGuia && valores.isNotEmpty
        ? guia[dia < guia.length ? dia : guia.length - 1] - saiu
        : null;
    final livre = limite == null || gasto == null ? null : limite - gasto;
    final estourou = livre != null && livre < 0;
    final cor = estourou
        ? Tons.estouro
        : folga != null && folga < 0
            ? t.marca
            : t.receita;

    final acabou = (fim ?? p.end).justDay().isBefore(_hoje);
    final comLimite = limite != null && _tocado == null;
    final rotulo = _tocado != null
        ? 'Saiu até ${getWordedDateShort(diaMais(p.start, dia))}'
        : limite == null
            ? 'Saiu ${widget.janela.quando}'
            : estourou
                ? 'Passou do orçamento'
                : acabou
                    ? 'Sobrou no mês'
                    : 'Livre no mês';
    final numero = comLimite ? livre?.abs() : saiu;
    final ritmo = folga == null
        ? null
        : comLimite && acabou
            ? null
            : noRitmo
                ? '${_inteiro(folga)} ${folga < 0 ? 'acima' : 'abaixo'} do ritmo'
                : '${_inteiro(folga)} a ${folga < 0 ? 'mais' : 'menos'} que ${widget.janela.anterior}';
    final dias = fim == null ? 0 : diasEntre(_hoje, fim);
    final resto = !comLimite
        ? limite == null && _tocado == null && widget.resumo.entrou > 0
            ? 'entrou ${_inteiro(widget.resumo.entrou)}'
            : null
        : gasto == null
            ? ' '
            : _emCurso && livre! > 0
                ? '${_inteiro(livre / dias)} por dia'
                : '${(gasto / limite * 100).round()}% de ${_inteiro(limite)}';
    final vazio = widget.resumo.saiu == 0 && widget.resumo.entrou == 0;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(
        button: abrir != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: abrir,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(margem, 6, margem, 0),
            child: SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Letra(rotulo, fraca: true),
                  const SizedBox(height: 2),
                  if (numero == null)
                    const Numero(' ', tamanho: 42)
                  else
                    NumeroRolante(dinheiro(context, numero, simbolo: true),
                        cor: estourou && comLimite ? Tons.estouro : null),
                  const SizedBox(height: 4),
                  if (vazio && limite == null)
                    Letra('Nenhuma transação ${widget.janela.quando}',
                        fraca: true)
                  else
                    Text.rich(
                      TextSpan(children: [
                        if (ritmo != null)
                          TextSpan(
                              text: ritmo,
                              style: letra(context, forte: true, cor: cor)),
                        if (ritmo != null && resto != null)
                          const TextSpan(text: '  ·  '),
                        TextSpan(text: resto ?? (ritmo == null ? ' ' : '')),
                      ]),
                      style: letra(context, cor: t.fraco),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      if (valores.isNotEmpty && widget.resumo.saiu > 0) ...[
        const SizedBox(height: 14),
        Curva(
          key: ValueKey(p),
          valores: valores,
          total: total,
          guia: temGuia ? guia : const [],
          cor: cor,
          aoTocar: (dia) => setState(() => _tocado = dia),
        ),
      ],
      const SizedBox(height: 10),
      _Abas(widget.aba, cor, widget.aoTrocar),
      const SizedBox(height: 14),
    ]);
  }

  String _inteiro(double v) => semCentavos(context, v.abs());
}

class _Abas extends StatelessWidget {
  const _Abas(this.aberta, this.cor, this.aoTrocar);

  final Janela aberta;
  final Color cor;
  final ValueChanged<Janela> aoTrocar;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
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
                              color: j == aberta ? cor : cor.withOpacity(0),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Letra(j.nome,
                                  tamanho: 14,
                                  forte: true,
                                  cor: j == aberta
                                      ? Tons.of(context).fundo
                                      : cor),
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

class _ParaValidar extends StatelessWidget {
  const _ParaValidar(this.pendentes, this.servico);

  final List<Pendente> pendentes;
  final ServicoBanco servico;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    final n = pendentes.length;
    final compras = pendentes.every((p) => p.transacao.amount < 0);
    final carteiras = Provider.of<AllWallets>(context);
    final contas = {for (final p in pendentes) p.carteira};
    final soma = pendentes.fold<double>(
        0,
        (s, p) =>
            s -
            p.transacao.amount *
                amountRatioToPrimaryCurrencyGivenPk(
                    carteiras, p.transacao.walletFk));
    return Semantics(
      button: true,
      child: Bloco(
        dentro: const EdgeInsetsDirectional.fromSTEB(12, 12, 14, 12),
        aoTocar: () => pushRoute(context, TelaValidar(servico: servico)),
        child: Row(children: [
          SizedBox(
            width: n > 1 ? 68 : 40,
            height: 40,
            child: Stack(children: [
              for (final (i, p) in pendentes.take(2).indexed)
                PositionedDirectional(
                  start: i * 27,
                  child: Container(
                    decoration: ShapeDecoration(
                      color: t.sup,
                      shape: CircleBorder(
                          side: BorderSide(
                              color: t.sup,
                              width: 3,
                              strokeAlign: BorderSide.strokeAlignOutside)),
                    ),
                    child: IconeCategoria(p.subcategoria ?? p.categoria,
                        tamanho: 23, circulo: true),
                  ),
                ),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Letra(
                    '$n ${compras ? 'compra' : 'transaç'}${switch ((
                      compras,
                      n
                    )) {
                      (true, 1) => ' nova',
                      (true, _) => 's novas',
                      (false, 1) => 'ão nova',
                      (false, _) => 'ões novas',
                    }}',
                    forte: true,
                    linhas: 2),
                Letra(
                  [
                    if (compras) dinheiro(context, soma),
                    contas.length == 1
                        ? contas.single
                        : '${contas.length} contas',
                  ].join(' · '),
                  tamanho: 13,
                  fraca: true,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: t.acento, borderRadius: BorderRadius.circular(18)),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Letra('Validar',
                  tamanho: 14, forte: true, cor: t.sobreAcento),
            ),
          ),
        ]),
      ),
    );
  }
}

/// As maiores categorias do período; no mês, com quanto resta do limite delas.
class _OndeFoi extends StatelessWidget {
  const _OndeFoi(this.resumo, this.periodo, this.orcamentos);

  final ResumoMes resumo;
  final DateTimeRange periodo;
  final List<Budget> orcamentos;

  @override
  Widget build(BuildContext context) {
    final maiores = [
      for (final (c, valor) in resumo.ondeFoi.take(5))
        (c, valor, orcamentoDaCategoria(orcamentos, c.categoryPk, periodo)),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(children: [
        Secao(
          'Para onde foi',
          atalho: 'Ver tudo',
          aoTocar: () =>
              pushRoute(context, const WalletDetailsPage(wallet: null)),
        ),
        BlocoLista([
          for (final (c, valor, limite) in maiores)
            if (limite == null)
              _linha(context, c, valor)
            else
              GastoDoOrcamento(
                limite,
                periodo,
                builder: (context, gasto, total) =>
                    _linha(context, c, gasto ?? valor, total),
              ),
        ]),
      ]),
    );
  }

  Widget _linha(BuildContext context, TransactionCategory c, double valor,
      [double? limite]) {
    final t = Tons.of(context);
    final resta = limite == null ? null : limite - valor;
    final cor = resta == null
        ? t.fraco
        : resta < 0
            ? Tons.estouro
            : valor >= limite! * 0.8
                ? t.marca
                : t.receita;
    final hoje = DateTime.now().justDay();
    final curva = resumo.acumulado(periodo, categoria: c.categoryPk);
    final ate = hoje.isAfter(periodo.end) || hoje.isBefore(periodo.start)
        ? curva.length
        : diasEntre(periodo.start, hoje);
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => pushRoute(
          context,
          TransactionsSearchPage(
            initialFilters: SearchFilters().copyWith(
              dateTimeRange: periodo,
              categoryPks: [c.categoryPk],
              expenseIncome: [ExpenseIncome.expense],
            ),
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 66),
          child: Row(children: [
            IconeCategoria(c, circulo: true),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Letra(c.name, forte: true),
                  Letra(
                    limite == null
                        ? '${(valor / resumo.saiu * 100).round()}% do que saiu'
                        : '${semCentavos(context, valor)} de ${semCentavos(context, limite)}',
                    tamanho: 13,
                    fraca: true,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (MediaQuery.sizeOf(context).width >= 360) ...[
              Fagulha(curva.take(ate).toList(), cor),
              const SizedBox(width: 12),
            ],
            Container(
              width: 92,
              height: 34,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: resta == null ? t.sup : cor.withOpacity(0.13),
                borderRadius: BorderRadius.circular(9),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Letra(
                    '${resta == null ? '' : resta < 0 ? 'passou ' : 'resta '}${semCentavos(context, (resta ?? valor).abs())}',
                    forte: true,
                    cor: resta == null ? t.texto : cor),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// As últimas transações do mês; o título leva a Dias.
class _Ultimas extends StatelessWidget {
  const _Ultimas(this.lista);

  final List<TransactionWithCategory> lista;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    final agora = DateTime.now();
    final ultimas = [
      for (final i in lista)
        if (i.transaction.paid && !i.transaction.dateCreated.isAfter(agora)) i,
    ]..sort((a, b) =>
        b.transaction.dateCreated.compareTo(a.transaction.dateCreated));
    if (ultimas.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(children: [
        Secao('Últimas', atalho: 'Ver todas', aoTocar: () {
          diaDoPainel.value = null;
          pageNavigationFrameworkKey.currentState?.changePage(1);
        }),
        for (final TransactionWithCategory(:transaction, :category)
            in ultimas.take(4))
          LinhaValor(
            categoria: category,
            nome: transaction.name.isEmpty ? category.name : transaction.name,
            detalhe: getWordedDateShort(transaction.dateCreated),
            valor: (transaction.income ? '+' : '') +
                dinheiro(context, transaction.amount.abs()),
            cor: transaction.income ? t.receita : null,
            aoTocar: () => pushRoute(
              context,
              AddTransactionPage(
                transaction: transaction,
                routesToPopAfterDelete: RoutesToPopAfterDelete.One,
              ),
            ),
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
