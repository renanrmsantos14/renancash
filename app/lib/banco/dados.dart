import 'dart:convert';
import 'dart:io';

import 'package:banco_nucleo/banco_nucleo.dart';

/// Tudo o que o importador guarda, num arquivo só: contas, registro e cursor precisam mudar juntos.
class DadosBanco {
  const DadosBanco({
    this.endereco,
    this.token,
    this.contas = const [],
    this.escolhidas = const [],
    this.semCarteira = const {},
    this.exclusoesDaPrincipal,
    this.dataInicio,
    this.registro = const Registro(),
    this.cursor,
    this.ultimaSincronizacao,
    this.contrapartes,
    this.aValidar,
  });

  factory DadosBanco.fromJson(Map<String, dynamic> json) {
    var registro = const Registro();
    var cursor = json['cursor'] as String?;
    try {
      registro = Registro.fromJson(json['registro'] as Map<String, dynamic>);
    } on FormatException {
      // Versão desconhecida: o registro é refeito pelo que está no app, e isso pede leitura completa.
      cursor = null;
    }
    final ultima = json['ultimaSincronizacao'] as String?;
    final contrapartes = json['contrapartes'] as Map<String, dynamic>?;
    // Arquivo de antes de o app guardar os nomes: só a leitura completa os traz.
    if (contrapartes == null) cursor = null;
    return DadosBanco(
      endereco: json['endereco'] as String?,
      token: json['token'] as String?,
      contas: (json['contas'] as List<dynamic>).cast<Map<String, dynamic>>(),
      escolhidas: [
        for (final e in json['escolhidas'] as List<dynamic>)
          ContaEscolhida.fromJson(e as Map<String, dynamic>),
      ],
      semCarteira:
          (json['semCarteira'] as List<dynamic>).cast<String>().toSet(),
      exclusoesDaPrincipal: json['exclusoesDaPrincipal'] as int?,
      dataInicio: json['dataInicio'] as String?,
      registro: registro,
      cursor: cursor,
      ultimaSincronizacao: ultima == null ? null : DateTime.parse(ultima),
      contrapartes: contrapartes?.cast<String, String>(),
      aValidar: (json['aValidar'] as List<dynamic>?)?.cast<String>().toSet(),
    );
  }

  final String? endereco;
  final String? token;

  /// Contas como o servidor mandou na última leitura.
  final List<Map<String, dynamic>> contas;
  final List<ContaEscolhida> escolhidas;

  /// Ids de contas escolhidas cuja carteira não existe mais no app.
  final Set<String> semCarteira;

  /// Quantas vezes a carteira principal tinha sido apagada no app na última conferência das carteiras. Nulo: ainda não
  /// houve conferência.
  final int? exclusoesDaPrincipal;

  /// `AAAA-MM-DD`.
  final String? dataInicio;
  final Registro registro;

  /// `desde` da próxima leitura; nulo = completa.
  final String? cursor;
  final DateTime? ultimaSincronizacao;

  /// Nome de quem pagou ou recebeu, por id da transação no banco. Nulo: arquivo de antes de o app os guardar.
  final Map<String, String>? contrapartes;

  /// Chaves das transações do banco que esperam a validação do usuário. Nulo: a fila ainda não foi montada.
  final Set<String>? aValidar;

  /// `token` e `cursor` vêm como função para poderem voltar a nulo.
  DadosBanco copyWith({
    String? endereco,
    String? Function()? token,
    List<Map<String, dynamic>>? contas,
    List<ContaEscolhida>? escolhidas,
    Set<String>? semCarteira,
    int? exclusoesDaPrincipal,
    String? dataInicio,
    Registro? registro,
    String? Function()? cursor,
    DateTime? ultimaSincronizacao,
    Map<String, String>? contrapartes,
    Set<String>? aValidar,
  }) =>
      DadosBanco(
        endereco: endereco ?? this.endereco,
        token: token == null ? this.token : token(),
        contas: contas ?? this.contas,
        escolhidas: escolhidas ?? this.escolhidas,
        semCarteira: semCarteira ?? this.semCarteira,
        exclusoesDaPrincipal: exclusoesDaPrincipal ?? this.exclusoesDaPrincipal,
        dataInicio: dataInicio ?? this.dataInicio,
        registro: registro ?? this.registro,
        cursor: cursor == null ? this.cursor : cursor(),
        ultimaSincronizacao: ultimaSincronizacao ?? this.ultimaSincronizacao,
        contrapartes: contrapartes ?? this.contrapartes,
        aValidar: aValidar ?? this.aValidar,
      );

  Map<String, dynamic> toJson() => {
        'endereco': endereco,
        'token': token,
        'contas': contas,
        'escolhidas': [for (final e in escolhidas) e.toJson()],
        'semCarteira': semCarteira.toList(),
        'exclusoesDaPrincipal': exclusoesDaPrincipal,
        'dataInicio': dataInicio,
        'registro': registro.toJson(),
        'cursor': cursor,
        'ultimaSincronizacao': ultimaSincronizacao?.toIso8601String(),
        'contrapartes': contrapartes,
        'aValidar': aValidar?.toList(),
      };
}

/// Arquivo na pasta privada do app. Fica fora das configurações do Cashew porque elas vão para o backup e a exportação.
class ArquivoBanco {
  const ArquivoBanco(this._pasta);

  final Future<Directory> Function() _pasta;

  Future<File> get _arquivo async =>
      File('${(await _pasta()).path}/banco.json');

  Future<DadosBanco> ler() async {
    final arquivo = await _arquivo;
    if (!await arquivo.exists()) return const DadosBanco();
    // Erro de disco sobe; conteúdo estragado, não.
    final bytes = await arquivo.readAsBytes();
    try {
      return DadosBanco.fromJson(
          jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>);
    } catch (_) {
      // Ilegível: volta a "não conectado". Reconectar relê tudo e reconhece o que já está no app.
      return const DadosBanco();
    }
  }

  Future<void> apagar() async {
    final arquivo = await _arquivo;
    if (await arquivo.exists()) await arquivo.delete();
  }

  Future<void> gravar(DadosBanco dados) async {
    final arquivo = await _arquivo;
    await arquivo.parent.create(recursive: true);
    // A troca de nome é atômica: um corte no meio da escrita deixa o arquivo anterior inteiro.
    final novo = File('${arquivo.path}.novo');
    await novo.writeAsString(jsonEncode(dados), flush: true);
    await novo.rename(arquivo.path);
  }
}
