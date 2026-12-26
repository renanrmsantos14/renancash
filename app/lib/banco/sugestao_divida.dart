import 'package:banco_nucleo/banco_nucleo.dart';

/// Uma transação do banco no app, só com o que a sugestão de dívida olha.
typedef TransacaoParaDivida = ({
  String chave,
  int centavos,

  /// `AAAA-MM-DD`.
  String data,
  String categoria,
  String? subcategoria,

  /// Empréstimo a que o usuário a ligou.
  String? emprestimo,

  /// Carteira do app em que ela está.
  String carteira,
});

/// O empréstimo sugerido e, se houver exemplo no mesmo sentido (emprestei ou recebi), a categoria usada nele.
typedef SugestaoDeDivida = ({
  String emprestimo,
  String? categoria,
  String? subcategoria,
});

/// Para cada transação de [pendentes] sem empréstimo, o empréstimo provável. É só sugestão: quem confirma é o usuário.
/// Vale a primeira regra que der resposta:
///
/// 1. a pessoa: o empréstimo a que ele ligou, por último, outra transação da mesma pessoa;
/// 2. o nome: o único empréstimo aberto cujo nome está inteiro no nome da pessoa ("Maria" em "Maria Exemplo");
/// 3. a conta: o empréstimo de quase tudo o que ele já validou naquela carteira (a conta que é de outra pessoa).
///
/// `contrapartes`: nome de quem pagou ou recebeu, por id do banco. `emprestimos`: nome dos que ainda existem e estão
/// abertos, por chave.
Map<String, SugestaoDeDivida> sugerirDividas({
  required Iterable<Importada> importadas,
  required Map<String, String> contrapartes,
  required Iterable<TransacaoParaDivida> locais,
  required Map<String, String> emprestimos,
  required Set<String> pendentes,
}) {
  final pessoaDe = <String, String>{};
  for (final i in importadas) {
    for (final v in i.vinculos) {
      final nome = normalizar(contrapartes[v.id] ?? '');
      if (nome.isNotEmpty) pessoaDe[i.chave] = nome;
    }
  }
  final ensinadas = [
    for (final t in locais)
      if (emprestimos.containsKey(t.emprestimo)) t,
  ]..sort((a, b) => a.data.compareTo(b.data));
  final daPessoa = <String, String>{};
  final exemploDaPessoa = <(String, bool), TransacaoParaDivida>{};
  final exemploDoEmprestimo = <(String, bool), TransacaoParaDivida>{};
  for (final t in ensinadas) {
    exemploDoEmprestimo[(t.emprestimo!, t.centavos < 0)] = t;
    final pessoa = pessoaDe[t.chave];
    if (pessoa == null) continue;
    daPessoa[pessoa] = t.emprestimo!;
    exemploDaPessoa[(pessoa, t.centavos < 0)] = t;
  }
  final daCarteira = _emprestimoDeCadaCarteira(
    [
      for (final t in locais)
        if (!pendentes.contains(t.chave)) t,
    ],
    emprestimos.keys.toSet(),
  );
  final palavras = {
    for (final e in emprestimos.entries)
      e.key: normalizar(e.value).split(' ').toSet()..remove(''),
  };
  String? peloNome(String? pessoa) {
    if (pessoa == null) return null;
    final dela = pessoa.split(' ').toSet();
    final batem = [
      for (final e in palavras.entries)
        if (e.value.join().length >= minimoDeLetrasNoNome &&
            dela.containsAll(e.value))
          e.key,
    ];
    return batem.length == 1 ? batem.single : null;
  }

  bool serve(TransacaoParaDivida? t, String emprestimo) =>
      t != null &&
      t.emprestimo == emprestimo &&
      t.categoria != categoriaAClassificar &&
      t.categoria != categoriaNaoSei;

  final sugestoes = <String, SugestaoDeDivida>{};
  for (final t in locais) {
    if (!pendentes.contains(t.chave) || t.emprestimo != null) continue;
    final pessoa = pessoaDe[t.chave];
    final emprestimo =
        daPessoa[pessoa] ?? peloNome(pessoa) ?? daCarteira[t.carteira];
    if (emprestimo == null) continue;
    final saiu = t.centavos < 0;
    final exemplo = [
      if (pessoa != null) exemploDaPessoa[(pessoa, saiu)],
      // Sem exemplo da pessoa (a regra foi a conta ou o nome), vale o último do próprio empréstimo.
      if (daPessoa[pessoa] == null) exemploDoEmprestimo[(emprestimo, saiu)],
    ].where((e) => serve(e, emprestimo)).firstOrNull;
    sugestoes[t.chave] = (
      emprestimo: emprestimo,
      categoria: exemplo?.categoria,
      subcategoria: exemplo?.subcategoria,
    );
  }
  return sugestoes;
}

/// Nome de empréstimo mais curto que isto não entra na regra do nome: "Zé" bateria com gente demais.
const minimoDeLetrasNoNome = 3;

/// A carteira é "de alguém" quando ao menos três e mais da metade das transações já validadas nela estão no mesmo
/// empréstimo. Na conta do dia a dia quase nada é empréstimo, e ela fica de fora.
Map<String, String> _emprestimoDeCadaCarteira(
    List<TransacaoParaDivida> validadas, Set<String> abertos) {
  final total = <String, int>{};
  final ligadas = <String, Map<String, int>>{};
  for (final t in validadas) {
    total[t.carteira] = (total[t.carteira] ?? 0) + 1;
    final e = t.emprestimo;
    if (e == null || !abertos.contains(e)) continue;
    final dela = ligadas.putIfAbsent(t.carteira, () => {});
    dela[e] = (dela[e] ?? 0) + 1;
  }
  return {
    for (final c in ligadas.entries)
      for (final e in c.value.entries)
        if (e.value >= 3 && e.value * 2 > total[c.key]!) c.key: e.key,
  };
}
