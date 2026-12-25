/// O gasto acumulado do período contra uma guia: o ritmo do orçamento ou o
/// período anterior. Arrastar o dedo escolhe um dia.
library;

import 'dart:math';

import 'package:budget/banco/painel/pele.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class Curva extends StatefulWidget {
  const Curva({
    super.key,
    required this.valores,
    required this.total,
    required this.guia,
    required this.cor,
    required this.aoTocar,
    this.altura = 190,
  });

  /// Acumulado por dia, só até hoje.
  final List<double> valores;

  /// Dias do período inteiro.
  final int total;
  final List<double> guia;
  final Color cor;

  /// Dia sob o dedo; nulo ao soltar.
  final ValueChanged<int?> aoTocar;
  final double altura;

  @override
  State<Curva> createState() => _CurvaState();
}

class _CurvaState extends State<Curva> {
  int? _tocado;

  void _tocar(double x, double largura) {
    final dia = (x / largura * (widget.total - 1))
        .round()
        .clamp(0, widget.valores.length - 1)
        .toInt();
    if (dia == _tocado) return;
    HapticFeedback.selectionClick();
    setState(() => _tocado = dia);
    widget.aoTocar(dia);
  }

  void _soltar() {
    setState(() => _tocado = null);
    widget.aoTocar(null);
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, limites) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) =>
                _tocar(d.localPosition.dx, limites.maxWidth),
            onHorizontalDragUpdate: (d) =>
                _tocar(d.localPosition.dx, limites.maxWidth),
            onHorizontalDragEnd: (_) => _soltar(),
            onHorizontalDragCancel: _soltar,
            child: RepaintBoundary(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: tempo(context, 300),
                curve: Curves.easeOutCubic,
                builder: (context, v, _) => CustomPaint(
                  size: Size(limites.maxWidth, widget.altura),
                  painter: _Traco(
                    valores: widget.valores,
                    guia: widget.guia,
                    total: widget.total,
                    tocado: _tocado,
                    visivel: v,
                    cor: widget.cor,
                    fraca: Tons.of(context).fraco,
                    fundo: Tons.of(context).fundo,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class _Traco extends CustomPainter {
  const _Traco({
    required this.valores,
    required this.guia,
    required this.total,
    required this.tocado,
    required this.visivel,
    required this.cor,
    required this.fraca,
    required this.fundo,
  });

  final List<double> valores, guia;
  final int total;
  final int? tocado;
  final double visivel;
  final Color cor, fraca, fundo;

  @override
  void paint(Canvas canvas, Size size) {
    if (valores.isEmpty) return;
    final maior = [1.0, ...valores, ...guia].reduce(max);
    // Folga para o traço e a bolinha não cortarem na borda.
    const folga = 8.0;
    Offset ponto(int dia, double valor) => Offset(
          folga + (size.width - 2 * folga) * dia / max(1, total - 1),
          size.height - folga - (size.height - 2 * folga) * valor / maior,
        );
    Path caminho(List<double> lista) => Path()
      ..addPolygon(
          [for (final (i, v) in lista.take(total).indexed) ponto(i, v)], false);

    if (guia.length > 1) {
      final pontinhos = Paint()..color = fraca.withOpacity(0.65);
      for (final m in caminho(guia).computeMetrics()) {
        for (var d = 0.0; d <= m.length; d += 6) {
          canvas.drawCircle(m.getTangentForOffset(d)!.position, 0.8, pontinhos);
        }
      }
    }

    final aqui = tocado ?? valores.length - 1;
    final fim = ponto(valores.length - 1, valores.last);
    canvas.save();
    canvas
        .clipRect(Rect.fromLTRB(0, 0, (fim.dx + folga) * visivel, size.height));
    canvas.drawPath(
        caminho(valores),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 2.5
          ..color = cor);
    canvas.restore();
    if (visivel < 1) return;

    final p = ponto(aqui, valores[aqui]);
    if (guia.isNotEmpty) {
      // A distância até a guia é o que o texto de cima diz.
      final g = ponto(aqui, guia[min(aqui, guia.length - 1)]);
      canvas.drawLine(
          p,
          g,
          Paint()
            ..strokeWidth = 1
            ..color = cor.withOpacity(0.5));
    }
    canvas.drawCircle(p, 6, Paint()..color = cor);
    canvas.drawCircle(p, 3.5, Paint()..color = fundo);
  }

  @override
  bool shouldRepaint(_Traco a) =>
      a.visivel != visivel ||
      a.tocado != tocado ||
      a.valores != valores ||
      a.guia != guia ||
      a.total != total ||
      a.cor != cor ||
      a.fraca != fraca ||
      a.fundo != fundo;
}

/// Acumulado em miniatura, para a linha de uma categoria.
class Fagulha extends StatelessWidget {
  const Fagulha(this.valores, this.cor, {super.key});

  final List<double> valores;
  final Color cor;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size(56, 26), painter: _Fagulha(valores, cor));
}

class _Fagulha extends CustomPainter {
  const _Fagulha(this.valores, this.cor);

  final List<double> valores;
  final Color cor;

  @override
  void paint(Canvas canvas, Size size) {
    if (valores.length < 2) return;
    final maior = max(valores.last, 1);
    canvas.drawPath(
      Path()
        ..addPolygon([
          for (final (i, v) in valores.indexed)
            Offset(size.width * i / (valores.length - 1),
                1 + (size.height - 2) * (1 - v / maior)),
        ], false),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 1.75
        ..color = cor,
    );
  }

  @override
  bool shouldRepaint(_Fagulha a) => a.valores != valores || a.cor != cor;
}
