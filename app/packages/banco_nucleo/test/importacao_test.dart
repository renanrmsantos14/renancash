import 'package:banco_nucleo/banco_nucleo.dart';
import 'package:test/test.dart';

import 'app_falso.dart';

void main() {
  final inter = conta('c1');
  final cc = cartao('k1');

  group('C4', () {
    test('C4: compra no cartão e Pix enviado entram com data, valor e sinal',
        () {
      final app = AppFalso([inter, cc]);
      final plano = app.sincronizar([
        inter,
        cc
      ], [
        tx('t1', 'k1', '2026-12-10', 'PADARIA SOL', 25.9),
        tx('t2', 'c1', '2026-12-11', 'PIX ENVIADO MARIA', -40),
        tx('t3', 'k1', '2026-12-12', 'ESTORNO LOJA', -15),
        tx('t4', 'c1', '2026-12-13', 'SALARIO', 7500),
      ]);
      expect(
        [
          for (final l in plano.inserir)
            (l.chave, l.carteira, l.data, l.centavos, l.receita)
        ],
        [
          ('mb:t1', 'mb:k1', '2026-12-10', -2590, false),
          ('mb:t2', 'mb:c1', '2026-12-11', -4000, false),
          ('mb:t3', 'mb:k1', '2026-12-12', 1500, true),
          ('mb:t4', 'mb:c1', '2026-12-13', 750000, true),
        ],
      );
      expect(plano.inserir.first.valor, -25.9);
      expect(plano.inserir.first.nome, 'PADARIA SOL');
      expect(plano.proximoDesde, '2026-12-24T12:00:00.000Z');
    });
  });

  group('C5', () {
    for (final completa in [true, false]) {
      test('C5: mesma resposta 3 vezes (completa: $completa) → uma transação',
          () {
        final app = AppFalso([inter]);
        for (var i = 0; i < 3; i++) {
          app.sincronizar(
            [inter],
            [tx('t1', 'c1', '2026-12-10', 'MERCADO', -10)],
            completa: completa,
          );
        }
        expect(app.locais.keys, ['mb:t1']);
      });
    }
  });

  group('C6', () {
    test('C6: o que já entrou não é atualizado, mesmo se o banco mudar', () {
      final app = AppFalso([inter]);
      app.sincronizar([inter], [tx('t1', 'c1', '2026-12-10', 'MERCADO', -10)]);
      app.editar('mb:t1', nome: 'Feira', categoria: 'comida');
      final plano = app.sincronizar(
        [inter],
        [tx('t1', 'c1', '2026-12-11', 'MERCADO CENTRAL', -12)],
      );
      expect(plano.inserir, isEmpty);
      expect(plano.remover, isEmpty);
      expect(app.locais['mb:t1']!.nome, 'Feira');
      expect(app.locais['mb:t1']!.centavos, -1000);
    });
  });

  group('C7', () {
    test('C7: apagada pelo usuário não volta, nem com id novo', () {
      final app = AppFalso([inter]);
      final t1 = tx('t1', 'c1', '2026-12-10', 'MERCADO', -10);
      app.sincronizar([inter], [t1]);
      app.apagar('mb:t1');
      app.sincronizar([inter], [t1]);
      app.sincronizar([inter], [t1], completa: false);
      expect(app.locais, isEmpty);
      app.sincronizar(
        [inter],
        [tx('t9', 'c1', '2026-12-10', 'MERCADO', -10)],
        removidas: ['t1'],
        completa: false,
      );
      expect(app.locais, isEmpty);
    });

    test('limite conhecido: volta uma vez se o id troca antes do aviso', () {
      final x = tx('x', 'c1', '2026-12-10', 'LOJA', -30);
      final y = tx('y', 'c1', '2026-12-10', 'LOJA', -30);
      final app = AppFalso([inter])..sincronizar([inter], [x]);
      app.apagar('mb:x');
      // Sem o aviso de remoção de x, y é uma segunda compra igual, e essa precisa entrar.
      app.sincronizar([inter], [y], completa: false);
      app.sincronizar([inter], [], removidas: ['x'], completa: false);
      expect(app.locais.keys, ['mb:y']);
      app.apagar('mb:y');
      app.sincronizar([inter], [y]);
      expect(app.locais, isEmpty);
    });
  });

  group('C8', () {
    final antes = [
      tx('a1', 'c1', '2026-12-10', 'CAFE', -5),
      tx('a2', 'c1', '2026-12-10', 'CAFE', -5),
      tx('a3', 'c1', '2026-12-11', 'MERCADO', -80.35),
    ];
    final depois = [
      tx('b1', 'c2', '2026-12-10', 'CAFE', -5),
      tx('b2', 'c2', '2026-12-10', 'CAFE', -5),
      tx('b3', 'c2', '2026-12-11', 'MERCADO', -80.35),
    ];
    final antiga = conta('c1', removida: 1);
    final nova = conta('c2');

    test('C8: reconexão com ids novos → nada entra de novo; iguais seguem duas',
        () {
      final app = AppFalso([inter]);
      app.sincronizar([inter], antes);
      expect(app.locais, hasLength(3));

      final plano = app.sincronizar([antiga, nova], [...antes, ...depois]);
      expect(plano.inserir, isEmpty);
      expect(plano.remover, isEmpty);
      expect(plano.contasNovas, isEmpty);
      expect(plano.contas.single.id, 'c2');
      expect(plano.contas.single.carteira, 'mb:c1');
      expect(app.locais, hasLength(3));

      // Compra nova, inclusive uma terceira igual às outras duas, entra na mesma carteira.
      final novas = app.sincronizar(
        [antiga, nova],
        [
          tx('b4', 'c2', '2026-12-12', 'POSTO', -100),
          tx('b5', 'c2', '2026-12-10', 'CAFE', -5),
        ],
        completa: false,
      );
      expect([for (final l in novas.inserir) (l.chave, l.carteira)],
          [('mb:b5', 'mb:c1'), ('mb:b4', 'mb:c1')]);
    });

    test('C8: conta antiga sumiu da resposta; segunda reconexão também passa',
        () {
      final app = AppFalso([inter]);
      app.sincronizar([inter], antes);
      expect(app.sincronizar([nova], depois).inserir, isEmpty);
      final terceira = [
        for (final (i, t) in depois.indexed)
          {...t, 'id': 'd$i', 'account_id': 'c3'},
      ];
      expect(app.sincronizar([conta('c3')], terceira).inserir, isEmpty);
      expect(app.contas.single.idsAnteriores, ['c1', 'c2']);
      expect(app.locais, hasLength(3));
    });

    test('C8: reconexão numa leitura parcial pede a completa em seguida', () {
      final app = AppFalso([inter]);
      app.sincronizar([inter], antes);
      final plano = app.sincronizar([antiga, nova], depois, completa: false);
      expect(plano.inserir, isEmpty);
      expect(plano.proximoDesde, isNull);
      expect(
        app.sincronizar([antiga, nova], [...antes, ...depois]).proximoDesde,
        isNotNull,
      );
      expect(app.locais, hasLength(3));
    });

    test('C8: a que veio pelas duas contas na mesma resposta entra uma vez',
        () {
      final app = AppFalso([inter]);
      app.sincronizar([antiga, nova], [...antes, ...depois]);
      expect(app.locais, hasLength(3));
    });

    test('C8: editada e apagada antes da reconexão ficam como estão', () {
      final app = AppFalso([inter]);
      app.sincronizar([inter], antes);
      app.editar('mb:a3', nome: 'Feira', centavos: -4000);
      app.apagar('mb:a1');
      app.sincronizar([antiga, nova], [...antes, ...depois]);
      expect(app.locais.keys, ['mb:a2', 'mb:a3']);
      expect(app.locais['mb:a3']!.centavos, -4000);
    });

    test('C8: banco mudou a descrição antes da reconexão → casa mesmo assim',
        () {
      final app = AppFalso([inter]);
      app.sincronizar([inter], [tx('a', 'c1', '2026-12-10', 'COMPRA', -9)]);
      app.sincronizar(
          [inter], [tx('a', 'c1', '2026-12-10', 'Compra Padaria', -9)]);
      app.sincronizar(
          [nova], [tx('b', 'c2', '2026-12-10', 'Compra Padaria', -9)]);
      expect(app.locais.keys, ['mb:a']);

      final outro = AppFalso([inter]);
      outro.sincronizar([inter], [tx('a', 'c1', '2026-12-10', 'COMPRA', -9)]);
      outro.sincronizar(
          [inter], [tx('a', 'c1', '2026-12-10', 'Compra Padaria', -9)]);
      outro.sincronizar([nova], [tx('b', 'c2', '2026-12-10', 'COMPRA', -9)]);
      expect(outro.locais.keys, ['mb:a']);
    });

    test('C8: cópia parada da conta antiga não desfaz o que a nova mandou', () {
      // A ordem da resposta (data, id) não pode decidir: a cópia velha vem antes ou depois da nova.
      for (final velha in ['a', 'z']) {
        final c1 = conta('c1', removida: 1);
        final antiga = tx(velha, 'c1', '2026-12-10', 'COMPRA', -9);
        final mudada = tx('m', 'c2', '2026-12-10', 'Compra Padaria', -9);
        final app = AppFalso([inter])
          ..sincronizar([inter], [antiga])
          ..sincronizar([c1, conta('c2')],
              [antiga, tx('m', 'c2', '2026-12-10', 'COMPRA', -9)])
          ..sincronizar([c1, conta('c2')], [mudada], completa: false)
          ..sincronizar([c1, conta('c2')], [mudada, antiga])
          ..sincronizar([c1, conta('c2')], [antiga], completa: false);

        final plano = app.sincronizar(
          [c1, conta('c2', removida: 1), conta('c3')],
          [tx('n', 'c3', '2026-12-10', 'Compra Padaria', -9)],
          completa: false,
        );
        expect(plano.inserir, isEmpty);
        app.sincronizar(
          [c1, conta('c2', removida: 1), conta('c3')],
          [tx('n', 'c3', '2026-12-10', 'Compra Padaria', -9), mudada, antiga],
        );
        expect(app.locais.keys, ['mb:$velha']);
      }
    });

    test('C8: cópia parada não vale mais que a posterior, ativa ou não', () {
      final c1 = conta('c1', removida: 1);
      final nova = tx('n', 'c3', '2026-12-10', 'Compra Padaria', -9);
      for (final velha in ['a', 'z']) {
        final antiga = tx(velha, 'c1', '2026-12-10', 'COMPRA', -9);
        final mudada = tx('m', 'c2', '2026-12-10', 'Compra Padaria', -9);
        AppFalso reconectado() => AppFalso([inter])
          ..sincronizar([inter], [antiga])
          ..sincronizar([c1, conta('c2')],
              [antiga, tx('m', 'c2', '2026-12-10', 'COMPRA', -9)])
          ..sincronizar([c1, conta('c2')], [mudada, antiga]);

        // A posterior saiu da resposta sem aviso, mas a conta dela continua ativa.
        final ativa = reconectado()
          ..sincronizar([c1, conta('c2')], [antiga])
          ..sincronizar([c1, conta('c2')],
              [antiga, tx('n', 'c2', '2026-12-10', 'Compra Padaria', -9)]);
        expect(ativa.locais.keys, ['mb:$velha'], reason: 'ativa, $velha');

        // A posterior continua no banco, numa conta que também foi desconectada.
        final desconectada = reconectado()
          ..sincronizar(
              [c1, conta('c2', removida: 1), conta('c3')], [mudada, antiga])
          ..sincronizar([c1, conta('c2', removida: 1), conta('c3')],
              [nova, mudada, antiga]);
        expect(desconectada.locais.keys, ['mb:$velha'],
            reason: 'desconectada, $velha');
      }
    });

    test('C8: banco troca o id de uma transação → continua uma', () {
      for (final completa in [true, false]) {
        final app = AppFalso([inter]);
        app.sincronizar([inter], [tx('x', 'c1', '2026-12-10', 'LOJA', -30)]);
        final plano = app.sincronizar(
          [inter],
          [tx('y', 'c1', '2026-12-10', 'LOJA', -30)],
          removidas: ['x'],
          completa: completa,
        );
        expect(plano.inserir, isEmpty);
        expect(plano.remover, isEmpty);
        expect(app.locais.keys, ['mb:x']);
      }
    });

    test('C8: aviso de remoção antes ou depois da substituta → continua uma',
        () {
      final x = tx('x', 'c1', '2026-12-10', 'LOJA', -30);
      final y = tx('y', 'c1', '2026-12-10', 'LOJA', -30);
      for (final editada in [true, false]) {
        final antes = AppFalso([inter])..sincronizar([inter], [x]);
        if (editada) antes.editar('mb:x', categoria: 'casa');
        antes
          ..sincronizar([inter], [], removidas: ['x'], completa: false)
          ..sincronizar([inter], [y], completa: false);
        expect(antes.locais.keys, [editada ? 'mb:x' : 'mb:y']);

        final depois = AppFalso([inter])..sincronizar([inter], [x]);
        if (editada) depois.editar('mb:x', categoria: 'casa');
        depois
          ..sincronizar([inter], [y], completa: false)
          ..sincronizar([inter], [], removidas: ['x'], completa: false)
          ..sincronizar([inter], [y]);
        // Editada nunca sai, e a que continua no banco também não: ficam as duas à vista.
        expect(depois.locais.keys, editada ? ['mb:x', 'mb:y'] : ['mb:y']);
      }
    });
  });

  group('C9', () {
    test('C9: pendente e parcela futura não entram; efetivada entra uma vez',
        () {
      final app = AppFalso([cc]);
      app.sincronizar([
        cc
      ], [
        tx('p1', 'k1', '2026-12-10', 'BAR', 50, status: 'PENDING'),
        tx('p2', 'k1', '2026-12-10', 'TAXI', 20, status: 'PENDING'),
        tx('f1', 'k1', '2027-01-10', 'NOTEBOOK 2/4', 750, scheduled: 1),
      ]);
      expect(app.locais, isEmpty);

      final efetivadas = [
        tx('p1', 'k1', '2026-12-10', 'BAR', 50),
        tx('novo', 'k1', '2026-12-10', 'TAXI', 20),
        tx('f1', 'k1', '2027-01-10', 'NOTEBOOK 2/4', 750),
      ];
      app.sincronizar([cc], efetivadas, removidas: ['p2'], completa: false);
      app.sincronizar([cc], efetivadas, removidas: ['p2']);
      expect(app.locais.keys, unorderedEquals(['mb:p1', 'mb:novo', 'mb:f1']));
    });

    test('C9: sem status informado conta como efetivada', () {
      final app = AppFalso([inter]);
      app.sincronizar(
          [inter], [tx('t', 'c1', '2026-12-10', 'LOJA', -1, status: null)]);
      expect(app.locais, hasLength(1));
    });
  });

  group('C10', () {
    test('C10: fatura, entre minhas contas e investimento → ajuste de saldo',
        () {
      final app = AppFalso(
        [inter, cc],
        titulos: const [TituloAssociado('pagamento', 'contas')],
      );
      final plano = app.sincronizar([
        inter,
        cc
      ], [
        tx('t1', 'c1', '2026-12-10', 'PAGAMENTO FATURA', -900,
            category: 'Credit card payment'),
        tx('t2', 'k1', '2026-12-10', 'PAGAMENTO ON LINE', -900,
            category: 'Credit card payment'),
        tx('t3', 'c1', '2026-12-10', 'PIX', -10,
            category: 'Transfer - PIX', entreMinhas: 1),
        tx('t4', 'c1', '2026-12-10', 'APLICACAO', -10,
            category: 'Fixed income'),
        tx('t5', 'c1', '2026-12-10', 'TED', -10,
            category: 'Same person transfer - TED'),
        tx('t6', 'c1', '2026-12-10', 'COFRINHO', -10, category: 'Savings'),
      ]);
      expect({for (final l in plano.inserir) l.categoria}, {categoriaAjuste});
      expect(
          [for (final l in plano.inserir.take(2)) l.centavos], [-90000, 90000]);
    });

    test('C10: fatura sem categoria do banco → ajuste de saldo, pelo texto',
        () {
      final app = AppFalso([inter, cc]);
      final plano = app.sincronizar([
        inter,
        cc
      ], [
        tx('t1', 'c1', '2026-12-10', 'PAGAMENTO DE FATURA', -1500),
        tx('t2', 'c1', '2026-12-10', 'Pgto. Fatura Cartão', -1500),
        tx('t3', 'k1', '2026-12-10', 'PAGAMENTO ON LINE', -1500),
        tx('t4', 'k1', '2026-12-10', 'Pagto recebido', -1500),
      ]);
      expect(
        [for (final l in plano.inserir) (l.centavos, l.categoria)],
        [
          (-150000, categoriaAjuste),
          (-150000, categoriaAjuste),
          (150000, categoriaAjuste),
          (150000, categoriaAjuste),
        ],
      );
    });

    test('C10: o resto do texto, imposto e estorno não viram ajuste de saldo',
        () {
      final app = AppFalso([inter, cc]);
      final plano = app.sincronizar([
        inter,
        cc
      ], [
        tx('t1', 'c1', '2026-12-10', 'APLICACAO CDB RESGATE POUPANCA', -9),
        tx('t2', 'c1', '2026-12-10', 'IR', -9,
            category: 'Taxes on investments'),
        tx('t3', 'c1', '2026-12-10', 'PIX', -9,
            category: 'Transfer - PIX', entreMinhas: 0),
        tx('t4', 'c1', '2026-12-10', 'PAGAMENTO ON LINE', -9),
        tx('t5', 'k1', '2026-12-10', 'ESTORNO LOJA', -9),
        tx('t6', 'k1', '2026-12-10', 'PAGAMENTO*LOJA', 9),
        tx('t7', 'k1', '2026-12-10', 'PAGAMENTOS SA', -9),
        tx('t8', 'k1', '2026-12-10', 'ESTORNO PAGAMENTO LOJA', -9),
      ]);
      expect({for (final l in plano.inserir) l.categoria},
          {categoriaAClassificar});
      expect(plano.inserir, hasLength(8));
    });
  });

  group('C11', () {
    test('C11: Pix recebido igual a um enviado antes → entrada simples', () {
      final app = AppFalso([inter]);
      final enviado = tx('t1', 'c1', '2026-12-10', 'PIX MARIA', -50);
      app.sincronizar([inter], [enviado]);
      final plano = app.sincronizar(
          [inter], [enviado, tx('t2', 'c1', '2026-12-12', 'PIX MARIA', 50)]);
      final l = plano.inserir.single;
      expect((l.chave, l.centavos, l.receita, l.categoria),
          ('mb:t2', 5000, true, categoriaAClassificar));
      expect(plano.remover, isEmpty);
      expect(app.locais['mb:t1']!.centavos, -5000);
    });
  });

  group('C12', () {
    String categoria(String descricao, List<TituloAssociado> titulos) =>
        AppFalso([inter], titulos: titulos)
            .sincronizar([
              inter
            ], [
              tx('t', 'c1', '2026-12-10', descricao, -10, category: 'Groceries')
            ])
            .inserir
            .single
            .categoria;

    test('C12: sem título → A classificar, nunca a categoria do banco', () {
      expect(categoria('MERCADO SOL', const []), 'mb:classificar');
      expect(
          categoria('MERCADO SOL', const [
            TituloAssociado('posto', 'carro'),
            TituloAssociado('  ', 'vazio')
          ]),
          'mb:classificar');
    });

    test('C12: título contido, sem diferenciar maiúsculas e acentos', () {
      const titulos = [TituloAssociado('Pão de Açúcar', 'mercado')];
      expect(categoria('COMPRA PAO DE  ACUCAR 123', titulos), 'mercado');
      expect(categoria('compra PÃO DE AÇÚCAR', titulos), 'mercado');
    });

    test('C12: título aprendido numa parcela vale para as outras', () {
      const titulos = [TituloAssociado('LOJA SOL 2/5', 'casa')];
      expect(categoria('LOJA SOL 3/5', titulos), 'casa');
      expect(categoria('LOJA SOL', titulos), 'casa');
      expect(categoria('LOJA LUA 3/5', titulos), 'mb:classificar');
      // Só o final: um título que é só o número continua como está.
      expect(categoria('LOJA SOL 3/5', const [TituloAssociado('2/5', 'x')]),
          'mb:classificar');
    });

    test('C12: dois títulos casando → o mais longo, em qualquer ordem', () {
      const uber = TituloAssociado('Uber', 'transporte');
      const eats = TituloAssociado('Uber Eats', 'delivery');
      expect(categoria('UBER EATS SP', const [uber, eats]), 'delivery');
      expect(categoria('UBER EATS SP', const [eats, uber]), 'delivery');
    });

    test('C12: título que aponta para A classificar não esconde o aprendido',
        () {
      expect(
          categoria('UBER EATS SP', const [
            TituloAssociado('Uber Eats SP', categoriaAClassificar),
            TituloAssociado('Uber', 'transporte'),
          ]),
          'transporte');
    });
  });

  group('Data de início', () {
    final txs = [
      tx('a', 'c1', '2026-11-29', 'A', -1),
      tx('b', 'c1', '2026-11-30', 'B', -1),
      tx('c', 'c1', '2026-12-01', 'C', -1),
    ];
    test('véspera não entra; voltar a data traz só as que faltavam', () {
      final app = AppFalso([inter]);
      app.sincronizar([inter], txs);
      expect(app.locais.keys, ['mb:c']);
      app.dataInicio = '2026-11-30';
      final plano = app.sincronizar([inter], txs);
      expect([for (final l in plano.inserir) l.chave], ['mb:b']);
    });

    test('formato errado é recusado', () {
      final app = AppFalso([inter], dataInicio: '1/12/2026');
      expect(() => app.sincronizar([inter], txs), throwsArgumentError);
    });
  });

  group('Removidas pelo banco', () {
    final t1 = tx('t1', 'c1', '2026-12-10', 'LOJA', -30);

    test('intocada sai; se o mesmo id voltar, entra de novo', () {
      final app = AppFalso([inter])..sincronizar([inter], [t1]);
      expect(
          app.sincronizar([inter], [], removidas: ['t1']).remover, ['mb:t1']);
      expect(app.sincronizar([inter], [], removidas: ['t1']).remover, isEmpty);
      app.sincronizar([inter], [t1], removidas: ['t1']);
      expect(app.locais.keys, ['mb:t1']);
    });

    test('editada fica, inclusive em campo que o núcleo não vê', () {
      for (final editar in <void Function(AppFalso)>[
        (a) => a.editar('mb:t1', nome: 'Presente'),
        (a) => a.editar('mb:t1', centavos: -1),
        (a) => a.editar('mb:t1', categoria: 'x'),
        (a) => a.editar('mb:t1', outraEdicao: true),
      ]) {
        final app = AppFalso([inter])..sincronizar([inter], [t1]);
        editar(app);
        expect(
            app.sincronizar([inter], [], removidas: ['t1']).remover, isEmpty);
        expect(app.locais, hasLength(1));
      }
    });

    test('descrição com espaço nas pontas continua intocada', () {
      // No segundo, o corte em 250 termina num espaço, que o Cashew também apara.
      for (final (descricao, nome) in [
        ('  LOJA  ', 'LOJA'),
        ('${'A' * 249} B', 'A' * 249),
      ]) {
        final app = AppFalso([inter])
          ..sincronizar(
              [inter], [tx('t1', 'c1', '2026-12-10', descricao, -30)]);
        expect(app.locais['mb:t1']!.nome, nome);
        expect(
            app.sincronizar([inter], [], removidas: ['t1']).remover, ['mb:t1']);
      }
    });

    test('uma de duas iguais sai e a outra fica', () {
      final app = AppFalso([inter])
        ..sincronizar([inter], [t1, tx('t2', 'c1', '2026-12-10', 'LOJA', -30)]);
      app.sincronizar([inter], [], removidas: ['t1'], completa: false);
      expect(app.locais.keys, ['mb:t2']);
    });

    test('depois da reconexão, vale o id novo', () {
      final nova = conta('c2');
      final app = AppFalso([inter])
        ..sincronizar([inter], [t1])
        ..sincronizar([nova], [tx('n1', 'c2', '2026-12-10', 'LOJA', -30)]);
      expect(
          app.sincronizar([nova], [],
              removidas: ['n1'], completa: false).remover,
          ['mb:t1']);
    });

    test('depois da reconexão, a cópia da conta antiga não traz de volta', () {
      final antiga = conta('c1', removida: 1);
      final nova = conta('c2');
      final t1 = tx('t1', 'c1', '2026-12-10', 'LOJA', -30);
      final n1 = tx('n1', 'c2', '2026-12-10', 'LOJA', -30);
      final app = AppFalso([inter])
        ..sincronizar([inter], [t1])
        ..sincronizar([antiga, nova], [t1, n1]);
      for (var i = 0; i < 2; i++) {
        app.sincronizar([antiga, nova], [t1], removidas: ['n1']);
        expect(app.locais, isEmpty);
      }
    });

    test('data de início adiantada: id trocado de antes dela não some', () {
      final app = AppFalso([inter])
        ..sincronizar([inter], [tx('x', 'c1', '2026-12-10', 'LOJA', -30)]);
      app.dataInicio = '2026-12-20';
      final plano = app.sincronizar(
        [inter],
        [tx('y', 'c1', '2026-12-10', 'LOJA', -30)],
        removidas: ['x'],
        completa: false,
      );
      expect(plano.remover, isEmpty);
      expect(app.locais.keys, ['mb:x']);
    });

    test('data de início adiantada: aviso atrasado também não some', () {
      final x = tx('x', 'c1', '2026-12-10', 'LOJA', -30);
      final y = tx('y', 'c1', '2026-12-10', 'LOJA', -30);
      final app = AppFalso([inter])..sincronizar([inter], [x]);
      app.dataInicio = '2026-12-20';
      app.sincronizar([inter], [x]);
      app.sincronizar([inter], [y], completa: false);
      app.sincronizar([inter], [], removidas: ['x'], completa: false);
      app.sincronizar([inter], [y], removidas: ['x']);
      expect(app.locais.keys, ['mb:x']);
    });

    test('id que nunca entrou é ignorado', () {
      final app = AppFalso([inter])..sincronizar([inter], [t1]);
      final plano = app.sincronizar([inter], [t1], removidas: ['desconhecido']);
      expect(plano.remover, isEmpty);
      expect(app.locais, hasLength(1));
    });
  });

  group('Contas', () {
    test('não escolhida não entra e aparece como nova', () {
      final app = AppFalso([inter]);
      final plano =
          app.sincronizar([inter, cc], [tx('t', 'k1', '2026-12-10', 'X', 9)]);
      expect(plano.inserir, isEmpty);
      expect(plano.contasNovas.single.id, 'k1');
    });

    test('escolhida e removida, sem sucessora: nada é apagado', () {
      final t1 = tx('t1', 'c1', '2026-12-10', 'LOJA', -30);
      final app = AppFalso([inter])..sincronizar([inter], [t1]);
      final plano =
          app.sincronizar([conta('c1', removida: 1)], [], removidas: ['t1']);
      expect(plano.remover, isEmpty);
      expect(plano.contas.single.id, 'c1');
      expect(app.locais, hasLength(1));
    });

    test('mais de uma candidata a sucessora: não presume', () {
      final app = AppFalso([inter]);
      final plano = app.sincronizar(
        [conta('c2'), conta('c3')],
        [tx('t', 'c2', '2026-12-10', 'X', -9)],
      );
      expect(plano.inserir, isEmpty);
      expect(plano.contas.single.id, 'c1');
      expect([for (final c in plano.contasNovas) c.id], ['c2', 'c3']);
    });

    test('duas sumidas iguais para uma nova: não presume', () {
      final app = AppFalso([inter, conta('c9')]);
      final plano = app.sincronizar([conta('c2')], []);
      expect(plano.contasNovas.single.id, 'c2');
      expect([for (final c in plano.contas) c.id], ['c1', 'c9']);
    });

    test('conta anterior que voltou a ficar ativa reassume a carteira', () {
      final t = tx('t', 'c1', '2026-12-10', 'LOJA', -30);
      final app = AppFalso([inter])
        ..sincronizar([inter], [])
        ..sincronizar([conta('c1', removida: 1), conta('c2')], []);
      expect(app.contas.single.idsAnteriores, ['c1']);

      final plano = app.sincronizar([inter, conta('c2', removida: 1)], [t]);
      expect(plano.contas.single.id, 'c1');
      expect(plano.contas.single.idsAnteriores, ['c2']);
      expect([for (final l in plano.inserir) (l.chave, l.carteira)],
          [('mb:t', 'mb:c1')]);

      // Com a sucessora ainda ativa, a antiga aparece para o usuário escolher em vez de sumir.
      final outro = AppFalso([inter])
        ..sincronizar([inter], [])
        ..sincronizar([conta('c1', removida: 1), conta('c2')], []);
      final novas = outro.sincronizar([inter, conta('c2')], [t]);
      expect(novas.contasNovas.single.id, 'c1');
      expect(novas.inserir, isEmpty);
      // Em qualquer posição da lista: o id atual vale mais que o mesmo id guardado como anterior da sucessora.
      for (final primeira in [false, true]) {
        final escolhida = AppFalso([inter])
          ..sincronizar([inter], [])
          ..sincronizar([conta('c1', removida: 1), conta('c2')], [])
          ..escolher(inter, primeira: primeira);
        expect(
          escolhida.sincronizar([inter, conta('c2')], [t]).inserir.single.chave,
          'mb:t',
        );
      }
    });

    test('sem o nome do banco, a de mesmo nome assume a carteira', () {
      Map<String, dynamic> semBanco(String id, {int removida = 0}) =>
          {...conta(id, removida: removida), 'bank': null};
      final t1 = tx('t1', 'c1', '2026-12-10', 'LOJA', -30);
      final app = AppFalso([semBanco('c1')])
        ..sincronizar([semBanco('c1')], [t1]);
      final plano = app.sincronizar(
        [semBanco('c1', removida: 1), semBanco('c2')],
        [t1, tx('n1', 'c2', '2026-12-10', 'LOJA', -30)],
      );
      expect(plano.contas.single.id, 'c2');
      expect(plano.inserir, isEmpty);
    });

    test('conta sem nome nem banco: não assume', () {
      Map<String, dynamic> semNome(String id) =>
          {'id': id, 'type': 'BANK', 'removida': 0};
      final plano = AppFalso([semNome('c1')]).sincronizar([semNome('c2')], []);
      expect(plano.contas.single.id, 'c1');
      expect(plano.contasNovas.single.id, 'c2');
    });

    test('conta desconectada não lança o que o app ainda não tinha', () {
      final app = AppFalso([inter]);
      final plano = app.sincronizar(
        [conta('c1', removida: 1)],
        [tx('t1', 'c1', '2026-12-10', 'LOJA', -30)],
      );
      expect(plano.inserir, isEmpty);
    });

    test('nome, banco, tipo ou subtipo diferente, ou antiga ativa: não assume',
        () {
      for (final contas in [
        [conta('c2', name: 'Outra')],
        [conta('c2', bank: 'Santander')],
        [conta('c2', type: 'CREDIT')],
        [conta('c2', subtype: 'SAVINGS_ACCOUNT')],
        [inter, conta('c2')],
      ]) {
        final plano = AppFalso([inter]).sincronizar(contas, []);
        expect(plano.contas.single.id, 'c1');
        expect(plano.contasNovas.single.id, 'c2');
      }
    });
  });

  group('Conta nova que continua uma carteira', () {
    final t1 = tx('t1', 'c1', '2026-12-10', 'LOJA', -30);
    final nova = conta('c2', name: 'Conta Inter');
    final contas = [conta('c1', removida: 1), nova];
    final txs = [
      t1,
      tx('n1', 'c2', '2026-12-10', 'LOJA', -30),
      tx('n2', 'c2', '2026-12-15', 'BAR', -20),
    ];

    test('o que já entrou não entra de novo e o novo vai para a carteira', () {
      final app = AppFalso([inter])..sincronizar([inter], [t1]);
      expect(app.sincronizar(contas, txs).contasNovas.single.id, 'c2');
      app.escolher(nova, carteira: 'mb:c1');
      final plano = app.sincronizar(contas, txs);
      expect(
        [for (final l in plano.inserir) (l.chave, l.carteira)],
        [('mb:n2', 'mb:c1')],
      );
      expect(app.locais.keys, ['mb:t1', 'mb:n2']);
    });

    test('duas contas ativas na mesma carteira: a mesma entra uma vez', () {
      final outra = conta('c2', name: 'Conta Inter 2');
      final app = AppFalso([inter])..escolher(outra, carteira: 'mb:c1');
      app.sincronizar([
        inter,
        outra
      ], [
        tx('a', 'c1', '2026-12-10', 'LOJA', -30),
        tx('b', 'c2', '2026-12-10', 'LOJA', -30),
      ]);
      expect(app.locais.keys, ['mb:a']);
    });

    test('escolhida como conta à parte, repete na carteira nova', () {
      final app = AppFalso([inter])..sincronizar([inter], [t1]);
      app.escolher(nova);
      app.sincronizar(contas, txs);
      expect(
        [for (final l in app.locais.values) (l.chave, l.carteira)],
        [('mb:t1', 'mb:c1'), ('mb:n1', 'mb:c2'), ('mb:n2', 'mb:c2')],
      );
    });
  });

  group('Registro perdido', () {
    final txs = [
      tx('t1', 'c1', '2026-12-10', 'LOJA', -30),
      tx('t2', 'c1', '2026-12-11', 'BAR', -20),
    ];

    test('chaves no banco local não entram de novo e o registro volta', () {
      final app = AppFalso([inter])..sincronizar([inter], txs);
      app.editar('mb:t1', nome: 'Presente');
      app.perderRegistro();
      final plano = app.sincronizar([inter], txs);
      expect(plano.inserir, isEmpty);
      expect([for (final i in plano.registro.importadas) i.chave],
          ['mb:t1', 'mb:t2']);
      app.apagar('mb:t1');
      app.sincronizar([inter], txs);
      expect(app.locais.keys, ['mb:t2']);
      // Reconstruído não prova que está intocada: a remoção do banco não apaga.
      expect(app.sincronizar([inter], [], removidas: ['t2']).remover, isEmpty);
    });

    test('id que sumiu e voltou não entra por cima do que está no app', () {
      final x = tx('x', 'c1', '2026-12-10', 'LOJA', -30);
      final app = AppFalso([inter])..sincronizar([inter], [x]);
      app.editar('mb:x', nome: 'Presente');
      app.perderRegistro();
      app.sincronizar([inter], []);
      expect(app.sincronizar([inter], [x]).inserir, isEmpty);
      expect(app.locais['mb:x']!.nome, 'Presente');
    });

    test('id que sumiu e voltou conta como presente: outra igual entra', () {
      final x = tx('x', 'c1', '2026-12-10', 'LOJA', -30);
      final app = AppFalso([inter])..sincronizar([inter], [x]);
      app.perderRegistro();
      app.sincronizar([inter], []);
      app.sincronizar([inter], [x]);
      app.sincronizar([inter], [x, tx('y', 'c1', '2026-12-10', 'LOJA', -30)]);
      expect(app.locais.keys, ['mb:x', 'mb:y']);
    });

    test('numa leitura parcial não faz nada e pede a completa', () {
      final app = AppFalso([inter])..sincronizar([inter], txs);
      app.perderRegistro();
      final plano = app.sincronizar(
        [inter],
        [tx('t3', 'c1', '2026-12-12', 'NOVA', -1)],
        completa: false,
      );
      expect(plano.inserir, isEmpty);
      expect(plano.proximoDesde, isNull);
    });

    test('leitura parcial com reconexão: a sucessora assume e pede a completa',
        () {
      final app = AppFalso([inter])..sincronizar([inter], txs);
      app.perderRegistro();
      final plano = app.sincronizar(
        [conta('c1', removida: 1), conta('c2')],
        [],
        completa: false,
      );
      expect(plano.contas.single.id, 'c2');
      expect(plano.contasNovas, isEmpty);
      expect(plano.proximoDesde, isNull);
    });

    test('junto com a reconexão, casa pelo que está no banco local', () {
      final app = AppFalso([inter])..sincronizar([inter], txs);
      app.perderRegistro();
      final plano = app.sincronizar([
        conta('c2')
      ], [
        tx('n1', 'c2', '2026-12-10', 'LOJA', -30),
        tx('n2', 'c2', '2026-12-11', 'BAR', -20),
      ]);
      expect(plano.inserir, isEmpty);
      expect(app.locais, hasLength(2));
    });

    test(
        'arquivo perdido: a conta antiga vale pela carteira onde a transação está',
        () {
      // Aparelho novo: o app tem as transações, mas não sabe mais que a conta antiga lançava na carteira "0".
      final antes = AppFalso([])
        ..escolher(inter, carteira: '0')
        ..sincronizar([inter], txs);
      final app = AppFalso([])
        ..locais.addAll(antes.locais)
        ..escolher(conta('c2'), carteira: '0');
      final plano = app.sincronizar([
        conta('c1', removida: 1),
        conta('c2'),
      ], [
        ...txs,
        tx('n1', 'c2', '2026-12-10', 'LOJA', -30),
        tx('n2', 'c2', '2026-12-11', 'BAR', -20),
      ]);
      expect(plano.inserir, isEmpty);
      expect(app.locais.keys, ['mb:t1', 'mb:t2']);
    });
  });

  group('Bordas', () {
    test('resposta vazia não muda nada', () {
      final app = AppFalso([inter])
        ..sincronizar([inter], [tx('t', 'c1', '2026-12-10', 'X', -9)]);
      final plano = app.sincronizar([], []);
      expect(plano.inserir, isEmpty);
      expect(plano.remover, isEmpty);
      expect(app.contas.single.id, 'c1');
      expect(app.locais, hasLength(1));
    });

    test('centavos: 0.1 + 0.2 casa com 0.3', () {
      final app = AppFalso([inter])
        ..sincronizar(
            [inter], [tx('x', 'c1', '2026-12-10', 'JUROS', 0.1 + 0.2)]);
      final plano = app.sincronizar(
          [inter], [tx('y', 'c1', '2026-12-10', 'JUROS', 0.3)],
          removidas: ['x']);
      expect(plano.inserir, isEmpty);
      expect(app.locais['mb:x']!.centavos, 30);
    });

    test('descrição nula entra com nome vazio e não duplica', () {
      final app = AppFalso([inter]);
      final t = tx('t', 'c1', '2026-12-10', null, -9);
      expect(app.sincronizar([inter], [t]).inserir.single.nome, '');
      expect(app.sincronizar([inter], [t]).inserir, isEmpty);
    });

    test('nome tem no máximo 250 caracteres, sem partir emoji', () {
      final app = AppFalso([inter]);
      final longa = '${'a' * 249}🍕 fim';
      final t = tx('t', 'c1', '2026-12-10', longa, -9);
      expect(app.sincronizar([inter], [t]).inserir.single.nome, 'a' * 249);
      // O corte não conta como edição do usuário.
      expect(app.sincronizar([inter], [], removidas: ['t']).remover, ['mb:t']);
    });

    test('registro só guarda o conteúdo atual quando o banco mudou', () {
      final app = AppFalso([inter]);
      final plano =
          app.sincronizar([inter], [tx('t1', 'c1', '2026-12-10', 'LOJA', -30)]);
      final importada = plano.registro.toJson()['importadas'] as List<dynamic>;
      expect((importada.single as Map).containsKey('atual'), isFalse);
      final depois = app
          .sincronizar([inter], [tx('t1', 'c1', '2026-12-10', 'LOJA 2', -30)]);
      expect(depois.registro.importadas.single.atual.descricao, 'LOJA 2');
      expect(depois.registro.importadas.single.lancado.descricao, 'LOJA');
    });

    test('registro de versão desconhecida é recusado', () {
      expect(() => Registro.fromJson({'versao': 2}), throwsFormatException);
    });
  });
}
