/// Início: quanto está livre e em quais categorias o dinheiro foi.
library;

import 'dart:async';

import 'package:budget/banco/banco.dart' as servico_global show banco;
import 'package:budget/banco/banco.dart' hide banco;
import 'package:budget/banco/painel/componentes.dart';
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

/// De quanto tempo é a soma; o mês vem de [mesDoPainel].
enum Janela {
  semana('Semana', 'na semana'),
  mes('Mês', 'no mês'),
  tresMeses('3 meses', 'em 3 meses'),
  ano('Ano', 'no ano');

  const Janela(this.nome, this.quando);

  final String nome, quando;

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
  final _orcamentos = database.watchAllBudgets(hideArchived: true);
  Janela _janela = Janela.mes;

  /// O que está na tela. Só muda quando o período novo já foi lido: nunca
  /// mostra o número de um com o nome do outro.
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
  }

  @override
  void dispose() {
    mesDoPainel.removeListener(_ler);
    _leitura?.cancel();
    super.dispose();
  }

  void _ler() {
    final janela = _janela;
    final periodo = janela.periodo(mesDoPainel.value);
    _leitura?.cancel();
    _leitura = transacoesDe(periodo).listen((lista) => setState(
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

/// Número do período, uma frase e as abas.
class _Destaque extends StatelessWidget {
  const _Destaque({
    required this.janela,
    required this.aba,
    required this.periodo,
    required this.resumo,
    required this.orcamento,
    required this.aoTrocar,
  });

  final Janela janela;

  /// A tocada agora; a leitura dela pode ainda estar chegando.
  final Janela aba;
  final DateTimeRange periodo;
  final ResumoMes resumo;
  final Budget? orcamento;
  final ValueChanged<Janela> aoTrocar;

  @override
  Widget build(BuildContext context) => Column(children: [
        orcamento == null ? _semLimite(context) : _livre(context, orcamento!),
        const SizedBox(height: 14),
        _Abas(aba, aoTrocar),
        const SizedBox(height: 14),
      ]);

  Widget _semLimite(BuildContext context) => _numero(
        context,
        rotulo: 'Saiu ${janela.quando}',
        valor: resumo.saiu,
        frase: resumo.entrou > 0
            ? 'entrou ${semCentavos(context, resumo.entrou)}'
            : resumo.saiu > 0
                ? ' '
                : 'Nenhuma transação ${janela.quando}',
      );

  Widget _livre(BuildContext context, Budget o) {
    final hoje = DateTime.now().justDay();
    final emCurso = !hoje.isBefore(periodo.start) && !hoje.isAfter(periodo.end);
    // Mês fechado: o período do orçamento que começa dentro dele.
    final data = emCurso ? DateTime.now() : periodo.end;
    final doOrcamento = getBudgetDate(o, data);
    return GastoDoOrcamento(o, doOrcamento, builder: (context, gasto, limite) {
      final livre = gasto == null ? null : limite - gasto;
      final estourou = livre != null && livre < 0;
      final dias = diasEntre(hoje, doOrcamento.end);
      return _numero(
        context,
        rotulo: estourou
            ? 'Passou do orçamento'
            : doOrcamento.end.justDay().isBefore(hoje)
                ? 'Sobrou no mês'
                : 'Livre no mês',
        valor: livre?.abs(),
        cor: estourou ? Tons.estouro : null,
        frase: gasto == null
            ? ' '
            : [
                'saiu ${semCentavos(context, gasto)} de ${semCentavos(context, limite)}',
                if (emCurso && livre! > 0)
                  '${semCentavos(context, livre / dias)} por dia',
              ].join('  ·  '),
        abrir: () => pushRoute(
            context, BudgetPage(budgetPk: o.budgetPk, dateForRange: data)),
      );
    });
  }

  Widget _numero(
    BuildContext context, {
    required String rotulo,
    required double? valor,
    required String frase,
    Color? cor,
    VoidCallback? abrir,
  }) =>
      Semantics(
        button: abrir != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: abrir,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(margem, 10, margem, 0),
            child: SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Letra(rotulo, fraca: true),
                  const SizedBox(height: 2),
                  if (valor == null)
                    const Numero(' ', tamanho: 48)
                  else
                    NumeroRolante(dinheiro(context, valor, simbolo: true),
                        tamanho: 48, cor: cor),
                  const SizedBox(height: 4),
                  Letra(frase, fraca: true, linhas: 2),
                ],
              ),
            ),
          ),
        ),
      );
}

class _Abas extends StatelessWidget {
  const _Abas(this.aberta, this.aoTrocar);

  final Janela aberta;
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
          // Tela estreita ou letra grande: o texto vem antes do desenho.
          if (MediaQuery.sizeOf(context).width >=
              MediaQuery.textScalerOf(context).scale(330)) ...[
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
          ],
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

/// Todas as categorias do período, da maior para a menor; no mês, com quanto
/// resta do limite de cada uma.
class _OndeFoi extends StatelessWidget {
  const _OndeFoi(this.resumo, this.periodo, this.orcamentos);

  final ResumoMes resumo;
  final DateTimeRange periodo;
  final List<Budget> orcamentos;

  @override
  Widget build(BuildContext context) {
    final categorias = [
      for (final (c, valor) in resumo.ondeFoi)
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
          for (final (c, valor, limite) in categorias)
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
                  Letra(c.name, tamanho: 16, forte: true),
                  Letra('${(valor / resumo.saiu * 100).round()}%',
                      tamanho: 13, fraca: true),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Letra(dinheiro(context, valor), tamanho: 17, forte: true),
                if (resta != null)
                  Letra(
                    '${resta < 0 ? 'passou' : 'resta'} ${semCentavos(context, resta.abs())}',
                    tamanho: 13,
                    cor: resta < 0
                        ? Tons.estouro
                        : valor >= limite! * 0.8
                            ? t.marca
                            : t.receita,
                  ),
              ],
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
