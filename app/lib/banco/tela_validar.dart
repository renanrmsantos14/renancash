/// Validar: as transações que chegam do banco, uma por vez, em baralho. O usuário confirma, troca a categoria, diz que não sabe
/// o que é ou pula para a próxima. Tocar no cartão abre a tela de edição do Cashew.
library;

import 'package:budget/banco/banco.dart' as servico_global show banco;
import 'package:budget/banco/banco.dart' hide banco;
import 'package:budget/banco/painel/carta.dart';
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/luz.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/banco/validar.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/navigationSidebar.dart' show enableDoubleColumn;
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

/// Quantas da fila aparecem em "A seguir".
const _quantasASeguir = 3;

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

  /// Tocada em "A seguir": passa na frente das outras.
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
        final aSeguir = [
          ...naFila.where((p) => p != atual),
          ...pendentes.where((p) => _puladas.contains(p.chave)),
        ];
        if (atual?.chave != _naCarta) {
          _naCarta = atual?.chave;
          _carta = GlobalKey();
        }
        final categoria = atual == null ? null : _categoriaDe(atual);
        return ComLuz(
          cor: categoria == null
              ? null
              : corDaCategoria(context, categoria.colour),
          child: Scaffold(
            backgroundColor:
                enableDoubleColumn(context) ? cores.fundo : Colors.transparent,
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(children: [
                    _topo(pendentes.length),
                    if (atual == null)
                      Expanded(child: _semCarta())
                    else ...[
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
                          child: Column(children: [
                            _baralho(atual, pendentes.length),
                            _dicas(pendentes.length),
                            if (atual.divida != null) _divida(atual),
                            _categorias(atual),
                            if (aSeguir.isNotEmpty) _aSeguir(aSeguir),
                          ]),
                        ),
                      ),
                      _acoes(atual, pendentes.length),
                    ],
                  ]),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _topo(int faltam) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 8, end: 20),
        child: SizedBox(
          height: 56,
          child: Row(children: [
            IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              padding: const EdgeInsets.all(12),
              onPressed: () => popRoute(context),
              icon: Icon(
                  icone(Icons.arrow_back_outlined, Icons.arrow_back_rounded)),
            ),
            const Expanded(child: Letra('Validar', tamanho: 18, forte: true)),
            if (faltam > 0)
              Letra(faltam == 1 ? 'falta 1' : 'faltam $faltam', fraca: true),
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
          if (!_lendo && erro == null) ...[
            const Center(child: Esfera(tamanho: 220)),
            const SizedBox(height: 28),
          ],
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

  Widget _baralho(Pendente p, int faltam) {
    return Stack(children: [
      if (faltam > 1)
        // A próxima carta, espiando por trás.
        PositionedDirectional(
          top: 0,
          start: 20,
          end: 20,
          child: Container(
            height: 60,
            decoration: BoxDecoration(
                color: Vidro.veu(context, forte: true),
                borderRadius: BorderRadius.circular(26)),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TweenAnimationBuilder<double>(
          key: ValueKey('entra-${p.chave}'),
          tween: Tween(begin: 0, end: 1),
          duration: tempo(context, 180),
          curve: Curves.easeOutCubic,
          builder: (context, v, filho) => Opacity(
            opacity: v,
            child: Transform.scale(scale: 0.96 + 0.04 * v, child: filho),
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
                  return _fazer(_servico.validar(p, comDivida: _comDivida(p)));
                case Saida.baixo:
                  return _fazer(_servico.naoSei(p));
              }
            },
            child: _conteudo(p),
          ),
        ),
      ),
    ]);
  }

  Widget _conteudo(Pendente p) {
    final cores = Tons.of(context);
    final t = p.transacao;
    final categoria = _categoriaDe(p);
    final valor = dinheiro(context, t.amount.abs());
    return Vidro(
      raio: 28,
      // Opaca: a próxima carta passa por trás.
      cor: categoria == null
          ? cores.sup2
          : Color.alphaBlend(
              corDaCategoria(context, categoria.colour).withOpacity(0.24),
              cores.sup),
      child: Tappable(
        borderRadius: 28,
        color: Colors.transparent,
        onTap: () => _editar(p),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 248),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    IconeCategoria(categoria, circulo: true),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Letra(categoria?.name ?? 'Escolha a categoria',
                          tamanho: 16, forte: true),
                    ),
                  ]),
                  const Spacer(),
                  const SizedBox(height: 28),
                  NumeroRolante(t.amount > 0 ? '+$valor' : valor,
                      tamanho: 58, cor: t.amount > 0 ? cores.receita : null),
                  const SizedBox(height: 2),
                  Letra(t.name, tamanho: 19, linhas: 2),
                  const SizedBox(height: 4),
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
          ),
        ),
      ),
    );
  }

  Widget _dicas(int faltam) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: faltam > 1
                  ? const Letra('← Arraste para pular',
                      tamanho: 13, fraca: true, linhas: 2)
                  : const SizedBox.shrink(),
            ),
            const SizedBox(width: 12),
            const Flexible(
              child: Letra('Arraste para confirmar →',
                  tamanho: 13, fraca: true, linhas: 2, alinhar: TextAlign.end),
            ),
          ],
        ),
      );

  Widget _divida(Pendente p) {
    final cores = Tons.of(context);
    final ligada = _comDivida(p);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        checked: ligada,
        child: Vidro(
          raio: raioBotao,
          child: Tappable(
            borderRadius: raioBotao,
            color: Colors.transparent,
            onTap: () => setState(() =>
                ligada ? _semDivida.add(p.chave) : _semDivida.remove(p.chave)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(children: [
                Expanded(child: Letra('Dívida: ${p.divida!.name}', linhas: 2)),
                Icon(
                  ligada
                      ? icone(Icons.check_box_outlined, Icons.check_box_rounded)
                      : Icons.check_box_outline_blank_rounded,
                  color: ligada ? cores.acento : cores.fraco,
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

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
          IconeCategoria(c, sobreAcento: c.categoryPk == escolhida?.categoryPk),
          marcado: c.categoryPk == escolhida?.categoryPk,
          onTap: c.categoryPk == escolhida?.categoryPk
              ? null
              : () => _fazer(_servico.categorizar(p, c)),
        ),
      _bloco(
        'Outra',
        Icon(icone(Icons.more_horiz_outlined, Icons.more_horiz_rounded)),
        onTap: () => _outraCategoria(p),
      ),
    ];
    return Column(children: [
      for (var i = 0; i < blocos.length; i += 3)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var j = i; j < i + 3; j++) ...[
                  if (j > i) const SizedBox(width: 8),
                  Expanded(
                      child: j < blocos.length
                          ? blocos[j]
                          : const SizedBox.shrink()),
                ],
              ],
            ),
          ),
        ),
    ]);
  }

  /// As próximas da fila; tocar numa traz para a vez.
  Widget _aSeguir(List<Pendente> proximas) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Letra('A seguir', fraca: true),
            const SizedBox(height: 8),
            BlocoLista([
              for (final p in proximas.take(_quantasASeguir)) _proxima(p),
            ]),
          ],
        ),
      );

  Widget _proxima(Pendente p) {
    final cores = Tons.of(context);
    final t = p.transacao;
    final valor = dinheiro(context, t.amount.abs());
    return Semantics(
      button: true,
      child: Tappable(
        key: ValueKey('seguir-${p.chave}'),
        color: Colors.transparent,
        onTap: () => setState(() {
          _puladas.remove(p.chave);
          _daVez = p.chave;
        }),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(children: [
              IconeCategoria(_categoriaDe(p), tamanho: 18, circulo: true),
              const SizedBox(width: 12),
              Expanded(child: Letra(t.name)),
              const SizedBox(width: 12),
              Letra(t.amount > 0 ? '+$valor' : valor,
                  forte: true, cor: t.amount > 0 ? cores.receita : null),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _bloco(String texto, Widget desenho,
      {bool marcado = false, VoidCallback? onTap}) {
    final cores = Tons.of(context);
    return Semantics(
      button: true,
      selected: marcado,
      child: Toque(
        ativo: onTap != null,
        child: Vidro(
          raio: 20,
          cor: marcado ? cores.acento : null,
          child: Tappable(
            borderRadius: 20,
            color: Colors.transparent,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  desenho,
                  const SizedBox(height: 8),
                  Rotulo(texto,
                      tamanho: 14,
                      forte: marcado,
                      centro: true,
                      cor: marcado ? cores.sobreAcento : cores.texto),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _acoes(Pendente p, int faltam) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
        child: Row(children: [
          if (faltam > 1) ...[
            Expanded(
              child: Botao('Pular',
                  aoTocar: () => _carta.currentState?.sair(Saida.esquerda)),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Botao('Não sei',
                aoTocar: () => _carta.currentState?.sair(Saida.baixo)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Botao(
              'Confirmar',
              principal: true,
              aoTocar: p.pronta(comDivida: _comDivida(p))
                  ? () => _carta.currentState?.sair(Saida.direita)
                  : null,
            ),
          ),
        ]),
      );
}
