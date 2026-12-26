/// Transações: o que entra no orçamento do mês, o que está fora dele, o que entrou e o que não conta em nada.
library;

import 'dart:async';

import 'package:banco_nucleo/banco_nucleo.dart' show categoriaAjuste;
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/mes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/banco/reembolso.dart' show ehAbatimento, ehSaldoInicial;
import 'package:budget/database/tables.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/banco/painel/trocar_categoria.dart';
import 'package:budget/banco/validar.dart' show Pendente;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

enum Destino {
  /// Sem orçamento geral, é tudo o que saiu.
  noOrcamento('No orçamento'),
  fora('Fora do orçamento'),
  entrou('Entrou'),
  naoConta('Não conta');

  const Destino(this.nome);

  final String nome;

  Color cor(BuildContext context) {
    final t = Tons.of(context);
    return switch (this) {
      noOrcamento => t.texto,
      fora => t.marca,
      entrou => t.receita,
      naoConta => t.fraco,
    };
  }
}

/// O mês lido: a lista e o destino de cada transação.
class LeituraDoMes {
  LeituraDoMes({
    required this.periodo,
    required this.temOrcamento,
    required List<TransactionWithCategory> lista,
    required Set<String> noOrcamento,
  }) : lista = [for (final item in lista) item.transaction] {
    for (final t in this.lista) {
      // O orçamento vem primeiro: ele pode incluir renda e empréstimo.
      destinos[t.transactionPk] = noOrcamento.contains(t.transactionPk)
          ? Destino.noOrcamento
          : !contaNoMes(t)
              ? Destino.naoConta
              : t.income
                  ? Destino.entrou
                  : temOrcamento
                      ? Destino.fora
                      : Destino.noOrcamento;
    }
  }

  final DateTimeRange periodo;
  final bool temOrcamento;
  final List<Transaction> lista;
  final destinos = <String, Destino>{};

  /// O primeiro lado de uma transferência: só o segundo guarda o par.
  late final _primeirosLados = {
    for (final t in lista)
      if (t.categoryFk == categoriaAjuste) t.pairedTransactionFk
  };

  /// Por que não conta; vazio quando conta ou o app não sabe dizer mais nada.
  String motivo(Transaction t) {
    if (destinos[t.transactionPk] != Destino.naoConta) return '';
    // Antes do pago: no Cashew, o empréstimo quitado fica como não pago.
    if (t.type == TransactionSpecialType.credit ||
        t.type == TransactionSpecialType.debt) return 'Empréstimo';
    if (!t.paid) return t.skipPaid ? 'Pulada' : 'Ainda não paga';
    if (t.objectiveLoanFk != null) return 'Empréstimo';
    if (ehSaldoInicial(t)) return 'Saldo inicial';
    return t.pairedTransactionFk != null ||
            _primeirosLados.contains(t.transactionPk)
        ? 'Entre contas'
        : '';
  }

  Iterable<Transaction> de(Destino d) =>
      lista.where((t) => destinos[t.transactionPk] == d);

  /// Na moeda principal.
  /// Com [entre], só as desse pedaço do mês.
  double soma(Destino d, AllWallets carteiras,
          {Iterable<Transaction>? entre}) =>
      (entre?.where((t) => destinos[t.transactionPk] == d) ?? de(d)).fold(
          0.0,
          (soma, t) =>
              soma +
              naPrincipal(t, carteiras) * (d == Destino.entrou ? 1 : -1));
}

/// Lê o mês escolhido no Painel, no período do orçamento geral: sem filtro, "No orçamento" é o "Gastei" do
/// Início.
class LerMes extends StatefulWidget {
  const LerMes({super.key, required this.filtros, required this.builder});

  final SearchFilters filtros;
  final Widget Function(BuildContext context, LeituraDoMes? lido) builder;

  @override
  State<LerMes> createState() => _LerMesState();
}

class _LerMesState extends State<LerMes> {
  LeituraDoMes? _lido;
  List<Budget>? _orcamentos;

  /// A folha do Cashew muda os filtros no mesmo objeto: só o texto diz se mudou.
  String? _filtrosLidos;
  late final StreamSubscription<void> _leituraOrcamentos;
  final _leituras = <StreamSubscription<void>>[];

  @override
  void initState() {
    super.initState();
    _leituraOrcamentos =
        database.watchAllBudgets(hideArchived: true).listen((lista) {
      _orcamentos = lista;
      _ler();
    });
    mesDoPainel.addListener(_ler);
  }

  @override
  void didUpdateWidget(LerMes antes) {
    super.didUpdateWidget(antes);
    if (widget.filtros.getFilterString() != _filtrosLidos) _ler();
  }

  @override
  void dispose() {
    mesDoPainel.removeListener(_ler);
    _leituraOrcamentos.cancel();
    _parar();
    super.dispose();
  }

  void _parar() {
    for (final leitura in _leituras) {
      leitura.cancel();
    }
    _leituras.clear();
  }

  void _ler() {
    final orcamentos = _orcamentos;
    if (orcamentos == null) return;
    _parar();
    _filtrosLidos = widget.filtros.getFilterString();
    final geral = orcamentoGeral(orcamentos);
    final periodo = periodoDoPainel(geral, mesDoPainel.value);
    List<TransactionWithCategory>? todas;
    Set<String>? noOrcamento = geral == null ? const {} : null;
    void mostrar() {
      if (todas == null || noOrcamento == null) return;
      setState(() => _lido = LeituraDoMes(
            periodo: periodo,
            temOrcamento: geral != null,
            lista: todas!,
            noOrcamento: noOrcamento!,
          ));
    }

    _leituras
        .add(transacoesDe(periodo, filtros: widget.filtros).listen((lista) {
      todas = lista;
      mostrar();
    }));
    if (geral != null) {
      _leituras.add(transacoesDe(periodo, o: geral).listen((lista) {
        // A tirada à mão do orçamento volta do Cashew como não paga.
        noOrcamento = {
          for (final x in lista)
            if (x.transaction.paid) x.transaction.transactionPk
        };
        mostrar();
      }));
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _lido);
}

/// Dentro dele, a lista do Cashew mostra as linhas do Painel.
class OQueConta extends InheritedWidget {
  const OQueConta(
    this.lido, {
    super.key,
    this.so,
    this.pendentes = const {},
    required super.child,
  });

  final LeituraDoMes lido;

  /// Só estas aparecem na lista; nulo mostra todas.
  final Set<String>? so;

  /// As que esperam no Validar, pela chave da transação.
  final Map<String, Pendente> pendentes;

  static OQueConta? de(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OQueConta>();

  /// O gasto do dia que conta no mês; sem gasto, o que entrou.
  String totalDoDia(BuildContext context, Iterable<Transaction> dia) {
    final carteiras = Provider.of<AllWallets>(context);
    double soma(Destino d) => lido.soma(d, carteiras, entre: dia);
    final gasto = soma(Destino.noOrcamento) + soma(Destino.fora);
    if (gasto >= 0.005) return dinheiro(context, gasto);
    // O que abateu mais do que se gastou no dia entra como recebido.
    final entrou = soma(Destino.entrou) - gasto;
    return entrou >= 0.005 ? '+${dinheiro(context, entrou)}' : '';
  }

  @override
  bool updateShouldNotify(OQueConta antes) =>
      lido != antes.lido ||
      !setEquals(so, antes.so) ||
      !mapEquals(pendentes, antes.pendentes);
}

/// A cor do que espera no Validar.
Color corDeValidar(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF5B9DFF)
        : const Color(0xFF1F6FEB);

/// As linhas de um dia dentro de um cartão, separadas por um fio.
class CartaoDoDia extends StatelessWidget {
  const CartaoDoDia(this.linhas, {super.key});

  final List<Widget> linhas;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: margem - 8),
      padding: const EdgeInsets.symmetric(vertical: 4),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: corDoCartao(context),
        borderRadius: BorderRadius.circular(raioBloco + 2),
      ),
      child: Column(children: [
        for (final (i, linha) in linhas.indexed) ...[
          if (i > 0)
            Divider(
                height: 1,
                thickness: 1,
                indent: 63,
                endIndent: 14,
                color: t.trilho.withOpacity(0.55)),
          linha,
        ],
      ]),
    );
  }
}

/// O fundo do cartão do dia: um degrau acima do fundo, mais discreto que os blocos.
Color corDoCartao(BuildContext context) {
  final t = Tons.of(context);
  return Color.alphaBlend(t.sup.withOpacity(0.6), t.fundo);
}

/// A linha da transação: só marca o que não entra no orçamento.
class LinhaDaTransacao extends StatelessWidget {
  const LinhaDaTransacao(
    this.transacao, {
    super.key,
    required this.destino,
    required this.motivo,
    this.categoria,
    this.subcategoria,
    required this.antes,
    required this.acao,
  });

  final Transaction transacao;

  /// Nulo enquanto a leitura nova não chega.
  final Destino? destino;

  /// Ver [LeituraDoMes.motivo].
  final String motivo;
  final TransactionCategory? categoria, subcategoria;

  /// A caixa de seleção e o botão de pagar ou receber do Cashew.
  final Widget antes, acao;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    final naoConta = destino == Destino.naoConta;
    final (nome, como) = nomeDaCompra(transacao.name);
    final daCategoria = subcategoria?.name ?? categoria?.name;
    final entrou = transacao.income || ehAbatimento(transacao);
    final valor =
        '${entrou ? '+' : ''}${dinheiro(context, naPrincipal(transacao, Provider.of<AllWallets>(context)).abs())}';
    final titulo = nome.isEmpty ? daCategoria ?? '' : nome;
    final pendente = OQueConta.de(context)?.pendentes[transacao.transactionPk];
    // A que ainda espera no Validar fica inteira, para dar para classificar.
    if (naoConta && pendente == null) {
      // O que não conta fica numa linha fina: está ali para conferir, não para ler.
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(children: [
          antes,
          SizedBox(
            width: _ladoDoIcone,
            child: Center(
              child: Opacity(
                opacity: 0.45,
                child: IconeCategoria(categoria,
                    tamanho: 14, circulo: true, canto: 9),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: titulo),
                TextSpan(
                  // O motivo já diz por que não conta; sem ele, o nome do grupo.
                  text: '  ${motivo.isNotEmpty ? motivo : destino!.nome}',
                  style: const TextStyle(fontSize: 12),
                ),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: letra(context, tamanho: 13.5, cor: t.fraco),
            ),
          ),
          // Pagar ou pular continua à mão, sem engrossar a linha.
          Align(
            widthFactor: 0.7,
            heightFactor: 0.7,
            child: Transform.scale(scale: 0.7, child: acao),
          ),
          const SizedBox(width: 10),
          Text(
            valor,
            style: letra(context, tamanho: 13.5, cor: t.fraco).copyWith(
                decoration: TextDecoration.lineThrough,
                decorationColor: t.fraco),
          ),
        ]),
      );
    }
    final detalhe = [
      // Na que espera, a categoria vai no botão de trocar.
      if (pendente == null && nome.isNotEmpty && daCategoria != null)
        daCategoria,
      if (como != null) como,
    ].join(' · ');
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 58),
      child: Row(children: [
        antes,
        Stack(clipBehavior: Clip.none, children: [
          IconeCategoria(categoria, tamanho: 22, circulo: true, canto: 13),
          if (pendente != null)
            PositionedDirectional(
              top: -2,
              end: -2,
              child: Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: corDeValidar(context),
                  border: Border.all(color: corDoCartao(context), width: 2),
                ),
              ),
            ),
        ]),
        acao,
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Letra(titulo),
              if (pendente != null)
                BotaoTrocarCategoria(pendente, detalhe: detalhe)
              else if (detalhe.isNotEmpty)
                Letra(detalhe, tamanho: 12.5, fraca: true),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              valor,
              style: letra(context,
                  tamanho: 15, forte: true, cor: entrou ? t.receita : null),
            ),
            if (destino == Destino.fora)
              Letra(destino!.nome,
                  tamanho: 11.5, forte: true, cor: destino!.cor(context)),
          ],
        ),
      ]),
    );
  }
}

const _ladoDoIcone = 22 * 1.75;
