/// Validar: as transações que chegam do banco, uma por vez, com a folha das categorias embaixo.
/// O usuário confirma, troca a categoria, diz que não sabe o que é ou pula para a próxima.
/// Tocar na transação abre a tela de edição do Cashew.
library;

import 'package:budget/banco/banco.dart' as servico_global show banco;
import 'package:budget/banco/banco.dart' hide banco;
import 'package:budget/banco/painel/carta.dart';
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/movimento.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/banco/painel/reembolso.dart';
import 'package:budget/banco/reembolso.dart' show podeSerReembolso;
import 'package:budget/banco/validar.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart' show RoutesToPopAfterDelete;
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/selectCategory.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

String quantasParaValidar(int n) =>
    n == 1 ? '1 transação para validar' : '$n transações para validar';

/// Faixa da tela inicial e linha das Configurações: só aparece com algo esperando.
class EntradaValidar extends StatelessWidget {
  const EntradaValidar({super.key, this.servico});

  final ServicoBanco? servico;

  @override
  Widget build(BuildContext context) {
    final servico = this.servico ?? servico_global.banco;
    return ValueListenableBuilder<List<Pendente>>(
      valueListenable: servico.pendentes,
      builder: (context, pendentes, _) => pendentes.isEmpty
          ? const SizedBox.shrink()
          : SettingsContainer(
              title: 'Validar',
              description: quantasParaValidar(pendentes.length),
              icon: icone(Icons.fact_check_outlined, Icons.fact_check_rounded),
              onTap: () => pushRoute(context, TelaValidar(servico: servico)),
            ),
    );
  }
}

class TelaValidar extends StatefulWidget {
  const TelaValidar({super.key, this.servico});

  /// Só para os testes; fora deles vale o serviço do app.
  final ServicoBanco? servico;

  @override
  State<TelaValidar> createState() => _TelaValidarState();
}

class _TelaValidarState extends State<TelaValidar> {
  late final ServicoBanco _servico = widget.servico ?? servico_global.banco;

  /// Sugestões de dívida recusadas e transações puladas nesta visita.
  final _semDivida = <String>{};
  final _puladas = <String>{};

  /// Passa na frente das outras depois de dar a volta na fila.
  String? _daVez;

  GlobalKey<CartaArrastavelState> _carta = GlobalKey();
  String? _naCarta;

  bool _lendo = true;
  String? _erroDeLeitura;

  @override
  void initState() {
    super.initState();
    _ler();
  }

  Future<void> _ler() async {
    final erro = await _servico.atualizarPendentes();
    if (!mounted) return;
    setState(() {
      _lendo = false;
      _erroDeLeitura = erro;
    });
  }

  /// Verdadeiro quando gravou.
  Future<bool> _fazer(Future<String?> acao) async {
    final erro = await acao;
    if (erro != null) {
      openSnackbar(SnackbarMessage(title: 'Não deu certo', description: erro));
    }
    return erro == null;
  }

  void _pular(Pendente p) {
    _puladas.add(p.chave);
    final fila = _servico.pendentes.value;
    if (!fila.every((o) => _puladas.contains(o.chave))) return;
    // Deu a volta: começa por outra, senão a carta que acabou de sair seguiria
    // na vez, fora da tela, com os botões valendo para ela.
    _puladas.clear();
    _daVez = fila.where((o) => o.chave != p.chave).firstOrNull?.chave;
    _naCarta = null;
  }

  Future<void> _editar(Pendente p) async {
    await pushRoute(
      context,
      AddTransactionPage(
        transaction: p.transacao,
        routesToPopAfterDelete: RoutesToPopAfterDelete.One,
      ),
    );
    await _servico.atualizarPendentes();
  }

  void _outraCategoria(Pendente p) {
    openBottomSheet(
      context,
      PopupFramework(
        title: 'Categoria',
        child: SelectCategory(
          selectedCategory: p.categoria,
          selectedIncome: p.transacao.income,
          addButton: false,
          setSelectedCategory: (categoria) =>
              _fazer(_servico.categorizar(p, categoria)),
        ),
      ),
    );
  }

  bool _comDivida(Pendente p) =>
      p.divida != null && !_semDivida.contains(p.chave);

  TransactionCategory? _categoriaDe(Pendente p) =>
      p.subcategoria ??
      p.categoria ??
      (_comDivida(p) ? p.categoriaDaDivida : null);

  @override
  Widget build(BuildContext context) {
    final cores = Tons.of(context);
    return ValueListenableBuilder<List<Pendente>>(
      valueListenable: _servico.pendentes,
      builder: (context, pendentes, _) {
        // Só restam puladas: começa de novo pela primeira.
        if (pendentes.every((p) => _puladas.contains(p.chave))) {
          _puladas.clear();
        }
        final naFila =
            pendentes.where((p) => !_puladas.contains(p.chave)).toList();
        final atual = naFila.where((p) => p.chave == _daVez).firstOrNull ??
            naFila.firstOrNull;
        if (atual?.chave != _naCarta) {
          _naCarta = atual?.chave;
          _carta = GlobalKey();
        }
        return Scaffold(
          backgroundColor: cores.fundo,
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(children: [
                SafeArea(
                    bottom: false,
                    child: _topo(
                        pendentes.length, pendentes.length - naFila.length)),
                if (atual == null)
                  Expanded(child: _semCarta())
                else ...[
                  Expanded(child: _transacao(atual, pendentes.length)),
                  _folha(atual, pendentes.length),
                ],
              ]),
            ),
          ),
        );
      },
    );
  }

  Widget _topo(int faltam, int puladas) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 8, end: margem),
        child: SizedBox(
          height: 52,
          child: Row(children: [
            IconButton(
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              padding: const EdgeInsets.all(12),
              onPressed: () => popRoute(context),
              icon: Icon(icone(Icons.close_outlined, Icons.close_rounded)),
            ),
            const Spacer(),
            if (faltam > 0) Letra('${puladas + 1} de $faltam', fraca: true),
          ]),
        ),
      );

  /// Vazio, lendo ou com erro.
  Widget _semCarta() {
    final erro = _erroDeLeitura;
    final (titulo, texto) = _lendo
        ? ('Procurando…', 'Lendo o que chegou do banco.')
        : erro != null
            ? ('Não deu para ler a fila', erro)
            : ('Tudo validado', 'O que chegar do banco aparece aqui.');
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 56),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Letra(titulo, tamanho: 30, forte: true, linhas: 2),
          const SizedBox(height: 6),
          Letra(texto, tamanho: 16, fraca: true, linhas: 5),
          if (!_lendo) ...[
            const SizedBox(height: 24),
            Botao(
              erro == null ? 'Voltar' : 'Tentar de novo',
              principal: true,
              aoTocar: erro == null
                  ? () => popRoute(context)
                  : () {
                      setState(() => _lendo = true);
                      _ler();
                    },
            ),
          ],
        ],
      ),
    );
  }

  Widget _transacao(Pendente p, int faltam) => Center(
        child: SingleChildScrollView(
          // Na tela baixa a folha fica por cima; aqui rola.
          child: TweenAnimationBuilder<double>(
            key: ValueKey('entra-${p.chave}'),
            tween: Tween(begin: 0, end: 1),
            duration: tempo(context, 220),
            curve: Curves.easeOutCubic,
            builder: (context, v, filho) => Opacity(
              opacity: v,
              child: Transform.translate(
                  offset: Offset(0, 14 * (1 - v)), child: filho),
            ),
            child: CartaArrastavel(
              key: _carta,
              podeSair: (saida) => switch (saida) {
                Saida.esquerda => faltam > 1,
                Saida.direita => p.pronta(comDivida: _comDivida(p)),
                Saida.baixo => true,
              },
              aoSair: (saida) async {
                switch (saida) {
                  case Saida.esquerda:
                    if (mounted) setState(() => _pular(p));
                    return true;
                  case Saida.direita:
                    return _fazer(
                        _servico.validar(p, comDivida: _comDivida(p)));
                  case Saida.baixo:
                    return _fazer(_servico.naoSei(p));
                }
              },
              child: _conteudo(p),
            ),
          ),
        ),
      );

  Widget _conteudo(Pendente p) {
    final t = p.transacao;
    final valor = dinheiro(context, t.amount.abs(), simbolo: true);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _editar(p),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: margem, vertical: 12),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                IconeCategoria(_categoriaDe(p), tamanho: 32, circulo: true),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Letra(t.name, tamanho: 20, forte: true, linhas: 2),
                      const SizedBox(height: 2),
                      Letra(
                        [
                          DateFormat('dd/MM').format(t.dateCreated),
                          p.carteira,
                          if (p.pessoa case final pessoa?) pessoa,
                        ].join(' · '),
                        fraca: true,
                        linhas: 2,
                      ),
                    ],
                  ),
                ),
              ]),
              const SizedBox(height: 18),
              Numero(t.amount > 0 ? '+$valor' : valor,
                  tamanho: 60,
                  cor: t.amount > 0 ? Tons.of(context).receita : null),
            ],
          ),
        ),
      ),
    );
  }

  /// "O que foi isso?": categorias e botões, sempre à mão.
  Widget _folha(Pendente p, int faltam) => Container(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.64),
        decoration: BoxDecoration(
          color: Tons.of(context).sup,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
        ),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(margem, 24, margem, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Letra('O que foi isso?', tamanho: 20, forte: true),
                    const SizedBox(height: 18),
                    _categorias(p),
                    if (p.divida != null) _divida(p),
                    if (p.transacao.income && podeSerReembolso(p.transacao))
                      _abater(p),
                  ],
                ),
              ),
            ),
            _acoes(p, faltam),
          ]),
        ),
      );

  Widget _divida(Pendente p) {
    final cores = Tons.of(context);
    final ligada = _comDivida(p);
    return Semantics(
      checked: ligada,
      child: _linha(
        'Dívida: ${p.divida!.name}',
        Icon(
          ligada
              ? icone(Icons.check_box_outlined, Icons.check_box_rounded)
              : Icons.check_box_outline_blank_rounded,
          color: ligada ? cores.acento : cores.fraco,
        ),
        () => setState(() =>
            ligada ? _semDivida.add(p.chave) : _semDivida.remove(p.chave)),
      ),
    );
  }

  Widget _abater(Pendente p) => Semantics(
        button: true,
        child: _linha(
          'Abater de um gasto',
          Icon(icone(Icons.chevron_right_outlined, Icons.chevron_right_rounded),
              color: Tons.of(context).fraco),
          () => escolherGastoParaAbater(context, _servico, p.transacao),
        ),
      );

  Widget _linha(String texto, Widget icone, VoidCallback aoTocar) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Tappable(
          borderRadius: raioBotao,
          color: Tons.of(context).sup2,
          onTap: aoTocar,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(children: [
              Expanded(child: Letra(texto, linhas: 2)),
              icone,
            ]),
          ),
        ),
      );

  Widget _categorias(Pendente p) {
    final escolhida = _categoriaDe(p);
    // A escolhida não pula de lugar: só entra na frente se não era atalho.
    final opcoes = [
      if (escolhida != null &&
          !p.atalhos.any((c) => c.categoryPk == escolhida.categoryPk))
        escolhida,
      for (final c in p.atalhos)
        if (c.categoryPk == escolhida?.categoryPk ||
            c.categoryPk != p.categoria?.categoryPk)
          c,
    ];
    final blocos = [
      for (final c in opcoes)
        _bloco(
          c.name,
          IconeCategoria(c, tamanho: 34),
          cor: fundoDoIcone(context, c.colour),
          marcado: c.categoryPk == escolhida?.categoryPk,
          onTap: c.categoryPk == escolhida?.categoryPk
              ? null
              : () => _fazer(_servico.categorizar(p, c)),
        ),
      _bloco(
        'Outra',
        Icon(icone(Icons.more_horiz_outlined, Icons.more_horiz_rounded),
            size: 28, color: Tons.of(context).fraco),
        cor: Tons.of(context).trilho,
        onTap: () => _outraCategoria(p),
      ),
    ];
    return Column(children: [
      for (var i = 0; i < blocos.length; i += 4)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var j = i; j < i + 4; j++) ...[
              if (j > i) const SizedBox(width: 8),
              Expanded(child: j < blocos.length ? blocos[j] : const SizedBox()),
            ],
          ]),
        ),
    ]);
  }

  Widget _bloco(String texto, Widget desenho,
      {required Color cor, bool marcado = false, VoidCallback? onTap}) {
    final cores = Tons.of(context);
    return Semantics(
      button: true,
      selected: marcado,
      child: Toque(
        ativo: onTap != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(children: [
            // O anel fica por fora: trocar a escolha não mexe em nada.
            AnimatedContainer(
              duration: tempo(context, 160),
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(23),
                border: Border.all(
                    width: 2,
                    color: marcado ? cores.texto : cores.texto.withOpacity(0)),
              ),
              child: Container(
                width: 60,
                height: 60,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: cor, borderRadius: BorderRadius.circular(19)),
                child: desenho,
              ),
            ),
            const SizedBox(height: 5),
            Rotulo(texto,
                tamanho: 13,
                forte: marcado,
                centro: true,
                cor: marcado ? cores.texto : cores.fraco),
          ]),
        ),
      ),
    );
  }

  Widget _acoes(Pendente p, int faltam) {
    final categoria = _categoriaDe(p);
    return Padding(
      padding: const EdgeInsets.fromLTRB(margem, 4, margem, 6),
      child: Column(children: [
        Botao(
          categoria == null
              ? 'Escolha a categoria'
              : 'Confirmar ${categoria.name}',
          principal: true,
          aoTocar: p.pronta(comDivida: _comDivida(p))
              ? () => _carta.currentState?.sair(Saida.direita)
              : null,
        ),
        Row(children: [
          Expanded(
            child: Botao('Não sei',
                aoTocar: () => _carta.currentState?.sair(Saida.baixo)),
          ),
          Expanded(
            child: Botao('Não conta',
                aoTocar: () =>
                    marcarQueNaoConta(context, _servico, p.transacao)),
          ),
          if (faltam > 1)
            Expanded(
              child: Botao('Pular',
                  aoTocar: () => _carta.currentState?.sair(Saida.esquerda)),
            ),
        ]),
      ]),
    );
  }
}
