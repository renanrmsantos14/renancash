/// Validar: as transações que chegam do banco, uma por vez. O usuário confirma, troca a categoria, diz que não sabe
/// o que é ou pula para a próxima. Tocar no cartão abre a tela de edição do Cashew.
library;

import 'package:budget/banco/banco.dart' as servico_global show banco;
import 'package:budget/banco/banco.dart' hide banco;
import 'package:budget/banco/validar.dart';
import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/categoryIcon.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart' show RoutesToPopAfterDelete;
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/selectCategory.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/statusBox.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

IconData _icone(IconData contornado, IconData arredondado) =>
    appStateSettings['outlinedIcons'] == true ? contornado : arredondado;

String quantasParaValidar(int n) =>
    n == 1 ? '1 transação para validar' : '$n transações para validar';

/// Faixa da tela inicial e linha das Configurações: só aparece com algo esperando.
class EntradaValidar extends StatelessWidget {
  const EntradaValidar({super.key, this.servico});

  final ServicoBanco? servico;

  @override
  Widget build(BuildContext context) {
    final servico = this.servico ?? servico_global.banco;
    return ValueListenableBuilder<List<Pendente>>(
      valueListenable: servico.pendentes,
      builder: (context, pendentes, _) => pendentes.isEmpty
          ? const SizedBox.shrink()
          : SettingsContainer(
              title: 'Validar',
              description: quantasParaValidar(pendentes.length),
              icon: _icone(Icons.fact_check_outlined, Icons.fact_check_rounded),
              onTap: () => pushRoute(context, TelaValidar(servico: servico)),
            ),
    );
  }
}

class TelaValidar extends StatefulWidget {
  const TelaValidar({super.key, this.servico});

  /// Só para os testes; fora deles vale o serviço do app.
  final ServicoBanco? servico;

  @override
  State<TelaValidar> createState() => _TelaValidarState();
}

class _TelaValidarState extends State<TelaValidar> {
  late final ServicoBanco _servico = widget.servico ?? servico_global.banco;

  /// Sugestões de dívida recusadas e transações puladas nesta visita.
  final _semDivida = <String>{};
  final _puladas = <String>{};

  /// Quantas saíram da fila nesta visita, para a barra de progresso.
  int _feitas = 0;

  @override
  void initState() {
    super.initState();
    _servico.atualizarPendentes();
  }

  Future<void> _fazer(Future<String?> acao, {bool conta = false}) async {
    final erro = await acao;
    if (erro != null) {
      openSnackbar(SnackbarMessage(title: 'Não deu certo', description: erro));
    } else if (conta && mounted) {
      setState(() => _feitas++);
    }
  }

  Future<void> _editar(Pendente p) async {
    await pushRoute(
      context,
      AddTransactionPage(
        transaction: p.transacao,
        routesToPopAfterDelete: RoutesToPopAfterDelete.One,
      ),
    );
    await _servico.atualizarPendentes();
  }

  void _outraCategoria(Pendente p) {
    openBottomSheet(
      context,
      PopupFramework(
        title: 'Categoria',
        child: SelectCategory(
          selectedCategory: p.categoria,
          selectedIncome: p.transacao.income,
          addButton: false,
          setSelectedCategory: (categoria) =>
              _fazer(_servico.categorizar(p, categoria)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<Pendente>>(
      valueListenable: _servico.pendentes,
      builder: (context, pendentes, _) {
        // Pulou todas: começa de novo pela primeira.
        if (pendentes.every((p) => _puladas.contains(p.chave))) {
          _puladas.clear();
        }
        final atual =
            pendentes.where((p) => !_puladas.contains(p.chave)).firstOrNull;
        return Material(
          color: Theme.of(context).colorScheme.background,
          child: Column(
            children: [
              Expanded(
                child: PageFramework(
                  title: 'Validar',
                  dragDownToDismiss: true,
                  horizontalPaddingConstrained: true,
                  expandedHeight: 56,
                  backgroundColor: Theme.of(context).colorScheme.background,
                  appBarBackgroundColor:
                      Theme.of(context).colorScheme.background,
                  appBarBackgroundColorStart:
                      Theme.of(context).colorScheme.background,
                  listWidgets: [
                    if (atual == null)
                      StatusBox(
                        title: 'Tudo validado',
                        description: 'O que chegar do banco aparece aqui.',
                        icon: _icone(Icons.check_circle_outlined,
                            Icons.check_circle_rounded),
                        color: Theme.of(context).colorScheme.secondary,
                        padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: 18, vertical: 6),
                      )
                    else ...[
                      _progresso(pendentes.length),
                      _cartao(atual),
                      _categorias(atual),
                    ],
                  ],
                ),
              ),
              if (atual != null) _acoes(atual, pendentes.length),
            ],
          ),
        );
      },
    );
  }

  bool _comDivida(Pendente p) =>
      p.divida != null && !_semDivida.contains(p.chave);

  TransactionCategory? _categoriaDe(Pendente p) =>
      p.categoria ?? (_comDivida(p) ? p.categoriaDaDivida : null);

  Widget _progresso(int faltam) {
    final cores = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 14, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: LinearProgressIndicator(
              value: _feitas / (_feitas + faltam),
              minHeight: 4,
              backgroundColor: cores.onSurface.withOpacity(0.08),
            ),
          ),
          const SizedBox(height: 6),
          TextFont(
            text: faltam == 1 ? 'falta 1' : 'faltam $faltam',
            fontSize: 14,
            textColor: getColor(context, 'textLight'),
          ),
        ],
      ),
    );
  }

  Widget _cartao(Pendente p) {
    final t = p.transacao;
    final categoria = _categoriaDe(p);
    final cores = Theme.of(context).colorScheme;
    final valor =
        convertToMoney(Provider.of<AllWallets>(context), t.amount.abs());
    return Padding(
      key: ValueKey('validar-${p.chave}'),
      padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 0),
      child: Tappable(
        borderRadius: 28,
        color: getColor(context, 'lightDarkAccentHeavyLight'),
        onTap: () => _editar(p),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 26, 20, 24),
          child: SizedBox(
            width: double.infinity,
            child: Column(
              children: [
                if (categoria == null)
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: cores.onSurface.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Icon(
                      _icone(Icons.question_mark_outlined,
                          Icons.question_mark_rounded),
                      size: 24,
                      color: cores.onSurfaceVariant,
                    ),
                  )
                else
                  CategoryIcon(
                    categoryPk: categoria.categoryPk,
                    category: categoria,
                    size: 30,
                    sizePadding: 18,
                    margin: EdgeInsetsDirectional.zero,
                    canEditByLongPress: false,
                  ),
                const SizedBox(height: 14),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: TextFont(
                    text: t.amount > 0 ? '+$valor' : valor,
                    fontSize: 42,
                    fontWeight: FontWeight.bold,
                    textColor: t.amount > 0
                        ? getColor(context, 'incomeAmount')
                        : getColor(context, 'black'),
                  ),
                ),
                const SizedBox(height: 4),
                TextFont(
                  text: t.name,
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                ),
                const SizedBox(height: 6),
                TextFont(
                  text: [
                    DateFormat('dd/MM').format(t.dateCreated),
                    p.carteira,
                    if (p.pessoa case final pessoa?) pessoa,
                  ].join(' · '),
                  fontSize: 15,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  textColor: getColor(context, 'textLight'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _categorias(Pendente p) {
    final escolhida = p.subcategoria ?? _categoriaDe(p);
    final comDivida = _comDivida(p);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 18, 20, 20),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (p.divida case final divida?)
            _chip(
              'Dívida: ${divida.name}',
              marcado: comDivida,
              icone: comDivida
                  ? _icone(Icons.check_box_outlined, Icons.check_box_rounded)
                  : Icons.check_box_outline_blank_rounded,
              onTap: () => setState(() => comDivida
                  ? _semDivida.add(p.chave)
                  : _semDivida.remove(p.chave)),
            ),
          if (escolhida != null) _chip(escolhida.name, marcado: true),
          for (final c in p.atalhos)
            if (c.categoryPk != escolhida?.categoryPk &&
                c.categoryPk != p.categoria?.categoryPk)
              _chip(c.name, onTap: () => _fazer(_servico.categorizar(p, c))),
          _chip('Outra',
              icone: Icons.add_rounded, onTap: () => _outraCategoria(p)),
        ],
      ),
    );
  }

  Widget _chip(String texto,
      {bool marcado = false, IconData? icone, VoidCallback? onTap}) {
    final cores = Theme.of(context).colorScheme;
    final cor = marcado ? cores.onPrimary : getColor(context, 'black');
    return Tappable(
      borderRadius: 999,
      color: marcado ? cores.primary : cores.onSurface.withOpacity(0.08),
      onTap: onTap,
      child: Padding(
        padding:
            const EdgeInsetsDirectional.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icone != null) ...[
              Icon(icone, size: 18, color: cor),
              const SizedBox(width: 6),
            ],
            Flexible(
                child: TextFont(text: texto, fontSize: 15, textColor: cor)),
          ],
        ),
      ),
    );
  }

  Widget _acoes(Pendente p, int faltam) {
    final comDivida = _comDivida(p);
    final categoria = p.subcategoria ?? _categoriaDe(p);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Button(
              label: categoria == null
                  ? 'Escolha a categoria'
                  : 'Confirmar · ${categoria.name}',
              expandedLayout: true,
              disabled: !p.pronta(comDivida: comDivida),
              onTap: () => _fazer(_servico.validar(p, comDivida: comDivida),
                  conta: true),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _secundario(
                      'Não sei', () => _fazer(_servico.naoSei(p), conta: true)),
                ),
                if (faltam > 1) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: _secundario(
                        'Pular', () => setState(() => _puladas.add(p.chave))),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _secundario(String texto, VoidCallback onTap) => Button(
        label: texto,
        expandedLayout: true,
        color: Theme.of(context).colorScheme.onSurface.withOpacity(0.08),
        textColor: getColor(context, 'black'),
        onTap: onTap,
      );
}
