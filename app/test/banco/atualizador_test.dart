import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:budget/banco/atualizador.dart';
import 'package:budget/struct/settings.dart' show packageInfoGlobal;
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';

const _download =
    'https://github.com/renanrmsantos14/renancash/releases/download';

/// Uma release como a API do GitHub a devolve, com o APK `renancash2-<versao>.apk` e o `.sha256` dele.
Map<String, dynamic> release(
  String tag,
  String versao, {
  bool hash = true,
  bool rascunho = false,
  int tamanho = 1000,
  String? urlApk,
  String? urlHash,
  Object? tamanhoCru,
  String prefixo = 'renancash2',
}) {
  final apk = '$prefixo-$versao.apk';
  return {
    'tag_name': tag,
    'draft': rascunho,
    'assets': [
      {
        'name': apk,
        'browser_download_url': urlApk ?? '$_download/$tag/$apk',
        'size': tamanhoCru ?? tamanho,
      },
      if (hash)
        {
          'name': '$apk.sha256',
          'browser_download_url': urlHash ?? '$_download/$tag/$apk.sha256',
          'size': 92,
        },
    ],
  };
}

void main() {
  group('qual versão oferecer', () {
    final oficial = release('app-v5.4.3+1011', '5.4.3+1011');
    final teste = release('app-teste', '5.4.3+1015');

    test('build maior, com APK e SHA-256: oferece com os dois endereços', () {
      final nova = atualizacaoEntre([oficial], 1010, teste: false)!;
      expect(nova.versao, '5.4.3');
      expect(nova.build, 1011);
      expect(nova.tamanho, 1000);
      expect(
          nova.urlApk, '$_download/app-v5.4.3+1011/renancash2-5.4.3+1011.apk');
      expect(nova.urlSha256, '${nova.urlApk}.sha256');
    });

    test('mesmo build ou build menor: nada (não volta de versão)', () {
      expect(atualizacaoEntre([oficial], 1011, teste: false), isNull);
      expect(atualizacaoEntre([oficial], 2000, teste: false), isNull);
    });

    test('várias: vale o maior build, em qualquer ordem', () {
      final antiga = release('app-v5.4.3+1005', '5.4.3+1005');
      final maior = release('app-v5.4.4+1020', '5.4.4+1020');
      for (final lista in [
        [antiga, maior, oficial],
        [maior, oficial, antiga],
      ]) {
        final nova = atualizacaoEntre(lista, 1000, teste: false)!;
        expect(nova.build, 1020);
        expect(nova.versao, '5.4.4');
      }
    });

    test('APK oficial não enxerga a pré-release de teste; o de teste enxerga',
        () {
      expect(
          atualizacaoEntre([teste, oficial], 1010, teste: false)!.build, 1011);
      expect(atualizacaoEntre([teste], 1011, teste: false), isNull);
      expect(
          atualizacaoEntre([teste, oficial], 1010, teste: true)!.build, 1015);
    });

    test('APK de teste também recebe a oficial mais nova', () {
      final nova = release('app-v5.4.3+1030', '5.4.3+1030');
      expect(atualizacaoEntre([teste, nova], 1015, teste: true)!.build, 1030);
    });

    test('sem o SHA-256 ao lado: não oferece', () {
      final semHash = release('app-v5.4.3+1011', '5.4.3+1011', hash: false);
      expect(atualizacaoEntre([semHash], 1010, teste: false), isNull);
    });

    test('a maior sem SHA-256 não esconde a anterior, que tem', () {
      final semHash = release('app-v5.4.3+1020', '5.4.3+1020', hash: false);
      expect(atualizacaoEntre([semHash, oficial], 1010, teste: false)!.build,
          1011);
    });

    test('rascunho: não oferece', () {
      final rascunho = release('app-v5.4.3+1011', '5.4.3+1011', rascunho: true);
      expect(atualizacaoEntre([rascunho], 1010, teste: false), isNull);
    });

    test('APK do RenanCash antigo ou de nome estranho: não oferece', () {
      for (final r in [
        release('v5.4.46+2000', '5.4.46+2000', prefixo: 'renancash'),
        release('app-v5.4.3+1011', '5.4.3', prefixo: 'renancash2'),
        release('app-v5.4.3+1011', '5.4.3+1011-debug'),
      ]) {
        expect(atualizacaoEntre([r], 1010, teste: true), isNull);
      }
    });

    test('endereço fora das releases deste repositório: não oferece', () {
      for (final url in [
        'https://evil.example/renancash2-5.4.3+1011.apk',
        'http://github.com/renanrmsantos14/renancash/releases/download/x/a.apk',
        'https://github.com/outro/renancash/releases/download/x/a.apk',
        '$_download/../../../../outro/repo/releases/download/x/a.apk',
      ]) {
        final r = release('app-v5.4.3+1011', '5.4.3+1011', urlApk: url);
        expect(atualizacaoEntre([r], 1010, teste: false), isNull, reason: url);
      }
    });

    test('SHA-256 em endereço de fora: não oferece', () {
      final r = release('app-v5.4.3+1011', '5.4.3+1011',
          urlHash: 'https://evil.example/a.apk.sha256');
      expect(atualizacaoEntre([r], 1010, teste: false), isNull);
    });

    test('item malformado na lista não esconde a versão boa', () {
      final lista = [
        null,
        'texto',
        {
          'tag_name': 'x',
          'assets': [null, 7]
        },
        release('app-v5.4.3+1012', '5.4.3+1012', tamanhoCru: '1000'),
        release('app-v9+1', '9+99999999999999999999'),
        release('app-v5.4.3+1011', '5.4.3+1011'),
      ];
      expect(atualizacaoEntre(lista, 1010, teste: false)!.build, 1011);
    });

    test('tamanho ausente, zero ou absurdo: não oferece', () {
      for (final tamanho in [0, -1, 301 * 1024 * 1024]) {
        final r = release('app-v5.4.3+1011', '5.4.3+1011', tamanho: tamanho);
        expect(atualizacaoEntre([r], 1010, teste: false), isNull);
      }
      final semTamanho = release('app-v5.4.3+1011', '5.4.3+1011');
      ((semTamanho['assets'] as List).first as Map).remove('size');
      expect(atualizacaoEntre([semTamanho], 1010, teste: false), isNull);
    });

    test('release sem arquivos e lista vazia: nada', () {
      expect(
          atualizacaoEntre([
            {'tag_name': 'app-v1'}
          ], 1010, teste: false),
          isNull);
      expect(atualizacaoEntre([], 1010, teste: false), isNull);
    });
  });

  group('API do GitHub recusou', () {
    String entrada(String tag) =>
        '<entry><id>tag:github.com,2008:Repository/1/$tag</id>'
        '<link rel="alternate" type="text/html" href="https://github.com/renanrmsantos14/renancash/releases/tag/${tag.replaceAll('+', '%2B')}"/></entry>';
    final feed = [
      entrada('app-v5.4.3+1032'),
      entrada('app-v5.4.3+1034'),
      entrada('app-teste'),
      entrada('v5.4.95+9999'),
    ].join();

    setUp(() => packageInfoGlobal = PackageInfo(
        appName: '', packageName: '', version: '5.4.3', buildNumber: '1032'));

    MockClient github({int api = 403, int statusDoFeed = 200, String? corpo}) =>
        MockClient((pedido) async => pedido.url.host == 'api.github.com'
            ? http.Response(
                jsonEncode([release('app-v5.4.3+1040', '5.4.3+1040')]), api)
            : http.Response(corpo ?? feed, statusDoFeed));

    test('acha a versão pelo feed, com os endereços do download', () async {
      final nova = (await procurarAtualizacao(cliente: github()))!;
      expect((nova.versao, nova.build, nova.tamanho), ('5.4.3', 1034, null));
      expect(nova.urlApk,
          '$_download/app-v5.4.3%2B1034/renancash2-5.4.3%2B1034.apk');
      expect(nova.urlSha256, '${nova.urlApk}.sha256');
    });

    test('com a API no ar, vale ela', () async {
      expect(
          (await procurarAtualizacao(cliente: github(api: 200)))!.build, 1040);
    });

    test('já na última: nada', () {
      expect(atualizacaoNoFeed(feed, 1034), isNull);
    });

    test('feed sem versão nova: só diz "já na última" quando dá para saber',
        () async {
      final soAInstalada = entrada('app-v5.4.3+1032') + entrada('app-teste');
      expect(
          await procurarAtualizacao(
              cliente: github(corpo: soAInstalada), teste: false),
          isNull);
      for (final (corpo, teste) in [
        (soAInstalada, true),
        (entrada('v5.4.95+9999'), false),
      ]) {
        await expectLater(
            procurarAtualizacao(cliente: github(corpo: corpo), teste: teste),
            throwsA(isA<FalhaAtualizacao>()));
      }
    });

    test('os dois recusam: diz o motivo', () async {
      await expectLater(
          procurarAtualizacao(cliente: github(statusDoFeed: 429)),
          throwsA(isA<FalhaAtualizacao>()
              .having((e) => e.mensagem, 'mensagem', contains('403'))));
    });
  });

  group('download conferido', () {
    final apk = utf8.encode('conteudo-do-apk-' * 50);
    final hashCerto = sha256.convert(apk).toString();
    late Directory pasta;

    setUp(() => pasta = Directory.systemTemp.createTempSync('atualizador_'));
    tearDown(() => pasta.deleteSync(recursive: true));

    Atualizacao nova({int? tamanho, String? urlApk}) => Atualizacao(
          versao: '5.4.3',
          build: 1011,
          urlApk: urlApk ?? '$_download/app-teste/a.apk',
          tamanho: tamanho ?? apk.length,
          urlSha256: '$_download/app-teste/a.apk.sha256',
        );

    // `hash` nulo: 404 no .sha256. `corpo` troca o conteúdo do APK; `status`, a resposta dele.
    var pedidos = <String>[];
    http.Client cliente({
      String? hash,
      Stream<List<int>>? corpo,
      int status = 200,
      int statusDoHash = 200,
    }) {
      pedidos = [];
      return MockClient.streaming((pedido, _) async {
        pedidos.add(pedido.url.path.split('/').last);
        if (pedido.url.path.endsWith('.sha256')) {
          return hash == null
              ? http.StreamedResponse(const Stream.empty(), 404)
              : http.StreamedResponse(
                  Stream.value(utf8.encode(hash)), statusDoHash);
        }
        return http.StreamedResponse(corpo ?? Stream.value(apk), status);
      });
    }

    File baixado() => File('${pasta.path}/renancash2-5.4.3+1011.apk');

    Matcher falha(String trecho) => throwsA(isA<FalhaAtualizacao>()
        .having((e) => e.mensagem, 'mensagem', contains(trecho)));

    test('tamanho e SHA-256 certos: arquivo pronto para instalar', () async {
      final progresso = <double>[];
      final arquivo = await baixarConferido(nova(),
          cliente: cliente(hash: '$hashCerto  a.apk\n'),
          pasta: pasta,
          aoProgredir: progresso.add);
      expect(arquivo.path, baixado().path);
      expect(arquivo.readAsBytesSync(), apk);
      expect(progresso.last, 1);
    });

    test('sobra de uma tentativa anterior: é substituída', () async {
      baixado().writeAsStringSync('resto de outro download');
      final arquivo = await baixarConferido(nova(),
          cliente: cliente(hash: hashCerto), pasta: pasta);
      expect(arquivo.readAsBytesSync(), apk);
    });

    test('SHA-256 diferente: apaga o arquivo', () async {
      await expectLater(
          baixarConferido(nova(),
              cliente: cliente(hash: '${'0' * 64}  a.apk'), pasta: pasta),
          falha('SHA-256'));
      expect(baixado().existsSync(), isFalse);
    });

    test('SHA-256 ausente, ilegível ou grande demais: nem baixa o APK',
        () async {
      for (final hash in [null, 'não é um hash', '$hashCerto ${'x' * 1024}']) {
        await expectLater(
            baixarConferido(nova(), cliente: cliente(hash: hash), pasta: pasta),
            falha('SHA-256'));
        expect(pedidos, ['a.apk.sha256']);
        expect(baixado().existsSync(), isFalse);
      }
    });

    test('SHA-256 que vem numa resposta de erro: não vale', () async {
      await expectLater(
          baixarConferido(nova(),
              cliente: cliente(hash: hashCerto, statusDoHash: 500),
              pasta: pasta),
          falha('SHA-256'));
      expect(pedidos, ['a.apk.sha256']);
    });

    test('menor que o publicado: apaga o arquivo', () async {
      await expectLater(
          baixarConferido(nova(tamanho: apk.length + 1),
              cliente: cliente(hash: hashCerto), pasta: pasta),
          falha('incompleto'));
      expect(baixado().existsSync(), isFalse);
    });

    test('maior que o publicado: para e apaga o arquivo', () async {
      await expectLater(
          baixarConferido(nova(tamanho: apk.length - 1),
              cliente: cliente(hash: hashCerto), pasta: pasta),
          falha('maior'));
      expect(baixado().existsSync(), isFalse);
    });

    test('versão do feed: usa o tamanho que o servidor diz', () async {
      const doFeed = Atualizacao(
          versao: '5.4.3',
          build: 1011,
          urlApk: '$_download/x/a.apk',
          tamanho: null,
          urlSha256: '$_download/x/a.apk.sha256');
      http.Client servidor(int? tamanho) => MockClient.streaming(
          (pedido, _) async => pedido.url.path.endsWith('.sha256')
              ? http.StreamedResponse(Stream.value(utf8.encode(hashCerto)), 200)
              : http.StreamedResponse(Stream.value(apk), 200,
                  contentLength: tamanho));
      final arquivo = await baixarConferido(doFeed,
          cliente: servidor(apk.length), pasta: pasta);
      expect(arquivo.readAsBytesSync(), apk);
      for (final ruim in [null, 301 * 1024 * 1024]) {
        await expectLater(
            baixarConferido(doFeed, cliente: servidor(ruim), pasta: pasta),
            falha('tamanho'));
        expect(baixado().existsSync(), isFalse);
      }
    });

    test('servidor recusa o APK: erro e nada fica', () async {
      await expectLater(
          baixarConferido(nova(),
              cliente: cliente(hash: hashCerto, status: 404), pasta: pasta),
          falha('404'));
      expect(baixado().existsSync(), isFalse);
    });

    test('download que para no meio: desiste e apaga o arquivo', () async {
      final parado = StreamController<List<int>>()..add(apk.sublist(0, 10));
      addTearDown(parado.close);
      final progresso = <double>[];
      await expectLater(
          baixarConferido(nova(),
              cliente: cliente(hash: hashCerto, corpo: parado.stream),
              pasta: pasta,
              aoProgredir: progresso.add,
              inatividade: const Duration(milliseconds: 200)),
          falha('parou'));
      expect(progresso, isNotEmpty);
      expect(baixado().existsSync(), isFalse);
    });

    test('endereço fora das releases deste repositório: não pede nada',
        () async {
      await expectLater(
          baixarConferido(nova(urlApk: 'https://evil.example/a.apk'),
              cliente: cliente(hash: hashCerto), pasta: pasta),
          falha('confiável'));
      expect(pedidos, isEmpty);
    });
  });
}
