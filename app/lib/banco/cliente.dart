import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:banco_nucleo/banco_nucleo.dart';

/// Falha com texto pronto para a tela.
class FalhaBanco implements Exception {
  const FalhaBanco(this.mensagem, {this.tokenRecusado = false});

  final String mensagem;
  final bool tokenRecusado;

  @override
  String toString() => mensagem;
}

/// `contas` fica também como veio, para guardar em arquivo.
typedef Leitura = ({
  RespostaBanco resposta,
  List<Map<String, dynamic>> contas,
});

/// Endereço sem barra no fim e com esquema. Senha e token só saem por https; http vale apenas para o próprio aparelho.
String normalizarEndereco(String digitado) {
  final texto = digitado.trim();
  final uri = Uri.tryParse(texto.contains('://') ? texto : 'https://$texto');
  const locais = {'localhost', '127.0.0.1'};
  if (uri == null ||
      uri.host.isEmpty ||
      !(uri.isScheme('https') ||
          uri.isScheme('http') && locais.contains(uri.host))) {
    throw const FalhaBanco('Endereço do servidor inválido.');
  }
  return uri.origin;
}

/// Troca a senha do painel por um token deste aparelho.
Future<String> parearNoServidor(
  String endereco,
  String senha,
  String nome,
) async {
  final r = await _pedir(
    'POST',
    Uri.parse('$endereco/api/app/parear'),
    corpo: {'senha': senha, 'nome': nome},
  );
  final corpo = r.corpo;
  final token = corpo is Map ? corpo['token'] : null;
  if (r.status == 201 && token is String && token.isNotEmpty) return token;
  final erro = corpo is Map ? corpo['erro'] : null;
  throw FalhaBanco(erro is String ? erro : _respostaInesperada(r.status));
}

/// `desde` nulo = leitura completa.
Future<Leitura> lerDoServidor(
  String endereco,
  String token,
  String? desde,
) async {
  final r = await _pedir(
    'GET',
    Uri.parse('$endereco/api/sync').replace(
      queryParameters: desde == null ? null : {'desde': desde},
    ),
    token: token,
  );
  if (r.status == 401) {
    throw const FalhaBanco(
      'O servidor recusou este aparelho. Conecte de novo.',
      tokenRecusado: true,
    );
  }
  if (r.status != 200) throw FalhaBanco(_respostaInesperada(r.status));
  try {
    final json = r.corpo as Map<String, dynamic>;
    // O app grava o nome sem espaços nas pontas; sem isto toda transação com espaço sobrando pareceria editada.
    for (final t in json['transacoes'] as List<dynamic>) {
      t['description'] = (t['description'] as String?)?.trim();
    }
    return (
      resposta: RespostaBanco.fromJson(json),
      contas: (json['contas'] as List<dynamic>).cast<Map<String, dynamic>>(),
    );
  } catch (_) {
    throw const FalhaBanco('O servidor mandou uma resposta inválida.');
  }
}

String _respostaInesperada(int status) =>
    'O servidor respondeu com erro ($status).';

Future<({int status, Object? corpo})> _pedir(
  String metodo,
  Uri uri, {
  String? token,
  Map<String, String>? corpo,
}) async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    return await () async {
      final pedido = await http.openUrl(metodo, uri);
      // Um redirecionamento levaria o token para outro endereço.
      pedido.followRedirects = false;
      if (token != null) {
        pedido.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      if (corpo != null) {
        pedido.headers.contentType = ContentType.json;
        pedido.write(jsonEncode(corpo));
      }
      final resposta = await pedido.close();
      final texto = await utf8.decodeStream(resposta);
      Object? json;
      try {
        json = jsonDecode(texto);
      } on FormatException {
        json = null;
      }
      return (status: resposta.statusCode, corpo: json);
    }()
        .timeout(const Duration(seconds: 60));
  } on TimeoutException {
    throw const FalhaBanco('O servidor do banco demorou demais.');
  } on IOException {
    throw const FalhaBanco('Sem conexão com o servidor do banco.');
  } on FormatException {
    throw const FalhaBanco('O servidor mandou uma resposta inválida.');
  } finally {
    http.close(force: true);
  }
}
