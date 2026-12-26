/// Escolher que uma transação não conta, ou qual gasto um recebido abate: em Validar e na edição.
library;

import 'dart:async';

import 'package:banco_nucleo/banco_nucleo.dart' show categoriaAjuste;
import 'package:budget/banco/banco.dart';
import 'package:budget/banco/painel/barra.dart' show servicoDoBanco;
import 'package:budget/banco/painel/componentes.dart';
import 'package:budget/banco/painel/editar.dart';
import 'package:budget/banco/painel/pele.dart';
import 'package:budget/banco/reembolso.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart' show AddTransactionPage;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart' show RoutesToPopAfterDelete;
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:flutter/material.dart';

/// Verdadeiro quando gravou.
Future<bool> _deu(Future<String?> acao) async {
  final erro = await acao;
  if (erro != null) {
    openSnackbar(SnackbarMessage(title: 'Não deu certo', description: erro));
  }
  return erro == null;
}

String _nome(Transaction t) => t.name.isEmpty ? 'Sem nome' : t.name;

String _dia(Transaction t) => getWordedDateShort(t.dateCreated);

/// Marca que não conta. Achando a outra ponta do Pix, pergunta se ela também não.
Future<bool> marcarQueNaoConta(
    BuildContext context, ServicoBanco servico, Transaction t) async {
  final outra = await servico.devolucaoProvavel(t);
  String? par;
  if (outra != null) {
    if (!context.mounted) return false;
    final osDois = await openBottomSheet(
      context,
      PopupFramework(
        child: Column(children: [
          const _Pergunta('Um anula o outro?'),
          BlocoLista([
            for (final lado in [t, outra]) _Opcao(_nome(lado), de: lado),
          ]),
          const SizedBox(height: 14),
          Botao('Os dois não contam',
              principal: true, aoTocar: () => popRoute(context, true)),
          Botao('Só este', aoTocar: () => popRoute(context, false)),
        ]),
      ),
    );
    // Fechou sem escolher.
    if (osDois is! bool) return false;
    if (osDois) par = outra.transactionPk;
  }
  return _deu(servico.naoConta(t.transactionPk, par: par));
}

Future<bool> escolherGastoParaAbater(
    BuildContext context, ServicoBanco servico, Transaction recebido) async {
  final gastos = await gastosParaAbater(recebido);
  if (!context.mounted) return false;
  final escolhido = await openBottomSheet(
    context,
    PopupFramework(child: _Gastos(gastos, recebido)),
  );
  if (escolhido is! String) return false;
  return _deu(servico.abater(recebido.transactionPk, escolhido));
}

class _Gastos extends StatelessWidget {
  const _Gastos(this.gastos, this.recebido);

  final List<Gasto> gastos;
  final Transaction recebido;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Pergunta('De qual gasto?'),
          if (gastos.isEmpty)
            Letra(
                'Nenhum gasto de ${dinheiro(context, recebido.amount, simbolo: true)} ou mais nos $diasParaAbater dias antes.',
                fraca: true,
                linhas: 4),
          BlocoLista([
            for (final g in gastos)
              _Opcao(
                _nome(g.transacao),
                de: g.transacao,
                detalhe: g.voltou > 0
                    ? 'já voltaram ${dinheiro(context, g.voltou)}'
                    : null,
                aoTocar: () => popRoute(context, g.transacao.transactionPk),
              ),
          ]),
        ],
      );
}

/// O título do Cashew põe maiúscula em cada palavra.
class _Pergunta extends StatelessWidget {
  const _Pergunta(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Letra(texto, tamanho: 20, forte: true, linhas: 2),
        ),
      );
}

/// Nome e detalhe à esquerda, valor à direita.
class _Opcao extends StatelessWidget {
  const _Opcao(this.nome, {this.de, this.detalhe, this.aoTocar});

  final String nome;
  final Transaction? de;
  final String? detalhe;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
    final linha = [if (de case final t?) _dia(t), if (detalhe != null) detalhe]
        .join(' · ');
    return Semantics(
      button: aoTocar != null,
      child: Tappable(
        color: Colors.transparent,
        onTap: aoTocar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Letra(nome, linhas: 2),
                    if (linha.isNotEmpty)
                      Letra(linha, tamanho: 13, fraca: true, linhas: 2),
                  ],
                ),
              ),
              if (de case final t?) ...[
                const SizedBox(width: 12),
                Letra(
                  '${t.amount > 0 ? '+' : ''}${dinheiro(context, t.amount.abs())}',
                  forte: true,
                  cor: t.amount > 0 ? Tons.of(context).receita : null,
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// A linha "Reembolso" da edição: diz como a transação conta e deixa mudar.
class CampoReembolso extends StatefulWidget {
  const CampoReembolso(this.transacao, {super.key, required this.aoMarcar});

  final Transaction transacao;

  /// Salva o que mudou na página antes de marcar. Falso quando não salvou.
  final Future<bool> Function() aoMarcar;

  @override
  State<CampoReembolso> createState() => _CampoReembolsoState();
}

class _CampoReembolsoState extends State<CampoReembolso> {
  Transaction get t => widget.transacao;
  Transaction? _gasto;
  List<Transaction> _abatimentos = const [];
  bool _transferencia = false;

  bool get _naoConta => t.categoryFk == categoriaAjuste;
  double get _voltou => _abatimentos.fold(0, (soma, a) => soma + a.amount);

  @override
  void initState() {
    super.initState();
    unawaited(_ler());
  }

  Future<void> _ler() async {
    final gasto = await gastoAbatidoPor(t);
    final abatimentos = await abatimentosDe(t.transactionPk);
    final transferencia = await ehTransferencia(t);
    if (!mounted) return;
    setState(() {
      _gasto = gasto;
      _abatimentos = abatimentos;
      _transferencia = transferencia;
    });
  }

  /// Fecha a folha, salva a página, marca e volta. A ação recebe a transação como ficou salva.
  Future<void> _marcar(Future<bool> Function(Transaction salva) acao) async {
    popRoute(context);
    if (!await widget.aoMarcar()) return;
    final salva = await database.tryGetTransactionFromPk(t.transactionPk);
    if (!mounted || salva == null) return;
    if (!await acao(salva) || !mounted) return;
    popRoute(context);
  }

  Future<void> _verAbatimento(Transaction a) async {
    popRoute(context);
    await pushRoute(
      context,
      AddTransactionPage(
        transaction: a,
        routesToPopAfterDelete: RoutesToPopAfterDelete.One,
      ),
    );
    await _ler();
  }

  void _abrir() {
    final servico = servicoDoBanco;
    openBottomSheet(
      context,
      PopupFramework(
        title: 'Reembolso',
        child: BlocoLista([
          if (_naoConta || ehAbatimento(t))
            _Opcao(
              _naoConta ? 'Voltar a contar' : 'Parar de abater',
              detalhe: 'Volta para Validar, sem categoria',
              aoTocar: () =>
                  _marcar((t) => _deu(servico.voltarAContar(t.transactionPk))),
            ),
          for (final a in _abatimentos)
            _Opcao(_nome(a), de: a, aoTocar: () => _verAbatimento(a)),
          if (!_naoConta && _abatimentos.isEmpty)
            _Opcao(
              'Não conta',
              detalhe: 'Fora de entrada, saída e orçamento',
              aoTocar: () =>
                  _marcar((t) => marcarQueNaoConta(context, servico, t)),
            ),
          if (!_naoConta && t.amount > 0)
            _Opcao(
              ehAbatimento(t) ? 'Abater de outro gasto' : 'Abater de um gasto',
              detalhe: 'Desconta do que você pagou',
              aoTocar: () =>
                  _marcar((t) => escolherGastoParaAbater(context, servico, t)),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _transferencia
      ? const SizedBox.shrink()
      : Campo(
          'Reembolso',
          _naoConta
              ? 'Não conta'
              : _gasto != null
                  ? 'Abate ${_nome(_gasto!)}'
                  : _abatimentos.isEmpty
                      ? 'Não'
                      : 'Custou ${dinheiro(context, t.amount.abs() - _voltou)}',
          aoTocar: _abrir,
        );
}
