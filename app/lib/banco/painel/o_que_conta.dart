/// Transações: o que entra no orçamento do mês, o que está fora dele, o que entrou e o que não conta em nada.
library;

import 'dart:async';

import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/mes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/banco/reembolso.dart' show ehAbatimento;
import 'package:budget/database/tables.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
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

  IconData get desenho => switch (this) {
        noOrcamento => icone(Icons.pie_chart_outline, Icons.pie_chart_rounded),
        fora => icone(Icons.call_made_outlined, Icons.call_made_rounded),
        entrou => icone(Icons.south_west_outlined, Icons.south_west_rounded),
        naoConta => icone(Icons.block_outlined, Icons.block_rounded),
      };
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
      destinos[t.transactionPk] = !contaNoMes(t)
          ? Destino.naoConta
          : t.income
              ? Destino.entrou
              : !temOrcamento || noOrcamento.contains(t.transactionPk)
                  ? Destino.noOrcamento
                  : Destino.fora;
    }
  }

  final DateTimeRange periodo;
  final bool temOrcamento;
  final List<Transaction> lista;
  final destinos = <String, Destino>{};

  /// O primeiro lado de uma transferência: só o segundo guarda o par.
  late final _primeirosLados = {
    for (final t in lista)
      if (t.categoryFk == '0') t.pairedTransactionFk
  };

  String nome(Destino d) =>
      d == Destino.noOrcamento && !temOrcamento ? 'Saiu' : d.nome;

  /// Por que não conta; vazio quando conta ou o app não sabe dizer mais nada.
  String motivo(Transaction t) {
    if (destinos[t.transactionPk] != Destino.naoConta) return '';
    // Antes do pago: no Cashew, o empréstimo quitado fica como não pago.
    if (t.type == TransactionSpecialType.credit ||
        t.type == TransactionSpecialType.debt) return 'Empréstimo';
    if (!t.paid) return t.skipPaid ? 'Pulada' : 'Ainda não paga';
    if (t.categoryFk != '0') return 'Empréstimo';
    if (t.transactionPk.startsWith('mb:saldo-inicial:')) return 'Saldo inicial';
    return t.pairedTransactionFk != null ||
            _primeirosLados.contains(t.transactionPk)
        ? 'Entre contas'
        : '';
  }

  Iterable<Transaction> de(Destino d) =>
      lista.where((t) => destinos[t.transactionPk] == d);

  /// Na moeda principal.
  double soma(Destino d, AllWallets carteiras) => de(d).fold(
      0.0,
      (soma, t) =>
          soma +
          t.amount *
              amountRatioToPrimaryCurrencyGivenPk(carteiras, t.walletFk) *
              (t.income ? 1 : -1));
}

/// Lê o mês escolhido no Painel, no período do orçamento geral: a soma bate com a do Início.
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
    // A folha do Cashew muda os filtros no mesmo objeto: não dá para comparar.
    _ler();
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
            if (contaNoMes(x.transaction)) x.transaction.transactionPk
        };
        mostrar();
      }));
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _lido);
}

/// Os quatro totais; tocar num deles deixa só ele na lista, tocar de novo volta.
class BlocosDoMes extends StatelessWidget {
  const BlocosDoMes(this.lido,
      {super.key, required this.escolhido, required this.aoEscolher});

  final LeituraDoMes lido;
  final Destino? escolhido;
  final ValueChanged<Destino?> aoEscolher;

  @override
  Widget build(BuildContext context) {
    final carteiras = Provider.of<AllWallets>(context);
    Widget bloco(Destino d) {
      final quantas = lido.de(d).length;
      return Expanded(
        child: _Bloco(
          d,
          nome: lido.nome(d),
          // Misturar o que entrou com o que saiu não daria um total: diz quantas são.
          valor: d == Destino.naoConta
              ? '$quantas ${quantas == 1 ? 'transação' : 'transações'}'
              : semCentavos(context, lido.soma(d, carteiras)),
          marcado: d == escolhido,
          aoTocar: () => aoEscolher(d == escolhido ? null : d),
        ),
      );
    }

    Widget linha(List<Destino> dois) => IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            bloco(dois.first),
            const SizedBox(width: 8),
            bloco(dois.last),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: margem),
      child: Column(children: [
        if (lido.temOrcamento) ...[
          linha(const [Destino.noOrcamento, Destino.fora]),
          const SizedBox(height: 8),
          linha(const [Destino.entrou, Destino.naoConta]),
        ] else ...[
          linha(const [Destino.noOrcamento, Destino.entrou]),
          const SizedBox(height: 8),
          Row(children: [bloco(Destino.naoConta)]),
        ],
      ]),
    );
  }
}

class _Bloco extends StatelessWidget {
  const _Bloco(this.destino,
      {required this.nome,
      required this.valor,
      required this.marcado,
      required this.aoTocar});

  final Destino destino;
  final String nome, valor;
  final bool marcado;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) {
    final t = Tons.of(context);
    final cor = marcado ? t.fundo : destino.cor(context);
    return Semantics(
      button: true,
      selected: marcado,
      child: Bloco(
        cor: marcado ? t.texto : null,
        dentro: const EdgeInsetsDirectional.all(14),
        aoTocar: aoTocar,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(destino.desenho, size: 15, color: cor),
            const SizedBox(width: 6),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child:
                    Letra(nome, tamanho: 13, cor: marcado ? t.fundo : t.fraco),
              ),
            ),
          ]),
          const SizedBox(height: 5),
          Numero(valor, tamanho: 20, cor: cor),
        ]),
      ),
    );
  }
}

/// Dentro dele, a lista do Cashew mostra as linhas do Painel e só as do bloco escolhido.
class OQueConta extends InheritedWidget {
  const OQueConta(this.lido,
      {super.key, required this.escolhido, required super.child});

  final LeituraDoMes lido;
  final Destino? escolhido;

  static OQueConta? de(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OQueConta>();

  static List<TransactionWithCategory> filtrar(
      BuildContext context, List<TransactionWithCategory> lista) {
    final aqui = de(context);
    final escolhido = aqui?.escolhido;
    return escolhido == null
        ? lista
        : [
            for (final item in lista)
              if (aqui!.lido.destinos[item.transaction.transactionPk] ==
                  escolhido)
                item
          ];
  }

  @override
  bool updateShouldNotify(OQueConta antes) =>
      lido != antes.lido || escolhido != antes.escolhido;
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
    final valor = transacao.amount.abs() *
        amountRatioToPrimaryCurrencyGivenPk(
            Provider.of<AllWallets>(context), transacao.walletFk);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(children: [
        antes,
        Opacity(
          opacity: naoConta ? 0.45 : 1,
          child: IconeCategoria(categoria, tamanho: 21, circulo: true),
        ),
        acao,
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Letra(nome.isEmpty ? daCategoria ?? '' : nome, fraca: naoConta),
              Letra(
                [
                  // No ajuste de saldo, a categoria do Cashew só repetiria o selo.
                  if (nome.isNotEmpty &&
                      daCategoria != null &&
                      transacao.categoryFk != '0')
                    daCategoria,
                  if (como != null) como,
                ].join(' · '),
                tamanho: 12.5,
                fraca: true,
              ),
              if (destino == Destino.fora || naoConta)
                _Selo(
                  destino!,
                  [destino!.nome, if (motivo.isNotEmpty) motivo].join(' · '),
                ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '${entrou ? '+' : ''}${dinheiro(context, valor)}',
          style: letra(context,
                  tamanho: 15,
                  forte: true,
                  cor: naoConta
                      ? t.fraco
                      : entrou
                          ? t.receita
                          : null)
              .copyWith(
                  decoration: naoConta ? TextDecoration.lineThrough : null,
                  decorationColor: t.fraco),
        ),
      ]),
    );
  }
}

class _Selo extends StatelessWidget {
  const _Selo(this.destino, this.texto);

  final Destino destino;
  final String texto;

  @override
  Widget build(BuildContext context) {
    final cor = destino.cor(context);
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
          color: cor.withOpacity(0.16), borderRadius: BorderRadius.circular(6)),
      child: Letra(texto, tamanho: 11.5, forte: true, cor: cor),
    );
  }
}
