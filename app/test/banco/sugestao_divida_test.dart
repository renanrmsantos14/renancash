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
  String carteira = 'mb:corrente',
}) =>
    (
      chave: 'mb:$id',
      centavos: centavos,
      data: data,
      categoria: categoria,
      subcategoria: subcategoria,
      emprestimo: emprestimo,
      carteira: carteira,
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
    Map<String, String> emprestimos = const {'pai': 'Pai', 'mae': 'Mãe'},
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
          emprestimos: const {'mae': 'Mãe'},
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

  group('a conta que é de outra pessoa', () {
    // 'x', 'y', 'z' e 'w' não têm nome de pessoa: só a carteira diz de quem são.
    test('quase tudo validado nela é do mesmo empréstimo: sugere', () {
      final s = sugerir(
        [
          _t('x', -5000,
              carteira: 'mb:pai', categoria: 'paguei', emprestimo: 'pai'),
          _t('y', 9000, carteira: 'mb:pai', emprestimo: 'pai'),
          _t('v', 1200, carteira: 'mb:pai', emprestimo: 'pai'),
          _t('z', -700, carteira: 'mb:pai'),
          _t('w', -300),
        ],
        pendentes: {'mb:z', 'mb:w'},
      );
      expect(s.keys, ['mb:z']);
      expect(s['mb:z'],
          (emprestimo: 'pai', categoria: 'paguei', subcategoria: null));
    });

    test('uma só validada não basta', () {
      expect(
          sugerir(
            [
              _t('x', -5000, carteira: 'mb:pai', emprestimo: 'pai'),
              _t('z', -700, carteira: 'mb:pai'),
            ],
            pendentes: {'mb:z'},
          ),
          isEmpty);
    });

    test('na conta do dia a dia, onde a maioria não é empréstimo, não sugere',
        () {
      expect(
          sugerir(
            [
              _t('x', -5000, emprestimo: 'pai'),
              _t('y', -5000, emprestimo: 'pai'),
              _t('w', -100),
              _t('v', -100),
              _t('z', -700),
            ],
            pendentes: {'mb:z'},
          ),
          isEmpty);
    });

    test('a pessoa vale mais que a conta', () {
      final s = sugerir(
        [
          _t('x', -5000, carteira: 'mb:pai', emprestimo: 'pai'),
          _t('y', 9000, carteira: 'mb:pai', emprestimo: 'pai'),
          _t('a', 100, emprestimo: 'mae'),
          _t('b', 3000, carteira: 'mb:pai'),
        ],
        pendentes: {'mb:b'},
      );
      expect(s['mb:b']!.emprestimo, 'mae');
    });
  });

  group('o nome do empréstimo no nome da pessoa', () {
    test('bate inteiro, sem acento nem caixa: sugere', () {
      final s = sugerir([_t('c', 3000)],
          emprestimos: const {'m': 'maria', 'pai': 'Pai'});
      expect(s['mb:c']!.emprestimo, 'm');
    });

    test('dois empréstimos batem: não escolhe', () {
      expect(
          sugerir([_t('c', 3000)],
              emprestimos: const {'m': 'Maria', 'e': 'Exemplo'}),
          isEmpty);
    });

    test('nome curto demais ou só um pedaço de palavra não conta', () {
      expect(
          sugerir([_t('c', 3000)], emprestimos: const {'m': 'Ma', 'e': 'Exem'}),
          isEmpty);
    });
  });
}
