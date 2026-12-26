/// Orçamentos: um por linha, com quanto resta e a marca de hoje.
library;

import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/mes.dart';
import 'package:budget/banco/painel/movimento.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addBudgetPage.dart';
import 'package:budget/pages/budgetPage.dart';
import 'package:budget/pages/pastBudgetsPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

class CartaoOrcamento extends StatefulWidget {
  const CartaoOrcamento(this.orcamento, {super.key});

  final Budget orcamento;

  @override
  State<CartaoOrcamento> createState() => _CartaoOrcamentoState();
}

class _CartaoOrcamentoState extends State<CartaoOrcamento> {
  late final Stream<List<TransactionCategory>> _categorias =
      database.watchAllCategories();

  @override
  Widget build(BuildContext context) {
    final o = widget.orcamento;
    final periodo = getBudgetDate(o, DateTime.now());
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: Tons.of(context).fio))),
      child: GastoDoOrcamento(
        o,
        periodo,
        builder: (context, gasto, limite) => Bloco(
          cor: Colors.transparent,
          dentro: const EdgeInsetsDirectional.fromSTEB(4, 12, 4, 18),
          aoTocar: () => pushRoute(context,
              BudgetPage(budgetPk: o.budgetPk, dateForRange: DateTime.now())),
          aoSegurar: () => pushRoute(
            context,
            AddBudgetPage(
              budget: o,
              routesToPopAfterDelete: RoutesToPopAfterDelete.One,
            ),
          ),
          child: _conteudo(context, o, periodo, limite, gasto),
        ),
      ),
    );
  }

  Widget _conteudo(BuildContext context, Budget o, DateTimeRange periodo,
      double limite, double? lido) {
    final gasto = lido ?? 0;
    final resta = limite - gasto;
    final passou = resta < 0;
    final mostrarGasto = appStateSettings['showTotalSpentForBudget'] == true;
    final categorias = o.categoryFks ?? const <String>[];
    final dias = _diasQueFaltam(periodo);
    final valor = mostrarGasto ? gasto : resta.abs();
    final de = dinheiro(context, limite);
    final tamanho = categorias.isEmpty ? 42.0 : 28.0;
    final legenda = mostrarGasto
        ? (o.income ? 'recebidos de $de' : 'gastos de $de')
        : passou
            ? 'acima de $de'
            : o.income
                ? 'faltam para $de'
                : 'restam de $de';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          if (categorias.length == 1) ...[
            StreamBuilder<List<TransactionCategory>>(
              stream: _categorias,
              builder: (context, lidas) => IconeCategoria(
                  circulo: true,
                  (lidas.data ?? const [])
                      .where((c) => c.categoryPk == categorias.first)
                      .firstOrNull),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(child: Letra(o.name, tamanho: 18, forte: true)),
          const SizedBox(width: 8),
          Letra(_ate(context, periodo.end), tamanho: 13, fraca: true),
          if (o.reoccurrence != BudgetReoccurence.custom)
            IconButton(
              tooltip: 'history'.tr(),
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              onPressed: () =>
                  pushRoute(context, PastBudgetsPage(budgetPk: o.budgetPk)),
              icon: Icon(icone(Icons.history_outlined, Icons.history_rounded),
                  size: 20, color: Tons.of(context).fraco),
            )
          else
            const SizedBox(height: 44),
        ]),
        if (lido == null)
          Numero(' ', tamanho: tamanho)
        else
          NumeroRolante(dinheiro(context, valor),
              tamanho: tamanho,
              cor: passou && !o.income && !mostrarGasto
                  ? Tons.of(context).estouro
                  : null),
        Letra(legenda, fraca: true),
        const SizedBox(height: 10),
        Trilho(
          limite == 0 ? 0 : gasto / limite,
          cor: o.income
              ? Tons.of(context).receita
              : _corDoGasto(context, gasto, limite),
          hoje: _marcaDeHoje(periodo),
        ),
        const SizedBox(height: 4),
        Pontas(
          lido == null || limite == 0
              ? ' '
              : '${(gasto / limite * 100).round()}% ${o.income ? 'recebido' : 'usado'}',
          lido != null && dias != null && resta > 0
              ? '${dinheiro(context, resta / dias)} por dia'
              : null,
        ),
      ],
    );
  }

  String _ate(BuildContext context, DateTime fim) {
    final hoje = DateTime.now();
    return fim.year == hoje.year && fim.month == hoje.month
        ? 'até dia ${fim.day}'
        : 'até ${DateFormat.MMMd(Localizations.localeOf(context).toString()).format(fim)}';
  }
}

/// Contando hoje; nulo se [periodo] não é o de hoje.
int? _diasQueFaltam(DateTimeRange periodo) {
  final hoje = DateTime.now().justDay();
  return hoje.isBefore(periodo.start.justDay()) || hoje.isAfter(periodo.end)
      ? null
      : diasEntre(hoje, periodo.end);
}

/// Onde hoje cai na barra, de 0 a 1.
double? _marcaDeHoje(DateTimeRange periodo) {
  final dias = _diasQueFaltam(periodo);
  final total = diasEntre(periodo.start, periodo.end);
  return dias == null || total <= 1 ? null : (total - dias + 0.5) / total;
}

Color _corDoGasto(BuildContext context, double gasto, double limite) {
  final t = Tons.of(context);
  return gasto > limite
      ? t.estouro
      : gasto < limite * 0.8
          ? t.receita
          : t.marca;
}

/// O orçamento do mês no Início, em dois blocos: o que já gastei e o que ainda posso gastar.
class OrcamentoDoInicio extends StatelessWidget {
  const OrcamentoDoInicio(this.orcamento, this.periodo,
      {super.key, required this.haMeses});

  final Budget orcamento;
  final DateTimeRange periodo;

  /// Quantos períodos atrás do de hoje.
  final int haMeses;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    final dias = _diasQueFaltam(periodo);
    final marca = _marcaDeHoje(periodo);
    return GastoDoOrcamento(
      // Outro período começa vazio: nunca mostra o gasto de um no lugar do outro.
      key: ValueKey((orcamento.budgetPk, periodo)),
      orcamento,
      periodo,
      builder: (context, lido, limite) {
        final gasto = lido ?? 0;
        final resta = limite - gasto;
        final passou = resta < 0;
        final cor = _corDoGasto(context, gasto, limite);
        String valor(double v) => lido == null ? ' ' : semCentavos(context, v);
        return Bloco(
          cor: Colors.transparent,
          dentro: const EdgeInsetsDirectional.only(top: 2, bottom: 4),
          aoTocar: () => pushRoute(
            context,
            BudgetPage(
                budgetPk: orcamento.budgetPk,
                dateForRange:
                    getDatePastToDetermineBudgetDate(haMeses, orcamento),
                dateForRangeIndex: haMeses),
          ),
          child: Column(children: [
            _bloco(t.sup, [
              const Letra('Gastei', fraca: true),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    NumeroRolante(valor(gasto),
                        tamanho: 36, cor: passou ? t.estouro : null),
                    const SizedBox(width: 8),
                    Letra('de ${semCentavos(context, limite)}', fraca: true),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              if (marca != null) _Hoje(marca),
              Trilho(gasto / limite, cor: cor, hoje: marca, altura: 10),
            ]),
            const SizedBox(height: 8),
            _bloco(
              Color.alphaBlend(
                  cor.withOpacity(
                      Theme.of(context).brightness == Brightness.dark
                          ? 0.16
                          : 0.1),
                  t.fundo),
              [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 16,
                    runSpacing: 6,
                    children: [
                      _linhas(CrossAxisAlignment.start, [
                        Letra(
                            passou
                                ? 'Passei'
                                : dias == null
                                    ? haMeses < 0
                                        ? 'Posso gastar'
                                        : 'Sobrou'
                                    : 'Posso gastar por dia',
                            linhas: 3,
                            cor: cor),
                        Numero(valor(passou ? -resta : resta / (dias ?? 1)),
                            tamanho: 28),
                      ]),
                      if (dias != null)
                        _linhas(CrossAxisAlignment.end, [
                          if (!passou)
                            Numero('Restam ${valor(resta)}', tamanho: 15),
                          Letra(
                              dias == 1
                                  ? 'no último dia'
                                  : passou
                                      ? 'faltam $dias dias'
                                      : 'para $dias dias',
                              fraca: true),
                        ]),
                    ],
                  ),
                ),
              ],
            ),
          ]),
        );
      },
    );
  }

  Widget _bloco(Color cor, List<Widget> filhos) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration:
            BoxDecoration(color: cor, borderRadius: BorderRadius.circular(22)),
        child: _linhas(CrossAxisAlignment.start, filhos),
      );

  Widget _linhas(CrossAxisAlignment lado, List<Widget> filhos) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: lado,
      children: filhos);
}

/// O balão em cima da marca do dia.
class _Hoje extends StatelessWidget {
  const _Hoje(this.onde);

  final double onde;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    return Align(
      alignment: Alignment(onde * 2 - 1, 0),
      // O alinhamento encosta nas pontas; isto põe o meio do balão na marca.
      child: FractionalTranslation(
        translation: Offset(onde - 0.5, 0),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
              color: t.texto, borderRadius: BorderRadius.circular(7)),
          child: Letra('Hoje', tamanho: 12, forte: true, cor: t.fundo),
        ),
      ),
    );
  }
}

class NovoOrcamento extends StatelessWidget {
  const NovoOrcamento({super.key});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          border: Border.all(color: Tons.of(context).trilho),
          borderRadius: BorderRadius.circular(raioBloco),
        ),
        child: Bloco(
          cor: Colors.transparent,
          aoTocar: () => pushRoute(
            context,
            AddBudgetPage(
                routesToPopAfterDelete: RoutesToPopAfterDelete.PreventDelete),
          ),
          child: Row(children: [
            Icon(icone(Icons.add_outlined, Icons.add_rounded)),
            const SizedBox(width: 10),
            const Expanded(child: Letra('Novo orçamento')),
          ]),
        ),
      );
}
