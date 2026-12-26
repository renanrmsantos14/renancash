/// Atualização do app por dentro: procura o APK mais novo nas pré-releases do GitHub, baixa, confere o tamanho e o
/// SHA-256 publicado ao lado dele e abre o instalador do Android. Mesma mecânica do atualizador do RenanCash antigo.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/navigationFramework.dart' show navigatorKey;
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

const _releases =
    'https://api.github.com/repos/renanrmsantos14/renancash/releases?per_page=100';

/// A mesma lista, sem o tamanho dos arquivos e só com as dez últimas. Fica fora do limite da API, que é de 60 consultas
/// por hora para todos que usam a mesma rede.
const _feed = 'https://github.com/renanrmsantos14/renancash/releases.atom';
const _prefixoDoDownload =
    'https://github.com/renanrmsantos14/renancash/releases/download/';
const _tagDeTeste = 'app-teste';
const _tamanhoMaximo = 300 * 1024 * 1024;
const _chaveDaOferta = 'atualizacaoOfertada';
const _entreProcuras = Duration(hours: 1);

/// APK gerado num PR (`--dart-define=CANAL_TESTE=true`): também enxerga a pré-release de teste. O APK oficial, da
/// `main`, não: senão todo PR aberto viraria aviso de versão nova para quem usa o app.
const canalDeTeste = bool.fromEnvironment('CANAL_TESTE');

/// O nome que o CI dá ao APK deste app; o do RenanCash antigo (`renancash-…`) fica de fora.
final _nomeDoApk = RegExp(r'^renancash2-(\d+(?:\.\d+)*)\+(\d+)\.apk$');

class Atualizacao {
  const Atualizacao({
    required this.versao,
    required this.build,
    required this.urlApk,
    required this.tamanho,
    required this.urlSha256,
  });

  final String versao;
  final int build;
  final String urlApk;

  /// Nulo quando a versão veio do feed: vale o que o servidor disser no download.
  final int? tamanho;

  /// O arquivo `<apk>.sha256` da mesma release, no formato do `sha256sum`.
  final String urlSha256;
}

/// Falha com mensagem pronta para mostrar.
class FalhaAtualizacao implements Exception {
  const FalhaAtualizacao(this.mensagem);
  final String mensagem;
  @override
  String toString() => mensagem;
}

bool _urlConfiavel(String url) {
  final uri = Uri.tryParse(url)?.normalizePath();
  return uri != null && uri.toString().startsWith(_prefixoDoDownload);
}

/// O APK de maior build acima de [buildInstalado] entre as releases de [dados] (a lista da API do GitHub), ou nulo.
/// Só conta APK com o `.sha256` ao lado, endereço das releases deste repositório e tamanho plausível: sem isso não dá
/// para conferir o que foi baixado.
Atualizacao? atualizacaoEntre(
  List<dynamic> dados,
  int buildInstalado, {
  required bool teste,
}) {
  Atualizacao? melhor;
  for (final release in dados.whereType<Map>()) {
    if (release['draft'] == true) continue;
    if (release['tag_name'] == _tagDeTeste && !teste) continue;
    final arquivos = {
      for (final a in (release['assets'] as List? ?? []).whereType<Map>())
        '${a['name']}': a,
    };
    for (final MapEntry(key: nome, value: apk) in arquivos.entries) {
      final partes = _nomeDoApk.firstMatch(nome);
      final hash = arquivos['$nome.sha256'];
      final build = int.tryParse(partes?.group(2) ?? '');
      final tamanho = apk['size'];
      if (build == null || hash == null || tamanho is! int) continue;
      final nova = Atualizacao(
        versao: partes!.group(1)!,
        build: build,
        urlApk: '${apk['browser_download_url']}',
        tamanho: tamanho,
        urlSha256: '${hash['browser_download_url']}',
      );
      if (build <= (melhor?.build ?? buildInstalado) ||
          !_urlConfiavel(nova.urlApk) ||
          !_urlConfiavel(nova.urlSha256) ||
          tamanho <= 0 ||
          tamanho > _tamanhoMaximo) {
        continue;
      }
      melhor = nova;
    }
  }
  return melhor;
}

final _tagNoFeed =
    RegExp(r'/releases/tag/app-v(\d+(?:\.\d+)*)(?:%2B|\+)(\d+)"');

/// O mesmo que [atualizacaoEntre], do feed. Só as oficiais: a tag de teste não diz a versão.
Atualizacao? atualizacaoNoFeed(String feed, int buildInstalado) {
  Atualizacao? melhor;
  for (final m in _tagNoFeed.allMatches(feed)) {
    final (versao, build) = (m.group(1)!, int.tryParse(m.group(2)!));
    if (build == null || build <= (melhor?.build ?? buildInstalado)) continue;
    final apk = '${_prefixoDoDownload}app-v$versao%2B$build/'
        'renancash2-$versao%2B$build.apk';
    melhor = Atualizacao(
      versao: versao,
      build: build,
      urlApk: apk,
      tamanho: null,
      urlSha256: '$apk.sha256',
    );
  }
  return melhor;
}

/// Nulo quando não há versão mais nova. Falha de rede ou de formato vira exceção: quem chama decide se mostra.
Future<Atualizacao?> procurarAtualizacao(
    {http.Client? cliente, bool teste = canalDeTeste}) async {
  final instalado = int.tryParse(packageInfoGlobal?.buildNumber ?? '') ?? 0;
  if (instalado <= 0) {
    throw const FalhaAtualizacao('Não consegui ler a versão instalada do app.');
  }
  final c = cliente ?? http.Client();
  try {
    Future<http.Response> ler(String url, [Map<String, String>? cabecalho]) => c
        .get(Uri.parse(url), headers: cabecalho)
        .timeout(const Duration(seconds: 15));
    final api = await ler(_releases, {'Accept': 'application/vnd.github+json'});
    if (api.statusCode == 200) {
      return atualizacaoEntre(jsonDecode(api.body) as List, instalado,
          teste: teste);
    }
    final feed = await ler(_feed);
    if (feed.statusCode == 200) {
      final nova = atualizacaoNoFeed(feed.body, instalado);
      // Sem versão nova, o feed só garante "já está na última" se mostra alguma oficial (as dez últimas podem ser todas
      // do app antigo) e se o APK instalado não é de teste (a tag de teste não diz a versão).
      if (nova != null || (!teste && _tagNoFeed.hasMatch(feed.body))) {
        return nova;
      }
    }
    throw FalhaAtualizacao(
        'O GitHub recusou a consulta (${api.statusCode}). Tente de novo mais tarde.');
  } finally {
    if (cliente == null) c.close();
  }
}

Future<T> _comLimite<T>(Future<T> f, Duration limite, String quando) => f.timeout(
    limite,
    onTimeout: () => throw FalhaAtualizacao(
        'O servidor não respondeu $quando. Confira a internet e tente de novo.'));

Future<String> _hashPublicado(
    http.Client cliente, String url, Duration inatividade) async {
  final resposta = await _comLimite(
      cliente.get(Uri.parse(url)), inatividade, 'ao baixar o SHA-256');
  final achado = resposta.statusCode != 200 || resposta.bodyBytes.length > 1024
      ? null
      : RegExp(r'^\s*([0-9a-fA-F]{64})(?:\s|$)').firstMatch(resposta.body);
  if (achado == null) {
    throw const FalhaAtualizacao(
        'Não consegui ler o SHA-256 publicado desta versão.');
  }
  return achado.group(1)!.toLowerCase();
}

/// Baixa o APK para [pasta] e só o devolve se o tamanho e o SHA-256 baterem com os publicados; em qualquer falha
/// apaga o arquivo. [inatividade] é o tempo máximo sem receber nada.
Future<File> baixarConferido(
  Atualizacao nova, {
  required http.Client cliente,
  required Directory pasta,
  void Function(double progresso)? aoProgredir,
  Duration inatividade = const Duration(seconds: 30),
}) async {
  if (!_urlConfiavel(nova.urlApk) || !_urlConfiavel(nova.urlSha256)) {
    throw const FalhaAtualizacao('Endereço de download não confiável.');
  }
  final esperado = await _hashPublicado(cliente, nova.urlSha256, inatividade);
  final arquivo =
      File('${pasta.path}/renancash2-${nova.versao}+${nova.build}.apk');
  try {
    final resposta = await _comLimite(
        cliente.send(http.Request('GET', Uri.parse(nova.urlApk))),
        inatividade,
        'ao iniciar o download');
    if (resposta.statusCode != 200) {
      throw FalhaAtualizacao(
          'O servidor respondeu ${resposta.statusCode} ao baixar o APK.');
    }
    final tamanho = nova.tamanho ?? resposta.contentLength ?? 0;
    if (tamanho <= 0 || tamanho > _tamanhoMaximo) {
      throw const FalhaAtualizacao(
          'O servidor não disse um tamanho válido para o APK.');
    }
    var baixado = 0;
    final saida = arquivo.openWrite();
    try {
      await for (final parte in resposta.stream.timeout(inatividade)) {
        baixado += parte.length;
        if (baixado > tamanho) {
          throw const FalhaAtualizacao(
              'O arquivo baixado é maior que o publicado.');
        }
        saida.add(parte);
        aoProgredir?.call(baixado / tamanho);
      }
    } on TimeoutException {
      throw const FalhaAtualizacao(
          'O download parou. Confira a internet e tente de novo.');
    } finally {
      await saida.close();
    }
    if (baixado != tamanho) {
      throw FalhaAtualizacao(
          'Arquivo incompleto ($baixado de $tamanho bytes). Tente de novo.');
    }
    final calculado = (await sha256.bind(arquivo.openRead()).first).toString();
    if (calculado != esperado) {
      throw const FalhaAtualizacao(
          'O arquivo baixado não confere com o SHA-256 publicado. Nada foi instalado.');
    }
    return arquivo;
  } catch (_) {
    if (await arquivo.exists()) await arquivo.delete();
    rethrow;
  }
}

String _hoje() => DateTime.now().toIso8601String().substring(0, 10);

DateTime? _ultimaProcura;
var _ofertaAberta = false;

/// Ao abrir e ao voltar para o app: no máximo uma procura por hora, calada quando falha. Depois de "Depois", a mesma
/// versão só é oferecida de novo no dia seguinte.
Future<void> procurarAtualizacaoAoAbrir() async {
  if (kIsWeb || !Platform.isAndroid) return;
  final agora = DateTime.now();
  if (_ultimaProcura case final ultima?
      when agora.difference(ultima) < _entreProcuras) {
    return;
  }
  _ultimaProcura = agora;
  try {
    final nova = await procurarAtualizacao();
    final context = navigatorKey.currentContext;
    if (nova == null ||
        appStateSettings[_chaveDaOferta] == '${nova.build}|${_hoje()}') {
      return;
    }
    if (context == null) {
      // App ainda bloqueado pela biometria: não há onde mostrar. A próxima volta tenta de novo.
      _ultimaProcura = null;
      return;
    }
    await _oferecer(context, nova);
  } catch (e) {
    // Sem internet ao abrir: a próxima volta ao app tenta de novo.
    _ultimaProcura = null;
    debugPrint('Atualizador: $e');
  }
}

/// O botão da tela: sempre responde, com a oferta ou com o motivo de não haver.
Future<void> procurarAtualizacaoAgora(BuildContext context) async {
  String aviso;
  try {
    final nova = await procurarAtualizacao();
    if (nova != null) {
      if (context.mounted) await _oferecer(context, nova);
      return;
    }
    aviso = 'Você já está na versão mais recente';
  } on FalhaAtualizacao catch (e) {
    aviso = e.mensagem;
  } catch (_) {
    aviso = 'Sem conexão para procurar atualização';
  }
  openSnackbar(SnackbarMessage(title: aviso));
}

Future<void> _oferecer(BuildContext context, Atualizacao nova) async {
  // Uma oferta e um download por vez: dois downloads escreveriam no mesmo arquivo.
  if (_ofertaAberta) return;
  _ofertaAberta = true;
  try {
    var atualizar = false;
    await openPopup(
      context,
      icon: Icons.system_update_rounded,
      title: 'Versão nova: ${nova.versao} (${nova.build})',
      description: 'Baixar e instalar agora?',
      onSubmitLabel: 'Atualizar',
      onCancelLabel: 'Depois',
      onSubmit: () {
        atualizar = true;
        Navigator.of(context).pop();
      },
      onCancel: () => Navigator.of(context).pop(),
    );
    if (!atualizar) {
      // Fechar tocando fora ou com Voltar vale como "Depois".
      await updateSettings(_chaveDaOferta, '${nova.build}|${_hoje()}',
          updateGlobalState: false);
    } else if (context.mounted) {
      await _baixarEInstalar(context, nova);
    }
  } finally {
    _ofertaAberta = false;
  }
}

Future<void> _baixarEInstalar(BuildContext context, Atualizacao nova) async {
  final progresso = ValueNotifier<double>(0);
  final navegador = Navigator.of(context, rootNavigator: true);
  showDialog(
    context: context,
    barrierDismissible: false,
    // Sem Voltar: o `pop` do fim fecha este diálogo, e não a tela que estiver embaixo.
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text('Baixando ${nova.versao}'),
        content: ValueListenableBuilder<double>(
          valueListenable: progresso,
          builder: (_, p, __) =>
              Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: p),
            const SizedBox(height: 10),
            Text('${(p * 100).round()}%'),
          ]),
        ),
      ),
    ),
  );
  final cliente = http.Client();
  File arquivo;
  try {
    arquivo = await baixarConferido(nova,
        cliente: cliente,
        pasta: await getTemporaryDirectory(),
        aoProgredir: (p) => progresso.value = p);
  } catch (e) {
    openSnackbar(SnackbarMessage(
      title: 'Não deu para baixar a atualização',
      description: e is FalhaAtualizacao
          ? e.mensagem
          : 'Falha de rede ou de armazenamento.',
    ));
    return;
  } finally {
    cliente.close();
    navegador.pop();
  }
  final aberto = await OpenFilex.open(arquivo.path,
      type: 'application/vnd.android.package-archive');
  if (aberto.type != ResultType.done) {
    openSnackbar(SnackbarMessage(
      title: 'O instalador não abriu',
      description: aberto.message,
    ));
  }
}
