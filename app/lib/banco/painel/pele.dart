/// A cara do Painel: cores, raios e tempos num lugar só.
library;

import 'package:budget/colors.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter/material.dart';

const raioBloco = 24.0;
const raioBotao = 16.0;
const alturaBarra = 60.0;
const folgaBarra = 12.0;

/// Título das telas internas, em tela estreita.
const alturaCabecalho = 104.0;
const _corNeutra = Color(0xFF8A8A8A);

class Tons {
  const Tons({
    required this.fundo,
    required this.sup,
    required this.sup2,
    required this.trilho,
    required this.fio,
    required this.texto,
    required this.fraco,
    required this.acento,
    required this.sobreAcento,
    required this.receita,
    required this.vidro,
    required this.marca,
  });

  final Color fundo, sup, sup2, trilho, fio, texto, fraco;
  final Color acento, sobreAcento, receita, vidro;

  /// Marca de hoje e barra estourada.
  final Color marca;

  /// Texto secundário em cima da luz do topo, onde o cinza some.
  Color get sobreLuz => texto.withOpacity(0.74);
  static const alerta = Color(0xFFFFB35C);
  static const sobreAlerta = Color(0xFF1C1204);

  static const escuro = Tons(
    fundo: Color(0xFF0A0A0C),
    sup: Color(0xFF1A1A1D),
    sup2: Color(0xFF26262A),
    trilho: Color(0x2EFFFFFF),
    fio: Color(0x1AFFFFFF),
    texto: Color(0xFFF4F4F4),
    fraco: Color(0xFFA3A3A3),
    acento: Color(0xFFF4F4F4),
    sobreAcento: Color(0xFF0A0A0C),
    receita: Color(0xFF5FD39A),
    vidro: Color(0x8C2A2A30),
    marca: alerta,
  );
  static const claro = Tons(
    fundo: Color(0xFFF4F4F4),
    sup: Color(0xFFFFFFFF),
    sup2: Color(0xFFEAEAEA),
    trilho: Color(0x1F000000),
    fio: Color(0x1A000000),
    texto: Color(0xFF1A1A1A),
    fraco: Color(0xFF666666),
    acento: Color(0xFF1A1A1A),
    sobreAcento: Color(0xFFFFFFFF),
    receita: Color(0xFF1B7F4B),
    vidro: Color(0xD9FFFFFF),
    marca: Color(0xFFC46A00),
  );

  /// Neutros fixos; a cor escolhida pelo usuário pinta só o destaque e, com
  /// "Material You" ligado, tinge de leve as superfícies.
  factory Tons.para(Brightness brilho, Color cor) {
    final base = brilho == Brightness.dark ? escuro : claro;
    final preto = brilho == Brightness.dark &&
        appStateSettings['forceFullDarkBackground'] == true;
    if (isGrayScale(cor, threshold: 15)) {
      return base._com(fundo: preto ? Colors.black : null);
    }
    final esquema = ColorScheme.fromSeed(seedColor: cor, brightness: brilho);
    final tinge = appStateSettings['materialYou'] == true;
    Color tingida(Color c, double forca) =>
        tinge ? Color.alphaBlend(esquema.primary.withOpacity(forca), c) : c;
    return base._com(
      fundo: preto ? Colors.black : tingida(base.fundo, 0.03),
      sup: tingida(base.sup, 0.06),
      sup2: tingida(base.sup2, 0.12),
      acento: esquema.primary,
      sobreAcento: esquema.onPrimary,
    );
  }

  Tons _com({
    Color? fundo,
    Color? sup,
    Color? sup2,
    Color? acento,
    Color? sobreAcento,
    Color? fraco,
  }) =>
      Tons(
        fundo: fundo ?? this.fundo,
        sup: sup ?? this.sup,
        sup2: sup2 ?? this.sup2,
        trilho: trilho,
        fio: fio,
        texto: texto,
        fraco: fraco ?? this.fraco,
        acento: acento ?? this.acento,
        sobreAcento: sobreAcento ?? this.sobreAcento,
        receita: receita,
        vidro: vidro,
        marca: marca,
      );

  static Tons of(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final base =
        Theme.of(context).brightness == Brightness.dark ? escuro : claro;
    return base._com(
      fundo: esquema.background,
      sup: getColor(context, 'lightDarkAccentHeavyLight'),
      sup2: esquema.secondaryContainer,
      acento: esquema.primary,
      sobreAcento: esquema.onPrimary,
      fraco: getColor(context, 'textLight'),
    );
  }
}

/// Esquema do Cashew com os papéis de cor do Painel.
ColorScheme vestirEsquema(ColorScheme c, Color cor) {
  final t = Tons.para(c.brightness, cor);
  return c.copyWith(
    background: t.fundo,
    onBackground: t.texto,
    surface: t.fundo,
    onSurface: t.texto,
    surfaceVariant: t.sup2,
    onSurfaceVariant: t.fraco,
    surfaceTint: Colors.transparent,
    primary: t.acento,
    onPrimary: t.sobreAcento,
    primaryContainer: t.sup2,
    onPrimaryContainer: t.texto,
    secondary: t.acento,
    onSecondary: t.sobreAcento,
    secondaryContainer: t.sup2,
    onSecondaryContainer: t.texto,
    tertiary: t.acento,
    onTertiary: t.sobreAcento,
    tertiaryContainer: t.sup2,
    onTertiaryContainer: t.texto,
    // Bolinha da chave desligada e contorno dos campos do Material.
    outline: t.fraco,
    outlineVariant: t.fio,
  );
}

/// Cores soltas do Cashew (getColor) trocadas pelas do Painel.
AppColors vestirCores(AppColors cores, Brightness brilho, Color cor) {
  final t = Tons.para(brilho, cor);
  final contraste = appStateSettings['increaseTextContrast'] == true;
  return AppColors(colors: {
    ...cores.colors,
    'black': t.texto,
    'textLight': contraste ? t.texto.withOpacity(0.8) : t.fraco,
    'lightDarkAccent': t.sup,
    'lightDarkAccentHeavyLight': t.sup,
    'canvasContainer': t.sup2,
    'lightDarkAccentHeavy': t.sup2,
    'standardContainerColor': t.sup,
    'incomeAmount': t.receita,
    'expenseAmount': t.texto,
    'dividerColor': t.fio,
  });
}

const _blocosDoCashew = {
  'showWalletSwitcher': true,
  'showWalletList': false,
  'showPinnedBudgets': true,
  'showObjectives': false,
  'showAllSpendingSummary': false,
  'showNetWorth': false,
  'showOverdueUpcoming': false,
  'showObjectiveLoans': false,
  'showCreditDebt': false,
  'showSpendingGraph': true,
  'showPieChart': false,
  'showHeatMap': false,
  'showTransactionsList': true,
  'showUsernameWelcomeBanner': true,
};

/// Uma vez por instalação: quem estava na fonte e na cor de fábrica do Cashew
/// passa para as do Painel. Escolha feita à mão fica, e trocar depois vale.
void vestirPreferencias(Map<String, dynamic> prefs) {
  if (prefs['pelePainel'] == true) return;
  prefs['pelePainel'] = true;
  // Linha de duas alturas: nome e, embaixo, a categoria.
  prefs['nonCompactTransactions'] = true;
  if (prefs['font'] == 'Avenir') prefs['font'] = 'Inter';
  final corDeFabrica = prefs['accentSystemColor'] == true ||
      prefs['accentColor'] == null ||
      HexColor(prefs['accentColor'].toString()).value == 0xFF1B447A;
  if (corDeFabrica) {
    prefs['accentSystemColor'] = false;
    prefs['accentColor'] = toHexString(_corNeutra);
  }
  // O Painel já mostra o que os blocos de fábrica mostravam. Quem mexeu nos
  // blocos do Início fica com os que escolheu, abaixo do Painel.
  if (_blocosDoCashew.entries.every((b) => prefs[b.key] == b.value)) {
    for (final bloco in _blocosDoCashew.keys) {
      prefs[bloco] = false;
    }
  }
}

/// A cor da categoria com luz ajustada ao tema: a mesma no ícone, na barra e no
/// cartão do Validar. Cor sem saturação fica cinza.
Color corDaCategoria(BuildContext context, String? cor, {Brightness? tema}) {
  final brilho = tema ?? Theme.of(context).brightness;
  final base = HSLColor.fromColor(HexColor(cor,
      defaultColor: brilho == Brightness.dark
          ? const Color(0xFFB8B8B8)
          : const Color(0xFF5C5C5C)));
  return base
      .withSaturation(base.saturation.clamp(0.0, 0.72).toDouble())
      .withLightness(brilho == Brightness.dark ? 0.7 : 0.38)
      .toColor();
}

/// Círculo atrás do ícone de categoria: um tom da própria cor.
Color fundoDoIcone(BuildContext context, String? cor) => Color.alphaBlend(
    corDaCategoria(context, cor).withOpacity(0.16), Tons.of(context).sup);

/// Tempo de animação, zerado quando o sistema ou o app pede menos movimento.
Duration tempo(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context) ||
            appStateSettings['appAnimations'] != AppAnimations.all.index
        ? Duration.zero
        : Duration(milliseconds: ms);

TextStyle letra(BuildContext context,
        {double tamanho = 15,
        bool forte = false,
        Color? cor,
        double? altura}) =>
    TextStyle(
      fontFamily: appStateSettings['font'],
      fontFamilyFallback: const ['Inter'],
      fontFeatures: const [FontFeature.tabularFigures()],
      fontSize: tamanho,
      height: altura ?? (tamanho >= 28 ? 1.12 : 1.33),
      letterSpacing: tamanho >= 28
          ? -tamanho * 0.035
          : tamanho >= 20
              ? -0.4
              : 0,
      fontWeight: forte ? FontWeight.w700 : FontWeight.w400,
      color: cor ?? Tons.of(context).texto,
    );
