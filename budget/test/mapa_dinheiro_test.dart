// Mapa do dinheiro: agrupamento, sobra/falta, detalhe e layout. Dados fictícios.
import 'dart:ui';

import 'package:budget/struct/mapaDinheiro.dart';
import 'package:flutter_test/flutter_test.dart';

MovimentoMapa _r(double v, String cat, {String titulo = ''}) =>
    MovimentoMapa(valor: v, receita: true, categoriaId: cat, categoria: cat, titulo: titulo);
MovimentoMapa _d(double v, String cat, {String? sub, String titulo = ''}) => MovimentoMapa(
    valor: v,
    receita: false,
    categoriaId: cat,
    categoria: cat,
    subcategoriaId: sub,
    subcategoria: sub,
    titulo: titulo);

void main() {
  group('montarGrafoMapa', () {
    test('mês sem movimento é vazio', () {
      expect(montarGrafoMapa(const []).semMovimento, isTrue);
      expect(montarGrafoMapa([_d(0, 'Mercado')]).semMovimento, isTrue);
    });

    test('sobra vira o último ramo das saídas e fecha as contas', () {
      final g = montarGrafoMapa(
          [_r(5000, 'Salário'), _r(200, 'Rendimentos'), _d(1200, 'Mercado'), _d(800, 'Casa')]);
      expect(g.entrou, 5200);
      expect(g.saiu, 2000);
      final saidas = g.nos.where((n) => n.coluna == 2).toList();
      expect(saidas.map((n) => n.id), ['sai:Mercado', 'sai:Casa', idSobra]);
      expect(saidas.last.valor, 3200);
      expect(g.no(idCentro)!.valor, 5200);
      expect(g.nos.any((n) => n.id == idFalta), isFalse);
      // Cada coluna soma o mesmo que o centro.
      double soma(int c) => g.nos.where((n) => n.coluna == c).fold(0.0, (s, n) => s + n.valor);
      expect(soma(0), 5200);
      expect(soma(2), 5200);
      expect(g.textoFracao(saidas.last), '62% do que entrou ficou');
      expect(g.textoFracao(saidas.first), '60% das saídas');
    });

    test('falta vira o último ramo das entradas', () {
      final g = montarGrafoMapa([_r(1000, 'Salário'), _d(1500, 'Mercado')]);
      final entradas = g.nos.where((n) => n.coluna == 0).toList();
      expect(entradas.map((n) => n.id), ['ent:Salário', idFalta]);
      expect(entradas.last.valor, 500);
      expect(g.nos.any((n) => n.id == idSobra), isFalse);
      expect(g.no(idCentro)!.valor, 1500);
    });

    test('só gastos: tudo vem da falta', () {
      final g = montarGrafoMapa([_d(300, 'Lazer')]);
      expect(g.nos.where((n) => n.coluna == 0).map((n) => n.id), [idFalta]);
    });

    test('mês empatado não tem sobra nem falta', () {
      final g = montarGrafoMapa([_r(100, 'Salário'), _d(100, 'Mercado')]);
      expect(g.nos.any((n) => n.tipo == TipoNoMapa.sobra || n.tipo == TipoNoMapa.falta), isFalse);
    });

    test('categorias além do limite vão para "Outras", ordenadas do maior para o menor', () {
      final g = montarGrafoMapa([
        _r(10000, 'Salário'),
        for (var i = 1; i <= 9; i++) _d(i * 100.0, 'C$i'),
      ], maxRamos: 5);
      final saidas = g.nos.where((n) => n.tipo == TipoNoMapa.saida).toList();
      expect(saidas.map((n) => n.rotulo), ['C9', 'C8', 'C7', 'Outras']);
      expect(saidas.last.valor, 2100); // 1+2+...+6 centenas
    });
  });

  group('detalhe', () {
    final movs = [
      _r(4000, 'Salário', titulo: 'EMPRESA X'),
      _r(1000, 'Salário', titulo: 'empresa x '),
      _r(300, 'Pix', titulo: 'Ana'),
      _d(500, 'Mercado', sub: 'Feira'),
      _d(300, 'Mercado', sub: 'Atacado'),
      _d(100, 'Mercado'),
      _d(90, 'Alimentação fora', titulo: 'Padaria Sol'),
      _d(60, 'Alimentação fora', titulo: 'padaria sol'),
      _d(40, 'Alimentação fora', titulo: 'Café Lua'),
    ];

    test('categoria com subcategoria abre por subcategoria', () {
      final g = montarGrafoMapa(movs, foco: 'sai:Mercado');
      expect(g.foco, 'sai:Mercado');
      expect(g.no('sai:Mercado')!.coluna, 0);
      final filhos = g.nos.where((n) => n.tipo == TipoNoMapa.detalhe).toList();
      expect(filhos.map((n) => n.rotulo), ['Feira', 'Atacado', 'Sem subcategoria']);
      expect(g.textoFracao(filhos.first), '56% de Mercado');
    });

    test('categoria sem subcategoria abre por estabelecimento (sem diferenciar maiúsculas)', () {
      final g = montarGrafoMapa(movs, foco: 'sai:Alimentação fora');
      final filhos = g.nos.where((n) => n.tipo == TipoNoMapa.detalhe).toList();
      expect(filhos.map((n) => (n.rotulo, n.valor)), [('Padaria Sol', 150.0), ('Café Lua', 40.0)]);
    });

    test('entrada abre por origem, à esquerda do ramo', () {
      final g = montarGrafoMapa(movs, foco: 'ent:Salário');
      expect(g.no('ent:Salário')!.coluna, 1);
      final filhos = g.nos.where((n) => n.tipo == TipoNoMapa.detalhe).toList();
      expect(filhos.single.valor, 5000);
      // Origens seguem a cor de receita, como a entrada.
      expect(filhos.single.receita && g.no('ent:Salário')!.receita, isTrue);
      expect(g.ligacoes.single.destino, 'ent:Salário');
    });

    test('a visão geral diz o que cada ramo abre', () {
      final g = montarGrafoMapa(movs);
      expect(g.no('sai:Mercado')!.abre, AberturaMapa.subcategorias);
      expect(g.no('sai:Alimentação fora')!.abre, AberturaMapa.estabelecimentos);
      expect(g.no('ent:Salário')!.abre, AberturaMapa.origens);
      expect(g.no(idCentro)!.abre, isNull);
      // Entradas em tons da mesma cor, na ordem.
      expect(g.nos.where((n) => n.tipo == TipoNoMapa.entrada).map((n) => n.tom), [0, 1]);
      // No detalhe, nada abre de novo; os itens seguem os tons da categoria.
      final d = montarGrafoMapa(movs, foco: 'sai:Mercado');
      expect(d.nos.every((n) => n.abre == null), isTrue);
      expect(d.nos.where((n) => n.tipo == TipoNoMapa.detalhe).map((n) => n.tom), [0, 1, 2]);
    });

    test('foco inexistente volta para a visão geral', () {
      expect(montarGrafoMapa(movs, foco: 'sai:Nada').foco, isNull);
      expect(montarGrafoMapa(movs, foco: idSobra).foco, isNull);
    });

    test('"Outras" abre nas categorias que juntou', () {
      final g = montarGrafoMapa([
        _r(10000, 'Salário'),
        for (var i = 1; i <= 6; i++) _d(i * 100.0, 'C$i'),
      ], maxRamos: 4, foco: 'sai:outras');
      final filhos = g.nos.where((n) => n.tipo == TipoNoMapa.detalhe).map((n) => n.rotulo);
      expect(filhos, ['C4', 'C3', 'C2', 'C1']);
      expect(g.no('sai:outras')!.agrupado, isTrue);
    });
  });

  group('layout', () {
    final g = montarGrafoMapa([_r(3000, 'Salário'), _r(1000, 'Pix'), _d(2000, 'Mercado'), _d(1000, 'Casa')]);

    test('colunas nas pontas e no meio; faixas fecham com os nós', () {
      final l = calcularLayoutMapa(g, const Size(300, 400), larguraNo: 6, vao: 10);
      expect(l.nos['ent:Salário']!.left, 0);
      expect(l.nos[idCentro]!.left, closeTo(147, .01));
      expect(l.nos['sai:Mercado']!.right, closeTo(300, .01));
      // Centro (1 nó) com a mesma altura da soma das entradas.
      final centro = l.nos[idCentro]!;
      final entrada = l.faixas['ent:Salário>$idCentro']!;
      final pix = l.faixas['ent:Pix>$idCentro']!;
      expect(entrada.y1a, closeTo(centro.top, .01));
      expect(pix.y1b, closeTo(centro.bottom, .01));
      expect(entrada.espessura, closeTo(l.nos['ent:Salário']!.height, .01));
      // A sobra (1000) sai por último, embaixo do centro.
      final sobra = l.faixas['$idCentro>$idSobra']!;
      expect(sobra.y0b, closeTo(centro.bottom, .01));
      // A ponta da faixa é o lado que não é o mês.
      expect(entrada.ponta, 'ent:Salário');
      expect(sobra.ponta, idSobra);
    });

    test('lerp: nó que aparece cresce do zero; t=1 é o destino', () {
      final a =
          calcularLayoutMapa(montarGrafoMapa([_r(100, 'Salário'), _d(50, 'Mercado')]), const Size(300, 400));
      final b = calcularLayoutMapa(g, const Size(300, 400));
      final meio = LayoutMapa.lerp(a, b, .5);
      expect(meio.nos['sai:Casa']!.height, closeTo(b.nos['sai:Casa']!.height / 2, .01));
      expect(meio.presenca['sai:Casa'], .5);
      expect(LayoutMapa.lerp(a, b, 1).nos, b.nos);
      expect(meio.faixas.containsKey('$idCentro>sai:Casa'), isTrue);
    });

    test('vazio não quebra', () {
      expect(calcularLayoutMapa(GrafoMapa.vazio, const Size(300, 400)).nos, isEmpty);
      expect(calcularLayoutMapa(g, Size.zero).nos, isEmpty);
    });
  });
}
