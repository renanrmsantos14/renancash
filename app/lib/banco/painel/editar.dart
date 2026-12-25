/// Lançar e editar: aparência. Escolher e gravar continuam em `addTransactionPage.dart`.
library;

import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:flutter/material.dart';

/// Escolha em pílula; a marcada inverte as cores.
class Pilula extends StatelessWidget {
  const Pilula(
    this.texto, {
    super.key,
    this.marcada = false,
    this.antes,
    required this.aoTocar,
    this.aoSegurar,
    this.baixa = false,
    this.depois,
  });

  final String texto;
  final bool marcada;
  final Widget? antes;
  final IconData? depois;

  /// Desenho de 36 px dentro da área de toque de 44.
  final bool baixa;
  final VoidCallback? aoTocar, aoSegurar;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    return Semantics(
      button: true,
      selected: marcada,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: baixa ? 4 : 0),
        child: Tappable(
          color: marcada ? t.acento : t.sup2,
          borderRadius: 24,
          onTap: aoTocar,
          onLongPress: aoSegurar,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: baixa ? 36 : 44),
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: baixa ? 15 : 16, vertical: baixa ? 0 : 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (antes case final antes?) ...[
                  antes,
                  const SizedBox(width: 8),
                ],
                Letra(texto,
                    tamanho: baixa ? 14 : 15,
                    forte: marcada,
                    cor: marcada ? t.sobreAcento : t.texto),
                if (depois case final depois?) ...[
                  const SizedBox(width: 5),
                  Icon(depois,
                      size: 18, color: marcada ? t.sobreAcento : t.fraco),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Voltar à esquerda, despesa ou renda à direita.
class TopoEditar extends StatelessWidget {
  const TopoEditar({super.key, required this.aoVoltar, required this.pilulas});

  final VoidCallback aoVoltar;
  final List<Widget> pilulas;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(4, 6, 16, 6),
        child: Row(children: [
          IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            padding: const EdgeInsets.all(12),
            onPressed: aoVoltar,
            icon: Icon(
                icone(Icons.arrow_back_outlined, Icons.arrow_back_rounded)),
          ),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: true,
                child: Row(children: [
                  for (final (i, p) in pilulas.indexed) ...[
                    if (i > 0) const SizedBox(width: 6),
                    p,
                  ],
                ]),
              ),
            ),
          ),
        ]),
      );
}

/// Categorias do lado escolhido (despesa ou renda) em uma linha que rola.
class FitaCategorias extends StatefulWidget {
  const FitaCategorias({
    super.key,
    required this.escolhida,
    required this.renda,
    required this.aoEscolher,
    required this.aoSegurarEscolhida,
    required this.aoVerTodas,
  });

  final TransactionCategory? escolhida;
  final bool renda;
  final void Function(TransactionCategory) aoEscolher;
  final VoidCallback aoSegurarEscolhida, aoVerTodas;

  @override
  State<FitaCategorias> createState() => _FitaCategoriasState();
}

class _FitaCategoriasState extends State<FitaCategorias> {
  late Stream<List<TransactionCategory>> _categorias = _ler();
  final _rolagem = ScrollController();

  /// Vai na frente a que veio de fora (transação aberta, título, "Todas"). A tocada aqui fica onde está.
  late TransactionCategory? _frente = widget.escolhida;
  String? _tocada;

  Stream<List<TransactionCategory>> _ler() =>
      database.watchAllCategories(selectedIncome: widget.renda, limit: 8);

  @override
  void didUpdateWidget(FitaCategorias antes) {
    super.didUpdateWidget(antes);
    if (antes.renda != widget.renda) {
      _categorias = _ler();
      // A escolhida pode não estar na lista do outro lado: vai na frente.
      _frente = widget.escolhida;
    }
    final pk = widget.escolhida?.categoryPk;
    if (pk == antes.escolhida?.categoryPk) {
      if (pk != null && pk == _frente?.categoryPk) _frente = widget.escolhida;
    } else if (pk != _tocada) {
      _frente = widget.escolhida;
      if (_rolagem.hasClients) _rolagem.jumpTo(0);
    }
    _tocada = null;
  }

  @override
  void dispose() {
    _rolagem.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      StreamBuilder<List<TransactionCategory>>(
        stream: _categorias,
        builder: (context, lidas) {
          final escolhida = widget.escolhida?.categoryPk;
          final frente = _frente;
          final opcoes = [
            // Trocou despesa por renda: a da frente só fica se ainda for a escolhida.
            if (frente != null &&
                (frente.income == widget.renda ||
                    frente.categoryPk == escolhida))
              frente,
            for (final c in lidas.data ?? const <TransactionCategory>[])
              if (c.categoryPk != frente?.categoryPk) c,
          ];
          return SingleChildScrollView(
            controller: _rolagem,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              for (final c in opcoes) ...[
                Pilula(
                  c.name,
                  marcada: c.categoryPk == escolhida,
                  antes: IconeCategoria(c, tamanho: 22),
                  aoTocar: c.categoryPk == escolhida
                      ? widget.aoVerTodas
                      : () {
                          _tocada = c.categoryPk;
                          widget.aoEscolher(c);
                        },
                  aoSegurar: c.categoryPk == escolhida
                      ? widget.aoSegurarEscolhida
                      : null,
                ),
                const SizedBox(width: 8),
              ],
              Pilula('Todas', aoTocar: widget.aoVerTodas),
            ]),
          );
        },
      );
}

/// Nome à esquerda, valor à direita; vai dentro de um [BlocoLista].
class Campo extends StatelessWidget {
  const Campo(this.nome, this.valor,
      {super.key, required this.aoTocar, this.aoSegurar, this.depois});

  final String nome, valor;
  final VoidCallback aoTocar;
  final VoidCallback? aoSegurar;

  /// Segundo valor, com toque próprio (a hora).
  final Widget? depois;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: Semantics(
            button: true,
            child: Tappable(
              color: Colors.transparent,
              onTap: aoTocar,
              onLongPress: aoSegurar,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 54),
                child: Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                      4, 8, depois == null ? 4 : 6, 8),
                  child: Row(children: [
                    Letra(nome, fraca: true),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Letra(valor, linhas: 2, alinhar: TextAlign.end)),
                  ]),
                ),
              ),
            ),
          ),
        ),
        if (depois case final depois?) depois,
      ]);
}
