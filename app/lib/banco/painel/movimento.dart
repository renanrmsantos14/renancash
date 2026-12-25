/// Movimento curto do Painel: toque que encolhe e número que rola.
library;

import 'dart:math';

import 'package:budget/banco/painel/pele.dart';
import 'package:flutter/material.dart';

/// Encolhe de leve enquanto o dedo está em cima.
class Toque extends StatefulWidget {
  const Toque({super.key, required this.child, this.ativo = true});

  final Widget child;
  final bool ativo;

  @override
  State<Toque> createState() => _ToqueState();
}

class _ToqueState extends State<Toque> {
  bool _apertado = false;

  void _mudar(bool v) {
    if (mounted && _apertado != v) setState(() => _apertado = v);
  }

  @override
  Widget build(BuildContext context) => widget.ativo
      ? Listener(
          onPointerDown: (_) => _mudar(true),
          onPointerUp: (_) => _mudar(false),
          onPointerCancel: (_) => _mudar(false),
          child: AnimatedScale(
            scale: _apertado ? 0.965 : 1,
            duration: tempo(context, _apertado ? 90 : 200),
            curve: Curves.easeOutCubic,
            child: widget.child,
          ),
        )
      : widget.child;
}

/// Número de destaque: cada algarismo rola até o novo valor; os centavos ficam
/// mais fracos.
class NumeroRolante extends StatelessWidget {
  const NumeroRolante(this.texto, {super.key, this.tamanho = 42, this.cor});

  final String texto;
  final double tamanho;
  final Color? cor;

  static final _centavos = RegExp(r'[.,]\d{1,2}$');
  static final _digito = RegExp(r'\d');

  @override
  Widget build(BuildContext context) {
    final corte = _centavos.firstMatch(texto)?.start ?? texto.length;
    final n = texto.length;
    return Semantics(
      label: texto,
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            for (var i = 0; i < n; i++)
              _digito.hasMatch(texto[i])
                  ? _Algarismo(
                      int.parse(texto[i]),
                      // Contado do fim: ganhar uma casa não troca as outras.
                      key: ValueKey('d${n - i}'),
                      estilo: _estilo(context, i >= corte),
                    )
                  : Text(texto[i],
                      key: ValueKey('s${n - i}'),
                      style: _estilo(context, i >= corte)),
          ],
        ),
      ),
    );
  }

  TextStyle _estilo(BuildContext context, bool centavo) => letra(context,
      tamanho: tamanho,
      forte: true,
      cor: centavo ? cor ?? Tons.of(context).fraco : cor);
}

class _Algarismo extends StatelessWidget {
  const _Algarismo(this.valor, {super.key, required this.estilo});

  final int valor;
  final TextStyle estilo;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: valor.toDouble()),
        duration: tempo(context, 300),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) {
          final parado = v == v.roundToDouble();
          if (parado) return Text('${v.round()}', style: estilo);
          final altura = MediaQuery.textScalerOf(context)
              .scale(estilo.fontSize! * (estilo.height ?? 1.2));
          final baixo = v.floor();
          final parte = v - baixo;
          return ClipRect(
            child: Stack(children: [
              Transform.translate(
                offset: Offset(0, -parte * altura),
                child: Text('$baixo', style: estilo),
              ),
              Transform.translate(
                offset: Offset(0, (1 - parte) * altura),
                child: Text('${min(9, baixo + 1)}', style: estilo),
              ),
            ]),
          );
        },
      );
}
