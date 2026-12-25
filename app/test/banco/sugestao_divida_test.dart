import 'package:banco_nucleo/banco_nucleo.dart';
import 'package:budget/banco/sugestao_divida.dart';
import 'package:flutter_test/flutter_test.dart';

Importada _importada(String id) => Importada(
      chave: 'mb:$id',
      carteira: 'mb:corrente',
      ondeEntrou: 'mb:corrente',
      lancado: const Conteudo(data: '2026-12-01', centavos: 0, descricao: ''),
      atual: const Conteudo(data: '2026-12-01', centavos: 0, descricao: ''),
      categoria: categoriaAClassificar,
      vinculos: [Vinculo(id: id, conta: 'corrente', noBanco: true)],
    );

TransacaoParaDivida _t(
  String id,
  int centavos, {
  String data = '2026-12-10',
  String categoria = categoriaAClassificar,
  String? subcategoria,
  String? emprestimo,
}) =>
    (
      chave: 'mb:$id',
      centavos: centavos,
      data: data,
      categoria: categoria,
      subcategoria: subcategoria,
      emprestimo: emprestimo,
    );

void main() {
  const nomes = {
    'a': 'João Exemplo',
    'b': 'JOAO  EXEMPLO',
    'c': 'Maria Exemplo',
    'd': 'joão exemplo',
    'e': 'Joao Exemplo',
  };
  Map<String, SugestaoDeDivida> sugerir(
    List<TransacaoParaDivida> locais, {
    Set<String> emprestimos = const {'pai', 'mae'},
    Set<String>? pendentes,
    Map<String, String> contrapartes = nomes,
  }) =>
      sugerirDividas(
        importadas: [for (final id in nomes.keys) _importada(id)],
        contrapartes: contrapartes,
        locais: locais,
        emprestimos: emprestimos,
        pendentes: pendentes ?? {for (final t in locais) t.chave},
      );

  test('mesma pessoa, com ou sem acento e maiúscula: sugere o empréstimo', () {
    final s = sugerir([
      _t('a', 5000, categoria: 'recebi', emprestimo: 'pai'),
      _t('b', 3000),
    ]);
    expect(s.keys, ['mb:b']);
    expect(s['mb:b'],
        (emprestimo: 'pai', categoria: 'recebi', subcategoria: null));
  });

  test('outra pessoa, ou ninguém ensinado: sem sugestão', () {
    expect(
        sugerir([
          _t('a', 5000, emprestimo: 'pai'),
          _t('c', 3000),
        ]),
        isEmpty);
    expect(sugerir([_t('a', 5000), _t('b', 3000)]), isEmpty);
  });

  test('sem nome de quem pagou: sem sugestão, mesmo com outra sem nome ligada',
      () {
    expect(
        sugerir(
          [_t('a', 5000, emprestimo: 'pai'), _t('b', 3000)],
          contrapartes: const {'a': ' ', 'b': ''},
        ),
        isEmpty);
  });

  test('a ligação mais recente vale', () {
    final s = sugerir([
      _t('a', 5000, data: '2026-12-05', emprestimo: 'pai'),
      _t('b', 5000, data: '2026-12-08', emprestimo: 'mae'),
      _t('d', 100),
    ]);
    expect(s['mb:d']!.emprestimo, 'mae');
  });

  test('empréstimo apagado ou arquivado não é sugerido', () {
    expect(
        sugerir(
          [_t('a', 5000, emprestimo: 'pai'), _t('b', 3000)],
          emprestimos: const {'mae'},
        ),
        isEmpty);
  });

  test('categoria vem só do exemplo no mesmo sentido e no mesmo empréstimo',
      () {
    final s = sugerir([
      _t('a', -5000,
          categoria: 'emprestimo', subcategoria: 'sub', emprestimo: 'pai'),
      _t('b', 3000),
      _t('d', -200),
    ]);
    expect(s['mb:b'], (emprestimo: 'pai', categoria: null, subcategoria: null));
    expect(s['mb:d'],
        (emprestimo: 'pai', categoria: 'emprestimo', subcategoria: 'sub'));

    final trocou = sugerir([
      _t('a', 5000, data: '2026-12-01', categoria: 'recebi', emprestimo: 'pai'),
      _t('b', -100, data: '2026-12-02', categoria: 'x', emprestimo: 'mae'),
      _t('d', 700),
    ]);
    expect(trocou['mb:d'],
        (emprestimo: 'mae', categoria: null, subcategoria: null));
  });

  test('exemplo sem categoria de verdade não vira categoria sugerida', () {
    for (final vazia in [categoriaAClassificar, categoriaNaoSei]) {
      final s = sugerir([
        _t('a', 5000, categoria: vazia, emprestimo: 'pai'),
        _t('b', 3000),
      ]);
      expect(s['mb:b']!.categoria, isNull);
    }
  });

  test('só para quem está na fila e ainda sem empréstimo', () {
    final s = sugerir(
      [
        _t('a', 5000, emprestimo: 'pai'),
        _t('b', 3000),
        _t('d', 3000, emprestimo: 'mae'),
        _t('e', 3000),
      ],
      pendentes: {'mb:a', 'mb:d', 'mb:e'},
    );
    expect(s.keys, ['mb:e']);
  });
}
