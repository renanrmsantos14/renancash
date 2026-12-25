import 'categoria.dart';
import 'contas.dart';
import 'modelos.dart';
import 'registro.dart';
import 'resposta.dart';
import 'texto.dart';

const _limiteNome = 250;
const _prefixoDoSaldo = '${prefixoBanco}saldo-inicial:';
const _nomeDoSaldo = 'Saldo inicial';
final _formatoData = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Fim da chave do saldo inicial, `mb:saldo-inicial:<conta>:<AAAA-MM-DD>` ou com `:<n>` depois.
final _dataNaChaveDoSaldo = RegExp(r':\d{4}-\d{2}-\d{2}(:\d+)?$');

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

  /// Chaves de transações intocadas que o banco apagou, e a do saldo inicial intocado que foi refeito.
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
String chaveDaTransacao(String idBanco) => '$prefixoBanco$idBanco';

/// Decide o que lançar e o que remover. Pura: a mesma entrada dá sempre o mesmo plano.
///
/// `locais` são todas as transações do app com chave `mb:`; as demais são ignoradas. `dataInicio` é `AAAA-MM-DD`.
/// `totais` é o total de cada carteira como o app o mostra, em centavos: conta também o que não veio do banco.
/// Ao mudar a data de início ou as contas escolhidas, a leitura seguinte precisa ser completa (sem `desde`).
PlanoImportacao planejarImportacao({
  required RespostaBanco resposta,
  required List<ContaEscolhida> contas,
  List<ContaEscolhida> paradas = const [],
  required String dataInicio,
  required Registro registro,
  required List<TransacaoLocal> locais,
  required List<TituloAssociado> titulos,
  required Map<String, int> totais,
}) {
  if (!_formatoData.hasMatch(dataInicio)) {
    throw ArgumentError.value(dataInicio, 'dataInicio', 'use AAAA-MM-DD');
  }

  final resolvidas = resolverContas(contas, resposta.contas, paradas: paradas);
  final memoria = _Memoria(registro);
  final transacoes = {for (final t in resposta.transacoes) t.id: t};
  final locaisPorChave = {
    for (final l in locais)
      if (l.chave.startsWith(prefixoBanco)) l.chave: l,
  };

  final semRegistro = [
    for (final l in locaisPorChave.values)
      if (!memoria.temChave(l.chave)) l,
  ];
  if (!resposta.completa &&
      semRegistro.any((l) => !transacoes.containsKey(_idDaChave(l.chave)))) {
    // Registro perdido: numa leitura parcial não dá para saber se estas ainda estão no banco. Melhor esperar que duplicar.
    return PlanoImportacao(
      inserir: const [],
      remover: const [],
      registro: registro,
      contas: resolvidas.escolhidas,
      contasNovas: resolvidas.novas,
      proximoDesde: null,
    );
  }

  final escolhidaPorConta = {
    for (final e in resolvidas.escolhidas)
      for (final id in e.idsAnteriores) id: e,
    // Por último: o id atual de uma escolha vale mais que o mesmo id guardado como anterior de outra.
    for (final e in resolvidas.escolhidas) e.id: e,
  };
  final tipoPorConta = {
    for (final MapEntry(:key, :value) in escolhidaPorConta.entries)
      key: value.type,
    for (final c in resposta.contas) c.id: c.type,
  };
  bool ehCartao(String contaId) => tipoPorConta[contaId] == 'CREDIT';
  String carteiraDe(String contaId) =>
      escolhidaPorConta[contaId]?.carteira ?? carteiraDaConta(contaId);
  Conteudo conteudoDe(TransacaoBanco t) {
    final centavos = (t.amount * 100).round();
    return Conteudo(
      data: t.data,
      // No servidor o cartão é invertido: compra positiva, estorno e pagamento negativos.
      centavos: ehCartao(t.contaId) ? -centavos : centavos,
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
      // Conta que não é de nenhuma escolha (o arquivo se perdeu e ela já tinha sido trocada no banco): vale a carteira
      // onde a transação está, que é onde a sucessora vai procurar.
      carteira: escolhidaPorConta[t?.contaId]?.carteira ?? local.carteira,
      lancado: conteudo,
      atual: conteudo,
      categoria: null,
      vinculos: [if (t != null) _vinculoDe(t)],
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

  // Conta desconectada não lança nem apaga: as transações dela continuam no servidor e só servem para reconhecer
  // o que já entrou.
  final contasAtivas = {
    for (final c in resposta.contas)
      if (!c.removida && escolhidaPorConta[c.id]?.id == c.id) c.id,
  };
  final aceitas = <TransacaoBanco>[];
  for (final t in transacoes.values) {
    final item = memoria.porId(t.id);
    if (item == null) {
      if (t.efetivada && contasAtivas.contains(t.contaId)) aceitas.add(t);
      continue;
    }
    final posicao = item.vinculos.indexWhere((v) => v.id == t.id);
    if (posicao < 0) {
      // Achada só pela chave (registro reconstruído sem o id): o id voltou ao banco e passa a contar como presente.
      item.vinculos = [...item.vinculos, _vinculoDe(t)];
    } else if (!contasAtivas.contains(t.contaId) &&
        item.vinculos
            .skip(posicao + 1)
            .any((v) => v.noBanco || contasAtivas.contains(v.conta))) {
      // Cópia de conexão anterior: fica parada no servidor e não vale mais que a que veio por um vínculo posterior.
      continue;
    }
    item.atual = conteudoDe(t);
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
    if (restantes.isEmpty) break;
    final indice = _Indice(memoria.itens, conteudoDoItem, carteiraDe);
    restantes = [
      for (final t in restantes)
        if (!indice.casar(t, carteiraDe(t.contaId), conteudoDe(t))) t,
    ];
  }

  // O que sobrou é novo. O índice das novas vale a mesma regra dentro da resposta: a que veio por duas contas da
  // mesma carteira entra uma vez.
  final inserir = <Lancamento>[];
  final novas = _Indice(const [], (i) => i.atual, carteiraDe);
  final titulosProntos = normalizarTitulos(titulos);
  for (final t in restantes) {
    // A data de início só barra o que é novo: id trocado de transação que já entrou casa em qualquer data.
    if (t.data.compareTo(dataInicio) < 0) continue;
    final carteira = carteiraDe(t.contaId);
    final conteudo = conteudoDe(t);
    if (novas.casar(t, carteira, conteudo)) continue;
    final categoria =
        categoriaPara(t, titulosProntos, cartao: ehCartao(t.contaId));
    final item = _Item(
      chave: chaveDaTransacao(t.id),
      carteira: carteira,
      lancado: conteudo,
      atual: conteudo,
      categoria: categoria,
      vinculos: [_vinculoDe(t)],
    );
    memoria.incluir(item);
    novas.incluir(item);
    inserir.add(Lancamento(
      chave: item.chave,
      carteira: carteira,
      nome: _nomeDe(t.descricao),
      centavos: conteudo.centavos,
      data: t.data,
      categoria: categoria,
    ));
  }

  // Só sai o que o banco apagou e o usuário não tocou. Nunca uma transação que continua no banco.
  final remover = <String>[];
  for (final item in memoria.itens.toList()) {
    final local = locaisPorChave[item.chave];
    final apagada = item.vinculos
        .any((v) => removidas.contains(v.id) && contasAtivas.contains(v.conta));
    final viva =
        item.vinculos.any((v) => v.noBanco && contasAtivas.contains(v.conta));
    if (local == null || !apagada || viva || !_intocada(item, local)) continue;
    // Antes da data de início a substituta não entra: melhor uma sobra à vista que uma transação sumida.
    if (item.atual.data.compareTo(dataInicio) < 0) continue;
    remover.add(item.chave);
    memoria.excluir(item);
  }

  // Saldo inicial: uma transação de ajuste faz a carteira da conta corrente bater com o saldo do banco, uma vez. Depois
  // só as transações mexem no saldo. Vale o que está na carteira, onde quer que tenha entrado, e o que o usuário apagou
  // dela, que não volta. É da carteira, não da conta: fica onde foi lançado quando a conta passa a lançar noutra.
  bool ehSaldo(_Item i) => i.chave.startsWith(_prefixoDoSaldo);
  void lancarSaldo(String base, String carteira, int centavos) {
    // A conta pode ter saldo inicial noutra carteira, com a mesma data de início.
    var chave = '$base:$dataInicio';
    for (var n = 2; memoria.temChave(chave); n++) {
      chave = '$base:$dataInicio:$n';
    }
    final conteudo = Conteudo(
      data: dataInicio,
      centavos: centavos,
      descricao: _nomeDoSaldo,
    );
    memoria.incluir(_Item(
      chave: chave,
      carteira: carteira,
      lancado: conteudo,
      atual: conteudo,
      categoria: categoriaAjuste,
      vinculos: const [],
    ));
    inserir.add(Lancamento(
      chave: chave,
      carteira: carteira,
      nome: _nomeDoSaldo,
      centavos: centavos,
      data: dataInicio,
      categoria: categoriaAjuste,
    ));
  }

  // Data de início recuada: o saldo inicial intocado vai para a data nova, e o que entra com data anterior à dele sai
  // do valor. O total da carteira não muda, e a diferença para o banco que já existia continua à vista. Não usa o saldo
  // do banco nem depende de a conta ainda lançar na carteira.
  final entram = List.of(inserir);
  final absorvidas = <String>{};
  for (final i in memoria.itens.where(ehSaldo).toList()) {
    final local = locaisPorChave[i.chave];
    if (local == null ||
        !_intocada(i, local) ||
        i.lancado.data.compareTo(dataInicio) <= 0) {
      continue;
    }
    var centavos = i.lancado.centavos;
    for (final l in entram) {
      if (l.carteira == local.carteira &&
          l.data.compareTo(i.lancado.data) < 0 &&
          absorvidas.add(l.chave)) {
        centavos -= l.centavos;
      }
    }
    remover.add(i.chave);
    memoria.excluir(i);
    lancarSaldo(
      i.chave.replaceFirst(_dataNaChaveDoSaldo, ''),
      local.carteira,
      centavos,
    );
  }

  // Nasce na primeira leitura completa em que a carteira tem conta corrente e não tem saldo inicial, pela conta do
  // "Corrigir saldo total" do Cashew: o saldo do banco menos tudo o que há na carteira. Espera o saldo de todas as
  // contas correntes dela. A leitura parcial pode não trazer tudo o que o saldo já conta, e por isso só pede a completa.
  final correntes = <String, List<ContaBanco>>{};
  for (final c in resposta.contas) {
    if (c.type == 'BANK' && contasAtivas.contains(c.id)) {
      (correntes[carteiraDe(c.id)] ??= []).add(c);
    }
  }
  var faltaSaldo = false;
  for (final MapEntry(key: carteira, value: daCarteira) in correntes.entries) {
    final saldos = [for (final c in daCarteira) resposta.saldoDe(c)];
    if (saldos.contains(null) ||
        memoria.itens.any((i) =>
            ehSaldo(i) &&
            (locaisPorChave[i.chave]?.carteira ?? i.carteira) == carteira)) {
      continue;
    }
    if (!resposta.completa) {
      faltaSaldo = true;
      continue;
    }
    var total = totais[carteira] ?? 0;
    for (final l in inserir) {
      if (l.carteira == carteira) total += l.centavos;
    }
    for (final removida in remover) {
      final local = locaisPorChave[removida]!;
      if (local.carteira == carteira) total -= local.centavos;
    }
    lancarSaldo(
      '$_prefixoDoSaldo${daCarteira.first.id}',
      carteira,
      saldos.fold(0, (soma, saldo) => soma + saldo!) - total,
    );
  }

  return PlanoImportacao(
    inserir: inserir,
    remover: remover,
    registro: memoria.registro,
    contas: resolvidas.escolhidas,
    contasNovas: resolvidas.novas,
    // A sucessora pode ter mandado transações antes de assumir a carteira; só a leitura completa as traz de volta.
    proximoDesde: (resolvidas.houveSucessao || faltaSaldo) && !resposta.completa
        ? null
        : resposta.agora,
  );
}

String _idDaChave(String chave) => chave.substring(prefixoBanco.length);

bool _intocada(_Item item, TransacaoLocal local) =>
    !local.outraEdicao &&
    local.categoria == item.categoria &&
    local.carteira == (item.ondeEntrou ?? item.carteira) &&
    local.centavos == item.lancado.centavos &&
    local.data == item.lancado.data &&
    local.nome == _nomeDe(item.lancado.descricao);

/// Nome com que a transação é lançada; `_intocada` compara com o mesmo corte. Sem espaços nas pontas, antes e depois
/// do corte: o Cashew apara o nome ao gravar, e com eles a transação intocada pareceria editada.
String _nomeDe(String descricao) =>
    cortar(descricao.trim(), _limiteNome).trim();

Vinculo _vinculoDe(TransacaoBanco t) =>
    Vinculo(id: t.id, conta: t.contaId, noBanco: true);

/// O que faz duas transações de ids diferentes serem a mesma.
String _identidade(String carteira, Conteudo c) =>
    '$carteira|${c.data}|${c.centavos}|${normalizar(c.descricao)}';

/// Versão mutável de `Importada`, só durante o plano.
class _Item {
  _Item({
    required this.chave,
    required this.carteira,
    required this.lancado,
    required this.atual,
    required this.categoria,
    required this.vinculos,
  }) : ondeEntrou = null;

  _Item.de(Importada i)
      : chave = i.chave,
        carteira = i.carteira,
        ondeEntrou = i.ondeEntrou,
        lancado = i.lancado,
        atual = i.atual,
        categoria = i.categoria,
        vinculos = i.vinculos;

  final String chave;
  final String carteira;
  final String? ondeEntrou;
  final Conteudo lancado;
  Conteudo atual;
  final String? categoria;
  List<Vinculo> vinculos;

  Importada get importada => Importada(
        chave: chave,
        ondeEntrou: ondeEntrou,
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
  _Item? porId(String id) => _porId[id] ?? _porChave[chaveDaTransacao(id)];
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
  _Indice(Iterable<_Item> itens, this._conteudo, this._carteiraDe) {
    itens.forEach(incluir);
  }

  final Conteudo Function(_Item) _conteudo;
  final String Function(String conta) _carteiraDe;
  final _itens = <String, List<_Item>>{};

  /// Na carteira do registro e na de cada conta por onde a transação veio: a conta pode ter mudado de carteira.
  void incluir(_Item item) {
    for (final carteira in {
      item.carteira,
      for (final v in item.vinculos) _carteiraDe(v.conta),
    }) {
      (_itens[_identidade(carteira, _conteudo(item))] ??= []).add(item);
    }
  }

  /// Vincula `t` à primeira importada igual que não tenha outro id presente na mesma conta: dois ids ao mesmo tempo na
  /// mesma conta são duas compras; ids em contas diferentes, ou no lugar de um apagado, são a mesma.
  bool casar(TransacaoBanco t, String carteira, Conteudo conteudo) {
    for (final item
        in _itens[_identidade(carteira, conteudo)] ?? const <_Item>[]) {
      if (item.vinculos.any((v) => v.noBanco && v.conta == t.contaId)) continue;
      item
        ..vinculos = [...item.vinculos, _vinculoDe(t)]
        ..atual = conteudo;
      return true;
    }
    return false;
  }
}
