/// A cara do Painel: cores, raios e tempos num lugar só.
library;

import 'package:budget/colors.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter/material.dart';
import 'package:universal_io/io.dart';

const raioBloco = 18.0;

/// Margem lateral das telas.
const margem = 20.0;
const raioBotao = 16.0;
const alturaBarra = 62.0;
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
    required this.marca,
    required this.estouro,
  });

  final Color fundo, sup, sup2, trilho, fio, texto, fraco;
  final Color acento, sobreAcento, receita;

  /// Atenção: perto do limite.
  final Color marca;

  final Color estouro;

  static const escuro = Tons(
    fundo: Color(0xFF000000),
    sup: Color(0xFF1A1A1D),
    sup2: Color(0xFF242427),
    trilho: Color(0xFF2F2F33),
    fio: Color(0xFF1F1F22),
    texto: Color(0xFFFFFFFF),
    fraco: Color(0xFF98989F),
    acento: Color(0xFFFFFFFF),
    sobreAcento: Color(0xFF000000),
    receita: Color(0xFF34C77B),
    marca: Color(0xFFF5A524),
    estouro: Color(0xFFF2555A),
  );
  static const claro = Tons(
    fundo: Color(0xFFFFFFFF),
    sup: Color(0xFFF4F4F6),
    sup2: Color(0xFFEAEAED),
    trilho: Color(0xFFDDDDE1),
    fio: Color(0xFFECECEF),
    texto: Color(0xFF0B0B0C),
    fraco: Color(0xFF66666D),
    acento: Color(0xFF0B0B0C),
    sobreAcento: Color(0xFFFFFFFF),
    receita: Color(0xFF0A7F49),
    marca: Color(0xFFA85F00),
    estouro: Color(0xFFD32F2F),
  );

  /// Neutros fixos; a cor escolhida pelo usuário pinta só o destaque e, com
  /// "Material You" ligado, tinge de leve as superfícies.
  factory Tons.para(Brightness brilho, Color cor) {
    final base = brilho == Brightness.dark ? escuro : claro;
    final preto = brilho == Brightness.dark &&
        appStateSettings['forceFullDarkBackground'] == true;
    if (isGrayScale(cor, threshold: 15)) return base;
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
        marca: marca,
        estouro: estouro,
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
    error: t.estouro,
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
/// [idioma] é o do celular.
void vestirPreferencias(Map<String, dynamic> prefs, {String? idioma}) {
  _numeroBrasileiro(prefs, idioma ?? Platform.localeName);
  if (prefs['pelePainel'] == true) return;
  prefs['pelePainel'] = true;
  // Linha de duas alturas: nome e, embaixo, a categoria.
  prefs['nonCompactTransactions'] = true;
  prefs['disableShadows'] = true;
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

/// Celular noutro idioma mostrava "1,300.50". Uma vez só: quem trocar depois, em Configurações, fica com a troca.
/// Celular em português do Brasil já mostra certo, e o formato fixo trocaria "1,5 mil" por "1,5K" nos gráficos.
void _numeroBrasileiro(Map<String, dynamic> prefs, String idioma) {
  if (RegExp(r'^pt($|[-_]BR)').hasMatch(idioma)) return;
  if (prefs['numeroBrasileiro'] == true) return;
  prefs['numeroBrasileiro'] = true;
  if (prefs['customNumberFormat'] == true) return;
  prefs['customNumberFormat'] = true;
  prefs['numberFormatDelimiter'] = '.';
  prefs['numberFormatDecimal'] = ',';
  prefs['numberFormatCurrencyFirst'] = true;
}

/// Círculo atrás do ícone de categoria: um tom da própria cor.
Color fundoDoIcone(BuildContext context, String? cor) {
  final escuro = Theme.of(context).brightness == Brightness.dark;
  final base = HSLColor.fromColor(HexColor(cor,
      defaultColor:
          escuro ? const Color(0xFFB8B8B8) : const Color(0xFF5C5C5C)));
  return Color.alphaBlend(
      base
          .withSaturation(base.saturation.clamp(0.0, 0.72).toDouble())
          .withLightness(escuro ? 0.7 : 0.38)
          .toColor()
          .withOpacity(0.16),
      Tons.of(context).sup);
}

/// Tempo de animação, zerado quando o sistema ou o app pede menos movimento.
Duration tempo(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context) ||
            appStateSettings['appAnimations'] != AppAnimations.all.index
        ? Duration.zero
        : Duration(milliseconds: ms);

TextStyle letra(BuildContext context,
        {double tamanho = 15, bool forte = false, Color? cor}) =>
    TextStyle(
      fontFamily: appStateSettings['font'],
      fontFamilyFallback: const ['Inter'],
      fontFeatures: const [FontFeature.tabularFigures()],
      fontSize: tamanho,
      height: tamanho >= 28 ? 1.12 : 1.33,
      letterSpacing: tamanho >= 28
          ? -tamanho * 0.035
          : tamanho >= 20
              ? -0.4
              : 0,
      fontWeight: forte ? FontWeight.w700 : FontWeight.w400,
      color: cor ?? Tons.of(context).texto,
    );
