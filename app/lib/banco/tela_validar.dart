/// Validar: as transações que chegam do banco, uma por vez. Na folha de baixo o usuário diz
/// primeiro o que foi (gasto ou ganho, empréstimo, reembolso, não conta) e depois só o que
/// aquele tipo pede. Um toque grava e a próxima entra; dá para desfazer ou deixar para depois.
/// Tocar na transação abre a tela de edição do Cashew.
library;

import 'package:banco_nucleo/banco_nucleo.dart' show normalizar;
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
import 'package:budget/widgets/navigationFramework.dart' show snackbarKey;
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart' show RoutesToPopAfterDelete;
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/selectCategory.dart';
import 'package:budget/widgets/settingsContainers.dart';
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

  /// Deixadas para depois nesta visita.
  final _puladas = <String>{};

  /// Quantas saíram da fila nesta visita: é o que a barra do topo mostra.
  int _feitas = 0;

  /// Aba escolhida para a carta da vez; nula enquanto vale a sugerida.
  _Tipo? _tipo;

  /// O que um toque na folha mandou gravar, até a carta sair.
  _Gravacao? _escolhida;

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
          setSelectedCategory: (categoria) => _gravar((
            acao: () => _servico.validar(p, categoria: categoria),
            aviso: categoria.name,
          )),
        ),
      ),
    );
  }

  _Tipo _tipoDe(Pendente p) =>
      _tipo ?? (p.divida != null ? _Tipo.emprestimo : _Tipo.gasto);

  List<_Tipo> _tiposDe(Pendente p) => [
        _Tipo.gasto,
        _Tipo.emprestimo,
        if (p.transacao.income && podeSerReembolso(p.transacao))
          _Tipo.reembolso,
        _Tipo.naoConta,
      ];

  TransactionCategory? _categoriaDe(Pendente p) =>
      p.subcategoria ?? p.categoria;

  /// O que o botão principal e o arrasto para a direita gravam; nulo quando ainda falta escolher.
  _Gravacao? _confirmacao(Pendente p) => switch (_tipoDe(p)) {
        _Tipo.gasto when p.pronta => (
            acao: () => _servico.validar(p),
            aviso: _categoriaDe(p)!.name,
          ),
        _Tipo.emprestimo when p.divida != null => (
            acao: () => _servico.emprestar(p, emprestimo: p.divida),
            aviso: 'Empréstimo · ${p.divida!.name}',
          ),
        _ => null,
      };

  /// Grava com a carta saindo para a direita, como na confirmação.
  Future<void> _gravar(_Gravacao gravacao) async {
    // Uma por vez: um segundo toque enquanto a primeira grava não troca o que a carta leva.
    if (_escolhida != null) return;
    _escolhida = gravacao;
    await _carta.currentState?.sair(Saida.direita);
    _escolhida = null;
  }

  /// Saiu da fila: conta e deixa voltar atrás.
  void _feito(String aviso, Pendente p, Future<String?> Function() desfazer) {
    if (!mounted) return;
    setState(() => _feitas++);
    var desfeito = false;
    // Sem a barra de avisos na árvore não há como oferecer o desfazer; a gravação já valeu.
    snackbarKey.currentState?.post(SnackbarMessage(
      // Os avisos fazem fila: o nome diz de qual transação é este.
      title: '$aviso · ${p.transacao.name}',
      description: 'Toque para desfazer',
      icon: icone(Icons.undo_outlined, Icons.undo_rounded),
      onTap: () async {
        if (desfeito) return;
        desfeito = true;
        if (!await _fazer(desfazer())) {
          desfeito = false;
          return;
        }
        if (!mounted) return;
        setState(() {
          _feitas--;
          _daVez = p.chave;
        });
      },
    ));
  }

  Future<void> _naoConta(Pendente p) async {
    // "Os dois não contam" mexe também na outra ponta: guarda como ela estava para o desfazer.
    final par = await _servico.devolucaoProvavel(p.transacao);
    final parNaFila =
        _servico.pendentes.value.any((o) => o.chave == par?.transactionPk);
    if (!mounted) return;
    if (await marcarQueNaoConta(context, _servico, p.transacao)) {
      _feito('Não conta', p,
          () => _servico.desfazer(p, par: par, parNaFila: parNaFila));
    }
  }

  Future<void> _abater(Pendente p) async {
    if (await escolherGastoParaAbater(context, _servico, p.transacao)) {
      _feito('Reembolso', p, () => _servico.desfazer(p));
    }
  }

  void _outraPessoa(Pendente p) {
    openBottomSheet(
      context,
      popupWithKeyboard: true,
      PopupFramework(
        title: 'Outra pessoa',
        child: SelectText(
          setSelectedText: (_) {},
          placeholder: 'Nome',
          buttonLabel: 'Usar',
          textCapitalization: TextCapitalization.words,
          nextWithInput: (nome) {
            if (nome.trim().isEmpty) return;
            _gravar((
              acao: () => _servico.emprestar(p, nome: nome.trim()),
              aviso: 'Empréstimo · ${nome.trim()}',
            ));
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cores = Tons.of(context);
    return ValueListenableBuilder<List<Pendente>>(
      valueListenable: _servico.pendentes,
      builder: (context, pendentes, _) {
        // Só restam as deixadas para depois: começa de novo pela primeira.
        if (pendentes.every((p) => _puladas.contains(p.chave))) {
          _puladas.clear();
        }
        final naFila =
            pendentes.where((p) => !_puladas.contains(p.chave)).toList();
        final atual = naFila.where((p) => p.chave == _daVez).firstOrNull ??
            naFila.firstOrNull;
        // Fica na vez até sair: uma leitura que chega no meio não troca a carta debaixo do dedo nem da folha aberta.
        _daVez = atual?.chave;
        if (atual?.chave != _naCarta) {
          _naCarta = atual?.chave;
          _carta = GlobalKey();
          _tipo = null;
          _escolhida = null;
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

  Widget _topo(int faltam, int puladas) {
    final cores = Tons.of(context);
    final total = _feitas + faltam;
    return Padding(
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
          if (faltam > 0) ...[
            const SizedBox(width: 4),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: SizedBox(
                  height: 6,
                  child: ColoredBox(
                    color: cores.trilho,
                    child: AnimatedFractionallySizedBox(
                      duration: tempo(context, 240),
                      curve: Curves.easeOutCubic,
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: (_feitas / total).clamp(0.0, 1.0),
                      child: ColoredBox(color: cores.texto),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Letra('${_feitas + puladas + 1} de $total', fraca: true),
          ],
        ]),
      ),
    );
  }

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
                Saida.direita => (_escolhida ?? _confirmacao(p)) != null,
              },
              aoSair: (saida) async {
                if (saida == Saida.esquerda) {
                  if (mounted) setState(() => _pular(p));
                  return true;
                }
                final gravacao = _escolhida ?? _confirmacao(p);
                if (gravacao == null || !await _fazer(gravacao.acao())) {
                  return false;
                }
                _feito(gravacao.aviso, p, () => _servico.desfazer(p));
                return true;
              },
              child: _conteudo(p),
            ),
          ),
        ),
      );

  Widget _conteudo(Pendente p) {
    final t = p.transacao;
    final cores = Tons.of(context);
    final entrou = t.amount > 0;
    final valor = dinheiro(context, t.amount.abs(), simbolo: true);
    final categoria = _categoriaDe(p);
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
                if (categoria != null)
                  IconeCategoria(categoria, tamanho: 32, circulo: true)
                else
                  // Sem categoria, o sentido do dinheiro é o que há para mostrar.
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                        color: cores.sup2, shape: BoxShape.circle),
                    child: Icon(
                      entrou
                          ? Icons.south_west_rounded
                          : Icons.north_east_rounded,
                      size: 24,
                      color: entrou ? cores.receita : cores.fraco,
                    ),
                  ),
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
              Numero(entrou ? '+$valor' : valor,
                  tamanho: 60, cor: entrou ? cores.receita : null),
            ],
          ),
        ),
      ),
    );
  }

  /// Primeiro o tipo, depois só o que aquele tipo pede.
  Widget _folha(Pendente p, int faltam) {
    final tipo = _tipoDe(p);
    final entrou = p.transacao.income;
    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.64),
      decoration: BoxDecoration(
        color: Tons.of(context).sup,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
      ),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(margem, 20, margem, 0),
            child: _Abas(
              opcoes: {
                for (final t in _tiposDe(p))
                  t: switch (t) {
                    _Tipo.gasto => entrou ? 'Ganho' : 'Gasto',
                    _Tipo.emprestimo => 'Empréstimo',
                    _Tipo.reembolso => 'Reembolso',
                    _Tipo.naoConta => 'Não conta',
                  },
              },
              atual: tipo,
              aoEscolher: (t) => setState(() => _tipo = t),
            ),
          ),
          Flexible(
            child: AnimatedSize(
              duration: tempo(context, 200),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: SingleChildScrollView(
                key: ValueKey(tipo),
                padding: const EdgeInsets.fromLTRB(margem, 20, margem, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: switch (tipo) {
                    _Tipo.gasto => [
                        _pergunta(
                            entrou ? 'Ganho de quê?' : 'Gasto com o quê?'),
                        _categorias(p),
                      ],
                    _Tipo.emprestimo => [
                        _pergunta('Com quem?'),
                        ..._pessoas(p),
                      ],
                    _Tipo.reembolso => [
                        _pergunta('Devolveram um gasto seu?'),
                        _explica(
                            'O valor é abatido do gasto que você escolher.'),
                      ],
                    _Tipo.naoConta => [
                        _pergunta('Fica fora das contas'),
                        _explica(
                            'Use para dinheiro que só passou pela conta, como '
                            'transferência entre contas suas.'),
                      ],
                  },
                ),
              ),
            ),
          ),
          _acoes(p, faltam),
        ]),
      ),
    );
  }

  Widget _pergunta(String texto) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Letra(texto, tamanho: 20, forte: true),
      );

  Widget _explica(String texto) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Letra(texto, fraca: true, linhas: 4),
      );

  /// Quem já tem empréstimo aberto, a pessoa do Pix (se ainda não tem) e uma pessoa nova.
  List<Widget> _pessoas(Pendente p) {
    final sugerida = p.divida;
    final pessoa = p.pessoa;
    final temEmprestimo = pessoa != null &&
        p.emprestimos.any((o) => normalizar(o.name) == normalizar(pessoa));
    void ligar(Objective o) => _gravar((
          acao: () => _servico.emprestar(p, emprestimo: o),
          aviso: 'Empréstimo · ${o.name}',
        ));
    return [
      if (sugerida != null)
        _pessoa(sugerida.name, marcada: true, aoTocar: () => ligar(sugerida)),
      if (pessoa != null && !temEmprestimo)
        _pessoa(pessoa,
            nota: 'novo',
            aoTocar: () => _gravar((
                  acao: () => _servico.emprestar(p, nome: pessoa),
                  aviso: 'Empréstimo · $pessoa',
                ))),
      for (final o in p.emprestimos)
        if (o.objectivePk != sugerida?.objectivePk)
          _pessoa(o.name, aoTocar: () => ligar(o)),
      _pessoa('Outra pessoa', nova: true, aoTocar: () => _outraPessoa(p)),
    ];
  }

  Widget _pessoa(String nome,
      {bool marcada = false,
      bool nova = false,
      String? nota,
      required VoidCallback aoTocar}) {
    final cores = Tons.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        selected: marcada,
        child: Toque(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: aoTocar,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: cores.sup2,
                borderRadius: BorderRadius.circular(raioBotao),
                border: Border.all(
                    width: 2,
                    color: marcada ? cores.texto : cores.texto.withOpacity(0)),
              ),
              child: Row(children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: cores.trilho, shape: BoxShape.circle),
                  child: nova
                      ? Icon(icone(Icons.add_outlined, Icons.add_rounded),
                          size: 20, color: cores.fraco)
                      : Letra(nome.characters.first.toUpperCase(), forte: true),
                ),
                const SizedBox(width: 12),
                Expanded(child: Letra(nome, forte: marcada, linhas: 2)),
                if (nota != null) Letra(nota, tamanho: 13, fraca: true),
                if (marcada)
                  Icon(icone(Icons.check_outlined, Icons.check_rounded),
                      size: 22, color: cores.texto),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _categorias(Pendente p) {
    final cores = Tons.of(context);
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
    ].take(_quantasCategorias);
    final blocos = [
      for (final c in opcoes)
        _bloco(
          c.name,
          IconeCategoria(c, tamanho: 34),
          cor: fundoDoIcone(context, c.colour),
          marcado: c.categoryPk == escolhida?.categoryPk,
          onTap: () => _gravar((
            acao: () => c.categoryPk == escolhida?.categoryPk
                ? _servico.validar(p)
                : _servico.validar(p, categoria: c),
            aviso: c.name,
          )),
        ),
      _bloco(
        'Não sei',
        Icon(icone(Icons.question_mark_outlined, Icons.question_mark_rounded),
            size: 24, color: cores.fraco),
        cor: cores.trilho,
        onTap: () =>
            _gravar((acao: () => _servico.naoSei(p), aviso: 'Não sei')),
      ),
      _bloco(
        'Outra',
        Icon(icone(Icons.more_horiz_outlined, Icons.more_horiz_rounded),
            size: 28, color: cores.fraco),
        cor: cores.trilho,
        onTap: () => _outraCategoria(p),
      ),
    ];
    return Column(children: [
      for (var i = 0; i < blocos.length; i += 4)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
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

  /// Um botão principal, sempre no mesmo lugar, e "Deixar para depois".
  Widget _acoes(Pendente p, int faltam) {
    final confirmacao = _confirmacao(p);
    final (texto, aoTocar) = switch (_tipoDe(p)) {
      _Tipo.reembolso => ('Escolher o gasto', () => _abater(p)),
      _Tipo.naoConta => ('Não conta', () => _naoConta(p)),
      _ when confirmacao != null => (
          'Confirmar · ${confirmacao.nome}',
          () => _carta.currentState?.sair(Saida.direita),
        ),
      _ => (null, null),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(margem, 4, margem, 6),
      child: Column(children: [
        if (texto != null) Botao(texto, principal: true, aoTocar: aoTocar),
        if (faltam > 1)
          Botao('Deixar para depois',
              aoTocar: () => _carta.currentState?.sair(Saida.esquerda)),
      ]),
    );
  }
}

/// Blocos de categoria à mão, fora "Não sei" e "Outra": com eles, duas fileiras de quatro.
const _quantasCategorias = 6;

/// O que a transação foi. "Gasto" vale por "Ganho" quando o dinheiro entrou.
enum _Tipo { gasto, emprestimo, reembolso, naoConta }

/// Uma gravação que tira a transação da fila, com o texto do aviso de "desfazer".
typedef _Gravacao = ({Future<String?> Function() acao, String aviso});

extension on _Gravacao {
  /// O aviso sem o tipo na frente.
  String get nome => aviso.replaceFirst('Empréstimo · ', '');
}

/// Abas em trilho: a marca desliza até a escolhida.
class _Abas extends StatelessWidget {
  const _Abas(
      {required this.opcoes, required this.atual, required this.aoEscolher});

  final Map<_Tipo, String> opcoes;
  final _Tipo atual;
  final ValueChanged<_Tipo> aoEscolher;

  @override
  Widget build(BuildContext context) {
    final cores = Tons.of(context);
    final tipos = opcoes.keys.toList();
    final onde = tipos.indexOf(atual);
    return Container(
      height: 46,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
          color: cores.sup2, borderRadius: BorderRadius.circular(15)),
      child: Stack(children: [
        AnimatedAlign(
          duration: tempo(context, 200),
          curve: Curves.easeOutCubic,
          alignment:
              AlignmentDirectional(-1 + 2 * onde / (tipos.length - 1), 0),
          child: FractionallySizedBox(
            widthFactor: 1 / tipos.length,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: cores.sup,
                borderRadius: BorderRadius.circular(11),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withOpacity(0.10),
                      blurRadius: 6,
                      offset: const Offset(0, 1)),
                ],
              ),
            ),
          ),
        ),
        Row(children: [
          for (final MapEntry(key: tipo, value: nome) in opcoes.entries)
            Expanded(
              child: Semantics(
                button: true,
                selected: tipo == atual,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => aoEscolher(tipo),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Letra(nome,
                            tamanho: 14,
                            forte: tipo == atual,
                            cor: tipo == atual ? cores.texto : cores.fraco),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ]),
    );
  }
}
