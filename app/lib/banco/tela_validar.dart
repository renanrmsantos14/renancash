/// Validar: cada transação que chega do banco espera aqui até o usuário confirmar, trocar a categoria ou dizer que
/// não sabe o que é. Feita com os componentes do Cashew; tocar na transação abre a tela de edição dele.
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
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart' show RoutesToPopAfterDelete;
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/selectCategory.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/statusBox.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/viewAllTransactionsButton.dart'
    show LowKeyButton;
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

  /// Sugestões de dívida que o usuário recusou nesta visita.
  final _semDivida = <String>{};

  @override
  void initState() {
    super.initState();
    _servico.atualizarPendentes();
  }

  Future<void> _fazer(Future<String?> acao) async {
    final erro = await acao;
    if (erro != null) {
      openSnackbar(SnackbarMessage(title: 'Não deu certo', description: erro));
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

  void _escolherCategoria(Pendente p) {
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
      builder: (context, pendentes, _) => PageFramework(
        title: 'Validar',
        dragDownToDismiss: true,
        horizontalPaddingConstrained: true,
        listWidgets: [
          if (pendentes.isEmpty)
            StatusBox(
              title: 'Tudo validado',
              description: 'O que chegar do banco aparece aqui.',
              icon: _icone(
                  Icons.check_circle_outlined, Icons.check_circle_rounded),
              color: Theme.of(context).colorScheme.secondary,
              padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 18, vertical: 6),
            ),
          for (final p in pendentes) _cartao(p),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _cartao(Pendente p) {
    final comDivida = p.divida != null && !_semDivida.contains(p.chave);
    final t = p.transacao;
    final categoria = p.categoria ?? (comDivida ? p.categoriaDaDivida : null);
    final sub = p.categoria != null
        ? p.subcategoria
        : (comDivida ? p.subcategoriaDaDivida : null);
    final detalhe = [
      DateFormat('dd/MM').format(t.dateCreated),
      p.carteira,
      if (p.pessoa case final pessoa?) pessoa,
      if (categoria == null)
        'Sem categoria'
      else if (sub == null)
        categoria.name
      else
        '${categoria.name} › ${sub.name}',
    ].join(' · ');
    final cores = Theme.of(context).colorScheme;
    return Padding(
      key: ValueKey('validar-${p.chave}'),
      padding:
          const EdgeInsetsDirectional.symmetric(horizontal: 13, vertical: 5),
      child: Tappable(
        borderRadius: 18,
        color: getColor(context, 'lightDarkAccentHeavyLight'),
        onTap: () => _editar(p),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (categoria == null)
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: cores.onSurface.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Icon(
                        _icone(Icons.question_mark_outlined,
                            Icons.question_mark_rounded),
                        size: 22,
                        color: cores.onSurfaceVariant,
                      ),
                    )
                  else
                    CategoryIcon(
                      categoryPk: categoria.categoryPk,
                      category: categoria,
                      size: 28,
                      sizePadding: 16,
                      margin: EdgeInsetsDirectional.zero,
                      canEditByLongPress: false,
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextFont(
                          text: t.name,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          maxLines: 2,
                        ),
                        TextFont(
                          text: detalhe,
                          fontSize: 14,
                          maxLines: 2,
                          textColor: getColor(context, 'textLight'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextFont(
                    text: convertToMoney(
                        Provider.of<AllWallets>(context), t.amount),
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    textColor: t.amount > 0
                        ? getColor(context, 'incomeAmount')
                        : getColor(context, 'black'),
                  ),
                ],
              ),
              if (p.divida case final divida?)
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 8),
                  child: Tappable(
                    borderRadius: 12,
                    color: comDivida
                        ? cores.secondaryContainer
                        : Colors.transparent,
                    onTap: () => setState(() => comDivida
                        ? _semDivida.add(p.chave)
                        : _semDivida.remove(p.chave)),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: 10, vertical: 7),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            comDivida
                                ? _icone(Icons.check_box_outlined,
                                    Icons.check_box_rounded)
                                : Icons.check_box_outline_blank_rounded,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: TextFont(
                              text: 'Dívida: ${divida.name}',
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                // Com fonte grande os botões descem de linha em vez de estourar.
                child: Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 6,
                  children: [
                    LowKeyButton(
                      text: 'Não sei',
                      onTap: () => _fazer(_servico.naoSei(p)),
                    ),
                    LowKeyButton(
                      text: 'Categoria',
                      onTap: () => _escolherCategoria(p),
                    ),
                    IntrinsicWidth(
                      child: Button(
                        label: 'Confirmar',
                        disabled: !p.pronta(comDivida: comDivida),
                        padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: 16, vertical: 9),
                        onTap: () =>
                            _fazer(_servico.validar(p, comDivida: comDivida)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
