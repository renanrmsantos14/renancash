/// Barra de abas de vidro, com a lista passando por trás; ao lado, o botão de
/// validar, só quando há o que validar.
library;

import 'dart:ui';

import 'package:budget/banco/banco.dart' as servico_global show banco;
import 'package:budget/banco/banco.dart' hide banco;
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/banco/tela_validar.dart';
import 'package:budget/banco/validar.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/navBarIconsData.dart';
import 'package:budget/widgets/bottomNavBar.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// O serviço que as peças montadas dentro das páginas do Cashew usam.
ServicoBanco get servicoDoBanco =>
    BarraPainel.servicoDeTeste ?? servico_global.banco;

class BarraPainel extends StatelessWidget {
  const BarraPainel({super.key, required this.indice, required this.aoTocar});

  final int indice;
  final void Function(int indice, {bool allowReApply}) aoTocar;

  /// Só para os testes: a barra é montada pelo Cashew, sem parâmetro.
  @visibleForTesting
  static ServicoBanco? servicoDeTeste;

  static const _abas = 4;
  static const _borda = 5.0;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 12, 16, MediaQuery.viewPaddingOf(context).bottom + folgaBarra),
      child: SizedBox(
        height: alturaBarra,
        child: Row(children: [
          Expanded(child: _vidro(context)),
          const BotaoValidar(),
        ]),
      ),
    );
  }

  Widget _vidro(BuildContext context) {
    final t = Tons.of(context);
    const raio = BorderRadius.all(Radius.circular(alturaBarra / 2));
    return ClipRRect(
      borderRadius: raio,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: const EdgeInsets.all(_borda),
          foregroundDecoration: BoxDecoration(
            borderRadius: raio,
            border: Border.all(color: t.texto.withOpacity(0.12)),
          ),
          color: t.sup2.withOpacity(0.72),
          child: Stack(children: [
            // A marca corre de uma aba para a outra.
            AnimatedAlign(
              duration: tempo(context, 260),
              curve: Curves.easeOutCubic,
              alignment: AlignmentDirectional(indice * 2 / (_abas - 1) - 1, 0),
              child: FractionallySizedBox(
                widthFactor: 1 / _abas,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: t.texto.withOpacity(0.14),
                    borderRadius: raio,
                  ),
                ),
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < _abas - 1; i++)
                  Expanded(
                    // Segurar troca o atalho, como na barra do Cashew.
                    child: CustomizableNavigationBarIcon(
                      shortcutAppSettingKey: 'customNavBarShortcut$i',
                      afterSet: () => aoTocar(i, allowReApply: true),
                      navigationBarIconBuilder: (dados) => _aba(t, i, dados),
                    ),
                  ),
                Expanded(child: _aba(t, _abas - 1, navBarIconsData['more']!)),
              ],
            ),
          ]),
        ),
      ),
    );
  }

  Widget _aba(Tons t, int i, NavBarIconData dados) {
    final transacoes = dados.label == 'transactions';
    return Semantics(
      button: true,
      selected: i == indice,
      label: dados.label.tr(),
      onTap: () => aoTocar(i),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => aoTocar(i),
        child: Icon(
          transacoes
              ? icone(Icons.receipt_long_outlined, Icons.receipt_long_rounded)
              : dados.iconData,
          size: transacoes ? 23 : dados.iconSize,
          color: i == indice ? t.texto : t.texto.withOpacity(0.62),
        ),
      ),
    );
  }
}

/// Validar, só enquanto houver pendente. Com a barra lateral, em que esta barra
/// não existe, fica no topo do Início.
class BotaoValidar extends StatelessWidget {
  const BotaoValidar({super.key});

  @override
  Widget build(BuildContext context) {
    final servico = servicoDoBanco;
    return ValueListenableBuilder<List<Pendente>>(
      valueListenable: servico.pendentes,
      builder: (context, pendentes, _) => AnimatedSize(
        duration: tempo(context, 260),
        curve: Curves.easeOutCubic,
        alignment: AlignmentDirectional.centerEnd,
        clipBehavior: Clip.none,
        child: pendentes.isEmpty
            ? const SizedBox(height: alturaBarra)
            : Padding(
                padding: const EdgeInsetsDirectional.only(start: 10),
                child: _Validar(pendentes.length, servico),
              ),
      ),
    );
  }
}

class _Validar extends StatelessWidget {
  const _Validar(this.quantas, this.servico);

  final int quantas;
  final ServicoBanco servico;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    void abrir() => pushRoute(context, TelaValidar(servico: servico));
    return Tooltip(
      message: 'Validar',
      child: Semantics(
        button: true,
        label: 'Validar, $quantas',
        onTap: abrir,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: abrir,
          child: Stack(clipBehavior: Clip.none, children: [
            Container(
              width: alturaBarra,
              height: alturaBarra,
              decoration:
                  BoxDecoration(color: t.acento, shape: BoxShape.circle),
              child: Icon(icone(Icons.inbox_outlined, Icons.inbox_rounded),
                  size: 26, color: t.sobreAcento),
            ),
            PositionedDirectional(
              top: -5,
              end: -4,
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.2,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 24),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: t.marca,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Letra(quantas > 99 ? '99+' : '$quantas',
                      tamanho: 14,
                      forte: true,
                      cor: t.fundo,
                      alinhar: TextAlign.center),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
