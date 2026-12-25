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
import 'package:budget/struct/settings.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

const enderecoPadrao = 'https://renancash.renanrmsantos14.workers.dev';

final banco = ServicoBanco(getApplicationSupportDirectory);

/// Gancho de `main.dart`, logo depois de `initializeSettings()`: num backup restaurado ou app zerado
/// (`hasOnboarded` volta a falso), o que falta no banco local não foi apagado pelo usuário.
Future<void> prepararBanco() async {
  if (isDatabaseImportedOnThisSession ||
      appStateSettings['hasOnboarded'] != true) {
    await banco.esquecerImportadas();
  }
}

/// Gancho ao abrir e ao voltar para o app. Não espera: o app abre normal sem internet.
void sincronizarBanco() {
  // Backup recém-importado ou app zerado: até reiniciar, o banco aberto não é o que vale.
  if (lockAppWaitForRestart) return;
  unawaited(banco.sincronizar());
}

/// O que a tela precisa saber.
class EstadoBanco {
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

  /// Escolhidas que pararam de importar porque a carteira foi apagada no app.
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
  bool _esquecer = false;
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
  /// carteira de novo e traz outra vez as transações dela. Não sincroniza: chame `sincronizar()` em seguida.
  Future<String?> escolherContas({
    required List<EscolhaDeConta> contas,
    required DateTime dataInicio,
  }) =>
      _emFila(() async {
        final dados = await _carregar();
        final novos = await database
            .transaction(() => _comContasEscolhidas(dados, contas));
        await _guardar(novos.copyWith(
          dataInicio: diaDe(dataInicio),
          cursor: () => null,
        ));
        _publicar();
      });

  /// Uma por vez: chamada durante outra, espera a que está em andamento. Sem conexão configurada não faz nada.
  Future<void> sincronizar() => _sincronizacao ??=
      _emFila(_sincronizar).whenComplete(() => _sincronizacao = null);

  /// Descarta o registro e o cursor antes de qualquer leitura.
  Future<void> esquecerImportadas() {
    _esquecer = true;
    return _emFila(_carregar);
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

  Future<DadosBanco> _carregar() async {
    var dados = _dados ??= await _arquivo.ler();
    if (_esquecer) {
      if (dados.cursor != null || dados.registro.importadas.isNotEmpty) {
        dados = dados.copyWith(
          registro: const Registro(),
          cursor: () => null,
        );
        await _guardar(dados);
      }
      _esquecer = false;
    }
    return dados;
  }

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
      final importa =
          dados.escolhidas.any((e) => carteiras.contains(e.carteira));
      // Enquanto a conta ficou sem carteira, as transações dela passaram sem entrar.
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
        final r = await database.transaction(() => _importar(dados, leitura));
        await _guardar(r.dados);
        dados = r.dados;
        if (!r.relerTudo || desde == null) break;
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

/// Dentro de uma transação do banco local. Devolve o que guardar em arquivo depois que ela terminar; `relerTudo` quando
/// a leitura parcial não bastou (conta reconectada ou registro perdido).
Future<({DadosBanco dados, bool relerTudo})> _importar(
  DadosBanco dados,
  Leitura leitura,
) async {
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
  if (comCarteira.isEmpty) {
    return (dados: lidos.copyWith(cursor: () => null), relerTudo: false);
  }

  await garantirCategorias();
  final plano = planejarImportacao(
    resposta: leitura.resposta,
    contas: comCarteira,
    dataInicio: dados.dataInicio!,
    registro: dados.registro,
    locais: await transacoesDoBanco(),
    titulos: await titulosAssociados(),
  );
  await aplicarPlano(plano);
  final atualizadas = plano.contas.iterator;
  return (
    dados: lidos.copyWith(
      escolhidas: [
        for (final e in dados.escolhidas)
          if (carteiras.contains(e.carteira))
            (atualizadas..moveNext()).current
          else
            e,
      ],
      registro: plano.registro,
      cursor: () => plano.proximoDesde,
    ),
    relerTudo: plano.proximoDesde == null,
  );
}

/// Dentro de uma transação do banco local: cria as carteiras que faltam e acerta o registro com elas.
Future<DadosBanco> _comContasEscolhidas(
  DadosBanco dados,
  List<EscolhaDeConta> escolhas,
) async {
  final carteiras = await chavesDasCarteiras();
  final doBanco = {
    for (final c in dados.contas) c['id'] as String: ContaBanco.fromJson(c),
  };
  final marcadas = {for (final e in escolhas) e.conta};
  var importadas = dados.registro.importadas;
  final escolhidas = <ContaEscolhida>[];
  for (final (:conta, :carteira) in escolhas) {
    final antes = dados.escolhidas.where((e) => e.id == conta).firstOrNull;
    final base = antes ??
        (doBanco[conta] == null
            ? throw const FalhaBanco('Conta desconhecida.')
            : ContaEscolhida.deConta(doBanco[conta]!));
    if (carteira != null) await conferirCarteira(carteira);
    final destino = carteira ??
        (antes != null && carteiras.contains(antes.carteira)
            ? antes.carteira
            : carteiraDaConta(conta));

    if (carteiras.add(destino)) {
      await criarCarteira(destino, base.name);
      // O Cashew apaga as transações junto com a carteira. Se continuassem no registro, a carteira refeita ficaria vazia.
      importadas = [
        for (final i in importadas)
          if (i.carteira != destino && i.carteira != antes?.carteira) i,
      ];
    } else if (antes != null && antes.carteira != destino) {
      // Sem isto, uma reconexão do banco não reconheceria na carteira nova o que entrou pela antiga.
      importadas = [
        for (final i in importadas)
          if (i.carteira == antes.carteira &&
              i.vinculos.any((v) => antes.ids.contains(v.conta)))
            Importada(
              chave: i.chave,
              carteira: destino,
              lancado: i.lancado,
              atual: i.atual,
              categoria: i.categoria,
              vinculos: i.vinculos,
            )
          else
            i,
      ];
    }

    escolhidas.add(ContaEscolhida(
      id: base.id,
      carteira: destino,
      type: base.type,
      subtype: base.subtype,
      name: base.name,
      bank: base.bank,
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
