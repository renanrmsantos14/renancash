/// Início: o mês em blocos, com um número por bloco.
library;

import 'package:budget/banco/banco.dart' as servico_global show banco;
import 'package:budget/banco/banco.dart' hide banco;
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/curva.dart';
import 'package:budget/banco/painel/luz.dart';
import 'package:budget/banco/painel/mes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/banco/tela_validar.dart';
import 'package:budget/banco/validar.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/main.dart' show pageNavigationFrameworkKey;
import 'package:budget/pages/addBudgetPage.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/budgetPage.dart';
import 'package:budget/pages/editHomePage.dart';
import 'package:budget/pages/editWalletsPage.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/pages/transactionsSearchPage.dart';
import 'package:budget/pages/walletDetailsPage.dart';
import 'package:budget/pages/upcomingOverdueTransactionsPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/navBarIconsData.dart';
import 'package:budget/widgets/openPopup.dart' show RoutesToPopAfterDelete;
import 'package:budget/widgets/tappable.dart';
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

class _PainelInicioState extends State<PainelInicio> {
  final _orcamentos = database.watchAllBudgets(hideArchived: true);
  late DateTime _mes;
  late Stream<List<TransactionWithCategory>> _transacoes, _anteriores;

  @override
  void initState() {
    super.initState();
    _ler();
    mesDoPainel.addListener(_trocouMes);
  }

  @override
  void dispose() {
    mesDoPainel.removeListener(_trocouMes);
    super.dispose();
  }

  void _ler() {
    _mes = mesDoPainel.value;
    _transacoes = transacoesDoMes(_mes);
    _anteriores = transacoesDoMes(_mesAnterior);
  }

  DateTime get _mesAnterior => DateTime(_mes.year, _mes.month - 1);

  void _trocouMes() => setState(_ler);

  @override
  Widget build(BuildContext context) {
    final carteiras = Provider.of<AllWallets>(context);
    return StreamBuilder<List<TransactionWithCategory>>(
      stream: _transacoes,
      builder: (context, lidas) => StreamBuilder<List<Budget>>(
        stream: _orcamentos,
        builder: (context, orcamentos) {
          // Antes da primeira leitura não mostra zero: reserva o lugar.
          if (!lidas.hasData || !orcamentos.hasData) {
            return const SizedBox(height: 420);
          }
          final resumo = ResumoMes(lidas.data!, carteiras);
          final orcamento = orcamentoDoMes(orcamentos.data!);
          final servico = PainelInicio.servicoDeTeste ?? servico_global.banco;
          return Column(children: [
            Entra(
              0,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: orcamento == null
                    ? _Saldo(resumo)
                    : _Livre(orcamento, _mes),
              ),
            ),
            if (resumo.saiu > 0) ...[
              const SizedBox(height: 8),
              // De ponta a ponta da tela.
              StreamBuilder<List<TransactionWithCategory>>(
                stream: _anteriores,
                builder: (context, antes) => CurvaMes(
                  mes: _mes,
                  dias: resumo.acumulado(_mes),
                  anterior: antes.hasData
                      ? ResumoMes(antes.data!, carteiras)
                          .acumulado(_mesAnterior)
                      : const [],
                ),
              ),
            ],
            const SizedBox(height: 26),
            Entra(1, child: _acoes(context, orcamento, servico)),
            const SizedBox(height: 26),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(children: [
                Entra(2, child: _numeros(context, resumo)),
                if (resumo.ondeFoi.isNotEmpty)
                  Entra(3, child: _OndeFoi(resumo, _mes)),
                if (lidas.data!.isNotEmpty)
                  Entra(4, child: _Ultimas(lidas.data!)),
              ]),
            ),
          ]);
        },
      ),
    );
  }

  Widget _acoes(
          BuildContext context, Budget? orcamento, ServicoBanco servico) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: LinhaDeAcoes([
          ValueListenableBuilder<List<Pendente>>(
            valueListenable: servico.pendentes,
            builder: (context, pendentes, _) => AcaoRedonda(
              'Validar',
              icone(Icons.done_all_outlined, Icons.done_all_rounded),
              quantas: pendentes.length,
              aoTocar: () => pushRoute(context, TelaValidar(servico: servico)),
            ),
          ),
          AcaoRedonda(
            navBarIconsData['scheduled']!.label.tr(),
            icone(Icons.event_repeat_outlined, Icons.event_repeat_rounded),
            aoTocar: () => pushRoute(context,
                const UpcomingOverdueTransactions(overdueTransactions: null)),
          ),
          AcaoRedonda(
            'Orçamento',
            icone(Icons.donut_large_outlined, Icons.donut_large_rounded),
            aoTocar: () => pushRoute(
              context,
              orcamento == null
                  ? AddBudgetPage(
                      routesToPopAfterDelete: RoutesToPopAfterDelete.One)
                  : BudgetPage(
                      budgetPk: orcamento.budgetPk,
                      dateForRange: ehMesAtual(_mes)
                          ? DateTime.now()
                          : periodoDoMes(_mes).end),
            ),
          ),
          AcaoRedonda(
            'Contas',
            icone(Icons.account_balance_wallet_outlined,
                Icons.account_balance_wallet_rounded),
            aoTocar: () => pushRoute(context, EditWalletsPage()),
          ),
        ]),
      );

  void _abrirHoje() {
    diaDoPainel.value = DateTime.now().justDay();
    pageNavigationFrameworkKey.currentState?.changePage(1);
  }

  /// Hoje, saiu e entrou num vidro só, separados por fio.
  Widget _numeros(BuildContext context, ResumoMes resumo) {
    final colunas = [
      if (ehMesAtual(_mes))
        _numero(context, 'Hoje',
            resumo.saiuNoDia[DateTime.now().justDay()] ?? 0, _abrirHoje),
      _numero(context, 'Saiu', resumo.saiu,
          () => _buscar(context, ExpenseIncome.expense)),
      _numero(context, 'Entrou', resumo.entrou,
          () => _buscar(context, ExpenseIncome.income),
          cor: resumo.entrou > 0 ? Tons.of(context).receita : null),
    ];
    return Vidro(
      child: IntrinsicHeight(
        child: Row(children: [
          for (final (i, coluna) in colunas.indexed) ...[
            if (i > 0)
              VerticalDivider(
                  width: 1,
                  thickness: 1,
                  indent: 16,
                  endIndent: 16,
                  color: Tons.of(context).fio),
            Expanded(child: coluna),
          ],
        ]),
      ),
    );
  }

  void _buscar(BuildContext context, ExpenseIncome tipo) => pushRoute(
        context,
        TransactionsSearchPage(
          initialFilters: SearchFilters().copyWith(
            dateTimeRange: periodoDoMes(_mes),
            expenseIncome: [tipo],
          ),
        ),
      );

  Widget _numero(BuildContext context, String rotulo, double valor,
          VoidCallback aoTocar,
          {Color? cor}) =>
      Semantics(
        button: true,
        child: Tappable(
          color: Colors.transparent,
          onTap: aoTocar,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Letra(rotulo, tamanho: 13, fraca: true),
                const SizedBox(height: 6),
                Numero(dinheiro(context, valor), tamanho: 20, cor: cor),
              ],
            ),
          ),
        ),
      );
}

/// O número da tela, solto sobre a luz.
class _Destaque extends StatelessWidget {
  const _Destaque(this.titulo, this.valor, this.detalhe, {this.luz});

  final String titulo, detalhe;

  /// Nulo enquanto lê: reserva o lugar.
  final String? valor;
  final Luz? luz;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    final estado = luz?.nome ?? '';
    return SizedBox(
      width: double.infinity,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          spacing: 10,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Letra(titulo, tamanho: 16, cor: t.sobreLuz),
            if (estado.isNotEmpty)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                    color: Vidro.veu(context, forte: true),
                    borderRadius: BorderRadius.circular(14)),
                child: Letra(estado, tamanho: 13, forte: true),
              ),
          ],
        ),
        const SizedBox(height: 4),
        valor == null
            ? const Numero(' ', tamanho: 68)
            : NumeroRolante(valor!, tamanho: 68),
        const SizedBox(height: 4),
        Letra(detalhe, linhas: 2, cor: t.sobreLuz),
      ]),
    );
  }
}

/// Sem orçamento mensal: o que entrou menos o que saiu.
class _Saldo extends StatelessWidget {
  const _Saldo(this.resumo);

  final ResumoMes resumo;

  @override
  Widget build(BuildContext context) {
    acender(luzDoSaldo(resumo.entrou, resumo.saiu));
    return _Destaque(
      'Entrou menos saiu',
      dinheiro(context, resumo.entrou - resumo.saiu, simbolo: true),
      resumo.entrou == 0 && resumo.saiu == 0
          ? 'Nenhuma transação neste mês'
          : 'Crie um orçamento mensal para ver quanto está livre',
    );
  }
}

class _Livre extends StatelessWidget {
  const _Livre(this.orcamento, this.mes);

  final Budget orcamento;
  final DateTime mes;

  @override
  Widget build(BuildContext context) {
    final o = orcamento;
    final atual = ehMesAtual(mes);
    // Mês fechado: o período do orçamento que começa dentro dele.
    final data = atual ? DateTime.now() : periodoDoMes(mes).end;
    final periodo = getBudgetDate(o, data);
    final acabou = periodo.end.justDay().isBefore(DateTime.now().justDay());
    return GastoDoOrcamento(
      o,
      periodo,
      builder: (context, lido, limite) {
        final gasto = lido ?? 0;
        final livre = limite - gasto;
        final dias = diasEntre(DateTime.now(), periodo.end);
        final luz = luzDoOrcamento(
          gasto: gasto,
          limite: limite,
          diasRestantes: acabou ? 0 : dias,
          diasTotais: diasEntre(periodo.start, periodo.end),
        );
        if (lido != null) acender(luz);
        return Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => pushRoute(
                context, BudgetPage(budgetPk: o.budgetPk, dateForRange: data)),
            child: _Destaque(
              livre < 0
                  ? 'Passou do orçamento'
                  : acabou
                      ? 'Sobrou no mês'
                      : 'Livre no mês',
              lido == null
                  ? null
                  : dinheiro(context, livre.abs(), simbolo: true),
              lido == null
                  ? ' '
                  : [
                      if (atual && livre > 0 && dias > 0)
                        '${dinheiro(context, livre / dias)} por dia',
                      '${(gasto / limite * 100).round()}% de ${dinheiro(context, limite)}',
                    ].join('  ·  '),
              // Estourado, o título já diz.
              luz: lido == null || acabou || livre < 0 ? null : luz,
            ),
          ),
        );
      },
    );
  }
}

class _OndeFoi extends StatelessWidget {
  const _OndeFoi(this.resumo, this.mes);

  final ResumoMes resumo;
  final DateTime mes;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    final maiores = resumo.ondeFoi.take(4).toList();
    final soma = resumo.ondeFoi.fold<double>(0, (s, c) => s + c.$2);
    final resto = soma - maiores.fold<double>(0, (s, c) => s + c.$2);
    // Fatia mínima para a cor ainda ser vista.
    int fatia(double v) => (v / soma * 1000).round().clamp(18, 1000).toInt();
    return Tappable(
      color: Colors.transparent,
      borderRadius: raioBloco,
      onTap: () => pushRoute(context, const WalletDetailsPage(wallet: null)),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(6, 28, 6, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Letra('Onde foi', tamanho: 20, forte: true),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: SizedBox(
              height: 14,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, (categoria, valor)) in maiores.indexed) ...[
                    if (i > 0) const SizedBox(width: 2),
                    Expanded(
                      flex: fatia(valor),
                      child: ColoredBox(
                          color: corDaCategoria(context, categoria.colour)),
                    ),
                  ],
                  if (resto > 0) ...[
                    const SizedBox(width: 2),
                    Expanded(
                        flex: fatia(resto), child: ColoredBox(color: t.trilho)),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          for (final (categoria, valor) in maiores)
            LinhaValor(
              categoria: categoria,
              nome: categoria.name,
              detalhe: '${(valor / soma * 100).round()}%',
              valor: dinheiro(context, valor),
              aoTocar: () => pushRoute(
                context,
                TransactionsSearchPage(
                  initialFilters: SearchFilters().copyWith(
                    dateTimeRange: periodoDoMes(mes),
                    categoryPks: [categoria.categoryPk],
                    expenseIncome: [ExpenseIncome.expense],
                  ),
                ),
              ),
            ),
        ]),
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
      padding: const EdgeInsetsDirectional.fromSTEB(6, 20, 6, 8),
      child: Column(children: [
        Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              diaDoPainel.value = null;
              pageNavigationFrameworkKey.currentState?.changePage(1);
            },
            child: Row(children: [
              const Expanded(child: Letra('Últimas', tamanho: 20, forte: true)),
              Icon(
                  icone(Icons.chevron_right_outlined,
                      Icons.chevron_right_rounded),
                  color: t.fraco),
            ]),
          ),
        ),
        const SizedBox(height: 6),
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
