/// A luz do Painel: um brilho no topo da tela que segue o mês. O vidro dos
/// blocos deixa a cor passar.
library;

import 'dart:math';

import 'package:budget/banco/painel/pele.dart';
import 'package:budget/widgets/navigationSidebar.dart' show enableDoubleColumn;
import 'package:flutter/material.dart';

/// Como vai o mês. O nome aparece na tela: a cor nunca fala sozinha.
enum Luz {
  neutra('', Color(0xFF2F7DF6), Color(0xFF1F63D0)),
  sobrando('No ritmo', Color(0xFF12C481), Color(0xFF0B7F52)),
  apertado('Apertado', Color(0xFFFF8A1F), Color(0xFFB65800)),
  estourado('Estourou', Color(0xFFFF3D57), Color(0xFFC41F38));

  const Luz(this.nome, this.noEscuro, this.noClaro);

  final String nome;
  final Color noEscuro, noClaro;

  Color cor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? noEscuro : noClaro;
}

/// Vale para todas as abas; quem calcula é o Início.
final luzDoMes = ValueNotifier<Luz>(Luz.neutra);

/// Depois do quadro: pode ser chamada de dentro de um build.
void acender(Luz luz) {
  if (luzDoMes.value == luz) return;
  WidgetsBinding.instance.addPostFrameCallback((_) => luzDoMes.value = luz);
}

/// Aperta quando o que resta por dia fica abaixo de 60% da média do orçamento:
/// um aluguel no dia 1 não acende o laranja.
Luz luzDoOrcamento({
  required double gasto,
  required double limite,
  required int diasRestantes,
  required int diasTotais,
}) {
  if (gasto > limite) return Luz.estourado;
  if (diasRestantes <= 0 || diasTotais <= 0) return Luz.sobrando;
  final porDia = (limite - gasto) / diasRestantes;
  return porDia < 0.6 * limite / diasTotais ? Luz.apertado : Luz.sobrando;
}

/// Sem orçamento, compara o que entrou com o que saiu.
Luz luzDoSaldo(double entrou, double saiu) => entrou == 0
    ? Luz.neutra
    : saiu > entrou
        ? Luz.estourado
        : Luz.sobrando;

/// Fundo da tela com a luz no topo. Tela larga segue com o fundo do Cashew.
class ComLuz extends StatelessWidget {
  const ComLuz({super.key, required this.child, this.cor});

  final Widget child;

  /// Cor própria da tela (a categoria, em Validar e editar); nula, a do mês.
  final Color? cor;

  /// A cor da categoria é suave, para ícone; como luz, precisa de mais força.
  static Color _viva(BuildContext context, Color cor) {
    final tom = HSLColor.fromColor(cor);
    final escuro = Theme.of(context).brightness == Brightness.dark;
    return tom
        .withSaturation(tom.saturation < 0.12 ? tom.saturation : 0.58)
        .withLightness(escuro ? 0.46 : 0.36)
        .toColor();
  }

  @override
  Widget build(BuildContext context) {
    if (enableDoubleColumn(context)) return child;
    return Stack(children: [
      Positioned.fill(
        child: RepaintBoundary(
          child: ValueListenableBuilder<Luz>(
            valueListenable: luzDoMes,
            builder: (context, luz, _) => TweenAnimationBuilder<Color?>(
              tween: ColorTween(
                  end: cor == null ? luz.cor(context) : _viva(context, cor!)),
              duration: tempo(context, 300),
              curve: Curves.easeOutCubic,
              builder: (context, viva, _) => CustomPaint(
                painter: _Brilho(
                  viva!,
                  Theme.of(context).colorScheme.background,
                  Theme.of(context).brightness == Brightness.dark ? 0.8 : 0.4,
                ),
              ),
            ),
          ),
        ),
      ),
      child,
    ]);
  }
}

class _Brilho extends CustomPainter {
  const _Brilho(this.cor, this.fundo, this.forca);

  final Color cor, fundo;
  final double forca;

  @override
  void paint(Canvas canvas, Size size) {
    final tela = Offset.zero & size;
    canvas.drawRect(tela, Paint()..color = fundo);
    void foco(Color cor, Offset centro, double raio, double forca) {
      canvas.drawRect(
        tela,
        Paint()
          ..shader = RadialGradient(colors: [
            cor.withOpacity(forca),
            cor.withOpacity(forca * 0.42),
            cor.withOpacity(forca * 0.1),
            cor.withOpacity(0),
          ], stops: const [
            0,
            0.38,
            0.72,
            1
          ]).createShader(Rect.fromCircle(center: centro, radius: raio)),
      );
    }

    // Duas matizes vizinhas dão profundidade; uma só parece mancha.
    final tom = HSLColor.fromColor(cor);
    final vizinha = tom.withHue((tom.hue + 28) % 360).toColor();
    final l = size.width;
    foco(vizinha, Offset(l * 1.02, -l * 0.12), l * 0.95, forca * 0.75);
    foco(cor, Offset(l * 0.22, -l * 0.22), l * 1.12, forca);
  }

  @override
  bool shouldRepaint(_Brilho a) =>
      a.cor != cor || a.fundo != fundo || a.forca != forca;
}

/// Vidro: véu claro com o aro mais aceso em cima. Sem desfoque, que custaria
/// caro em lista.
class Vidro extends StatelessWidget {
  const Vidro({
    super.key,
    required this.child,
    this.raio = raioBloco,
    this.cor,
    this.forte = false,
  });

  final Widget child;
  final double raio;
  final Color? cor;

  /// Para o que se toca: véu mais claro que o dos blocos.
  final bool forte;

  static Color veu(BuildContext context, {bool forte = false}) =>
      Theme.of(context).brightness == Brightness.dark
          ? Colors.white.withOpacity(forte ? 0.12 : 0.065)
          : Colors.white.withOpacity(forte ? 0.85 : 0.72);

  @override
  Widget build(BuildContext context) => CustomPaint(
        foregroundPainter:
            _Aro(raio, Theme.of(context).brightness == Brightness.dark),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(raio),
          child: ColoredBox(
              color: cor ?? veu(context, forte: forte), child: child),
        ),
      );
}

class _Aro extends CustomPainter {
  const _Aro(this.raio, this.escuro);

  final double raio;
  final bool escuro;

  @override
  void paint(Canvas canvas, Size size) {
    final area = (Offset.zero & size).deflate(0.5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(area, Radius.circular(raio)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: escuro
              ? const [Color(0x3DFFFFFF), Color(0x0FFFFFFF), Color(0x1AFFFFFF)]
              : const [Color(0x12000000), Color(0x12000000), Color(0x12000000)],
        ).createShader(area),
    );
  }

  @override
  bool shouldRepaint(_Aro a) => a.raio != raio || a.escuro != escuro;
}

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

/// Entra subindo, um pouco depois do anterior. Só na primeira vez.
class Entra extends StatelessWidget {
  const Entra(this.ordem, {super.key, required this.child});

  final int ordem;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final espera = ordem * 45;
    final total = espera + 260;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: tempo(context, total),
      curve: Interval(espera / total, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, v, filho) => v == 1
          ? filho!
          : Opacity(
              opacity: v,
              child: Transform.translate(
                  offset: Offset(0, 16 * (1 - v)), child: filho),
            ),
    );
  }
}

/// Número de destaque: cada algarismo rola até o novo valor e os centavos ficam
/// menores.
class NumeroRolante extends StatelessWidget {
  const NumeroRolante(this.texto, {super.key, this.tamanho = 60, this.cor});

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
      tamanho: centavo ? tamanho * 0.52 : tamanho,
      forte: true,
      cor: centavo ? (cor ?? Tons.of(context).texto).withOpacity(0.72) : cor);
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

/// Botão redondo de vidro com o nome embaixo, para as ações do topo.
class AcaoRedonda extends StatelessWidget {
  const AcaoRedonda(this.nome, this.desenho,
      {super.key, required this.aoTocar, this.quantas = 0});

  final String nome;
  final IconData desenho;
  final VoidCallback aoTocar;

  /// Acima de zero, o botão acende e mostra o número.
  final int quantas;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    final aceso = quantas > 0;
    return Semantics(
      button: true,
      label: aceso ? '$nome, $quantas' : nome,
      excludeSemantics: true,
      onTap: aoTocar,
      child: Toque(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: aoTocar,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox.square(
              dimension: 58,
              child: Vidro(
                raio: 29,
                forte: true,
                cor: aceso ? Tons.alerta : null,
                child: Center(
                  child: aceso
                      ? MediaQuery.withNoTextScaling(
                          child: Text('$quantas',
                              style: letra(context,
                                  tamanho: 21,
                                  forte: true,
                                  cor: Tons.sobreAlerta)))
                      : Icon(desenho, size: 24, color: t.texto),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(nome,
                    style: letra(context,
                        tamanho: 13, cor: aceso ? t.texto : t.sobreLuz)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class LinhaDeAcoes extends StatelessWidget {
  const LinhaDeAcoes(this.acoes, {super.key});

  final List<Widget> acoes;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final a in acoes) Expanded(child: a)],
      );
}

/// Esfera luminosa: o prêmio de deixar a fila vazia.
class Esfera extends StatelessWidget {
  const Esfera({super.key, this.tamanho = 176});

  final double tamanho;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: ValueListenableBuilder<Luz>(
          valueListenable: luzDoMes,
          builder: (context, luz, _) => TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: tempo(context, 300),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => Opacity(
              opacity: v,
              child: Transform.scale(
                scale: 0.88 + 0.12 * v,
                child: CustomPaint(
                    size: Size.square(tamanho),
                    painter: _Esfera(luz.cor(context))),
              ),
            ),
          ),
        ),
      );
}

class _Esfera extends CustomPainter {
  const _Esfera(this.cor);

  final Color cor;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width * 0.36;
    final tom = HSLColor.fromColor(cor);
    final vizinha = tom.withHue((tom.hue + 45) % 360).toColor();
    final bola = Rect.fromCircle(center: c, radius: r);
    // Halo.
    canvas.drawCircle(
        c,
        size.width / 2,
        Paint()
          ..shader = RadialGradient(colors: [
            cor.withOpacity(0.5),
            cor.withOpacity(0)
          ], stops: const [
            0.45,
            1
          ]).createShader(Rect.fromCircle(center: c, radius: size.width / 2)));
    // Corpo escuro com a luz entrando por baixo.
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(0.1, 0.75),
            radius: 1.25,
            colors: [
              Color.lerp(vizinha, Colors.white, 0.35)!,
              cor,
              Color.lerp(cor, Colors.black, 0.72)!,
              const Color(0xFF0A0A0C),
            ],
            stops: const [0, 0.3, 0.68, 1],
          ).createShader(bola));
    // Aro e reflexo.
    canvas.drawCircle(
        c,
        r - 0.75,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withOpacity(0.75),
              Colors.white.withOpacity(0.05),
              vizinha.withOpacity(0.8),
            ],
          ).createShader(bola));
    final brilho = Rect.fromCenter(
        center: c + Offset(-r * 0.3, -r * 0.52),
        width: r * 0.9,
        height: r * 0.5);
    canvas.drawOval(
        brilho,
        Paint()
          ..shader = RadialGradient(colors: [
            Colors.white.withOpacity(0.55),
            Colors.white.withOpacity(0)
          ]).createShader(brilho));
  }

  @override
  bool shouldRepaint(_Esfera a) => a.cor != cor;
}
