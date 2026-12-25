/// Peças que se repetem nas telas do Painel.
library;

import 'package:budget/banco/painel/pele.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/categoryIcon.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

IconData icone(IconData contornado, IconData arredondado) =>
    appStateSettings['outlinedIcons'] == true ? contornado : arredondado;

/// Valor na moeda principal; sem símbolo nos blocos pequenos.
String dinheiro(BuildContext context, double valor, {bool simbolo = false}) =>
    convertToMoney(Provider.of<AllWallets>(context), valor,
            customSymbol: simbolo ? null : '')
        .trim();

/// Mês mostrado no Início e em Dias: trocar num lugar troca no outro.
final mesDoPainel = ValueNotifier<DateTime>(DateTime.now().firstDayOfMonth());

/// Dia escolhido em Dias; nulo mostra o mês inteiro.
final diaDoPainel = ValueNotifier<DateTime?>(null);

void escolherMes(DateTime mes) {
  diaDoPainel.value = null;
  mesDoPainel.value = mes.firstDayOfMonth();
}

/// O app ficou aberto de um dia para o outro: quem via o mês que era o atual
/// passa para o novo; quem escolheu outro mês fica nele.
void virarDia(DateTime ontem) {
  if (mesDoPainel.value == ontem.firstDayOfMonth() && !ehMesAtual(ontem)) {
    escolherMes(DateTime.now());
  }
}

bool ehMesAtual(DateTime mes) =>
    mes.firstDayOfMonth() == DateTime.now().firstDayOfMonth();

String nomeDoMes(DateTime mes) =>
    getMonth(mes, includeYear: mes.year != DateTime.now().year).capitalizeFirst;

/// Texto do Painel: um tamanho, um peso e a cor certa.
class Letra extends StatelessWidget {
  const Letra(
    this.texto, {
    super.key,
    this.tamanho = 15,
    this.forte = false,
    this.cor,
    this.fraca = false,
    this.linhas = 1,
    this.alinhar,
  });

  final String texto;
  final double tamanho;
  final bool forte, fraca;
  final Color? cor;
  final int linhas;
  final TextAlign? alinhar;

  @override
  Widget build(BuildContext context) => Text(
        texto,
        maxLines: linhas,
        textAlign: alinhar,
        overflow: TextOverflow.ellipsis,
        style: letra(context,
            tamanho: tamanho,
            forte: forte,
            cor: cor ?? (fraca ? Tons.of(context).fraco : null)),
      );
}

/// Número de destaque: encolhe em vez de cortar.
class Numero extends StatelessWidget {
  const Numero(this.texto, {super.key, this.tamanho = 46, this.cor});

  final String texto;
  final double tamanho;
  final Color? cor;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Letra(texto, tamanho: tamanho, forte: true, cor: cor),
      );
}

/// Rótulo curto: palavra sozinha encolhe em vez de partir ou cortar.
class Rotulo extends StatelessWidget {
  const Rotulo(this.texto,
      {super.key,
      this.tamanho = 15,
      this.forte = false,
      this.cor,
      this.centro = false});

  final String texto;
  final double tamanho;
  final bool forte, centro;
  final Color? cor;

  @override
  Widget build(BuildContext context) {
    final sozinha = !texto.trim().contains(' ');
    final letra = Letra(texto,
        tamanho: tamanho,
        forte: forte,
        cor: cor,
        linhas: sozinha ? 1 : 2,
        alinhar: centro ? TextAlign.center : null);
    return sozinha
        ? FittedBox(
            fit: BoxFit.scaleDown,
            alignment:
                centro ? Alignment.center : AlignmentDirectional.centerStart,
            child: letra)
        : letra;
  }
}

/// Dois textos pequenos nas pontas; em letra grande, um embaixo do outro.
class Pontas extends StatelessWidget {
  const Pontas(this.inicio, this.fim, {super.key});

  final String inicio;
  final String? fim;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          children: [
            Letra(inicio, tamanho: 13, fraca: true),
            if (fim case final fim?) Letra(fim, tamanho: 13, fraca: true),
          ],
        ),
      );
}

/// Cartão do Painel.
class Bloco extends StatelessWidget {
  const Bloco({
    super.key,
    required this.child,
    this.aoTocar,
    this.aoSegurar,
    this.cor,
    this.dentro = const EdgeInsetsDirectional.all(16),
  });

  final Widget child;
  final VoidCallback? aoTocar, aoSegurar;
  final Color? cor;
  final EdgeInsetsDirectional dentro;

  @override
  Widget build(BuildContext context) => Tappable(
        color: cor ?? Tons.of(context).sup,
        borderRadius: raioBloco,
        onTap: aoTocar,
        onLongPress: aoSegurar,
        child: Padding(
            padding: dentro,
            child: SizedBox(width: double.infinity, child: child)),
      );
}

/// Blocos lado a lado, da mesma altura.
class LinhaBlocos extends StatelessWidget {
  const LinhaBlocos(this.blocos, {super.key});

  final List<Widget> blocos;

  @override
  Widget build(BuildContext context) => blocos.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, b) in blocos.indexed) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(child: b),
                ],
              ],
            ),
          ),
        );
}

/// Cartão de linhas, separadas por um fio.
class BlocoLista extends StatelessWidget {
  const BlocoLista(this.linhas, {super.key});

  final List<Widget> linhas;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(raioBloco),
      child: ColoredBox(
        color: t.sup,
        child: Column(children: [
          for (final (i, linha) in linhas.indexed) ...[
            if (i > 0)
              Divider(
                  height: 1,
                  thickness: 1,
                  indent: 16,
                  endIndent: 16,
                  color: t.fio),
            linha,
          ],
        ]),
      ),
    );
  }
}

/// Barra de progresso com a marca de hoje opcional.
class Trilho extends StatelessWidget {
  const Trilho(this.parte, {super.key, this.hoje, this.passou = false});

  /// De 0 a 1.
  final double parte;
  final double? hoje;
  final bool passou;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    double ate1(double v) => v.isFinite ? v.clamp(0.0, 1.0).toDouble() : 0;
    return SizedBox(
      height: 18,
      child: LayoutBuilder(
        builder: (context, limites) => Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [
            Container(
              height: 8,
              decoration: BoxDecoration(
                  color: t.trilho, borderRadius: BorderRadius.circular(4)),
            ),
            TweenAnimationBuilder<double>(
              tween: Tween(end: ate1(parte)),
              duration: tempo(context, 280),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) => Container(
                height: 8,
                width: limites.maxWidth * v,
                decoration: BoxDecoration(
                  color: passou ? t.marca : t.acento,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            if (hoje case final hoje?)
              PositionedDirectional(
                start: (limites.maxWidth * ate1(hoje))
                    .clamp(0.0, limites.maxWidth - 2)
                    .toDouble(),
                child: Container(
                  width: 2,
                  height: 18,
                  color: passou ? t.texto : t.marca,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Ícones do Cashew quase todos brancos: somem em fundo claro sem o círculo colorido.
const _iconesBrancos = {
  'bank.png',
  'cards.png',
  'chef-hat.png',
  'cutlery.png',
  'dental-care.png',
  'feathers.png',
  'fried-egg.png',
  'gamepad.png',
  'golf-ball.png',
  'milk.png',
  'note.png',
  'open-book.png',
  'snowman.png',
  'sushi.png',
};

class IconeCategoria extends StatelessWidget {
  const IconeCategoria(this.categoria,
      {super.key, this.tamanho = 24, this.sobreAcento = false});

  /// Está em um bloco marcado, com as cores invertidas.
  final bool sobreAcento;

  final TransactionCategory? categoria;
  final double tamanho;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    final categoria = this.categoria;
    if (categoria == null) {
      return Icon(
        icone(Icons.question_mark_outlined, Icons.question_mark_rounded),
        size: tamanho,
        color: t.fraco,
      );
    }
    final desenho = CategoryIcon(
      categoryPk: categoria.categoryPk,
      category: categoria,
      size: tamanho,
      sizePadding: 0,
      noBackground: true,
      canEditByLongPress: false,
      margin: EdgeInsetsDirectional.zero,
    );
    final fundo = sobreAcento ? t.acento : t.sup;
    return fundo.computeLuminance() > 0.4 &&
            categoria.emojiIconName == null &&
            _iconesBrancos.contains(categoria.iconName)
        ? ColorFiltered(
            colorFilter:
                const ColorFilter.mode(Color(0xFF7A7A7A), BlendMode.modulate),
            child: desenho,
          )
        : desenho;
  }
}

/// Linha do topo das abas: título (ou mês) à esquerda, ações à direita.
class Topo extends StatelessWidget {
  const Topo({super.key, required this.titulo, this.acoes = const []});

  final Widget titulo;
  final List<Widget> acoes;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 8, end: 4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(children: [
            Expanded(
              child: Align(
                  alignment: AlignmentDirectional.centerStart, child: titulo),
            ),
            ...acoes,
          ]),
        ),
      );
}

class TituloTopo extends StatelessWidget {
  const TituloTopo(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 12),
        child: Letra(texto, tamanho: 20, forte: true),
      );
}

/// Mês com seta: abre a escolha de mês.
class TituloMes extends StatelessWidget {
  const TituloMes({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<DateTime>(
        valueListenable: mesDoPainel,
        builder: (context, mes, _) => Semantics(
          button: true,
          child: Tappable(
            color: Colors.transparent,
            borderRadius: raioBotao,
            onTap: () => openBottomSheet(
              context,
              PopupFramework(title: 'Mês', child: EscolhaMes(inicial: mes)),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 8, 10),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(
                    child: Letra(nomeDoMes(mes), tamanho: 20, forte: true)),
                const SizedBox(width: 2),
                Icon(
                    icone(
                        Icons.expand_more_outlined, Icons.expand_more_rounded),
                    color: Tons.of(context).texto),
              ]),
            ),
          ),
        ),
      );
}

class EscolhaMes extends StatefulWidget {
  const EscolhaMes({super.key, required this.inicial});

  final DateTime inicial;

  @override
  State<EscolhaMes> createState() => _EscolhaMesState();
}

class _EscolhaMesState extends State<EscolhaMes> {
  late int _ano = widget.inicial.year;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(children: [
          IconButton(
            tooltip: 'Ano anterior',
            onPressed: () => setState(() => _ano--),
            icon: Icon(
                icone(Icons.chevron_left_outlined, Icons.chevron_left_rounded)),
          ),
          Expanded(
              child: Letra('$_ano',
                  tamanho: 18, forte: true, alinhar: TextAlign.center)),
          IconButton(
            tooltip: 'Próximo ano',
            onPressed: () => setState(() => _ano++),
            icon: Icon(icone(
                Icons.chevron_right_outlined, Icons.chevron_right_rounded)),
          ),
        ]),
        const SizedBox(height: 8),
        for (var linha = 0; linha < 4; linha++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              for (var coluna = 0; coluna < 3; coluna++) ...[
                if (coluna > 0) const SizedBox(width: 8),
                Expanded(
                    child: _mes(t, DateTime(_ano, linha * 3 + coluna + 1))),
              ],
            ]),
          ),
      ],
    );
  }

  Widget _mes(Tons t, DateTime mes) {
    final marcado = mes == widget.inicial.firstDayOfMonth();
    return Semantics(
      selected: marcado,
      button: true,
      child: Tappable(
        borderRadius: raioBotao,
        color: marcado ? t.acento : t.sup2,
        onTap: () {
          escolherMes(mes);
          popRoute(context);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Center(
            child: Letra(
              DateFormat.MMM(Localizations.localeOf(context).toString())
                  .format(mes)
                  .replaceAll('.', '')
                  .capitalizeFirst,
              forte: marcado || ehMesAtual(mes),
              cor: marcado ? t.sobreAcento : t.texto,
            ),
          ),
        ),
      ),
    );
  }
}

/// Botão de ação do rodapé das telas cheias.
class Botao extends StatelessWidget {
  const Botao(this.texto, {super.key, this.aoTocar, this.principal = false});

  final String texto;
  final VoidCallback? aoTocar;
  final bool principal;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    final cor = principal ? t.sobreAcento : t.texto;
    return Semantics(
      button: true,
      enabled: aoTocar != null,
      child: Opacity(
        opacity: aoTocar == null ? 0.45 : 1,
        child: Tappable(
          borderRadius: raioBotao,
          color: principal ? t.acento : t.sup2,
          onTap: aoTocar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Letra(texto, forte: principal, cor: cor),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
