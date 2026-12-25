import 'modelos.dart';
import 'resposta.dart';

typedef ContasResolvidas = ({
  List<ContaEscolhida> escolhidas,
  List<ContaBanco> novas,
  bool houveSucessao,
});

/// Atualiza as contas escolhidas com a resposta e passa a carteira para a sucessora quando ela é única.
ContasResolvidas resolverContas(
  List<ContaEscolhida> escolhidas,
  List<ContaBanco> doBanco, {
  List<ContaEscolhida> paradas = const [],
}) {
  final ativas = {
    for (final c in doBanco)
      if (!c.removida) c.id: c,
  };
  // Só o id atual: uma conta anterior que voltou a ficar ativa (conexão religada) precisa aparecer de novo.
  final conhecidas = {for (final e in escolhidas) e.id};
  final novas = [
    for (final c in ativas.values)
      if (!conhecidas.contains(c.id)) c,
  ];
  final sumidas = [
    for (final e in escolhidas)
      if (!ativas.containsKey(e.id)) e,
  ];

  // Uma para uma: duas contas iguais, de qualquer um dos lados, deixam a escolha com o usuário.
  final sucessoras = <String, ContaBanco>{};
  for (final sumida in sumidas) {
    final candidatas = [
      for (final n in novas)
        if (_mesmaConta(sumida, n)) n,
    ];
    if (candidatas.length != 1) continue;
    final disputada = [
      ...sumidas,
      for (final p in paradas)
        if (!ativas.containsKey(p.id)) p,
    ].where((s) => _mesmaConta(s, candidatas.single));
    if (disputada.length == 1) sucessoras[sumida.id] = candidatas.single;
  }

  final assumidas = {for (final c in sucessoras.values) c.id};
  return (
    escolhidas: [
      for (final e in escolhidas)
        _atualizada(e, ativas[e.id] ?? sucessoras[e.id]),
    ],
    novas: [
      for (final n in novas)
        if (!assumidas.contains(n.id)) n,
    ],
    houveSucessao: sucessoras.isNotEmpty,
  );
}

// Sem nome não há o que comparar: a escolha fica com o usuário. O banco pode faltar dos dois lados (o servidor não
// tem o nome do banco nas conexões do Meu Pluggy).
bool _mesmaConta(ContaEscolhida e, ContaBanco c) =>
    c.name != null &&
    e.bank == c.bank &&
    e.type == c.type &&
    e.subtype == c.subtype &&
    e.name == c.name;

ContaEscolhida _atualizada(ContaEscolhida e, ContaBanco? c) => c == null
    ? e
    : ContaEscolhida(
        id: c.id,
        carteira: e.carteira,
        type: c.type,
        subtype: c.subtype,
        name: c.name,
        bank: c.bank,
        idsAnteriores: c.id == e.id
            ? e.idsAnteriores
            : [...e.idsAnteriores.where((id) => id != c.id), e.id],
      );
