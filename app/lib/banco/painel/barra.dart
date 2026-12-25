/// Barra de abas flutuante: pílula com o nome só na aba aberta.
library;

import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/struct/navBarIconsData.dart';
import 'package:budget/widgets/bottomNavBar.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

class BarraPainel extends StatelessWidget {
  const BarraPainel({super.key, required this.indice, required this.aoTocar});

  final int indice;
  final void Function(int indice, {bool allowReApply}) aoTocar;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    final itens = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; i++)
          // Segurar troca o atalho, como na barra do Cashew.
          _flexivel(
            i,
            CustomizableNavigationBarIcon(
              shortcutAppSettingKey: 'customNavBarShortcut$i',
              afterSet: () => aoTocar(i, allowReApply: true),
              navigationBarIconBuilder: (dados) => _aba(context, t, i, dados),
            ),
          ),
        _flexivel(3, _aba(context, t, 3, navBarIconsData['more']!)),
      ],
    );
    final barra = Padding(
      // À direita fica o botão de lançar.
      padding: EdgeInsetsDirectional.only(
        start: 16,
        end: 16 + alturaBarra + 10,
        bottom: MediaQuery.viewPaddingOf(context).bottom + folgaBarra,
      ),
      child: Align(
        alignment: AlignmentDirectional.bottomStart,
        heightFactor: 1,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.2,
          child: SizedBox(
            height: alturaBarra,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: t.sup2,
                borderRadius: BorderRadius.circular(alturaBarra / 2),
              ),
              child: Padding(padding: const EdgeInsets.all(5), child: itens),
            ),
          ),
        ),
      ),
    );
    // A lista some por baixo da barra em vez de cortar.
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [t.fundo.withOpacity(0), t.fundo],
          stops: const [0, 0.7],
        ),
      ),
      child: Padding(padding: const EdgeInsets.only(top: 28), child: barra),
    );
  }

  /// A aba aberta cede largura em tela estreita; as outras não encolhem.
  /// Sempre o mesmo widget: trocar o tipo perderia a animação da aba.
  Widget _flexivel(int i, Widget filho) =>
      Flexible(flex: i == indice ? 1 : 0, child: filho);

  Widget _aba(BuildContext context, Tons t, int i, NavBarIconData dados) {
    final aberta = i == indice;
    final nome = (dados.label.tr().length > 15
            ? dados.labelShort ?? dados.label
            : dados.label)
        .tr();
    final cor = aberta ? t.texto : t.fraco;
    return Semantics(
      button: true,
      selected: aberta,
      label: nome,
      onTap: () => aoTocar(i),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => aoTocar(i),
        child: AnimatedContainer(
          duration: tempo(context, 220),
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          padding: EdgeInsetsDirectional.symmetric(horizontal: aberta ? 14 : 0),
          decoration: BoxDecoration(
            color: aberta ? t.texto.withOpacity(0.13) : Colors.transparent,
            borderRadius: BorderRadius.circular(alturaBarra / 2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                dados.label == 'transactions'
                    ? icone(
                        Icons.receipt_long_outlined, Icons.receipt_long_rounded)
                    : dados.iconData,
                size: dados.label == 'transactions' ? 21 : dados.iconSize,
                color: cor,
              ),
              Flexible(
                child: AnimatedSize(
                  duration: tempo(context, 220),
                  curve: Curves.easeOutCubic,
                  alignment: AlignmentDirectional.centerStart,
                  child: aberta
                      ? Padding(
                          padding: const EdgeInsetsDirectional.only(start: 8),
                          child:
                              Letra(nome, tamanho: 14, forte: true, cor: cor),
                        )
                      : const SizedBox(height: 20),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
