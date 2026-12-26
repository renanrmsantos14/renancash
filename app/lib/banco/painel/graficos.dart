/// Os gráficos do Início: a rosca, o caminho do dinheiro e o que saiu do
/// normal. Os três mostram as mesmas fatias, nas mesmas cores.
library;

import 'dart:math';

import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/movimento.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:flutter/material.dart';

/// Uma categoria no gráfico; sem categoria, a soma das menores.
class Fatia {
  const Fatia(this.categoria, this.valor, [this._matiz]);

  final TransactionCategory? categoria;
  final double valor;

  /// A cor da categoria, já separada das vizinhas; nula fica cinza.
  final HSLColor? _matiz;

  static const outros = 'outros';

  String get chave => categoria?.categoryPk ?? outros;
  String get nome => categoria?.name ?? 'Outros';

  Color cor(BuildContext context) =>
      _matiz
          ?.withLightness(
              Theme.of(context).brightness == Brightness.dark ? 0.62 : 0.45)
          .toColor() ??
      Tons.of(context).fraco;

  Widget icone(double tamanho) => categoria == null
      ? Icon(Icons.more_horiz_rounded, size: tamanho)
      : IconeCategoria(categoria, tamanho: tamanho);
}

/// As maiores separadas e o resto junto: fatia fina demais não se lê.
List<Fatia> fatiar(List<(TransactionCategory, double)> ondeFoi) {
  const separadas = 5;
  // Uma categoria só não vira "Outros".
  final n = ondeFoi.length <= separadas + 1 ? ondeFoi.length : separadas;
  final maiores = ondeFoi.take(n).toList();
  final matizes = _separarMatizes([for (final (c, _) in maiores) c]);
  return [
    for (final (c, valor) in maiores) Fatia(c, valor, matizes[c.categoryPk]),
    if (ondeFoi.length > n)
      Fatia(null, ondeFoi.skip(n).fold(0, (soma, c) => soma + c.$2)),
  ];
}

/// Duas categorias da mesma cor não se distinguem no gráfico: a segunda anda no
/// círculo de cores. A ordem é a do cadastro, não a do gasto, para a cor de cada
/// uma mudar o mínimo de um mês para o outro.
Map<String, HSLColor> _separarMatizes(List<TransactionCategory> categorias) {
  final usados = <double>[];
  final matizes = <String, HSLColor>{};
  for (final c in [...categorias]..sort((a, b) => a.order.compareTo(b.order))) {
    final cor = c.colour;
    if (cor == null) continue;
    final base = HSLColor.fromColor(HexColor(cor));
    // Cinza escolhido de propósito fica cinza.
    if (base.saturation < 0.05) continue;
    bool perto(double h) => usados.any((u) {
          final d = (u - h).abs();
          return min(d, 360 - d) < 28;
        });
    var hue = base.hue;
    for (var i = 0; i < 12 && perto(hue); i++) {
      hue = (hue + 30) % 360;
    }
    usados.add(hue);
    matizes[c.categoryPk] = base
        .withHue(hue)
        .withSaturation(base.saturation.clamp(0.55, 0.78).toDouble());
  }
  return matizes;
}

double _soma(List<Fatia> fatias) => fatias.fold(0, (s, f) => s + f.valor);

class Rosca extends StatelessWidget {
  const Rosca({
    super.key,
    required this.fatias,
    required this.total,
    required this.marcada,
    required this.aoTocar,
  });

  final List<Fatia> fatias;
  final double total;
  final String? marcada;
  final ValueChanged<String> aoTocar;

  static const _grossura = 46.0;
  static const _vao = 0.035;

  /// Começo e tamanho de cada fatia, em radianos, a partir do topo. As fatias podem somar mais que o total: o que
  /// voltou de um gasto de outro mês desconta do total, e a categoria dele não tem fatia.
  List<(double, double)> get _arcos {
    final soma = _soma(fatias);
    var inicio = 0.0;
    final arcos = <(double, double)>[];
    for (final f in fatias) {
      final tamanho = 2 * pi * f.valor / soma;
      arcos.add((inicio, tamanho));
      inicio += tamanho;
    }
    return arcos;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final lado = min(c.maxWidth, c.maxHeight);
        final raio = lado / 2 - _grossura / 2 - 6;
        final arcos = _arcos;
        final aberta = fatias.where((f) => f.chave == marcada).firstOrNull;
        return Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (toque) {
              final d = toque.localPosition - Offset(lado / 2, lado / 2);
              if ((d.distance - raio).abs() > _grossura / 2 + 8) return;
              final angulo = (d.direction + pi / 2) % (2 * pi);
              for (final (i, (inicio, tamanho)) in arcos.indexed) {
                if (angulo < inicio + tamanho) return aoTocar(fatias[i].chave);
              }
            },
            child: SizedBox.square(
              dimension: lado,
              child: Stack(children: [
                Positioned.fill(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(total),
                    tween: Tween(begin: 0, end: 1),
                    duration: tempo(context, 300),
                    curve: Curves.easeOutCubic,
                    builder: (context, parte, _) => CustomPaint(
                      painter: _PintaRosca(
                        arcos: arcos,
                        cores: [for (final f in fatias) f.cor(context)],
                        marcada: fatias.indexWhere((f) => f.chave == marcada),
                        raio: raio,
                        parte: parte,
                      ),
                    ),
                  ),
                ),
                for (final (i, (inicio, tamanho)) in arcos.indexed)
                  if (tamanho * raio > 42)
                    Positioned(
                      left: lado / 2 + raio * sin(inicio + tamanho / 2) - 15,
                      top: lado / 2 - raio * cos(inicio + tamanho / 2) - 15,
                      width: 30,
                      height: 30,
                      child: Center(child: fatias[i].icone(30)),
                    ),
                Center(
                  child: SizedBox(
                    width: (raio - _grossura / 2) * 1.6,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      NumeroRolante(
                          semCentavos(context, aberta?.valor ?? total),
                          tamanho: 52),
                      Letra(aberta?.nome ?? 'saiu', fraca: true),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        );
      });
}

class _PintaRosca extends CustomPainter {
  const _PintaRosca({
    required this.arcos,
    required this.cores,
    required this.marcada,
    required this.raio,
    required this.parte,
  });

  final List<(double, double)> arcos;
  final List<Color> cores;
  final int marcada;
  final double raio, parte;

  @override
  void paint(Canvas canvas, Size size) {
    final area =
        Rect.fromCircle(center: size.center(Offset.zero), radius: raio);
    final vao = arcos.length > 1 ? Rosca._vao : 0.0;
    for (final (i, (inicio, tamanho)) in arcos.indexed) {
      canvas.drawArc(
        area,
        (inicio + vao) * parte - pi / 2,
        max(0.02, tamanho - 2 * vao) * parte,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = Rosca._grossura + (i == marcada ? 10 : 0)
          ..color =
              cores[i].withOpacity(marcada < 0 || i == marcada ? 1 : 0.28),
      );
    }
  }

  @override
  bool shouldRepaint(_PintaRosca antes) => true;
}

/// Do que entrou até cada categoria, com o que sobrou no fim.
class Caminho extends StatelessWidget {
  const Caminho({
    super.key,
    required this.fatias,
    required this.entrou,
    required this.saiu,
    required this.marcada,
    required this.aoTocar,
  });

  final List<Fatia> fatias;
  final double entrou, saiu;
  final String? marcada;
  final ValueChanged<String> aoTocar;

  static const _vao = 6.0, _minimo = 28.0, _tronco = 28.0;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    final sobrou = entrou - saiu;
    return Column(children: [
      Row(children: [
        Expanded(child: _total(context, entrou, 'entrou')),
        if (sobrou < 0) ...[
          const SizedBox(width: 12),
          Flexible(
              child: _total(context, -sobrou, 'faltou',
                  cor: Tons.of(context).estouro)),
        ],
      ]),
      const SizedBox(height: 10),
      Expanded(
        child: LayoutBuilder(builder: (context, c) {
          // O que voltou de um gasto de outro mês também cobre as fatias.
          final soma = _soma(fatias);
          final coberto = entrou + max(0.0, soma - saiu);
          final base = max(coberto, soma);
          final valores = [
            for (final f in fatias) f.valor,
            if (sobrou > 0) sobrou,
          ];
          final cores = [
            for (final f in fatias) f.cor(context),
            if (sobrou > 0) t.receita,
          ];
          // Todo destino tem altura para se ler; o que resta segue o valor.
          final livre = max(
              0.0,
              c.maxHeight -
                  _vao * (valores.length - 1) -
                  _minimo * valores.length);
          final alturas = [
            for (final v in valores) _minimo + livre * v / base,
          ];
          final fim = c.maxWidth * 0.64;
          final topos = <double>[];
          var y = 0.0;
          for (final h in alturas) {
            topos.add(y);
            y += h + _vao;
          }
          return Stack(children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _PintaCaminho(
                  partes: [for (final v in valores) v / base],
                  alturas: alturas,
                  cores: cores,
                  marcada: fatias.indexWhere((f) => f.chave == marcada),
                  entrou: coberto / base,
                  fim: fim,
                  tronco: t.acento,
                  falta: t.estouro,
                ),
              ),
            ),
            for (final (i, h) in alturas.indexed)
              Positioned(
                left: 0,
                right: 0,
                top: topos[i],
                height: h,
                child: _destino(context, i < fatias.length ? fatias[i] : null,
                    valores[i], fim + 12),
              ),
          ]);
        }),
      ),
    ]);
  }

  /// Ícone e valor na ponta do fio; sem fatia, é o que sobrou.
  Widget _destino(BuildContext context, Fatia? f, double valor, double recuo) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: f == null ? null : () => aoTocar(f.chave),
        child: Padding(
          padding: EdgeInsets.only(left: recuo),
          child: Opacity(
            opacity: marcada == null || f?.chave == marcada ? 1 : 0.35,
            child: Row(children: [
              if (f != null)
                f.icone(26)
              else
                Letra('sobrou',
                    tamanho: 14, forte: true, cor: Tons.of(context).receita),
              const SizedBox(width: 6),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Numero(semCentavos(context, valor), tamanho: 17),
                ),
              ),
            ]),
          ),
        ),
      );

  Widget _total(BuildContext context, double valor, String palavra,
          {Color? cor}) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(
            child: Letra(semCentavos(context, valor),
                tamanho: 20, forte: true, cor: cor)),
        const SizedBox(width: 6),
        Letra(palavra, fraca: true),
      ]);
}

class _PintaCaminho extends CustomPainter {
  const _PintaCaminho({
    required this.partes,
    required this.alturas,
    required this.cores,
    required this.marcada,
    required this.entrou,
    required this.fim,
    required this.tronco,
    required this.falta,
  });

  final List<double> partes, alturas;
  final List<Color> cores;
  final int marcada;

  /// Quanto do tronco foi coberto pelo que entrou.
  final double entrou, fim;
  final Color tronco, falta;

  @override
  void paint(Canvas canvas, Size size) {
    const x = Caminho._tronco;
    final meio = (x + fim) / 2;
    var de = 0.0, para = 0.0;
    for (final (i, h) in alturas.indexed) {
      final saida = partes[i] * size.height;
      final forte = marcada < 0 || i == marcada;
      canvas.drawPath(
        Path()
          ..moveTo(x, de)
          ..cubicTo(meio, de, meio, para, fim - 8, para)
          ..lineTo(fim - 8, para + h)
          ..cubicTo(meio, para + h, meio, de + saida, x, de + saida)
          ..close(),
        Paint()..color = cores[i].withOpacity(forte ? 0.45 : 0.1),
      );
      canvas.drawRRect(
        RRect.fromLTRBR(fim - 8, para, fim, para + h, const Radius.circular(4)),
        Paint()..color = cores[i].withOpacity(forte ? 1 : 0.28),
      );
      de += saida;
      para += h + Caminho._vao;
    }
    canvas.clipRRect(
        RRect.fromLTRBR(0, 0, x, size.height, const Radius.circular(9)));
    canvas.drawRect(
        Rect.fromLTWH(0, 0, x, size.height), Paint()..color = falta);
    canvas.drawRect(
        Rect.fromLTWH(0, 0, x, size.height * entrou), Paint()..color = tronco);
  }

  @override
  bool shouldRepaint(_PintaCaminho antes) => true;
}

/// A categoria que mais passou da média dela.
class ForaDoNormal extends StatelessWidget {
  const ForaDoNormal(this.maior, {super.key});

  /// Nula quando nenhuma passou.
  final (TransactionCategory, double)? maior;

  @override
  Widget build(BuildContext context) => switch (maior) {
        null => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.check_circle_rounded,
                size: 88, color: Tons.of(context).receita),
            const SizedBox(height: 18),
            const Letra('Tudo no seu normal', tamanho: 20, forte: true),
          ]),
        (final categoria, final aMais) =>
          Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconeCategoria(categoria, tamanho: 112),
            const SizedBox(height: 10),
            NumeroRolante('+${semCentavos(context, aMais)}', tamanho: 80),
            Letra('${categoria.name}, acima do seu normal', fraca: true),
          ]),
      };
}
