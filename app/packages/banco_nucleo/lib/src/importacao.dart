import 'categoria.dart';
import 'contas.dart';
import 'modelos.dart';
import 'registro.dart';
import 'resposta.dart';
import 'texto.dart';

const _limiteNome = 250;
final _formatoData = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// O que o app deve fazer com uma resposta do servidor.
class PlanoImportacao {
  const PlanoImportacao({
    required this.inserir,
    required this.remover,
    required this.registro,
    required this.contas,
    required this.contasNovas,
    required this.proximoDesde,
  });

  final List<Lancamento> inserir;

  /// Chaves de transações intocadas que o banco apagou.
  final List<String> remover;

  /// Registro a guardar depois de gravar o banco local.
  final Registro registro;

  /// Contas escolhidas a guardar no lugar das anteriores.
  final List<ContaEscolhida> contas;

  /// Contas ativas que o usuário ainda não escolheu.
  final List<ContaBanco> contasNovas;

  /// Cursor da próxima leitura. Nulo = a próxima precisa ser completa.
  final String? proximoDesde;
}

/// Chave da transação importada no app.
String chaveDaTransacao(String idBanco) => 'mb:$idBanco';

/// Decide o que lançar e o que remover. Pura: a mesma entrada dá sempre o mesmo plano.
///
/// `locais` são todas as transações do app com chave `mb:`; as demais são ignoradas. `dataInicio` é `AAAA-MM-DD`. Ao mudar a data de início ou as
/// contas escolhidas, a leitura seguinte precisa ser completa (sem `desde`).
PlanoImportacao planejarImportacao({
  required RespostaBanco resposta,
  required List<ContaEscolhida> contas,
  required String dataInicio,
  required Registro registro,
  required List<TransacaoLocal> locais,
  required List<TituloAssociado> titulos,
}) {
  if (!_formatoData.hasMatch(dataInicio)) {
    throw ArgumentError.value(dataInicio, 'dataInicio', 'use AAAA-MM-DD');
  }

  final resolvidas = resolverContas(contas, resposta.contas);
  final memoria = _Memoria(registro);
  final transacoes = {for (final t in resposta.transacoes) t.id: t};
  final locaisPorChave = {
    for (final l in locais)
      if (l.chave.startsWith('mb:')) l.chave: l,
  };

  final semRegistro = [
    for (final l in locaisPorChave.values)
      if (!memoria.temChave(l.chave)) l,
  ];
  final perdidas = [
    for (final l in semRegistro)
      if (!transacoes.containsKey(_idDaChave(l.chave))) l,
  ];
  if (perdidas.isNotEmpty && !resposta.completa) {
    // Registro perdido: numa leitura parcial não dá para saber se estas ainda estão no banco. Melhor esperar que duplicar.
    return PlanoImportacao(
      inserir: const [],
      remover: const [],
      registro: registro,
      contas: contas,
      contasNovas: resolvidas.novas,
      proximoDesde: null,
    );
  }

  final escolhidaPorConta = {
    for (final e in resolvidas.escolhidas)
      for (final id in [e.id, ...e.idsAnteriores]) id: e,
  };
  final tipoPorConta = {
    for (final MapEntry(:key, :value) in escolhidaPorConta.entries)
      key: value.type,
    for (final c in resposta.contas) c.id: c.type,
  };
  String carteiraDe(String contaId) =>
      escolhidaPorConta[contaId]?.carteira ?? carteiraDaConta(contaId);
  Conteudo conteudoDe(TransacaoBanco t) {
    final centavos = (t.amount * 100).round();
    return Conteudo(
      data: t.data,
      // No servidor o cartão é invertido: compra positiva, estorno e pagamento negativos.
      centavos: tipoPorConta[t.contaId] == 'CREDIT' ? -centavos : centavos,
      descricao: t.descricao,
    );
  }

  for (final local in semRegistro) {
    final t = transacoes[_idDaChave(local.chave)];
    final conteudo = t != null
        ? conteudoDe(t)
        : Conteudo(
            data: local.data,
            centavos: local.centavos,
            descricao: local.nome,
          );
    memoria.incluir(_Item(
      chave: local.chave,
      carteira: t != null ? carteiraDe(t.contaId) : local.carteira,
      lancado: conteudo,
      atual: conteudo,
      categoria: null,
      vinculos: [
        if (t != null) Vinculo(id: t.id, conta: t.contaId, noBanco: true),
      ],
    ));
  }

  // Um id que está nas duas listas voltou ao banco depois de apagado.
  final removidas = resposta.removidas.toSet()..removeAll(transacoes.keys);
  for (final item in memoria.itens) {
    item.vinculos = [
      for (final v in item.vinculos)
        Vinculo(
          id: v.id,
          conta: v.conta,
          noBanco: transacoes.containsKey(v.id) ||
              (v.noBanco && !resposta.completa && !removidas.contains(v.id)),
        ),
    ];
  }

  final aceitas = <TransacaoBanco>[];
  for (final t in transacoes.values) {
    final item = memoria.porId(t.id);
    if (item != null) {
      item.atual = conteudoDe(t);
    } else if (t.efetivada &&
        t.data.compareTo(dataInicio) >= 0 &&
        escolhidaPorConta.containsKey(t.contaId)) {
      aceitas.add(t);
    }
  }
  aceitas.sort((a, b) {
    final porData = a.data.compareTo(b.data);
    return porData != 0 ? porData : a.id.compareTo(b.id);
  });

  // Primeiro contra o conteúdo mais recente de cada importada, depois contra o do dia em que entrou.
  var restantes = aceitas;
  for (final conteudoDoItem in [
    (_Item i) => i.atual,
    (_Item i) => i.lancado,
  ]) {
    final indice = _Indice(memoria.itens, conteudoDoItem);
    restantes = [
      for (final t in restantes)
        if (!indice.casar(t, carteiraDe(t.contaId), conteudoDe(t))) t,
    ];
  }

  // O que sobrou é novo. O índice das novas evita lançar duas vezes a que veio pela conta antiga e pela sucessora.
  final inserir = <Lancamento>[];
  final novas = _Indice(const [], (i) => i.atual);
  for (final t in restantes) {
    final carteira = carteiraDe(t.contaId);
    final conteudo = conteudoDe(t);
    if (novas.casar(t, carteira, conteudo)) continue;
    final categoria = categoriaPara(t, titulos);
    final item = _Item(
      chave: chaveDaTransacao(t.id),
      carteira: carteira,
      lancado: conteudo,
      atual: conteudo,
      categoria: categoria,
      vinculos: [Vinculo(id: t.id, conta: t.contaId, noBanco: true)],
    );
    memoria.incluir(item);
    novas.incluir(item);
    inserir.add(Lancamento(
      chave: item.chave,
      carteira: carteira,
      nome: cortar(t.descricao, _limiteNome),
      centavos: conteudo.centavos,
      data: t.data,
      categoria: categoria,
    ));
  }

  // Só o que sumiu de uma conta que continua conectada. Banco desconectado não apaga histórico.
  final contasAtivas = {
    for (final c in resposta.contas)
      if (!c.removida && escolhidaPorConta[c.id]?.id == c.id) c.id,
  };
  final remover = <String>[];
  for (final item in memoria.itens.toList()) {
    if (remover.contains(item.chave)) continue;
    final local = locaisPorChave[item.chave];
    final apagada = item.vinculos
        .any((v) => removidas.contains(v.id) && contasAtivas.contains(v.conta));
    final continua =
        item.vinculos.any((v) => v.noBanco && contasAtivas.contains(v.conta));
    if (local == null || !apagada || continua) continue;
    if (_intocada(item, local)) {
      remover.add(item.chave);
      memoria.excluir(item);
      continue;
    }
    // Editada fica. Se a substituta chegou antes do aviso de remoção, ela entrou como outra igual: sai a intocada e a
    // editada herda o id que continua no banco.
    final substituta = memoria.itens.where((outro) {
      final localDoOutro = locaisPorChave[outro.chave];
      return outro != item &&
          outro.carteira == item.carteira &&
          _mesmoConteudo(outro.atual, item.atual) &&
          outro.vinculos
              .any((v) => v.noBanco && contasAtivas.contains(v.conta)) &&
          localDoOutro != null &&
          _intocada(outro, localDoOutro);
    }).firstOrNull;
    if (substituta != null) {
      remover.add(substituta.chave);
      memoria.excluir(substituta);
      item.vinculos = [...item.vinculos, ...substituta.vinculos];
    }
  }

  return PlanoImportacao(
    inserir: inserir,
    remover: remover,
    registro: memoria.registro,
    contas: resolvidas.escolhidas,
    contasNovas: resolvidas.novas,
    // A sucessora pode ter mandado transações antes de assumir a carteira; só a leitura completa as traz de volta.
    proximoDesde:
        resolvidas.houveSucessao && !resposta.completa ? null : resposta.agora,
  );
}

String _idDaChave(String chave) => chave.substring('mb:'.length);

bool _intocada(_Item item, TransacaoLocal local) =>
    !local.outraEdicao &&
    local.categoria == item.categoria &&
    local.carteira == item.carteira &&
    local.centavos == item.lancado.centavos &&
    local.data == item.lancado.data &&
    local.nome == cortar(item.lancado.descricao, _limiteNome);

bool _mesmoConteudo(Conteudo a, Conteudo b) =>
    a.data == b.data &&
    a.centavos == b.centavos &&
    normalizar(a.descricao) == normalizar(b.descricao);

/// Versão mutável de `Importada`, só durante o plano.
class _Item {
  _Item({
    required this.chave,
    required this.carteira,
    required this.lancado,
    required this.atual,
    required this.categoria,
    required this.vinculos,
  });

  _Item.de(Importada i)
      : chave = i.chave,
        carteira = i.carteira,
        lancado = i.lancado,
        atual = i.atual,
        categoria = i.categoria,
        vinculos = i.vinculos;

  final String chave;
  final String carteira;
  final Conteudo lancado;
  Conteudo atual;
  final String? categoria;
  List<Vinculo> vinculos;

  Importada get importada => Importada(
        chave: chave,
        carteira: carteira,
        lancado: lancado,
        atual: atual,
        categoria: categoria,
        vinculos: vinculos,
      );
}

class _Memoria {
  _Memoria(Registro registro) {
    for (final i in registro.importadas) {
      incluir(_Item.de(i));
    }
  }

  final _porChave = <String, _Item>{};
  final _porId = <String, _Item>{};

  Iterable<_Item> get itens => _porChave.values;
  bool temChave(String chave) => _porChave.containsKey(chave);
  _Item? porId(String id) => _porId[id];
  Registro get registro => Registro([for (final i in itens) i.importada]);

  void incluir(_Item item) {
    _porChave[item.chave] = item;
    for (final v in item.vinculos) {
      _porId[v.id] = item;
    }
  }

  void excluir(_Item item) => _porChave.remove(item.chave);
}

/// Acha a importada de mesmo conteúdo para uma transação que chegou com id desconhecido.
class _Indice {
  _Indice(Iterable<_Item> itens, this._conteudo) {
    itens.forEach(incluir);
  }

  final Conteudo Function(_Item) _conteudo;
  final _itens = <String, List<_Item>>{};

  void incluir(_Item item) =>
      (_itens[_chave(item.carteira, _conteudo(item))] ??= []).add(item);

  /// Vincula `t` à primeira importada igual que não tenha outro id presente na mesma conta: dois ids ao mesmo tempo na
  /// mesma conta são duas compras; ids em contas diferentes, ou no lugar de um apagado, são a mesma.
  bool casar(TransacaoBanco t, String carteira, Conteudo conteudo) {
    for (final item in _itens[_chave(carteira, conteudo)] ?? const <_Item>[]) {
      if (item.vinculos.any((v) => v.noBanco && v.conta == t.contaId)) continue;
      item
        ..vinculos = [
          ...item.vinculos,
          Vinculo(id: t.id, conta: t.contaId, noBanco: true),
        ]
        ..atual = conteudo;
      return true;
    }
    return false;
  }

  static String _chave(String carteira, Conteudo c) =>
      '$carteira|${c.data}|${c.centavos}|${normalizar(c.descricao)}';
}
