/// Transações do banco entrando sozinhas. API para a tela Configurações › Banco:
///
/// - `banco.estado`: `ValueListenable<EstadoBanco>` com tudo o que a tela mostra.
/// - `banco.parear(endereco:, senha:, nomeDoAparelho:)`: conecta e já lista as contas em `estado`.
/// - `banco.escolherContas(contas:, dataInicio:)`: a lista completa das contas marcadas, sempre.
/// - `banco.sincronizar()`: "sincronizar agora"; o erro, se houver, fica em `estado.ultimoErro`.
/// - `banco.desconectar()`: apaga o token; as transações ficam.
///
/// Nenhum método lança exceção. Os que devolvem `String?` devolvem nulo quando deu certo, ou o erro para mostrar.
library;

import 'dart:async';
import 'dart:io';

import 'package:banco_nucleo/banco_nucleo.dart';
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
  unawaited(banco.sincronizarAoVoltar());
}

const _entreLeituras = Duration(minutes: 5);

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
        _publicar();
      });

  /// Guarda as contas marcadas e cria as carteiras que faltam. Marcar uma conta que está em `contasSemCarteira` cria a
  /// carteira de novo e traz outra vez as transações que saíram com ela. Não sincroniza: chame `sincronizar()` em
  /// seguida.
  Future<String?> escolherContas({
    required List<EscolhaDeConta> contas,
    required DateTime dataInicio,
  }) =>
      _emFila(() async {
        final dados = await _carregar();
        // O arquivo é gravado antes de a transação fechar: se a gravação falhar, a carteira criada é desfeita. Com a
        // carteira refeita e o registro antigo, as transações dela não voltariam.
        await database.transaction(() async {
          final novos = await _comContasEscolhidas(dados, contas);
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
      var dados = await _carregar();
      final token = dados.token;
      if (token == null) return _publicar();
      _publicar(erro: _estado.value.ultimoErro, sincronizando: true);
      final carteiras = await chavesDasCarteiras();
      dados = await _seguindoAsTransacoes(dados, carteiras);
      final importa =
          dados.escolhidas.any((e) => carteiras.contains(e.carteira));
      // A conta voltou a ter carteira sem passar pela tela (backup restaurado, ou as transações dela foram achadas
      // noutra carteira). Enquanto ficou sem, as transações passaram sem entrar.
      final voltou = dados.escolhidas.any((e) =>
          dados.semCarteira.contains(e.id) && carteiras.contains(e.carteira));
      // Sem conta para importar, só interessa a lista de contas, que vem inteira em qualquer leitura.
      var desde = !importa
          ? DateTime.now().toUtc().toIso8601String()
          : voltou
              ? null
              : dados.cursor;
      while (true) {
        final leitura = await lerDoServidor(dados.endereco!, token, desde);
        final lidos = dados;
        dados = await database.transaction(() => _importar(lidos, leitura));
        await _guardar(dados);
        // Cursor nulo depois de uma leitura parcial: ela não bastou.
        if (desde == null || !importa || dados.cursor != null) break;
        desde = null;
      }
      _publicar();
    } catch (e) {
      _publicar(
        erro: _mensagemDe(e),
        tokenRecusado: e is FalhaBanco && e.tokenRecusado,
      );
    }
  }
}

String _mensagemDe(Object erro) => erro is FalhaBanco
    ? erro.mensagem
    : 'Não foi possível gravar no app: $erro';

/// Dentro de uma transação do banco local. Devolve o que guardar em arquivo depois que ela terminar; com o cursor nulo
/// quando a leitura parcial não bastou (conta reconectada, registro perdido ou banco local trocado).
Future<DadosBanco> _importar(DadosBanco dados, Leitura leitura) async {
  final carteiras = await chavesDasCarteiras();
  final comCarteira = [
    for (final e in dados.escolhidas)
      if (carteiras.contains(e.carteira)) e,
  ];
  final lidos = dados.copyWith(
    contas: leitura.contas,
    semCarteira: {
      for (final e in dados.escolhidas)
        if (!carteiras.contains(e.carteira)) e.id,
    },
    ultimaSincronizacao: DateTime.now(),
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
    dataInicio: dados.dataInicio!,
    registro: Registro(importadas),
    locais: locais,
    titulos: await titulosAssociados(),
  );
  await aplicarPlano(plano);
  final atualizadas = {
    for (final (i, e) in comCarteira.indexed) e: plano.contas[i],
  };
  return lidos.copyWith(
    escolhidas: [for (final e in dados.escolhidas) atualizadas[e] ?? e],
    registro: plano.registro,
    cursor: () =>
        trocado && !leitura.resposta.completa ? null : plano.proximoDesde,
  );
}

/// Dentro de uma transação do banco local: cria as carteiras que faltam e acerta o registro com elas.
Future<DadosBanco> _comContasEscolhidas(
  DadosBanco dados,
  List<EscolhaDeConta> escolhas,
) async {
  final carteiras = await chavesDasCarteiras();
  dados = await _seguindoAsTransacoes(dados, carteiras);
  final doBanco = {
    for (final c in dados.contas) c['id'] as String: ContaBanco.fromJson(c),
  };
  final marcadas = {for (final e in escolhas) e.conta};
  var importadas =
      await _semAsQueSairamComACarteira(dados.registro.importadas, carteiras);
  final escolhidas = <ContaEscolhida>[];
  for (final (:conta, :carteira) in escolhas) {
    final antes = dados.escolhidas.where((e) => e.id == conta).firstOrNull;
    final doServidor = doBanco[conta];
    final base = antes ??
        (doServidor != null
            ? ContaEscolhida.deConta(doServidor)
            : throw const FalhaBanco('Conta desconhecida.'));
    if (carteira != null) await conferirCarteira(carteira);
    final destino = carteira ??
        (antes != null && carteiras.contains(antes.carteira)
            ? antes.carteira
            : carteiraDaConta(conta));
    if (carteiras.add(destino)) await criarCarteira(destino, base.name);
    importadas = _noDestino(importadas, antes, destino);

    escolhidas.add(base.com(
      carteira: destino,
      idsAnteriores: [
        ...base.idsAnteriores,
        // A conta que esta continua: desconectada, fora da lista e com a mesma carteira.
        for (final e in dados.escolhidas)
          if (e.carteira == destino &&
              !marcadas.contains(e.id) &&
              doBanco[e.id]?.removida != false)
            ...e.ids,
      ],
    ));
  }
  return dados.copyWith(
    escolhidas: escolhidas,
    semCarteira: {},
    registro: Registro(importadas),
  );
}

/// A carteira de uma conta some sem as transações saírem do app quando o Cashew lhe troca a chave (ao apagar a carteira
/// principal, outra assume a chave "0") ou quando o usuário junta duas carteiras. A conta passa a lançar onde as
/// transações dela estão. Carteira apagada com transações da conta dentro, sem transação no app, com elas espalhadas
/// ou numa carteira noutra moeda: a conta fica sem carteira.
Future<DadosBanco> _seguindoAsTransacoes(
  DadosBanco dados,
  Set<String> carteiras,
) async {
  final sumidas = {
    for (final e in dados.escolhidas)
      if (!carteiras.contains(e.carteira)) e.carteira,
  };
  if (sumidas.isEmpty) return dados;
  final ondeEsta = {
    for (final l in await transacoesDoBanco()) l.chave: l.carteira,
  };
  var escolhidas = dados.escolhidas;
  var importadas = dados.registro.importadas;
  for (final sumida in sumidas) {
    final dela = [
      for (final i in importadas)
        if (i.carteira == sumida) i.chave,
    ];
    final comEla = await apagadasComACarteira(sumida);
    final destinos = {
      for (final chave in dela)
        if (ondeEsta[chave] case final onde?) onde,
    };
    if (dela.any(comEla.contains) ||
        destinos.length != 1 ||
        !await carteiraEmReal(destinos.single)) {
      continue;
    }
    escolhidas = [
      for (final e in escolhidas)
        e.carteira == sumida ? e.com(carteira: destinos.single) : e,
    ];
    importadas = [
      for (final i in importadas)
        i.carteira == sumida ? i.naCarteira(destinos.single) : i,
    ];
  }
  return dados.copyWith(
    escolhidas: escolhidas,
    registro: Registro(importadas),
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
  ContaEscolhida? antes,
  String destino,
) {
  if (antes == null || antes.carteira == destino) return importadas;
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
