/// Busca: o período em um toque e quanto o resultado soma.
library;

import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/editar.dart' show Pilula;
import 'package:budget/banco/painel/mes.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class ResumoDaBusca extends StatefulWidget {
  const ResumoDaBusca({super.key, required this.filtros, required this.mudou});

  final SearchFilters filtros;

  /// Trocou o período: a página grava e refaz a lista.
  final VoidCallback mudou;

  @override
  State<ResumoDaBusca> createState() => _ResumoDaBuscaState();
}

class _ResumoDaBuscaState extends State<ResumoDaBusca> {
  String? _lidos;
  late Stream<List<TransactionWithCategory>> _resultado;

  /// Os filtros mudam por dentro: a consulta só é refeita quando o texto deles muda.
  Stream<List<TransactionWithCategory>> _ler() {
    final agora = widget.filtros.getFilterString();
    if (agora != _lidos) {
      _lidos = agora;
      _resultado = transacoesDe(null, filtros: widget.filtros);
    }
    return _resultado;
  }

  @override
  Widget build(BuildContext context) {
    final hoje = DateTime.now();
    final periodos = <(String, DateTimeRange?)>[
      (
        'Este ano',
        DateTimeRange(
            start: DateTime(hoje.year), end: DateTime(hoje.year, 12, 31))
      ),
      (nomeDoMes(hoje), periodoDoMes(hoje)),
      ('Tudo', null),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(margem, 0, margem, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (nome, periodo) in periodos)
            Pilula(
              nome,
              marcada: widget.filtros.dateTimeRange == periodo,
              baixa: true,
              aoTocar: () {
                widget.filtros.dateTimeRange = periodo;
                widget.mudou();
              },
            ),
        ]),
        // Sem busca nem filtro o total seria o de tudo o que existe: não diz nada.
        // Texto apagado volta como "", que o Cashew não trata como vazio.
        if ((widget.filtros.searchQuery ?? '').trim().isNotEmpty ||
            !widget.filtros
                .isClear(ignoreDateTimeRange: true, ignoreSearchQuery: true))
          StreamBuilder(
            stream: _ler(),
            builder: (context, lido) {
              final lista = lido.data;
              if (lista == null || lista.isEmpty) return const SizedBox();
              final carteiras = Provider.of<AllWallets>(context);
              final resumo = ResumoMes(lista, carteiras);
              final total = resumo.entrou - resumo.saiu;
              final contam =
                  lista.where((item) => contaNoMes(item.transaction)).length;
              String valor(double v) =>
                  '${v > 0.005 ? '+' : ''}${dinheiro(context, v.abs())}';
              return Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Bloco(
                  dentro: const EdgeInsetsDirectional.symmetric(
                      horizontal: 16, vertical: 14),
                  child: Row(children: [
                    _Numero('Total', valor(total),
                        cor: total > 0.005 ? Tons.of(context).receita : null),
                    _Numero('Transações', '${lista.length}'),
                    _Numero('Média', contam == 0 ? '–' : valor(total / contam)),
                  ]),
                ),
              );
            },
          ),
      ]),
    );
  }
}

class _Numero extends StatelessWidget {
  const _Numero(this.rotulo, this.valor, {this.cor});

  final String rotulo, valor;
  final Color? cor;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Letra(rotulo, tamanho: 12, fraca: true),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Letra(valor, tamanho: 16, forte: true, cor: cor),
          ),
        ]),
      );
}
