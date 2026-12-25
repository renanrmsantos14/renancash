/// Carta que se arrasta para o lado: direita confirma, esquerda pula.
library;

import 'dart:math' show max;

import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum Saida { esquerda, direita, baixo }

class CartaArrastavel extends StatefulWidget {
  const CartaArrastavel({
    super.key,
    required this.child,
    required this.aoSair,
    required this.podeSair,
  });

  final Widget child;

  /// Falso traz a carta de volta: não deu para gravar.
  final Future<bool> Function(Saida saida) aoSair;

  /// Falso faz a carta voltar ao meio sem chamar [aoSair].
  final bool Function(Saida saida) podeSair;

  @override
  State<CartaArrastavel> createState() => CartaArrastavelState();
}

class CartaArrastavelState extends State<CartaArrastavel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anima;
  Offset _onde = Offset.zero;
  bool _saindo = false;

  /// Já saiu da tela e a gravação ainda não voltou (o banco pode estar lendo).
  bool _gravando = false;

  @override
  void initState() {
    super.initState();
    _anima = AnimationController(vsync: this);
  }

  @override
  void dispose() {
    _anima.dispose();
    super.dispose();
  }

  Future<void> _levar(Offset destino, int ms, Curve curva) async {
    final passos = _anima
        .drive(CurveTween(curve: curva))
        .drive(Tween(begin: _onde, end: destino));
    void anda() => setState(() => _onde = passos.value);
    _anima
      ..duration = tempo(context, ms)
      ..reset()
      ..addListener(anda);
    // Se a tela fechar ou o dedo pegar a carta no meio, o orCancel encerra sem
    // travar, e a carta fica onde está.
    var chegou = true;
    await _anima.forward().orCancel.catchError((Object _) {
      chegou = false;
    });
    _anima.removeListener(anda);
    if (mounted && chegou) setState(() => _onde = destino);
  }

  Future<void> sair(Saida saida) async {
    if (_saindo) return;
    if (!widget.podeSair(saida)) {
      return _levar(Offset.zero, 200, Curves.easeOutCubic);
    }
    _saindo = true;
    final tela = MediaQuery.sizeOf(context);
    await _levar(
      switch (saida) {
        Saida.esquerda => Offset(-tela.width * 1.08, _onde.dy),
        Saida.direita => Offset(tela.width * 1.08, _onde.dy),
        Saida.baixo => Offset(0, tela.height * 0.6),
      },
      180,
      Curves.easeInQuad,
    );
    if (mounted) setState(() => _gravando = true);
    final foi = await widget.aoSair(saida);
    _saindo = false;
    if (mounted) setState(() => _gravando = false);
    if (!foi && mounted) await _levar(Offset.zero, 200, Curves.easeOutCubic);
  }

  void _soltar(DragEndDetails d) {
    final largura = context.size?.width ?? 320;
    final v = d.primaryVelocity ?? 0;
    final longe = _onde.dx.abs() > largura * 0.32;
    final rapido = v.abs() > 700 && v.sign == _onde.dx.sign;
    if (longe || rapido) {
      HapticFeedback.selectionClick();
      sair(_onde.dx > 0 ? Saida.direita : Saida.esquerda);
    } else {
      _levar(Offset.zero, 200, Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    final largura = max(MediaQuery.sizeOf(context).width, 1.0);
    final quanto = (_onde.dx.abs() / (largura * 0.3)).clamp(0.0, 1.0);
    final direita = _onde.dx > 0;
    final carta = GestureDetector(
      onHorizontalDragStart: _saindo ? null : (_) => _anima.stop(),
      onHorizontalDragUpdate: _saindo
          ? null
          : (d) => setState(() => _onde += Offset(d.delta.dx, 0)),
      onHorizontalDragEnd: _saindo ? null : _soltar,
      onHorizontalDragCancel:
          _saindo ? null : () => _levar(Offset.zero, 200, Curves.easeOutCubic),
      child: Opacity(
        opacity:
            _onde.dy > 0 ? (1 - _onde.dy / 200).clamp(0.0, 1.0).toDouble() : 1,
        child: Transform.translate(
          offset: _onde,
          child: Transform.rotate(
            angle: _onde.dx / largura * 0.14,
            child: Stack(children: [
              RepaintBoundary(child: widget.child),
              if (_onde.dx != 0)
                PositionedDirectional(
                  top: 22,
                  start: direita ? null : 22,
                  end: direita ? 22 : null,
                  child: ExcludeSemantics(
                    child: Opacity(
                      opacity: quanto,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: direita ? t.acento : t.trilho,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Letra(
                          direita ? 'Confirmar' : 'Pular',
                          forte: true,
                          cor: direita ? t.sobreAcento : t.texto,
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
    return Stack(alignment: Alignment.center, children: [
      if (_gravando)
        // Só aparece se demorar: gravação comum nem chega a mostrar.
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 400),
          curve: const Interval(0.6, 1),
          builder: (context, v, filho) => Opacity(opacity: v, child: filho),
          child: const Letra('Gravando…', tamanho: 16, fraca: true),
        ),
      carta,
    ]);
  }
}
