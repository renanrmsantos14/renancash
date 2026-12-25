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
});

/// O empréstimo sugerido e, se houver exemplo no mesmo sentido (emprestei ou recebi), a categoria usada nele.
typedef SugestaoDeDivida = ({
  String emprestimo,
  String? categoria,
  String? subcategoria,
});

/// Para cada transação de [pendentes] sem empréstimo: o empréstimo a que o usuário ligou, por último, outra transação
/// da mesma pessoa. O app só repete o que ele já fez; quem nunca foi ligado a um empréstimo não gera sugestão.
///
/// `contrapartes`: nome de quem pagou ou recebeu, por id do banco. `emprestimos`: os que ainda existem e estão abertos.
Map<String, SugestaoDeDivida> sugerirDividas({
  required Iterable<Importada> importadas,
  required Map<String, String> contrapartes,
  required Iterable<TransacaoParaDivida> locais,
  required Set<String> emprestimos,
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
      if (emprestimos.contains(t.emprestimo) && pessoaDe[t.chave] != null) t,
  ]..sort((a, b) => a.data.compareTo(b.data));
  final emprestimoDe = <String, String>{};
  final exemplo = <(String, bool), TransacaoParaDivida>{};
  for (final t in ensinadas) {
    final pessoa = pessoaDe[t.chave]!;
    emprestimoDe[pessoa] = t.emprestimo!;
    exemplo[(pessoa, t.centavos < 0)] = t;
  }
  final sugestoes = <String, SugestaoDeDivida>{};
  for (final t in locais) {
    final emprestimo = emprestimoDe[pessoaDe[t.chave]];
    if (!pendentes.contains(t.chave) ||
        t.emprestimo != null ||
        emprestimo == null) {
      continue;
    }
    final igual = exemplo[(pessoaDe[t.chave]!, t.centavos < 0)];
    final vale = igual != null &&
        igual.emprestimo == emprestimo &&
        igual.categoria != categoriaAClassificar &&
        igual.categoria != categoriaNaoSei;
    sugestoes[t.chave] = (
      emprestimo: emprestimo,
      categoria: vale ? igual.categoria : null,
      subcategoria: vale ? igual.subcategoria : null,
    );
  }
  return sugestoes;
}
