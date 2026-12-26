import 'package:budget/banco/painel/barra.dart' show servicoDoBanco;
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/banco/validar.dart' show Pendente;
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/selectCategory.dart';
import 'package:flutter/material.dart';

/// Na linha da que espera no Validar: a categoria vira um botão, e escolher já valida.
class BotaoTrocarCategoria extends StatelessWidget {
  const BotaoTrocarCategoria(this.pendente, {super.key, this.detalhe = ''});

  final Pendente pendente;

  /// O que vem depois da categoria (Pix, débito...).
  final String detalhe;

  Future<void> _escolher(BuildContext context) => openBottomSheet(
        context,
        PopupFramework(
          title: 'Categoria',
          child: SelectCategory(
            selectedCategory: pendente.categoria,
            selectedIncome: pendente.transacao.income,
            addButton: false,
            setSelectedCategory: (categoria) async {
              final erro =
                  await servicoDoBanco.validar(pendente, categoria: categoria);
              openSnackbar(SnackbarMessage(
                title: erro == null
                    ? '${categoria.name} · ${pendente.transacao.name}'
                    : 'Não deu certo',
                description: erro ?? 'Validada',
              ));
            },
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    final nome = (pendente.subcategoria ?? pendente.categoria)?.name;
    return Semantics(
      button: true,
      label: 'Trocar categoria',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _escolher(context),
        child: Padding(
          // Área de toque maior que o texto, sem empurrar a linha.
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: Letra(nome ?? 'Escolher categoria',
                  tamanho: 12.5, forte: true, cor: t.texto),
            ),
            Icon(icone(Icons.expand_more_outlined, Icons.expand_more_rounded),
                size: 16, color: t.fraco),
            if (detalhe.isNotEmpty)
              Flexible(child: Letra(' · $detalhe', tamanho: 12.5, fraca: true)),
          ]),
        ),
      ),
    );
  }
}
