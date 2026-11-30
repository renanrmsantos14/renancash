// Diagrama de fluxo (Sankey) do Mapa do dinheiro, desenhado num CustomPainter.
//
// Movimento: na primeira vez as faixas se desenham da esquerda para a direita; trocar de mês ou abrir o detalhe
// transforma um layout no outro (mesmo id = o mesmo nó desliza e muda de altura; o resto cresce do zero ou
// encolhe até sumir); tocar num nó ou faixa acende o caminho, com o "rastro" da parte dele que atravessa o mês,
// e um brilho lento corre pelas faixas acesas. Sem animações (Configurações ou sistema), tudo é instantâneo.
import 'dart:math' as math;

import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/editorial.dart';
import 'package:budget/struct/mapaDinheiro.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/editorial/movimento.dart';
import 'package:flutter/material.dart';

/// Cor de um nó no diagrama (e na barrinha do painel da página, para as duas baterem).
Color corDoNoMapa(NoMapa? n, EditorialCores cores, {required bool escuro}) {
  if (n == null) return cores.mu;
  switch (n.tipo) {
    case TipoNoMapa.centro:
      return cores.tx;
    case TipoNoMapa.sobra:
      return cores.acc;
    case TipoNoMapa.falta:
      return cores.warn;
    case TipoNoMapa.entrada:
    case TipoNoMapa.saida:
    case TipoNoMapa.detalhe:
      // "Outras" junta várias categorias: cinza, para não parecer uma delas.
      if (n.agrupado) return cores.mu;
      var base = cores.tReceita;
      if (!n.receita) {
        // Cores das categorias (Cashew) um pouco menos saturadas, para combinar com o resto do app.
        final h = HSLColor.fromColor(n.cor ?? cores.tGasto);
        base = h
            .withSaturation(math.min(h.saturation, .62))
            .withLightness(escuro ? h.lightness.clamp(.55, .72) : h.lightness.clamp(.38, .55))
            .toColor();
      }
      // Tons da mesma cor, do mais forte ao mais claro.
      return Color.lerp(base, escuro ? cores.tx : cores.bg, math.min(.6, n.tom * .14))!;
  }
}

class SankeyMapa extends StatefulWidget {
  const SankeyMapa({
    super.key,
    required this.grafo,
    required this.formatar,
    required this.onToque,
    this.selecionado,
    this.altura = 380,
  });

  final GrafoMapa grafo;
  final String Function(double) formatar;

  /// Id do nó tocado (faixa conta como o nó da ponta que não é o mês); null = toque no vazio.
  final ValueChanged<String?> onToque;
  final String? selecionado;
  final double altura;

  /// Espaço acima das colunas para o rótulo do centro.
  static const topo = 26.0;

  @override
  State<SankeyMapa> createState() => _SankeyMapaState();
}

class _SankeyMapaState extends State<SankeyMapa> with TickerProviderStateMixin {
  late final AnimationController _forma =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  late final AnimationController _acender =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 280));
  late final AnimationController _brilho =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  LayoutMapa _de = LayoutMapa.vazio;
  LayoutMapa _para = LayoutMapa.vazio;
  Size _area = Size.zero;
  bool _primeira = true;
  String? _selAnterior;

  /// Nós do grafo atual e dos que estão saindo (rótulo e cor durante a transição).
  Map<String, NoMapa> _nos = {};
  final _toque = _AlvosToque();

  bool get _animarAgora =>
      appStateSettings["appAnimations"] == AppAnimations.all.index && !semMovimento(context);

  @override
  void initState() {
    super.initState();
    _nos = {for (final n in widget.grafo.nos) n.id: n};
    _selAnterior = widget.selecionado;
    _acender.value = 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Aqui, e não no initState: "reduzir movimento" vem do MediaQuery.
    _ajustarBrilho();
  }

  @override
  void didUpdateWidget(SankeyMapa antigo) {
    super.didUpdateWidget(antigo);
    if (!identical(antigo.grafo, widget.grafo)) {
      // Parte de onde está agora (mesmo no meio de outra transição).
      _de = _atual();
      _para = calcularLayoutMapa(widget.grafo, _area);
      // Fica só o que ainda aparece: o que está saindo e o grafo novo.
      _nos = {
        for (final id in _de.nos.keys)
          if (_nos[id] case final n?) id: n,
        for (final n in widget.grafo.nos) n.id: n,
      };
      _iniciarForma(_primeira && _de.nos.isEmpty ? 1100 : 720);
      if (!widget.grafo.semMovimento) _primeira = false;
    }
    if (antigo.selecionado != widget.selecionado) {
      _selAnterior = antigo.selecionado;
      if (_animarAgora) {
        _acender.forward(from: 0);
      } else {
        _acender.value = 1;
      }
      _ajustarBrilho();
    }
  }

  void _iniciarForma(int ms) {
    if (_animarAgora) {
      _forma.duration = Duration(milliseconds: ms);
      _forma.forward(from: 0);
    } else {
      _forma.value = 1;
    }
  }

  void _ajustarBrilho() {
    if (widget.selecionado != null && _animarAgora) {
      if (!_brilho.isAnimating) _brilho.repeat();
    } else {
      _brilho.stop();
    }
  }

  double get _t => curvaEditorial.transform(_forma.value);
  LayoutMapa _atual() => LayoutMapa.lerp(_de, _para, _t);

  @override
  void dispose() {
    _forma.dispose();
    _acender.dispose();
    _brilho.dispose();
    super.dispose();
  }

  void _tocar(Offset p) {
    widget.onToque(_toque.qual(p - const Offset(0, SankeyMapa.topo)));
  }

  @override
  Widget build(BuildContext context) {
    final e = cores(context);
    return LayoutBuilder(builder: (context, c) {
      final area = Size(c.maxWidth, widget.altura - SankeyMapa.topo - 8);
      if (area != _area) {
        _area = area;
        final novo = calcularLayoutMapa(widget.grafo, area);
        if (_forma.isAnimating) {
          _para = novo;
        } else if (_primeira && !widget.grafo.semMovimento) {
          // Primeira medida: nasce do zero, desenhando da esquerda para a direita.
          _de = LayoutMapa.vazio;
          _para = novo;
          _primeira = false;
          _iniciarForma(1100);
        } else {
          _de = _para = novo;
        }
      }
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => _tocar(d.localPosition),
        child: SizedBox(
          height: widget.altura,
          width: c.maxWidth,
          child: AnimatedBuilder(
            animation: Listenable.merge([_forma, _acender, _brilho]),
            builder: (context, _) => CustomPaint(
              painter: _Pintor(
                layout: _forma.isCompleted ? _para : _atual(),
                revelar: _de.nos.isEmpty ? _t : 1,
                nos: _nos,
                grafo: widget.grafo,
                sel: widget.selecionado,
                selAnterior: _selAnterior,
                acender: curvaEditorial.transform(_acender.value),
                brilho: _brilho.isAnimating ? _brilho.value : null,
                cores: e,
                formatar: widget.formatar,
                escuro: Theme.of(context).brightness == Brightness.dark,
                toque: _toque,
                fonte: DefaultTextStyle.of(context).style.fontFamily,
                fundo: corCartaoBento(context),
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// Áreas de toque montadas a cada pintura (nós e rótulos primeiro, depois as faixas).
class _AlvosToque {
  final List<(Rect, String)> caixas = [];
  final List<(Path, String)> faixas = [];

  String? qual(Offset p) {
    for (final (r, id) in caixas.reversed) {
      if (r.contains(p)) return id;
    }
    for (final (f, id) in faixas.reversed) {
      if (f.contains(p)) return id;
    }
    return null;
  }
}

class _Pintor extends CustomPainter {
  _Pintor({
    required this.layout,
    required this.revelar,
    required this.nos,
    required this.grafo,
    required this.sel,
    required this.selAnterior,
    required this.acender,
    required this.brilho,
    required this.cores,
    required this.formatar,
    required this.escuro,
    required this.toque,
    required this.fonte,
    required this.fundo,
  });

  final LayoutMapa layout;
  final double revelar, acender;
  final double? brilho;
  final Map<String, NoMapa> nos;
  final GrafoMapa grafo;
  final String? sel, selAnterior, fonte;
  final EditorialCores cores;
  final String Function(double) formatar;
  final bool escuro;
  final _AlvosToque toque;
  final Color fundo;

  double get _baseFaixa => escuro ? .30 : .22;

  Color _cor(String id) => corDoNoMapa(nos[id], cores, escuro: escuro);

  // ---- seleção ----
  // A seleção nunca é o eixo (tocar nele desmarca ou volta à visão geral): com [s] selecionado, ficam acesos
  // ele, o eixo e as faixas que têm [s] na ponta.
  bool _noAceso(String id, String? s) => s == null || id == s || id == grafo.eixo;

  /// Valor de [v] entre a seleção anterior e a atual, conforme [acender].
  double _mistura(double Function(String?) v) => v(selAnterior) + (v(sel) - v(selAnterior)) * acender;

  // ---- desenho ----
  Path _caminho(FaixaMapa f) {
    final xm = (f.x0 + f.x1) / 2;
    return Path()
      ..moveTo(f.x0, f.y0a)
      ..cubicTo(xm, f.y0a, xm, f.y1a, f.x1, f.y1a)
      ..lineTo(f.x1, f.y1b)
      ..cubicTo(xm, f.y1b, xm, f.y0b, f.x0, f.y0b)
      ..close();
  }

  Paint _tinta(FaixaMapa f, Color c, double alfa, {bool comBrilho = false}) {
    final p = Paint()..isAntiAlias = true;
    if (comBrilho && brilho != null && f.x1 > f.x0) {
      final b = brilho! * 1.6 - .3;
      final stops = [(b - .18).clamp(0.0, 1.0), b.clamp(0.0, 1.0), (b + .18).clamp(0.0, 1.0)];
      p.shader = LinearGradient(
        colors: [c.withOpacity(alfa), c.withOpacity(math.min(1, alfa + .22)), c.withOpacity(alfa)],
        stops: stops,
      ).createShader(Rect.fromLTRB(f.x0, 0, f.x1, 1));
    } else {
      p.color = c.withOpacity(alfa);
    }
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    toque.caixas.clear();
    toque.faixas.clear();
    canvas.save();
    // Na troca para um layout mais baixo, o "de" ainda é do tamanho antigo: nada sai do cartão.
    canvas.clipRect(Offset.zero & size);
    canvas.translate(0, SankeyMapa.topo);
    final largura = size.width;

    // Faixas (reveladas da esquerda para a direita na primeira vez).
    canvas.save();
    if (revelar < 1) canvas.clipRect(Rect.fromLTRB(-2, -SankeyMapa.topo, largura * revelar + 2, size.height));
    for (final f in layout.faixas.values) {
      if (f.espessura <= .05 && (f.y1b - f.y1a) <= .05) continue;
      final path = _caminho(f);
      final alfa = _mistura((s) => s == null
          ? _baseFaixa
          : f.ponta == s
              ? .55
              : .06);
      canvas.drawPath(path, _tinta(f, _cor(f.ponta), alfa, comBrilho: sel != null && f.ponta == sel));
      toque.faixas.add((path, f.ponta));
    }
    _rastro(canvas);
    canvas.restore();

    // Nós.
    for (final MapEntry(key: id, value: r) in layout.nos.entries) {
      if (r.height <= .05) continue;
      final alfa = _mistura((s) => _noAceso(id, s) ? 1 : .28) * (layout.presenca[id] ?? 1).clamp(0, 1);
      final n = nos[id];
      final cor = _cor(id);
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(3));
      if (n?.tipo == TipoNoMapa.sobra || n?.tipo == TipoNoMapa.falta) {
        // Sobra e falta: barra vazada, para ler como "não é categoria".
        canvas.drawRRect(
            rr.deflate(.6),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2
              ..color = cor.withOpacity(alfa));
        canvas.drawRRect(rr, Paint()..color = cor.withOpacity(alfa * .25));
      } else {
        canvas.drawRRect(rr, Paint()..color = cor.withOpacity(alfa));
      }
      if (id == sel) {
        canvas.drawRRect(
            rr.inflate(3),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..color = cor.withOpacity(.45 * acender));
      }
      toque.caixas
          .add((Rect.fromCenter(center: r.center, width: r.width + 28, height: math.max(r.height, 30)), id));
    }

    _rotulos(canvas, size);
    canvas.restore();
  }

  /// Parte do nó selecionado que atravessa o mês: com uma entrada escolhida, a fatia dela em cada saída
  /// (proporcional); com uma saída, a fatia de cada entrada que foi para ela.
  void _rastro(Canvas canvas) {
    final s = sel;
    final c = layout.nos[idCentro];
    if (s == null || c == null || c.height <= 0 || grafo.foco != null) return;
    final n = grafo.no(s);
    if (n == null) return;
    final vemDaEsquerda = n.coluna == 0;
    final propria = layout.faixas.values.where((f) => f.ponta == s).firstOrNull;
    if (propria == null) return;
    final ys0 = vemDaEsquerda ? propria.y1a : propria.y0a;
    final ys1 = vemDaEsquerda ? propria.y1b : propria.y0b;
    final fracao = ((ys1 - ys0) / c.height).clamp(0.0, 1.0);
    final posicao = ((ys0 - c.top) / c.height).clamp(0.0, 1.0);
    var acumulado = 0.0;
    for (final f in layout.faixas.values) {
      // Só as faixas do outro lado do mês.
      if ((nos[f.ponta]?.coluna ?? n.coluna) == n.coluna) continue;
      final FaixaMapa sub;
      if (vemDaEsquerda) {
        final h = f.espessura * fracao;
        final alvoA = f.y1a + (f.y1b - f.y1a) * posicao;
        sub = FaixaMapa(
            f.x0, ys0 + acumulado, ys0 + acumulado + h, f.x1, alvoA, alvoA + (f.y1b - f.y1a) * fracao,
            ponta: f.ponta);
        acumulado += h;
      } else {
        final h = (f.y1b - f.y1a) * fracao;
        final origemA = f.y0a + f.espessura * posicao;
        sub = FaixaMapa(
            f.x0, origemA, origemA + f.espessura * fracao, f.x1, ys0 + acumulado, ys0 + acumulado + h,
            ponta: f.ponta);
        acumulado += h;
      }
      if (sub.espessura <= .05) continue;
      canvas.drawPath(_caminho(sub), _tinta(sub, _cor(f.ponta), .42 * acender, comBrilho: true));
    }
  }

  void _rotulos(Canvas canvas, Size size) {
    final largura = size.width;
    final alturaUtil = size.height - SankeyMapa.topo - 8;
    // Rótulos dos dois lados param antes do meio, para não se cruzarem na mesma altura.
    final maxTexto = largura / 2 - 22;
    final esquerda = <_Rotulo>[], direita = <_Rotulo>[];
    for (final MapEntry(key: id, value: r) in layout.nos.entries) {
      final n = nos[id];
      final presenca = (layout.presenca[id] ?? 1).clamp(0.0, 1.0);
      if (n == null || presenca < .04) continue;
      final alfa = presenca * _mistura((s) => _noAceso(id, s) ? 1 : .38);
      if (n.tipo == TipoNoMapa.centro) {
        final tp = _texto('${n.rotulo}  ${formatar(n.valor)}', 11, FontWeight.w500,
            cores.mu.withOpacity(alfa), largura * .8,
            mono: false);
        tp.paint(canvas, Offset(r.center.dx - tp.width / 2, r.top - tp.height - 8));
        continue;
      }
      final aEsquerda = r.center.dx < largura / 2;
      final nome = _texto(n.rotulo, 12.5, FontWeight.w500, cores.tx.withOpacity(alfa), maxTexto);
      final valor =
          _texto(formatar(n.valor), 11, FontWeight.w400, cores.mu.withOpacity(alfa), maxTexto, mono: true);
      (aEsquerda ? esquerda : direita).add(_Rotulo(id, r, nome, valor));
    }
    for (final (lista, aEsquerda) in [(esquerda, true), (direita, false)]) {
      _espalhar(lista, alturaUtil);
      for (final l in lista) {
        final x = aEsquerda ? l.no.right + 8 : l.no.left - 8;
        final w = math.max(l.nome.width, l.valor.width);
        final x0 = aEsquerda ? x : x - w;
        final caixa = Rect.fromLTWH(x0 - 3, l.y - 1, w + 6, l.altura + 2);
        _comHalo(canvas, l.nome, Offset(aEsquerda ? x : x - l.nome.width, l.y));
        _comHalo(canvas, l.valor, Offset(aEsquerda ? x : x - l.valor.width, l.y + l.nome.height));
        toque.caixas.add((caixa.inflate(4), l.id));
      }
    }
  }

  /// Texto com contorno da cor do cartão (como nos mapas), para ler bem sobre as faixas sem caixa por trás.
  void _comHalo(Canvas canvas, TextPainter tp, Offset o) {
    final span = tp.text! as TextSpan;
    final estilo = span.style!;
    final halo = TextPainter(
      text: TextSpan(
          text: span.text,
          style: estilo.copyWith(
              color: null,
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2.8
                ..strokeJoin = StrokeJoin.round
                ..color = fundo.withOpacity(.72 * (estilo.color?.opacity ?? 1)))),
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: tp.width + 1);
    halo.paint(canvas, o);
    tp.paint(canvas, o);
  }

  /// Rótulos de um lado sem sobrepor: cada um no centro do seu nó, empurrado para baixo se colidir e,
  /// se passar do fim, de volta para cima.
  void _espalhar(List<_Rotulo> lista, double altura) {
    lista.sort((a, b) => a.no.center.dy.compareTo(b.no.center.dy));
    var fim = -SankeyMapa.topo + 18;
    for (final l in lista) {
      l.y = math.max(l.no.center.dy - l.altura / 2, fim);
      fim = l.y + l.altura + 3;
    }
    var limite = altura + 6;
    for (final l in lista.reversed) {
      if (l.y + l.altura > limite) l.y = limite - l.altura;
      limite = l.y - 3;
    }
  }

  TextPainter _texto(String s, double tamanho, FontWeight peso, Color cor, double max, {bool mono = false}) =>
      TextPainter(
        text: TextSpan(
            text: s,
            style: TextStyle(
              fontFamily: mono ? 'GeistMono' : (fonte ?? 'Geist'),
              fontSize: tamanho,
              fontWeight: peso,
              color: cor,
              height: 1.25,
              fontFeatures: const [FontFeature.tabularFigures()],
            )),
        maxLines: 1,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: math.max(0, max));

  @override
  bool shouldRepaint(_Pintor o) => true;
}

class _Rotulo {
  _Rotulo(this.id, this.no, this.nome, this.valor);
  final String id;
  final Rect no;
  final TextPainter nome, valor;
  double y = 0;
  double get altura => nome.height + valor.height;
}
