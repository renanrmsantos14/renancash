/// Início: o mês em blocos, com um número por bloco.
library;

import 'package:budget/banco/banco.dart' as servico_global show banco;
import 'package:budget/banco/banco.dart' hide banco;
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/curva.dart';
import 'package:budget/banco/painel/mes.dart';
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
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(children: [
                  if (orcamento == null)
                    _Saldo(resumo)
                  else
                    _Livre(orcamento, _mes),
                  if (resumo.saiu > 0) ...[
                    const SizedBox(height: 14),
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
                ]),
              ),
              const SizedBox(height: 18),
              ValueListenableBuilder<List<Pendente>>(
                valueListenable: servico.pendentes,
                builder: (context, pendentes, _) => pendentes.isEmpty
                    ? const SizedBox.shrink()
                    : _ParaValidar(pendentes.length, servico),
              ),
              LinhaBlocos([
                if (ehMesAtual(_mes)) _hoje(context, resumo),
                _valor(context, 'Saiu', resumo.saiu, ExpenseIncome.expense),
                _valor(context, 'Entrou', resumo.entrou, ExpenseIncome.income,
                    cor: resumo.entrou > 0 ? Tons.of(context).receita : null),
              ]),
              if (resumo.ondeFoi.isNotEmpty) ...[
                _OndeFoi(resumo, _mes),
                const SizedBox(height: 10),
              ],
              if (lidas.data!.isNotEmpty) _Ultimas(lidas.data!),
            ]),
          );
        },
      ),
    );
  }

  Widget _hoje(BuildContext context, ResumoMes resumo) {
    final hoje = DateTime.now().justDay();
    return Bloco(
      aoTocar: () {
        diaDoPainel.value = hoje;
        pageNavigationFrameworkKey.currentState?.changePage(1);
      },
      child: _Rotulado('Hoje',
          Numero(dinheiro(context, resumo.saiuNoDia[hoje] ?? 0), tamanho: 20)),
    );
  }

  Widget _valor(
          BuildContext context, String rotulo, double valor, ExpenseIncome tipo,
          {Color? cor}) =>
      Bloco(
        aoTocar: () => pushRoute(
          context,
          TransactionsSearchPage(
            initialFilters: SearchFilters().copyWith(
              dateTimeRange: periodoDoMes(_mes),
              expenseIncome: [tipo],
            ),
          ),
        ),
        child: _Rotulado(
            rotulo, Numero(dinheiro(context, valor), tamanho: 20, cor: cor)),
      );
}

class _Rotulado extends StatelessWidget {
  const _Rotulado(this.rotulo, this.numero);

  final String rotulo;
  final Widget numero;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Letra(rotulo, tamanho: 13, fraca: true),
          const SizedBox(height: 6),
          numero,
        ],
      );
}

/// Sem orçamento mensal: o que entrou menos o que saiu.
class _Saldo extends StatelessWidget {
  const _Saldo(this.resumo);

  final ResumoMes resumo;

  @override
  Widget build(BuildContext context) {
    final vazio = resumo.entrou == 0 && resumo.saiu == 0;
    return SizedBox(
      width: double.infinity,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Letra('Entrou menos saiu', fraca: true),
        Numero(dinheiro(context, resumo.entrou - resumo.saiu, simbolo: true),
            tamanho: 52),
        const SizedBox(height: 4),
        Letra(
          vazio
              ? 'Nenhuma transação neste mês'
              : 'Crie um orçamento mensal para ver quanto está livre',
          fraca: true,
          linhas: 2,
        ),
      ]),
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
        return Bloco(
          cor: Colors.transparent,
          dentro: EdgeInsetsDirectional.zero,
          aoTocar: () => pushRoute(
              context, BudgetPage(budgetPk: o.budgetPk, dateForRange: data)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Letra(
                livre < 0
                    ? 'Passou do orçamento'
                    : acabou
                        ? 'Sobrou no mês'
                        : 'Livre no mês',
                fraca: true),
            Numero(
              lido != null
                  ? dinheiro(context, livre.abs(), simbolo: true)
                  : ' ',
              tamanho: 52,
              cor: livre < 0 ? Tons.of(context).marca : null,
            ),
            const SizedBox(height: 4),
            Letra(
              lido == null
                  ? ' '
                  : [
                      if (atual && livre > 0 && dias > 0)
                        '${dinheiro(context, livre / dias)} por dia',
                      '${(gasto / limite * 100).round()}% de ${dinheiro(context, limite)}',
                    ].join('  ·  '),
              fraca: true,
              linhas: 2,
            ),
          ]),
        );
      },
    );
  }
}

class _ParaValidar extends StatelessWidget {
  const _ParaValidar(this.quantas, this.servico);

  final int quantas;
  final ServicoBanco servico;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        button: true,
        child: Bloco(
          cor: Color.alphaBlend(Tons.alerta.withOpacity(0.16), t.sup),
          dentro: const EdgeInsetsDirectional.fromSTEB(14, 12, 12, 12),
          aoTocar: () => pushRoute(context, TelaValidar(servico: servico)),
          child: Row(children: [
            Container(
              height: 36,
              constraints: const BoxConstraints(minWidth: 36),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                  color: Tons.alerta, borderRadius: BorderRadius.circular(18)),
              child: Center(
                widthFactor: 1,
                child: Letra('$quantas',
                    tamanho: 16, forte: true, cor: Tons.sobreAlerta),
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
                child: Letra('Para validar', tamanho: 16, forte: true)),
            Icon(
                icone(
                    Icons.chevron_right_outlined, Icons.chevron_right_rounded),
                color: t.marca),
          ]),
        ),
      ),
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
    return Bloco(
      aoTocar: () => pushRoute(context, const WalletDetailsPage(wallet: null)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Letra('Onde foi', tamanho: 16, forte: true),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: SizedBox(
            height: 10,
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
    return Bloco(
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
              const Expanded(child: Letra('Últimas', tamanho: 16, forte: true)),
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
