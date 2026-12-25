/// A curva do mês: quanto já saiu, dia a dia, contra o mês anterior. Arrastar o
/// dedo mostra o valor de um dia.
library;

import 'dart:math';

import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class CurvaMes extends StatefulWidget {
  const CurvaMes({
    super.key,
    required this.mes,
    required this.dias,
    required this.anterior,
  });

  final DateTime mes;

  /// Acumulado por dia. No mês atual, só o que vai até hoje é desenhado.
  final List<double> dias;
  final List<double> anterior;

  @override
  State<CurvaMes> createState() => _CurvaMesState();
}

class _CurvaMesState extends State<CurvaMes> {
  int? _tocado;

  int get _ultimo {
    final hoje = DateTime.now();
    if (ehMesAtual(widget.mes)) return hoje.day - 1;
    return widget.mes.isAfter(hoje) ? 0 : widget.dias.length - 1;
  }

  void _tocar(double x, double largura) {
    final dia = (x / largura * (widget.dias.length - 1))
        .round()
        .clamp(0, _ultimo)
        .toInt();
    if (dia == _tocado) return;
    HapticFeedback.selectionClick();
    setState(() => _tocado = dia);
  }

  void _soltar() => setState(() => _tocado = null);

  /// O dia marcado, ou o mês até agora.
  String _legenda(BuildContext context, int dia) {
    final valor = dinheiro(context, widget.dias[dia], simbolo: true);
    return _tocado == null ? 'Saiu $valor' : 'Até dia ${dia + 1} saiu $valor';
  }

  String? _comparacao(BuildContext context, int dia) {
    if (widget.anterior.isEmpty || widget.anterior.last <= 0) return null;
    final antes = widget.anterior[min(dia, widget.anterior.length - 1)];
    final diferenca = widget.dias[dia] - antes;
    final nome = nomeDoMes(DateTime(widget.mes.year, widget.mes.month - 1))
        .toLowerCase();
    if (diferenca.abs() < 1) return 'igual a $nome';
    return '${dinheiro(context, diferenca.abs())} '
        '${diferenca > 0 ? 'a mais' : 'a menos'} que $nome';
  }

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    final dia = min(_tocado ?? _ultimo, widget.dias.length - 1);
    final legenda = _legenda(context, dia);
    final comparacao = _comparacao(context, dia);
    return Semantics(
      label: [legenda, if (comparacao != null) comparacao].join(', '),
      excludeSemantics: true,
      child: Column(children: [
        LayoutBuilder(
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
                key: ValueKey(widget.mes),
                tween: Tween(begin: 0, end: 1),
                duration: tempo(context, 300),
                curve: Curves.easeOutCubic,
                builder: (context, v, _) => CustomPaint(
                  size: Size(limites.maxWidth, 132),
                  painter: _Curva(
                    dias: widget.dias.sublist(0, _ultimo + 1),
                    anterior: widget.anterior,
                    total: widget.dias.length,
                    marcado: dia,
                    tocando: _tocado != null,
                    visivel: v,
                    linha: t.acento,
                    fraca: t.trilho,
                    fundo: t.fundo,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Pontas(legenda, comparacao),
      ]),
    );
  }
}

class _Curva extends CustomPainter {
  const _Curva({
    required this.dias,
    required this.anterior,
    required this.total,
    required this.marcado,
    required this.tocando,
    required this.visivel,
    required this.linha,
    required this.fraca,
    required this.fundo,
  });

  final List<double> dias, anterior;
  final int total, marcado;
  final bool tocando;
  final double visivel;
  final Color linha, fraca, fundo;

  @override
  void paint(Canvas canvas, Size size) {
    final maior = [1.0, ...dias, ...anterior].reduce(max);
    // Folga para o traço e a bolinha não cortarem na borda.
    const folga = 7.0;
    Offset ponto(int dia, double valor) => Offset(
          folga + (size.width - 2 * folga) * dia / max(1, total - 1),
          size.height - folga - (size.height - 2 * folga) * valor / maior,
        );
    // Suave e sempre subindo: a inclinação em cada dia é a média harmônica das
    // vizinhas (Fritsch-Carlson), então a curva nunca passa do valor real.
    Path caminho(List<double> valores) {
      final p = [for (final (i, v) in valores.take(total).indexed) ponto(i, v)];
      final linha = Path()..moveTo(p.first.dx, p.first.dy);
      if (p.length < 2) return linha;
      final passo = p[1].dx - p[0].dx;
      final sobe = [
        for (var i = 1; i < p.length; i++) (p[i].dy - p[i - 1].dy) / passo
      ];
      double inclina(int i) {
        if (i == 0) return sobe.first;
        if (i == p.length - 1) return sobe.last;
        final (a, b) = (sobe[i - 1], sobe[i]);
        return a * b <= 0 ? 0 : 2 * a * b / (a + b);
      }

      for (var i = 1; i < p.length; i++) {
        final (a, b) = (p[i - 1], p[i]);
        linha.cubicTo(a.dx + passo / 3, a.dy + inclina(i - 1) * passo / 3,
            b.dx - passo / 3, b.dy - inclina(i) * passo / 3, b.dx, b.dy);
      }
      return linha;
    }

    final traco = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (anterior.isNotEmpty && anterior.last > 0) {
      canvas.drawPath(
          caminho(anterior),
          traco
            ..color = fraca
            ..strokeWidth = 2);
    }
    if (dias.isEmpty) return;

    final fim = ponto(dias.length - 1, dias.last);
    canvas.save();
    canvas
        .clipRect(Rect.fromLTRB(0, 0, (fim.dx + folga) * visivel, size.height));
    final curva = caminho(dias);
    final area = Path.from(curva)
      ..lineTo(fim.dx, size.height)
      ..lineTo(folga, size.height)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [linha.withOpacity(0.18), linha.withOpacity(0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
        curva,
        traco
          ..color = linha
          ..strokeWidth = 2.5);
    canvas.restore();

    if (visivel < 1) return;
    final aqui = ponto(marcado, dias[min(marcado, dias.length - 1)]);
    if (tocando) {
      canvas.drawLine(
          Offset(aqui.dx, 0),
          Offset(aqui.dx, size.height),
          Paint()
            ..color = fraca
            ..strokeWidth = 1);
    }
    canvas.drawCircle(aqui, 6.5, Paint()..color = fundo);
    canvas.drawCircle(aqui, 4.5, Paint()..color = linha);
  }

  @override
  bool shouldRepaint(_Curva a) =>
      a.visivel != visivel ||
      a.marcado != marcado ||
      a.tocando != tocando ||
      a.dias != dias ||
      a.anterior != anterior ||
      a.linha != linha ||
      a.fraca != fraca ||
      a.fundo != fundo;
}
