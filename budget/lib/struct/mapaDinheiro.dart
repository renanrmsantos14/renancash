// Mapa do dinheiro: de onde entrou e para onde foi cada real de um mês, como um diagrama de fluxo (Sankey).
//
// Parte pura (sem banco nem widget), testável:
//   montarGrafoMapa: movimentos do mês → nós e ligações (visão geral ou detalhe de um ramo);
//   calcularLayoutMapa: grafo + área → retângulos dos nós e faixas das ligações;
//   LayoutMapa.lerp: transição entre dois layouts (troca de mês, abrir e fechar o detalhe).
//
// Visão geral (3 colunas): entradas por categoria de receita (+ "Faltou", se saiu mais do que entrou) → o mês →
// saídas por categoria (+ "Sobrou", se entrou mais do que saiu). O ramo da sobra ou da falta é sempre o último.
// Detalhe (2 colunas): uma categoria de saída → subcategorias (ou estabelecimentos, se não houver subcategoria);
// uma categoria de entrada ← origens (quem pagou); "Outras" → as categorias agrupadas nela.
import 'dart:math' as math;
import 'dart:ui' show Color, Rect, Size, lerpDouble;

class MovimentoMapa {
  const MovimentoMapa({
    required this.valor,
    required this.receita,
    required this.categoriaId,
    required this.categoria,
    this.cor,
    this.subcategoriaId,
    this.subcategoria,
    this.titulo = '',
  });

  /// Sempre positivo (o sinal está em [receita]).
  final double valor;
  final bool receita;
  final String categoriaId, categoria;
  final Color? cor;
  final String? subcategoriaId, subcategoria;

  /// Estabelecimento ou origem (título da transação).
  final String titulo;
}

enum TipoNoMapa { entrada, falta, centro, saida, sobra, detalhe }

/// O que o detalhe de um nó mostra.
enum AberturaMapa { origens, categorias, subcategorias, estabelecimentos }

class NoMapa {
  const NoMapa(
      {required this.id,
      required this.rotulo,
      required this.valor,
      required this.coluna,
      required this.tipo,
      this.cor,
      this.abre,
      this.agrupado = false,
      this.receita = false,
      this.tom = 0});
  final String id, rotulo;
  final double valor;
  final int coluna;
  final TipoNoMapa tipo;
  final Color? cor;

  /// O que tocar de novo abre; null = não abre.
  final AberturaMapa? abre;

  /// "Outras": junta vários ramos.
  final bool agrupado;

  /// Lado das entradas (pinta na cor de receita).
  final bool receita;

  /// Posição entre irmãos da mesma cor (0 = a cor cheia; cada passo, um tom mais claro).
  final int tom;
}

class LigacaoMapa {
  const LigacaoMapa(this.origem, this.destino, this.valor);
  final String origem, destino;
  final double valor;
  String get id => '$origem>$destino';
}

class GrafoMapa {
  const GrafoMapa(
      {required this.nos, required this.ligacoes, required this.entrou, required this.saiu, this.foco});
  static const vazio = GrafoMapa(nos: [], ligacoes: [], entrou: 0, saiu: 0);

  final List<NoMapa> nos;
  final List<LigacaoMapa> ligacoes;
  final double entrou, saiu;

  /// Id do nó aberto no detalhe; null = visão geral.
  final String? foco;

  /// Toda ligação passa pelo eixo: o mês na visão geral, o ramo aberto no detalhe.
  String get eixo => foco ?? idCentro;

  double get saldo => entrou - saiu;
  bool get semMovimento => nos.isEmpty;
  int get colunas => nos.isEmpty ? 0 : nos.map((n) => n.coluna).reduce(math.max) + 1;
  int get maxNosPorColuna =>
      [for (var c = 0; c < colunas; c++) nos.where((n) => n.coluna == c).length].fold(0, math.max);
  NoMapa? no(String? id) => id == null ? null : nos.where((n) => n.id == id).firstOrNull;

  /// Fração que o nó representa: entrada e sobra sobre o que entrou; saída e falta sobre o que saiu;
  /// item do detalhe sobre o ramo aberto.
  double fracao(NoMapa n) {
    final base = switch (n.tipo) {
      TipoNoMapa.entrada || TipoNoMapa.sobra => entrou,
      TipoNoMapa.saida || TipoNoMapa.falta => saiu,
      TipoNoMapa.centro => n.valor,
      TipoNoMapa.detalhe => no(foco)?.valor ?? 0,
    };
    return base <= 0 ? 0 : n.valor / base;
  }

  /// Texto da fração para a tela: "18% das saídas".
  String textoFracao(NoMapa n) {
    final p = fracao(n) * 100;
    final pct = p > 0 && p < 1 ? '<1%' : '${p.round()}%';
    return switch (n.tipo) {
      TipoNoMapa.entrada => '$pct do que entrou',
      TipoNoMapa.sobra => '$pct do que entrou ficou',
      TipoNoMapa.saida => '$pct das saídas',
      TipoNoMapa.falta => '$pct das saídas sem entrada no mês',
      TipoNoMapa.centro => '',
      TipoNoMapa.detalhe => '$pct de ${no(foco)?.rotulo ?? ''}',
    };
  }
}

const idCentro = 'centro', idSobra = 'sobra', idFalta = 'falta';
const _outras = 'outras';

typedef _Grupo = ({String id, String rotulo, double valor, Color? cor});

/// Agrupa por chave, ordena do maior para o menor e junta o que passar de [maxRamos] em "Outras".
List<_Grupo> _agrupar(Iterable<MovimentoMapa> ms, String Function(MovimentoMapa) chave,
    String Function(MovimentoMapa) rotulo, int maxRamos, String rotuloOutras,
    {Color? Function(MovimentoMapa)? cor}) {
  final soma = <String, double>{};
  final nomes = <String, String>{};
  final cores = <String, Color?>{};
  for (final m in ms) {
    final k = chave(m);
    soma[k] = (soma[k] ?? 0) + m.valor;
    nomes.putIfAbsent(k, () => rotulo(m));
    cores.putIfAbsent(k, () => cor?.call(m));
  }
  final ordem = soma.keys.where((k) => soma[k]! > 0.004).toList()
    ..sort((a, b) {
      final d = soma[b]!.compareTo(soma[a]!);
      return d != 0 ? d : nomes[a]!.compareTo(nomes[b]!);
    });
  final grupos = [for (final k in ordem) (id: k, rotulo: nomes[k]!, valor: soma[k]!, cor: cores[k])];
  if (grupos.length <= maxRamos) return grupos;
  final cabe = grupos.take(maxRamos - 1).toList();
  final resto = grupos.skip(maxRamos - 1).fold<double>(0, (s, g) => s + g.valor);
  return [...cabe, (id: _outras, rotulo: rotuloOutras, valor: resto, cor: null)];
}

/// Gasto da categoria com subcategoria: o ramo abre por subcategoria; senão, por estabelecimento.
bool _temSubcategoria(List<MovimentoMapa> movs, String catId) =>
    movs.any((m) => m.categoriaId == catId && m.subcategoriaId != null);

String _chaveTitulo(MovimentoMapa m) => m.titulo.trim().toLowerCase();
String _rotuloTitulo(MovimentoMapa m) => m.titulo.trim().isEmpty ? 'Sem descrição' : m.titulo.trim();

/// Monta o grafo do mês. [foco] = id de um nó detalhável da visão geral (`sai:<cat>`, `ent:<cat>`,
/// `sai:outras`, `ent:outras`); id que não existe volta para a visão geral.
GrafoMapa montarGrafoMapa(List<MovimentoMapa> movimentos, {String? foco, int maxRamos = 7}) {
  final validos = movimentos.where((m) => m.valor > 0).toList();
  final receitas = validos.where((m) => m.receita).toList();
  final despesas = validos.where((m) => !m.receita).toList();
  final entrou = receitas.fold<double>(0, (s, m) => s + m.valor);
  final saiu = despesas.fold<double>(0, (s, m) => s + m.valor);
  if (entrou <= 0 && saiu <= 0) return GrafoMapa.vazio;

  // Com sobra ou falta, a coluna perde um ramo para ele.
  final ramos = math.max(2, maxRamos - 1);
  final gEnt = _agrupar(receitas, (m) => m.categoriaId, (m) => m.categoria, ramos, 'Outras entradas',
      cor: (m) => m.cor);
  final gSai =
      _agrupar(despesas, (m) => m.categoriaId, (m) => m.categoria, ramos, 'Outras', cor: (m) => m.cor);

  if (foco != null) {
    final detalhe = _detalhe(foco, receitas, despesas, gEnt, gSai, maxRamos, entrou, saiu);
    if (detalhe != null) return detalhe;
  }

  final saldo = entrou - saiu;
  final centro = math.max(entrou, saiu);
  final nos = <NoMapa>[
    for (final (i, g) in gEnt.indexed)
      NoMapa(
          id: 'ent:${g.id}',
          rotulo: g.rotulo,
          valor: g.valor,
          coluna: 0,
          tipo: TipoNoMapa.entrada,
          cor: g.cor,
          abre: g.id == _outras ? AberturaMapa.categorias : AberturaMapa.origens,
          agrupado: g.id == _outras,
          receita: true,
          tom: i),
    if (saldo < -0.004)
      NoMapa(id: idFalta, rotulo: 'Faltou', valor: -saldo, coluna: 0, tipo: TipoNoMapa.falta),
    NoMapa(id: idCentro, rotulo: 'No mês', valor: centro, coluna: 1, tipo: TipoNoMapa.centro),
    for (final g in gSai)
      NoMapa(
          id: 'sai:${g.id}',
          rotulo: g.rotulo,
          valor: g.valor,
          coluna: 2,
          tipo: TipoNoMapa.saida,
          cor: g.cor,
          abre: g.id == _outras
              ? AberturaMapa.categorias
              : _temSubcategoria(despesas, g.id)
                  ? AberturaMapa.subcategorias
                  : AberturaMapa.estabelecimentos,
          agrupado: g.id == _outras),
    if (saldo > 0.004) NoMapa(id: idSobra, rotulo: 'Sobrou', valor: saldo, coluna: 2, tipo: TipoNoMapa.sobra),
  ];
  final ligacoes = [
    for (final n in nos)
      if (n.coluna == 0) LigacaoMapa(n.id, idCentro, n.valor),
    for (final n in nos)
      if (n.coluna == 2) LigacaoMapa(idCentro, n.id, n.valor),
  ];
  return GrafoMapa(nos: nos, ligacoes: ligacoes, entrou: entrou, saiu: saiu);
}

GrafoMapa? _detalhe(String foco, List<MovimentoMapa> receitas, List<MovimentoMapa> despesas,
    List<_Grupo> gEnt, List<_Grupo> gSai, int maxRamos, double entrou, double saiu) {
  final receita = foco.startsWith('ent:');
  if (!receita && !foco.startsWith('sai:')) return null;
  final catId = foco.substring(4);
  final grupos = receita ? gEnt : gSai;
  final pai = grupos.where((g) => g.id == catId).firstOrNull;
  if (pai == null) return null;
  final base = receita ? receitas : despesas;

  final List<_Grupo> filhos;
  // Categorias (de "Outras") têm cor própria; subcategorias, estabelecimentos e origens ficam nos tons do pai.
  final corPropria = catId == _outras;
  if (corPropria) {
    final visiveis = grupos.map((g) => g.id).toSet();
    filhos = _agrupar(base.where((m) => !visiveis.contains(m.categoriaId)), (m) => m.categoriaId,
        (m) => m.categoria, maxRamos, 'Outras',
        cor: (m) => m.cor);
  } else {
    final daCat = base.where((m) => m.categoriaId == catId).toList();
    final comSub = !receita && _temSubcategoria(daCat, catId);
    filhos = comSub
        ? _agrupar(daCat, (m) => m.subcategoriaId ?? '', (m) => m.subcategoria ?? 'Sem subcategoria',
            maxRamos, 'Outras')
        : _agrupar(daCat, _chaveTitulo, _rotuloTitulo, maxRamos, receita ? 'Outras origens' : 'Outros');
  }

  final noPai = NoMapa(
      id: foco,
      rotulo: pai.rotulo,
      valor: pai.valor,
      coluna: receita ? 1 : 0,
      tipo: receita ? TipoNoMapa.entrada : TipoNoMapa.saida,
      cor: pai.cor,
      agrupado: corPropria,
      receita: receita);
  final nosFilhos = [
    for (final (i, f) in filhos.indexed)
      NoMapa(
          id: 'det:$foco:${f.id}',
          rotulo: f.rotulo,
          valor: f.valor,
          coluna: receita ? 0 : 1,
          tipo: TipoNoMapa.detalhe,
          cor: f.cor ?? pai.cor,
          agrupado: f.id == _outras,
          receita: receita,
          // Entradas são todas da cor de receita: sempre em tons.
          tom: corPropria && !receita ? 0 : i),
  ];
  return GrafoMapa(
    nos: receita ? [...nosFilhos, noPai] : [noPai, ...nosFilhos],
    ligacoes: [
      for (final f in nosFilhos) receita ? LigacaoMapa(f.id, foco, f.valor) : LigacaoMapa(foco, f.id, f.valor)
    ],
    entrou: entrou,
    saiu: saiu,
    foco: foco,
  );
}

// ---------------------------------------------------------------------------------------------
// Layout

/// Faixa de uma ligação: sai de x0 entre y0a e y0b e chega em x1 entre y1a e y1b.
/// [ponta] = o nó da ligação que não é o eixo (dá a cor e o alvo do toque).
class FaixaMapa {
  const FaixaMapa(this.x0, this.y0a, this.y0b, this.x1, this.y1a, this.y1b, {required this.ponta});
  final double x0, y0a, y0b, x1, y1a, y1b;
  final String ponta;
  double get espessura => y0b - y0a;

  static FaixaMapa lerp(FaixaMapa a, FaixaMapa b, double t) => FaixaMapa(
        lerpDouble(a.x0, b.x0, t)!,
        lerpDouble(a.y0a, b.y0a, t)!,
        lerpDouble(a.y0b, b.y0b, t)!,
        lerpDouble(a.x1, b.x1, t)!,
        lerpDouble(a.y1a, b.y1a, t)!,
        lerpDouble(a.y1b, b.y1b, t)!,
        ponta: b.ponta,
      );

  /// A mesma faixa com espessura zero, no meio (aparece ou some crescendo daí).
  FaixaMapa get fechada {
    final m0 = (y0a + y0b) / 2, m1 = (y1a + y1b) / 2;
    return FaixaMapa(x0, m0, m0, x1, m1, m1, ponta: ponta);
  }
}

class LayoutMapa {
  const LayoutMapa({required this.nos, required this.faixas, required this.presenca});
  static const vazio = LayoutMapa(nos: {}, faixas: {}, presenca: {});

  final Map<String, Rect> nos;
  final Map<String, FaixaMapa> faixas;

  /// 0..1 por nó: some e aparece (opacidade dos rótulos) na transição.
  final Map<String, double> presenca;

  /// Transição: nó ou faixa que só existe de um lado cresce (ou encolhe) a partir da espessura zero.
  static LayoutMapa lerp(LayoutMapa a, LayoutMapa b, double t) {
    if (t <= 0) return a;
    if (t >= 1) return b;
    Rect fechado(Rect r) => Rect.fromLTWH(r.left, r.center.dy, r.width, 0);
    final nos = <String, Rect>{};
    final presenca = <String, double>{};
    for (final id in {...a.nos.keys, ...b.nos.keys}) {
      final ra = a.nos[id], rb = b.nos[id];
      nos[id] = Rect.lerp(ra ?? fechado(rb!), rb ?? fechado(ra!), t)!;
      presenca[id] = lerpDouble(a.presenca[id] ?? 0, b.presenca[id] ?? 0, t)!;
    }
    final faixas = <String, FaixaMapa>{
      for (final id in {...a.faixas.keys, ...b.faixas.keys})
        id: FaixaMapa.lerp(a.faixas[id] ?? b.faixas[id]!.fechada, b.faixas[id] ?? a.faixas[id]!.fechada, t),
    };
    return LayoutMapa(nos: nos, faixas: faixas, presenca: presenca);
  }
}

/// Distribui as colunas na largura e empilha os nós de cada coluna (centralizados na altura), na
/// escala comum a todas: a coluna de maior soma ocupa a altura toda menos os vãos.
LayoutMapa calcularLayoutMapa(GrafoMapa g, Size area,
    {double larguraNo = 6, double vao = 14, double alturaMinima = 2}) {
  if (g.semMovimento || area.width <= 0 || area.height <= 0) return LayoutMapa.vazio;
  final colunas = g.colunas;
  final porColuna = [for (var c = 0; c < colunas; c++) g.nos.where((n) => n.coluna == c).toList()];
  final maisNos = g.maxNosPorColuna;
  final maiorSoma = porColuna.map((l) => l.fold<double>(0, (s, n) => s + n.valor)).reduce(math.max);
  final util = math.max(1.0, area.height - (maisNos - 1) * vao);
  final escala = maiorSoma <= 0 ? 0.0 : util / maiorSoma;
  double x(int c) => colunas == 1 ? 0 : c * (area.width - larguraNo) / (colunas - 1);

  final nos = <String, Rect>{};
  for (var c = 0; c < colunas; c++) {
    final lista = porColuna[c];
    final alturas = [for (final n in lista) math.max(alturaMinima, n.valor * escala)];
    final total = alturas.fold<double>(0, (s, h) => s + h) + (lista.length - 1) * vao;
    var y = (area.height - total) / 2;
    for (var i = 0; i < lista.length; i++) {
      nos[lista[i].id] = Rect.fromLTWH(x(c), y, larguraNo, alturas[i]);
      y += alturas[i] + vao;
    }
  }

  // Cada nó empilha as faixas na ordem das ligações (que o grafo já cria na ordem dos nós), proporcionais
  // à altura do nó, para que a soma feche mesmo com altura mínima.
  final totalSai = <String, double>{}, totalChega = <String, double>{};
  for (final l in g.ligacoes) {
    totalSai[l.origem] = (totalSai[l.origem] ?? 0) + l.valor;
    totalChega[l.destino] = (totalChega[l.destino] ?? 0) + l.valor;
  }
  final jaSai = <String, double>{}, jaChega = <String, double>{};
  (double, double) empilhar(String id, Map<String, double> total, Map<String, double> ja, double valor) {
    final r = nos[id]!;
    final h = r.height * valor / math.max(total[id]!, g.no(id)!.valor);
    final topo = r.top + (ja[id] ?? 0);
    ja[id] = (ja[id] ?? 0) + h;
    return (topo, topo + h);
  }

  final faixas = <String, FaixaMapa>{};
  for (final l in g.ligacoes) {
    final (y0a, y0b) = empilhar(l.origem, totalSai, jaSai, l.valor);
    final (y1a, y1b) = empilhar(l.destino, totalChega, jaChega, l.valor);
    faixas[l.id] = FaixaMapa(nos[l.origem]!.right, y0a, y0b, nos[l.destino]!.left, y1a, y1b,
        ponta: l.origem == g.eixo ? l.destino : l.origem);
  }
  return LayoutMapa(nos: nos, faixas: faixas, presenca: {for (final id in nos.keys) id: 1});
}
