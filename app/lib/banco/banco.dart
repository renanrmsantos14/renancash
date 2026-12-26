/// Transações do banco entrando sozinhas. API para a tela Configurações › Banco:
///
/// - `banco.estado`: `ValueListenable<EstadoBanco>` com tudo o que a tela mostra.
/// - `banco.parear(endereco:, senha:, nomeDoAparelho:)`: conecta e já lista as contas em `estado`.
/// - `banco.conferirCarteiras()`: ao abrir a tela; sem internet, acerta `estado` com as carteiras que existem agora.
/// - `banco.escolherContas(contas:, dataInicio:)`: as contas que estão marcadas na tela, todas.
/// - `banco.sincronizar()`: "sincronizar agora"; o erro, se houver, fica em `estado.ultimoErro`.
/// - `banco.desconectar()`: apaga o token; as transações ficam.
///
/// Nenhum método lança exceção. Os que devolvem `String?` devolvem nulo quando deu certo, ou o erro para mostrar.
library;

import 'dart:async';
import 'dart:io';

import 'package:banco_nucleo/banco_nucleo.dart';
import 'package:budget/banco/atualizador.dart';
import 'package:budget/banco/avisos.dart';
import 'package:budget/banco/reembolso.dart';
import 'package:budget/banco/validar.dart';
import 'package:budget/database/tables.dart'
    show Objective, Transaction, TransactionCategory;
import 'package:budget/banco/cashew.dart';
import 'package:budget/banco/cliente.dart';
import 'package:budget/banco/dados.dart';
import 'package:budget/functions.dart' show lockAppWaitForRestart;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

const enderecoPadrao = 'https://renancash.renanrmsantos14.workers.dev';

final banco = ServicoBanco(_pastaSemBackup);

/// O arquivo guarda o token do servidor: no Android fica na pasta que o backup automático do sistema não leva. Num
/// aparelho novo é preciso conectar de novo, e o registro é refeito pelo que está no app.
Future<Directory> _pastaSemBackup() async {
  final arquivos = await getApplicationSupportDirectory();
  return Platform.isAndroid
      ? Directory('${arquivos.parent.path}/no_backup')
      : arquivos;
}

/// Gancho ao abrir e ao voltar para o app. Não espera: o app abre normal sem internet.
void sincronizarBanco() {
  // Backup recém-importado ou app zerado: até reiniciar, o banco aberto não é o que vale.
  if (lockAppWaitForRestart) return;
  _vigiaDeAbatimentos ??=
      mudouComAbatimento().listen((_) => unawaited(banco.atualizarPendentes()));
  unawaited(procurarAtualizacaoAoAbrir());
  unawaited(banco.sincronizarAoVoltar());
}

StreamSubscription<void>? _vigiaDeAbatimentos;

const _entreLeituras = Duration(minutes: 5);

/// Transação que entra já com categoria só pede validação se for destes últimos dias.
const diasRecentes = 7;

/// O que a tela precisa saber.
class EstadoBanco {
  /// Só para os testes da tela montarem um estado sem servidor.
  @visibleForTesting
  EstadoBanco.deDados(
    DadosBanco dados, {
    String? ultimoErro,
    bool reconectar = false,
    bool sincronizando = false,
  }) : this._(
          dados,
          ultimoErro: ultimoErro,
          reconectar: reconectar,
          sincronizando: sincronizando,
        );

  EstadoBanco._(
    DadosBanco dados, {
    this.ultimoErro,
    this.reconectar = false,
    this.sincronizando = false,
  })  : conectado = dados.token != null,
        endereco = dados.endereco ?? enderecoPadrao,
        contas = [for (final c in dados.contas) ContaBanco.fromJson(c)],
        escolhidas = dados.escolhidas,
        contasSemCarteira = [
          for (final e in dados.escolhidas)
            if (dados.semCarteira.contains(e.id)) e,
        ],
        dataInicio =
            dados.dataInicio == null ? null : DateTime.parse(dados.dataInicio!),
        ultimaSincronizacao = dados.ultimaSincronizacao;

  final bool conectado;

  /// O servidor recusou o token: pedir a senha de novo. As contas escolhidas continuam valendo.
  final bool reconectar;
  final bool sincronizando;
  final String endereco;

  /// Todas as contas da última leitura, inclusive as de conexão removida (`removida`).
  final List<ContaBanco> contas;
  final List<ContaEscolhida> escolhidas;

  /// Escolhidas que pararam de importar: a carteira foi apagada no app e as transações não estão noutra, em real.
  final List<ContaEscolhida> contasSemCarteira;
  final DateTime? dataInicio;

  /// Última leitura que deu certo.
  final DateTime? ultimaSincronizacao;
  final String? ultimoErro;

  /// Contas ativas que o usuário ainda não escolheu. Só o id atual conta: uma conexão antiga religada aparece de novo.
  List<ContaBanco> get contasNovas {
    final conhecidas = {for (final e in escolhidas) e.id};
    return [
      for (final c in contas)
        if (!c.removida && !conhecidas.contains(c.id)) c,
    ];
  }
}

/// Conta marcada na tela. `carteira` só quando o usuário disser que ela continua uma carteira que já existe; sem isso
/// a conta mantém a carteira atual ou ganha uma própria.
typedef EscolhaDeConta = ({String conta, String? carteira});

class ServicoBanco {
  ServicoBanco(Future<Directory> Function() pasta)
      : _arquivo = ArquivoBanco(pasta);

  final ArquivoBanco _arquivo;
  DadosBanco? _dados;
  Future<void> _fila = Future.value();
  Future<void>? _sincronizacao;

  ValueListenable<EstadoBanco> get estado => _estado;
  final _estado = ValueNotifier(EstadoBanco._(const DadosBanco()));

  /// Transações do banco que esperam a validação, das mais novas para as mais antigas.
  ValueListenable<List<Pendente>> get pendentes => _pendentes;
  final _pendentes = ValueNotifier<List<Pendente>>(const []);

  /// Relê a fila: o usuário pode ter mexido nas transações pelas telas do Cashew.
  Future<String?> atualizarPendentes() => _emFila(() async {
        await _atualizarPendentes();
        unawaited(avisarPendentes(novas: 0, total: _pendentes.value.length));
      });

  /// Confirma a transação; com [categoria], troca para ela antes.
  Future<String?> validar(Pendente p, {TransactionCategory? categoria}) =>
      _emFila(() async {
        final atual = await _comoEsta(p);
        if (atual == null) return;
        if (categoria != null) await gravarCategoria(atual, categoria);
        await _tirarDaFila([p.chave]);
      });

  /// Liga a um empréstimo, o escolhido ou o de uma pessoa nova com [nome], e tira da fila.
  Future<String?> emprestar(Pendente p,
          {Objective? emprestimo, String? nome}) =>
      _emFila(() async {
        final atual = await _comoEsta(p);
        if (atual == null) return;
        await database.transaction(
            () => gravarEmprestimo(atual, emprestimo: emprestimo, nome: nome));
        await _tirarDaFila([p.chave]);
      });

  /// Desfaz o que a Validar gravou em [p], seja qual for o tipo: volta como estava e a esperar a validação. [par] é a
  /// outra ponta de "os dois não contam", como estava antes.
  Future<String?> desfazer(Pendente p,
          {Transaction? par, bool parNaFila = false}) =>
      _emFila(() async {
        await database.transaction(() async {
          await gravarComoEra(p, par);
          await _porNaFila(
              {p.chave, if (par != null && parNaFila) par.transactionPk});
        });
        await _atualizarPendentes();
      });

  /// "Não sei": vai para a categoria própria e sai da fila.
  Future<String?> naoSei(Pendente p) => _emFila(() async {
        final atual = await _comoEsta(p);
        if (atual == null) return;
        await gravarNaoSei(atual);
        await _tirarDaFila([p.chave]);
      });

  /// Fora de entrada, saída e orçamento, e fora da fila. `par`: a outra ponta de um Pix devolvido.
  Future<String?> naoConta(String chave, {String? par}) => _emFila(() async {
        final chaves = [chave, if (par != null) par];
        await database.transaction(() async {
          for (final c in chaves) {
            await gravarNaoConta(c);
          }
        });
        await _tirarDaFila(chaves);
      });

  /// O recebido desconta do gasto escolhido e sai da fila.
  Future<String?> abater(String chave, String gasto) => _emFila(() async {
        await gravarAbatimento(chave, gasto);
        await _tirarDaFila([chave]);
      });

  /// Desfaz os dois acima: volta a contar e a esperar a validação.
  Future<String?> voltarAContar(String chave) => _emFila(() async {
        // O arquivo é gravado antes de a transação fechar: fora da fila, ela ficaria sem categoria e sem aviso.
        await database.transaction(() async {
          await gravarQueConta(chave);
          await _porNaFila({chave});
        });
        await _atualizarPendentes();
      });

  /// A outra ponta provável de um Pix devolvido, para o usuário confirmar.
  Future<Transaction?> devolucaoProvavel(Transaction t) async =>
      devolucaoDe(t, pessoasDe(await _carregar()));

  /// Troca a categoria; a transação continua na fila até ser confirmada.
  Future<String?> categorizar(Pendente p, TransactionCategory categoria) =>
      _emFila(() async {
        final atual = await _comoEsta(p);
        if (atual == null) return;
        await gravarCategoria(atual, categoria);
        await _atualizarPendentes();
      });

  /// A pendente como está agora no app. O toque espera a leitura do banco terminar, e o usuário pode ter mexido na
  /// transação pelo Cashew: gravar a cópia que a tela mostrava traria de volta o que saiu e desfaria a edição.
  /// Nulo: não está mais na fila.
  Future<Pendente?> _comoEsta(Pendente p) async {
    await _atualizarPendentes();
    return _pendentes.value.where((a) => a.chave == p.chave).firstOrNull;
  }

  Future<void> _tirarDaFila(List<String> chaves) async {
    final dados = await _carregar();
    if (chaves.any((c) => dados.aValidar?.contains(c) ?? false)) {
      await _guardar(
          dados.copyWith(aValidar: {...?dados.aValidar}..removeAll(chaves)));
    }
    await _atualizarPendentes();
    unawaited(avisarPendentes(novas: 0, total: _pendentes.value.length));
  }

  Future<void> _porNaFila(Set<String> chaves) async {
    final dados = await _carregar();
    final fila = dados.aValidar;
    final doBanco = chaves.where((c) => c.startsWith(prefixoBanco));
    // Fila ainda não montada: ela nasce com o que está sem categoria.
    if (fila == null || doBanco.isEmpty) return;
    await _guardar(dados.copyWith(aValidar: {...fila, ...doBanco}));
  }

  Future<void> _atualizarPendentes() async {
    // Numa transação só, pelo mesmo motivo de `voltarAContar`.
    await database
        .transaction(() async => _porNaFila(await acertarAbatimentos()));
    final dados = await _carregar();
    if (dados.token == null) {
      _pendentes.value = const [];
      return;
    }
    final (fila, pendentes) = await lerPendentes(dados);
    if (fila.length != dados.aValidar?.length) {
      await _guardar(dados.copyWith(aValidar: fila));
    }
    _pendentes.value = pendentes;
  }

  Future<String?> parear({
    required String endereco,
    required String senha,
    required String nomeDoAparelho,
  }) =>
      _emFila(() async {
        final dados = await _carregar();
        final servidor = normalizarEndereco(endereco);
        final token = await parearNoServidor(servidor, senha, nomeDoAparelho);
        // O cursor é do servidor anterior: a próxima leitura é completa.
        await _guardar(dados.copyWith(
          endereco: servidor,
          token: () => token,
          cursor: () => null,
        ));
        _publicar();
        await _sincronizar();
      });

  /// Apaga o token deste aparelho. As transações, as contas escolhidas e o registro ficam.
  Future<String?> desconectar() => _emFila(() async {
        await _guardar((await _carregar()).copyWith(token: () => null));
        await _atualizarPendentes();
        unawaited(avisarPendentes(novas: 0, total: 0));
        _publicar();
      });

  /// "Apagar todos os dados" do Cashew: sem o banco local, o token, as contas e o registro deste aparelho saem juntos.
  Future<String?> esquecerTudo() => _emFila(() async {
        await _arquivo.apagar();
        _dados = const DadosBanco();
        _pendentes.value = const [];
        unawaited(avisarPendentes(novas: 0, total: 0));
        _publicar();
      });

  /// Confere, sem internet, se as carteiras das contas ainda existem. A tela chama ao abrir: quem apagou uma carteira
  /// vê a conta parada antes de salvar qualquer coisa.
  Future<String?> conferirCarteiras() => _emFila(() async {
        await _conferir();
        _publicar(erro: _estado.value.ultimoErro);
      });

  /// Guarda as contas marcadas e cria as carteiras que faltam. `contas` são as que a tela mostra marcadas; a conta
  /// desconectada no banco, que a tela não deixa marcar, continua valendo sozinha. Marcar uma conta que está em
  /// `contasSemCarteira` cria a carteira de novo e traz outra vez as transações que saíram com ela. Não sincroniza:
  /// chame `sincronizar()` em seguida.
  Future<String?> escolherContas({
    required List<EscolhaDeConta> contas,
    required DateTime dataInicio,
  }) =>
      _emFila(() async {
        final guardados = await _carregar();
        // O arquivo é gravado antes de a transação fechar: se a gravação falhar, a carteira criada é desfeita. Com a
        // carteira refeita e o registro antigo, as transações dela não voltariam.
        await database.transaction(() async {
          final dados = await _comCarteirasConferidas(guardados);
          // As contas que a tela já mostrava paradas: só essas o usuário pode ter marcado de novo.
          final novos =
              await _comContasEscolhidas(dados, contas, guardados.semCarteira);
          await _guardar(novos.copyWith(
            dataInicio: diaDe(dataInicio),
            cursor: () => null,
          ));
        });
        // Nenhuma leitura aconteceu: o erro e o pedido de reconexão da última continuam valendo.
        _publicar(erro: _estado.value.ultimoErro);
      });

  /// Uma por vez: chamada durante outra, espera a que está em andamento. Sem conexão configurada não faz nada.
  Future<void> sincronizar() => _sincronizacao ??=
      _emFila(_sincronizar).whenComplete(() => _sincronizacao = null);

  /// O Cashew avisa a volta ao app até ao fechar a barra de notificações, e cada leitura relê as transações do banco
  /// que estão no app. Dentro do intervalo, só lê de novo se a última falhou.
  Future<void> sincronizarAoVoltar() async {
    final EstadoBanco(:ultimaSincronizacao, :ultimoErro) = _estado.value;
    if (ultimoErro == null &&
        ultimaSincronizacao != null &&
        DateTime.now().difference(ultimaSincronizacao).abs() < _entreLeituras) {
      return;
    }
    await sincronizar();
  }

  /// Uma ação por vez: senão a gravação de uma sincronização em andamento desfaria a escolha de contas. Devolve o erro.
  Future<String?> _emFila(Future<void> Function() acao) {
    final resultado = _fila.then((_) async {
      try {
        await acao();
        return null;
      } catch (e) {
        return _mensagemDe(e);
      }
    });
    _fila = resultado;
    return resultado;
  }

  Future<DadosBanco> _carregar() async => _dados ??= await _arquivo.ler();

  Future<void> _guardar(DadosBanco dados) async {
    await _arquivo.gravar(dados);
    _dados = dados;
  }

  Future<DadosBanco> _conferir() async {
    final dados = await _carregar();
    // Sem conta escolhida não há o que parar; o registro é acertado quando uma for marcada.
    if (dados.escolhidas.isEmpty) return dados;
    final conferidos = await _comCarteirasConferidas(dados);
    if (!identical(conferidos, dados)) await _guardar(conferidos);
    return conferidos;
  }

  void _publicar({
    String? erro,
    bool tokenRecusado = false,
    bool sincronizando = false,
  }) {
    _estado.value = EstadoBanco._(
      _dados ?? const DadosBanco(),
      ultimoErro: erro,
      // Token recusado continua recusado depois de uma queda de rede; só uma leitura boa ou outro pareamento limpa.
      reconectar: tokenRecusado || erro != null && _estado.value.reconectar,
      sincronizando: sincronizando,
    );
  }

  Future<void> _sincronizar() async {
    try {
      final token = (await _carregar()).token;
      if (token == null) return _publicar();
      // Antes de falar com o servidor: sem internet a tela também fica sabendo da carteira apagada.
      var dados = await _conferir();
      final filaAntes = dados.aValidar;
      // Antes de falar com o servidor: sem internet a fila aparece do mesmo jeito.
      await _atualizarPendentes();
      dados = await _carregar();
      _publicar(erro: _estado.value.ultimoErro, sincronizando: true);
      final importa =
          dados.escolhidas.any((e) => !dados.semCarteira.contains(e.id));
      // Sem conta para importar, só interessa a lista de contas, que vem inteira em qualquer leitura.
      var desde =
          importa ? dados.cursor : DateTime.now().toUtc().toIso8601String();
      while (true) {
        final leitura = await lerDoServidor(dados.endereco!, token, desde);
        final lidos = dados;
        // O arquivo é gravado antes de a transação fechar: uma remoção gravada no app com o registro antigo em arquivo
        // faria a transação que a substitui parecer apagada pelo usuário, e ela nunca entraria.
        dados = await database.transaction(() async {
          final novos = await _importar(lidos, leitura);
          await _guardar(novos);
          return novos;
        });
        // Cursor nulo depois de uma leitura parcial: ela não bastou.
        if (desde == null || !importa || dados.cursor != null) break;
        desde = null;
      }
      await _atualizarPendentes();
      final fila = _pendentes.value;
      unawaited(avisarPendentes(
        // Fila recém-montada não é novidade: é o que já estava no app.
        novas: filaAntes == null
            ? 0
            : fila.where((p) => !filaAntes.contains(p.chave)).length,
        total: fila.length,
      ));
      _publicar();
    } catch (e) {
      _publicar(
        erro: _mensagemDe(e),
        tokenRecusado: e is FalhaBanco && e.tokenRecusado,
      );
    }
  }
}

// O texto do erro do banco local traz o comando e os dados da transação: na tela vai só o tipo.
String _mensagemDe(Object erro) => erro is FalhaBanco
    ? erro.mensagem
    : 'Não foi possível gravar no app (${erro.runtimeType}).';

/// Dentro de uma transação do banco local. Devolve o que guardar em arquivo antes de ela fechar; com o cursor nulo
/// quando a leitura parcial não bastou (conta reconectada, registro perdido, banco local trocado ou conta que voltou a
/// ter carteira).
Future<DadosBanco> _importar(DadosBanco lidosAntes, Leitura leitura) async {
  // De novo, agora na transação: uma carteira pode ter sido apagada ou juntada durante a leitura.
  final dados = await _comCarteirasConferidas(lidosAntes);
  final comCarteira = [
    for (final e in dados.escolhidas)
      if (!dados.semCarteira.contains(e.id)) e,
  ];
  final recente =
      diaDe(DateTime.now().subtract(const Duration(days: diasRecentes)));
  final lidos = dados.copyWith(
    contas: leitura.contas,
    ultimaSincronizacao: DateTime.now(),
    contrapartes: {
      ...?dados.contrapartes,
      for (final t in leitura.resposta.transacoes)
        if (t.contraparte?.trim() case final nome? when nome.isNotEmpty)
          t.id: nome,
    },
  );
  if (comCarteira.isEmpty) return lidos.copyWith(cursor: () => null);

  await garantirCategorias();
  final locais = await transacoesDoBanco();
  final noApp = {for (final l in locais) l.chave};
  final apagadas = await transacoesApagadas();
  // Fora do app sem exclusão registrada, a transação não foi apagada por ninguém: o banco local foi trocado (backup
  // restaurado, app zerado). Ela volta, e só a leitura completa a traz.
  final importadas = [
    for (final i in dados.registro.importadas)
      if (noApp.contains(i.chave) || apagadas.contains(i.chave)) i,
  ];
  final trocado = importadas.length < dados.registro.importadas.length;
  final plano = planejarImportacao(
    resposta: leitura.resposta,
    contas: comCarteira,
    paradas: [
      for (final e in dados.escolhidas)
        if (dados.semCarteira.contains(e.id)) e,
    ],
    dataInicio: dados.dataInicio!,
    registro: Registro(importadas),
    locais: locais,
    titulos: await titulosAssociados(),
    totais: await totaisDasCarteiras(),
  );
  await aplicarPlano(plano);
  final atualizadas = {
    for (final (i, e) in comCarteira.indexed) e: plano.contas[i],
  };
  return lidos.copyWith(
    escolhidas: [for (final e in dados.escolhidas) atualizadas[e] ?? e],
    registro: plano.registro,
    // Ajuste de saldo (transferência entre contas, fatura, saldo inicial) não pede validação. Nem o histórico que
    // entra já com categoria ao conectar uma conta: só o que está sem categoria ou é da última semana.
    aValidar: dados.aValidar == null
        ? null
        : {
            ...dados.aValidar!,
            for (final l in plano.inserir)
              if (l.categoria == categoriaAClassificar ||
                  l.categoria != categoriaAjuste &&
                      l.data.compareTo(recente) >= 0)
                l.chave,
          },
    cursor: () =>
        (trocado || dados.cursor == null) && !leitura.resposta.completa
            ? null
            : plano.proximoDesde,
  );
}

/// Dentro de uma transação do banco local, com as carteiras já conferidas: cria as carteiras que faltam e acerta o
/// registro com elas. `avisadas` são as contas que a tela já mostrava sem carteira.
Future<DadosBanco> _comContasEscolhidas(
  DadosBanco dados,
  List<EscolhaDeConta> escolhas,
  Set<String> avisadas,
) async {
  final carteiras = await chavesDasCarteirasEmReal();
  final existentes = await chavesDasCarteiras();
  final doBanco = {
    for (final c in dados.contas) c['id'] as String: ContaBanco.fromJson(c),
  };
  final marcadas = {for (final e in escolhas) e.conta};
  // A que a tela não deixa marcar.
  bool desconectada(ContaEscolhida e) =>
      !marcadas.contains(e.id) && doBanco[e.id]?.removida != false;
  // A que a tela mostrava desmarcada, com o aviso, e ninguém marcou de novo.
  bool parada(ContaEscolhida e) =>
      !marcadas.contains(e.id) &&
      avisadas.contains(e.id) &&
      doBanco[e.id]?.removida == false;
  var importadas =
      await _semAsQueSairamComACarteira(dados.registro.importadas, carteiras);
  final escolhidas = <ContaEscolhida>[];
  for (final (:conta, :carteira) in escolhas) {
    final guardada = dados.escolhidas.where((e) => e.id == conta).firstOrNull;
    if (guardada != null &&
        carteira == null &&
        !carteiras.contains(guardada.carteira) &&
        !avisadas.contains(conta)) {
      // A tela ainda mostrava a conta marcada: quem apagou a carteira não pediu para ela voltar.
      escolhidas.add(guardada);
      continue;
    }
    final antes = guardada ?? _comoEra(doBanco, conta, importadas);
    // Conta que volta a ser marcada vale como na primeira vez, que é o que a tela mostra: carteira nova, salvo escolha.
    final destino = carteira ??
        (guardada != null && carteiras.contains(guardada.carteira)
            ? guardada.carteira
            : carteiraDaConta(conta));
    if (carteira != null || existentes.contains(destino)) {
      // A escolhida na tela tem de existir; a da própria conta pode ter passado para outra moeda.
      await conferirCarteira(destino);
    } else {
      await criarCarteira(destino, antes.name);
    }
    carteiras.add(destino);
    importadas = _noDestino(importadas, antes, destino);

    escolhidas.add(antes.com(
      carteira: destino,
      idsAnteriores: [
        ...antes.idsAnteriores,
        // A conta desconectada que esta passa a continuar. Só por escolha do usuário: duas contas podem dividir uma
        // carteira sem ser a mesma.
        for (final e in dados.escolhidas)
          if (e.carteira == carteira && desconectada(e)) ...e.ids,
      ],
    ));
  }
  escolhidas.addAll([
    for (final e in dados.escolhidas)
      // Conta parada: salvar outra mudança não a tira da lista, senão ela perderia o aviso e não retomaria quando a
      // carteira voltasse para real.
      // Conta desconectada no banco: a tela não a deixa marcar, e ela continua valendo para reconhecer o que já entrou
      // e passar a carteira à sucessora. Sai quando a carteira foi apagada ou uma conta marcada a continua.
      if (parada(e) ||
          desconectada(e) &&
              carteiras.contains(e.carteira) &&
              !escolhas.any((m) => m.carteira == e.carteira))
        e,
  ]);
  return dados.copyWith(
    escolhidas: escolhidas,
    semCarteira: {
      for (final e in escolhidas)
        if (!carteiras.contains(e.carteira)) e.id,
    },
    registro: Registro(importadas),
  );
}

/// A conta que não estava marcada, como o registro a guarda: a carteira que serve de chave ao que já entrou por ela e as
/// contas que ela continuava. Sem isto o registro ficaria na carteira antiga, e a próxima reconexão do banco duplicaria
/// na carteira de agora o que já entrou.
ContaEscolhida _comoEra(
  Map<String, ContaBanco> doBanco,
  String id,
  List<Importada> importadas,
) {
  final conta = doBanco[id];
  if (conta == null) throw const FalhaBanco('Conta desconhecida.');
  final dela = [
    for (final i in importadas)
      if (i.vinculos.any((v) => v.conta == id)) i,
  ];
  final carteiras = {for (final i in dela) i.carteira};
  final nova = ContaEscolhida.deConta(conta);
  if (carteiras.length != 1) return nova;
  return nova.com(
    carteira: carteiras.single,
    idsAnteriores: {
      for (final i in dela)
        for (final v in i.vinculos)
          // Conta ativa na mesma carteira é outra conta, não uma anterior.
          if (v.conta != id && doBanco[v.conta]?.removida != false) v.conta,
    }.toList(),
  );
}

/// Onde ficam a conta e o registro que estavam na carteira principal quando ela foi apagada: uma chave que nenhuma
/// carteira tem.
const _principalApagada = '${prefixoBanco}principal-apagada';

/// As contas e o registro acertados com as carteiras que existem agora no app. Devolve o próprio `dados` quando nada
/// mudou.
///
/// A carteira de uma conta some sem as transações saírem do app quando o Cashew lhe troca a chave (ao apagar a carteira
/// principal, outra assume a chave "0") ou quando o usuário junta duas carteiras: a conta passa a lançar onde as
/// transações dela estão. Carteira apagada com transações da conta dentro, sem transação no app, com elas espalhadas ou
/// numa carteira noutra moeda: a conta fica sem carteira, e só volta marcada de novo na tela. Carteira que existe mas
/// deixou de estar em real: a conta para e retoma sozinha quando a moeda volta.
Future<DadosBanco> _comCarteirasConferidas(DadosBanco dados) async {
  final carteiras = await chavesDasCarteirasEmReal();
  final exclusoes = await exclusoesDaCarteira(carteiraPrincipal);
  final daPrincipal = exclusoes - (dados.exclusoesDaPrincipal ?? exclusoes);
  final paradas = {
    for (final e in dados.escolhidas)
      if (dados.semCarteira.contains(e.id)) e.carteira,
  };
  final sumidas = {
    // A chave da principal continua existindo depois de apagada, com a carteira que o Cashew pôs no lugar.
    if (daPrincipal > 0) carteiraPrincipal,
    for (final e in dados.escolhidas)
      // A conta que já parou não segue mais nada: senão iria atrás de uma transação que o usuário levou para outra
      // carteira antes de apagar a dela.
      if (!carteiras.contains(e.carteira) && !dados.semCarteira.contains(e.id))
        e.carteira,
    // Conta desmarcada: o registro segue as transações, senão a sucessora dela não as reconheceria na carteira de agora.
    for (final i in dados.registro.importadas)
      if (!carteiras.contains(i.carteira) && !paradas.contains(i.carteira))
        i.carteira,
  };
  var mudou = false;
  var escolhidas = dados.escolhidas;
  var importadas = dados.registro.importadas;
  if (sumidas.isNotEmpty) {
    final ondeEsta = {
      for (final l in await transacoesDoBanco()) l.chave: l.carteira,
    };
    for (final sumida in sumidas) {
      final dela = [
        for (final i in importadas)
          if (i.carteira == sumida) i.chave,
      ];
      final comEla = sumida == carteiraPrincipal
          ? await apagadasComACarteira(sumida, vezes: daPrincipal)
          : await apagadasComACarteira(sumida);
      final destinos = {
        for (final chave in dela)
          if (ondeEsta[chave] case final onde?) onde,
      };
      final segue = !dela.any(comEla.contains) &&
          destinos.length == 1 &&
          await carteiraEmReal(destinos.single);
      // Parada, a conta fica na chave que sumiu. Só a da principal não some: dela a conta e o registro saem, para nada
      // lançar nem ser reconhecido na carteira que tomou o lugar.
      final destino = segue
          ? destinos.single
          : sumida == carteiraPrincipal && daPrincipal > 0
              ? _principalApagada
              : null;
      if (destino == null) continue;
      mudou = true;
      escolhidas = [
        for (final e in escolhidas)
          e.carteira == sumida ? e.com(carteira: destino) : e,
      ];
      importadas = [
        for (final i in importadas)
          if (i.carteira != sumida)
            i
          // O que saiu do app com a principal sai do registro, para voltar quando a conta for marcada de novo.
          else if (segue ||
              !comEla.contains(i.chave) ||
              ondeEsta.containsKey(i.chave))
            i.naCarteira(destino, levada: segue),
      ];
    }
  }
  final semCarteira = {
    for (final e in escolhidas)
      if (!carteiras.contains(e.carteira)) e.id,
  };
  // A carteira da conta parada voltou sem passar pela tela (backup restaurado): enquanto ficou sem, as transações
  // passaram sem entrar.
  final voltou = dados.semCarteira.difference(semCarteira).isNotEmpty;
  if (!mudou &&
      exclusoes == dados.exclusoesDaPrincipal &&
      setEquals(semCarteira, dados.semCarteira)) {
    return dados;
  }
  return dados.copyWith(
    escolhidas: escolhidas,
    semCarteira: semCarteira,
    exclusoesDaPrincipal: exclusoes,
    registro: Registro(importadas),
    cursor: voltou ? () => null : null,
  );
}

/// O registro sem o que o Cashew apagou junto com uma carteira: é o que volta quando a conta é marcada de novo. O que o
/// usuário apagou uma a uma, ou levou para outra carteira, continua no registro e não entra outra vez.
Future<List<Importada>> _semAsQueSairamComACarteira(
  List<Importada> importadas,
  Set<String> carteiras,
) async {
  final sairam = {
    for (final sumida
        in {for (final i in importadas) i.carteira}.difference(carteiras))
      sumida: await apagadasComACarteira(sumida),
  };
  return [
    for (final i in importadas)
      if (!(sairam[i.carteira]?.contains(i.chave) ?? false)) i,
  ];
}

/// O registro depois de a conta `antes` passar a lançar na carteira `destino`.
List<Importada> _noDestino(
  List<Importada> importadas,
  ContaEscolhida antes,
  String destino,
) {
  if (antes.carteira == destino) return importadas;
  // Sem isto, uma reconexão do banco não reconheceria na carteira nova o que entrou pela antiga.
  return [
    for (final i in importadas)
      if (i.carteira == antes.carteira &&
          i.vinculos.any((v) => antes.ids.contains(v.conta)))
        i.naCarteira(destino)
      else
        i,
  ];
}
