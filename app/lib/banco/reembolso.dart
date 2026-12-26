/// Pix que não é gasto nem ganho. "Não conta": vai para o ajuste de saldo do Cashew, fora de entrada, saída e
/// orçamento. "Abater": o que alguém devolveu entra no gasto escolhido, na categoria dele, e o gasto passa a custar só a
/// parte do usuário. O saldo da conta não muda em nenhum dos dois, e nada é marcado sem o usuário escolher.
library;

import 'package:banco_nucleo/banco_nucleo.dart';
import 'package:budget/banco/cashew.dart';
import 'package:budget/banco/cliente.dart' show FalhaBanco;
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:drift/drift.dart';

/// Até quantos dias antes do Pix um gasto aparece para ser abatido.
const diasParaAbater = 60;

/// Até quantos dias separam um Pix da devolução dele.
const diasParaDevolver = 7;

/// O recebido que abate um gasto fica como despesa positiva, ligado a ele: as somas do Cashew por categoria, por
/// orçamento e de despesas já descontam.
bool ehAbatimento(Transaction t) =>
    t.pairedTransactionFk != null && !t.income && t.amount > 0;

/// O saldo que o app lançou ao ligar a conta do banco.
bool ehSaldoInicial(Transaction t) =>
    t.transactionPk.startsWith('mb:saldo-inicial:');

/// Empréstimo, conta a pagar, saldo inicial e transferência entre contas têm regra própria.
bool podeSerReembolso(Transaction t) =>
    t.paid &&
    t.type == null &&
    t.objectiveLoanFk == null &&
    !ehSaldoInicial(t) &&
    (t.categoryFk != categoriaAjuste || t.pairedTransactionFk == null);

/// Entra na despesa nas somas do Cashew e do Painel.
bool _somaComoGasto(Transaction t) =>
    !t.income &&
    t.amount < 0 &&
    t.paid &&
    t.type != TransactionSpecialType.credit &&
    t.type != TransactionSpecialType.debt &&
    t.objectiveLoanFk == null &&
    t.categoryFk != categoriaAjuste;

/// Um gasto e quanto dele já voltou.
class Gasto {
  const Gasto(this.transacao, this.voltou);

  final Transaction transacao;
  final double voltou;

  double get custou => transacao.amount.abs() - voltou;
}

int _centavos(double valor) => (valor.abs() * 100).round();

Future<List<Transaction>> _ler(
        Expression<bool> Function($TransactionsTable t) quais) =>
    (database.select(database.transactions)..where(quais)).get();

Future<Map<String, String?>> _moedas() async => {
      for (final w in await database.getAllWallets()) w.walletPk: w.currency,
    };

Future<void> _gravar(Transaction t) =>
    database.createOrUpdateTransaction(t, updateSharedEntry: false)!;

Expression<bool> _abate($TransactionsTable t) =>
    t.pairedTransactionFk.isNotNull() &
    t.income.equals(false) &
    t.amount.isBiggerThanValue(0);

Future<List<Transaction>> abatimentosDe(String gasto) =>
    _ler((t) => _abate(t) & t.pairedTransactionFk.equals(gasto));

/// Avisa a cada mudança nas transações, por qualquer tela, enquanto houver abatimento para acertar.
Stream<void> mudouComAbatimento() =>
    (database.select(database.transactions)..where(_abate))
        .watch()
        .where((abatimentos) => abatimentos.isNotEmpty);

/// Um dos lados de uma transferência do Cashew: só o segundo guarda o par.
Future<bool> ehTransferencia(Transaction t) async =>
    t.categoryFk == categoriaAjuste &&
    (t.pairedTransactionFk != null ||
        (await _ler((o) =>
                o.categoryFk.equals(categoriaAjuste) &
                o.pairedTransactionFk.equals(t.transactionPk)))
            .isNotEmpty);

/// O gasto que este recebido abate.
Future<Transaction?> gastoAbatidoPor(Transaction t) async => ehAbatimento(t)
    ? database.tryGetTransactionFromPk(t.pairedTransactionFk!)
    : null;

/// Os gastos que cabem no valor recebido: pagos, na mesma moeda e com o bastante ainda por voltar. Antes os que ele
/// divide certo (tudo, metade, um terço…); entre iguais, o mais novo.
Future<List<Gasto>> gastosParaAbater(Transaction recebido) async {
  final moedas = await _moedas();
  final abatido = <String, double>{};
  for (final t in await _ler(_abate)) {
    if (t.transactionPk == recebido.transactionPk) continue;
    abatido.update(t.pairedTransactionFk!, (v) => v + t.amount,
        ifAbsent: () => t.amount);
  }
  final linhas = await _ler((t) => t.dateCreated.isBetweenValues(
      recebido.dateCreated.justDay(dayOffset: -diasParaAbater),
      recebido.dateCreated.justDay(dayOffset: 1)));
  final alvo = _centavos(recebido.amount);
  final gastos = [
    for (final t in linhas)
      if (_somaComoGasto(t) && moedas[t.walletFk] == moedas[recebido.walletFk])
        Gasto(t, abatido[t.transactionPk] ?? 0),
  ].where((g) => _centavos(g.custou) >= alvo).toList();
  bool certo(Gasto g) {
    if (_centavos(g.custou) == alvo) return true;
    final total = _centavos(g.transacao.amount);
    // A divisão arredonda: um centavo de folga por parte.
    return [1, 2, 3, 4, 5, 6].any((n) => (alvo * n - total).abs() < n);
  }

  return gastos
    ..sort((a, b) {
      final (ca, cb) = (certo(a), certo(b));
      if (ca != cb) return ca ? -1 : 1;
      return b.transacao.dateCreated.compareTo(a.transacao.dateCreated);
    });
}

/// O outro lado de um Pix devolvido: mesmo valor, sentido contrário, poucos dias de distância e, quando o banco diz os
/// dois nomes, a mesma pessoa. Só sugestão. `pessoas`: nome por transação.
Future<Transaction?> devolucaoDe(
    Transaction t, Map<String, String> pessoas) async {
  if (ehAbatimento(t)) return null;
  final moedas = await _moedas();
  final pessoa = pessoas[t.transactionPk];
  bool mesma(Transaction o) => pessoas[o.transactionPk] == pessoa;
  final linhas = await _ler((o) =>
      o.income.equals(!t.income) &
      o.paid.equals(true) &
      o.type.isNull() &
      o.objectiveLoanFk.isNull() &
      o.categoryFk.equals(categoriaAjuste).not() &
      o.dateCreated.isBetweenValues(
          t.dateCreated.justDay(dayOffset: -diasParaDevolver),
          t.dateCreated.justDay(dayOffset: diasParaDevolver + 1)));
  final pares = [
    for (final o in linhas)
      if (_centavos(o.amount) == _centavos(t.amount) &&
          !ehAbatimento(o) &&
          moedas[o.walletFk] == moedas[t.walletFk] &&
          (pessoa == null || pessoas[o.transactionPk] == null || mesma(o)))
        o,
  ]..sort((a, b) {
      if (pessoa != null && mesma(a) != mesma(b)) return mesma(a) ? -1 : 1;
      Duration longe(Transaction o) =>
          o.dateCreated.difference(t.dateCreated).abs();
      return longe(a).compareTo(longe(b));
    });
  return pares.firstOrNull;
}

Future<Transaction> _existente(String chave) async =>
    await database.tryGetTransactionFromPk(chave) ??
    (throw const FalhaBanco('A transação não existe mais.'));

/// Um minuto do dia sem outro ajuste de saldo. O Cashew trata como transferência dois ajustes de sentido contrário no
/// mesmo minuto, e o que vem do banco entra todo ao meio-dia: apagar um Pix ofereceria apagar junto a fatura do dia.
Future<DateTime> _minutoLivre(Transaction t) async {
  final hora = t.dateCreated;
  final ocupados = {
    for (final o in await _ler((o) =>
        o.categoryFk.equals(categoriaAjuste) &
        o.transactionPk.equals(t.transactionPk).not() &
        o.dateCreated.isBetweenValues(
            DateTime(hora.year, hora.month, hora.day, hora.hour),
            DateTime(hora.year, hora.month, hora.day, hora.hour, 59, 59))))
      o.dateCreated.minute,
    // O minuto em que o importador ainda pode lançar outro.
    if (t.transactionPk.startsWith(prefixoBanco)) 0,
  };
  for (var i = 0; i < 60; i++) {
    final minuto = (hora.minute + i) % 60;
    if (!ocupados.contains(minuto)) return hora.copyWith(minute: minuto);
  }
  return hora;
}

Future<void> gravarNaoConta(String chave) async {
  await garantirCategorias();
  final t = await _existente(chave);
  // O que o abatimento herdou do gasto sai com ele: a meta soma até o que não conta.
  final herdou = ehAbatimento(t);
  await _gravar(t.copyWith(
    dateCreated: await _minutoLivre(t),
    income: t.amount > 0,
    pairedTransactionFk: const Value(null),
    categoryFk: categoriaAjuste,
    subCategoryFk: const Value(null),
    objectiveFk: herdou ? const Value(null) : const Value.absent(),
    sharedReferenceBudgetPk: herdou ? const Value(null) : const Value.absent(),
    budgetFksExclude: herdou ? const Value(null) : const Value.absent(),
  ));
}

Future<void> gravarAbatimento(String chave, String gasto) async {
  final recebido = await _existente(chave);
  if (recebido.amount <= 0 || !podeSerReembolso(recebido)) {
    throw const FalhaBanco('Só um valor recebido abate um gasto.');
  }
  final escolhido = (await gastosParaAbater(recebido))
      .where((g) => g.transacao.transactionPk == gasto)
      .firstOrNull;
  if (escolhido == null) {
    throw const FalhaBanco('Esse gasto mudou. Escolha de novo.');
  }
  await _gravar(_como(escolhido.transacao, recebido));
}

/// O abatimento acompanha o gasto em tudo o que decide onde ele soma.
Transaction _como(Transaction gasto, Transaction recebido) => recebido.copyWith(
      income: false,
      pairedTransactionFk: Value(gasto.transactionPk),
      categoryFk: gasto.categoryFk,
      subCategoryFk: Value(gasto.subCategoryFk),
      objectiveFk: Value(gasto.objectiveFk),
      sharedReferenceBudgetPk: Value(gasto.sharedReferenceBudgetPk),
      budgetFksExclude: Value(gasto.budgetFksExclude),
    );

/// O recebido como dinheiro que entrou, sem categoria nem o que herdou do gasto.
Transaction _comoRecebido(Transaction t) => t.copyWith(
      income: t.amount > 0,
      pairedTransactionFk: const Value(null),
      categoryFk: categoriaAClassificar,
      subCategoryFk: const Value(null),
      objectiveFk: const Value(null),
      sharedReferenceBudgetPk: const Value(null),
      budgetFksExclude: const Value(null),
    );

/// Para duplicar: a cópia de um abatimento não desconta o gasto de novo.
Transaction semVinculo(Transaction t) => ehAbatimento(t) ? _comoRecebido(t) : t;

/// Volta a contar, sem categoria.
Future<void> gravarQueConta(String chave) async {
  await garantirCategorias();
  await _gravar(_comoRecebido(await _existente(chave)));
}

/// Depois de mexer num gasto pelas telas do Cashew: os abatimentos dele mudam junto; se ele saiu, deixou de ser gasto
/// ou não os comporta mais, voltam a contar sozinhos. Devolve as chaves destes.
Future<Set<String>> acertarAbatimentos() async {
  final abatimentos = await _ler(_abate);
  if (abatimentos.isEmpty) return const {};
  // O mais antigo tem a vez quando não cabem todos.
  abatimentos.sort((a, b) {
    final porData = a.dateCreated.compareTo(b.dateCreated);
    return porData != 0 ? porData : a.transactionPk.compareTo(b.transactionPk);
  });
  final moedas = await _moedas();
  final soltos = <String>{};
  final voltou = <String, int>{};
  for (final t in abatimentos) {
    final gasto = await gastoAbatidoPor(t);
    final total = (voltou[t.pairedTransactionFk!] ?? 0) + _centavos(t.amount);
    if (gasto == null ||
        !_somaComoGasto(gasto) ||
        moedas[gasto.walletFk] != moedas[t.walletFk] ||
        total > _centavos(gasto.amount)) {
      await gravarQueConta(t.transactionPk);
      soltos.add(t.transactionPk);
      continue;
    }
    voltou[gasto.transactionPk] = total;
    if (_como(gasto, t) case final certo when certo != t) {
      await _gravar(certo);
    }
  }
  return soltos;
}
