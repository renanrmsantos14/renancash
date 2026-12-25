/// Início: o mês em blocos, com um número por bloco.
library;

import 'package:budget/banco/banco.dart' as servico_global show banco;
import 'package:budget/banco/banco.dart' hide banco;
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/mes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/banco/tela_validar.dart';
import 'package:budget/banco/validar.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/main.dart' show pageNavigationFrameworkKey;
import 'package:budget/pages/budgetPage.dart';
import 'package:budget/pages/editHomePage.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/pages/transactionsSearchPage.dart';
import 'package:budget/pages/walletDetailsPage.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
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
  late Stream<List<TransactionWithCategory>> _transacoes;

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
  }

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
              if (orcamento == null)
                _BlocoSaldo(resumo)
              else
                _BlocoLivre(orcamento, _mes),
              const SizedBox(height: 10),
              ValueListenableBuilder<List<Pendente>>(
                valueListenable: servico.pendentes,
                builder: (context, pendentes, _) => _linha([
                  if (pendentes.isNotEmpty)
                    _BlocoValidar(pendentes.length, servico),
                  if (ehMesAtual(_mes)) _hoje(context, resumo),
                ]),
              ),
              _linha([
                _valor(context, 'Entrou', resumo.entrou, ExpenseIncome.income,
                    cor: resumo.entrou > 0 ? Tons.of(context).receita : null),
                _valor(context, 'Saiu', resumo.saiu, ExpenseIncome.expense),
              ]),
              if (resumo.ondeFoi.isNotEmpty) _OndeFoi(resumo, _mes),
            ]),
          );
        },
      ),
    );
  }

  Widget _linha(List<Widget> blocos) => blocos.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, b) in blocos.indexed) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(child: b),
                ],
              ],
            ),
          ),
        );

  Widget _hoje(BuildContext context, ResumoMes resumo) {
    final hoje = DateTime.now().justDay();
    return Bloco(
      aoTocar: () {
        diaDoPainel.value = hoje;
        pageNavigationFrameworkKey.currentState?.changePage(1);
      },
      child: _Rotulado('Hoje',
          Numero(dinheiro(context, resumo.saiuNoDia[hoje] ?? 0), tamanho: 24)),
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
            rotulo, Numero(dinheiro(context, valor), tamanho: 24, cor: cor)),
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
          Letra(rotulo, fraca: true),
          const SizedBox(height: 4),
          numero,
        ],
      );
}

/// Sem orçamento mensal: o que entrou menos o que saiu.
class _BlocoSaldo extends StatelessWidget {
  const _BlocoSaldo(this.resumo);

  final ResumoMes resumo;

  @override
  Widget build(BuildContext context) {
    final vazio = resumo.entrou == 0 && resumo.saiu == 0;
    return Bloco(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Letra('Entrou menos saiu', fraca: true),
        Numero(dinheiro(context, resumo.entrou - resumo.saiu, simbolo: true)),
        const SizedBox(height: 4),
        Letra(
          vazio
              ? 'Nenhuma transação neste mês'
              : 'Crie um orçamento mensal para ver quanto está livre',
          tamanho: 13,
          fraca: true,
          linhas: 2,
        ),
      ]),
    );
  }
}

class _BlocoLivre extends StatefulWidget {
  const _BlocoLivre(this.orcamento, this.mes);

  final Budget orcamento;
  final DateTime mes;

  @override
  State<_BlocoLivre> createState() => _BlocoLivreState();
}

class _BlocoLivreState extends State<_BlocoLivre> {
  Stream<double>? _gasto;
  (Budget, DateTimeRange, AllWallets)? _de;

  @override
  Widget build(BuildContext context) {
    final o = widget.orcamento;
    final carteiras = Provider.of<AllWallets>(context);
    final atual = ehMesAtual(widget.mes);
    // Mês fechado: o período do orçamento que começa dentro dele.
    final data = atual ? DateTime.now() : periodoDoMes(widget.mes).end;
    final periodo = getBudgetDate(o, data);
    if (_de?.$1 != o || _de?.$2 != periodo || !identical(_de?.$3, carteiras)) {
      _de = (o, periodo, carteiras);
      _gasto = gastoDoOrcamento(o, periodo, carteiras);
    }
    final limite = budgetAmountToPrimaryCurrency(carteiras, o);
    return StreamBuilder<double>(
      stream: _gasto,
      builder: (context, lido) {
        final gasto = lido.data ?? 0;
        final livre = limite - gasto;
        final dias =
            periodo.end.difference(DateTime.now().justDay()).inDays + 1;
        return Bloco(
          aoTocar: () => pushRoute(
              context, BudgetPage(budgetPk: o.budgetPk, dateForRange: data)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Letra(
                livre < 0
                    ? 'Passou do orçamento'
                    : atual
                        ? 'Livre no mês'
                        : 'Sobrou no mês',
                fraca: true),
            Numero(lido.hasData
                ? dinheiro(context, livre.abs(), simbolo: true)
                : ' '),
            const SizedBox(height: 8),
            Trilho(gasto / limite, passou: livre < 0),
            const SizedBox(height: 4),
            Pontas(
              '${(gasto / limite * 100).round()}% de ${dinheiro(context, limite)}',
              atual && livre > 0 && dias > 0
                  ? '${dinheiro(context, livre / dias)} por dia'
                  : null,
            ),
          ]),
        );
      },
    );
  }
}

class _BlocoValidar extends StatelessWidget {
  const _BlocoValidar(this.quantas, this.servico);

  final int quantas;
  final ServicoBanco servico;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: Bloco(
          cor: Tons.alerta,
          aoTocar: () => pushRoute(context, TelaValidar(servico: servico)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Letra('Para validar', cor: Tons.sobreAlerta)),
              Row(children: [
                Expanded(
                  child: Numero('$quantas', tamanho: 36, cor: Tons.sobreAlerta),
                ),
                Icon(
                    icone(Icons.chevron_right_outlined,
                        Icons.chevron_right_rounded),
                    color: Tons.sobreAlerta),
              ]),
            ],
          ),
        ),
      );
}

class _OndeFoi extends StatelessWidget {
  const _OndeFoi(this.resumo, this.mes);

  final ResumoMes resumo;
  final DateTime mes;

  @override
  Widget build(BuildContext context) {
    final maior = resumo.ondeFoi.first.$2;
    return Bloco(
      aoTocar: () => pushRoute(context, const WalletDetailsPage(wallet: null)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Letra('Onde foi', fraca: true),
        const SizedBox(height: 6),
        for (final (categoria, valor) in resumo.ondeFoi.take(4))
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => pushRoute(
              context,
              TransactionsSearchPage(
                initialFilters: SearchFilters().copyWith(
                  dateTimeRange: periodoDoMes(mes),
                  categoryPks: [categoria.categoryPk],
                  expenseIncome: [ExpenseIncome.expense],
                ),
              ),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(children: [
                IconeCategoria(categoria),
                const SizedBox(width: 12),
                Expanded(flex: 5, child: Letra(categoria.name)),
                const SizedBox(width: 10),
                Expanded(flex: 5, child: Trilho(valor / maior)),
                const SizedBox(width: 10),
                Expanded(
                  flex: 4,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Letra(dinheiro(context, valor), forte: true),
                  ),
                ),
              ]),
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
