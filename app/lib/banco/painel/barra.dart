/// Barra de abas flutuante: pílula de vidro, com o nome só na aba aberta.
library;

import 'dart:ui' show ImageFilter;

import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/struct/navBarIconsData.dart';
import 'package:budget/struct/settings.dart';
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
    final economia = appStateSettings['batterySaver'] == true;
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
    final pilula = DecoratedBox(
      decoration: BoxDecoration(
        color: economia ? t.sup2 : t.vidro,
        borderRadius: BorderRadius.circular(alturaBarra / 2),
        border: Border.all(color: t.fio),
      ),
      child: Padding(padding: const EdgeInsets.all(5), child: itens),
    );
    return Padding(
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
            child: ClipRRect(
              borderRadius: BorderRadius.circular(alturaBarra / 2),
              child: economia
                  ? pilula
                  : BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                      child: pilula,
                    ),
            ),
          ),
        ),
      ),
    );
  }

  /// A aba aberta cede largura em tela estreita; as outras não encolhem.
  /// Sempre o mesmo widget: trocar o tipo perderia a animação da aba.
  Widget _flexivel(int i, Widget filho) =>
      Flexible(flex: i == indice ? 1 : 0, child: filho);

  Widget _aba(BuildContext context, Tons t, int i, NavBarIconData dados) {
    final aberta = i == indice;
    final nome = switch (dados.label) {
      'transactions' => 'Dias',
      _ => (dados.label.tr().length > 15
              ? dados.labelShort ?? dados.label
              : dados.label)
          .tr(),
    };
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
            color: aberta ? t.texto.withOpacity(0.12) : Colors.transparent,
            borderRadius: BorderRadius.circular(alturaBarra / 2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                dados.label == 'transactions'
                    ? icone(Icons.calendar_today_outlined,
                        Icons.calendar_today_rounded)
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
