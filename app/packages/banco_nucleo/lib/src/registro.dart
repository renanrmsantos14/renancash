/// Um id do banco que corresponde a uma transação importada. Reconectar o banco cria outro vínculo para a mesma transação.
class Vinculo {
  const Vinculo({required this.id, required this.conta, required this.noBanco});

  factory Vinculo.fromJson(Map<String, dynamic> json) => Vinculo(
        id: json['id'] as String,
        conta: json['conta'] as String,
        noBanco: json['noBanco'] as bool,
      );

  final String id;
  final String conta;

  /// Falso depois que o banco apagou este id.
  final bool noBanco;

  Map<String, dynamic> toJson() =>
      {'id': id, 'conta': conta, 'noBanco': noBanco};
}

/// O que o banco informa e identifica uma transação quando o id muda.
class Conteudo {
  const Conteudo({
    required this.data,
    required this.centavos,
    required this.descricao,
  });

  factory Conteudo.fromJson(Map<String, dynamic> json) => Conteudo(
        data: json['data'] as String,
        centavos: json['centavos'] as int,
        descricao: json['descricao'] as String,
      );

  final String data;

  /// Com o sinal do app: negativo = despesa.
  final int centavos;
  final String descricao;

  bool igualA(Conteudo outro) =>
      data == outro.data &&
      centavos == outro.centavos &&
      descricao == outro.descricao;

  Map<String, dynamic> toJson() =>
      {'data': data, 'centavos': centavos, 'descricao': descricao};
}

/// Memória de uma transação que já entrou no app.
class Importada {
  const Importada({
    required this.chave,
    required this.carteira,
    required this.lancado,
    required this.atual,
    required this.categoria,
    required this.vinculos,
    this.ondeEntrou,
  });

  factory Importada.fromJson(Map<String, dynamic> json) {
    final lancado = Conteudo.fromJson(json['lancado'] as Map<String, dynamic>);
    final atual = json['atual'] as Map<String, dynamic>?;
    return Importada(
      chave: json['chave'] as String,
      carteira: json['carteira'] as String,
      lancado: lancado,
      atual: atual == null ? lancado : Conteudo.fromJson(atual),
      categoria: json['categoria'] as String?,
      ondeEntrou: json['ondeEntrou'] as String?,
      vinculos: [
        for (final v in json['vinculos'] as List<dynamic>)
          Vinculo.fromJson(v as Map<String, dynamic>),
      ],
    );
  }

  /// Chave da transação no app. Não muda quando o id do banco muda.
  final String chave;
  final String carteira;

  /// Carteira em que a transação está no app, quando a conta passou a lançar noutra. Nulo = `carteira`.
  final String? ondeEntrou;

  /// Conteúdo no dia em que entrou.
  final Conteudo lancado;

  /// Último conteúdo que o banco mandou para esta transação. Serve só para reconhecê-la; o app nunca é atualizado com ele.
  final Conteudo atual;

  /// Categoria lançada. Nula quando o registro foi reconstruído: aí não dá para afirmar que está intocada.
  final String? categoria;
  final List<Vinculo> vinculos;

  /// `levada`: a transação mudou de carteira no app junto com a conta.
  Importada naCarteira(String carteira, {bool levada = false}) => Importada(
        ondeEntrou: levada ? null : ondeEntrou ?? this.carteira,
        chave: chave,
        carteira: carteira,
        lancado: lancado,
        atual: atual,
        categoria: categoria,
        vinculos: vinculos,
      );

  Map<String, dynamic> toJson() => {
        'chave': chave,
        'carteira': carteira,
        if (ondeEntrou != null) 'ondeEntrou': ondeEntrou,
        'lancado': lancado.toJson(),
        // Quase sempre igual ao lançado: fora do arquivo, ele fica um quarto menor.
        if (!atual.igualA(lancado)) 'atual': atual.toJson(),
        'categoria': categoria,
        'vinculos': [for (final v in vinculos) v.toJson()],
      };
}

/// Memória do importador, que o app guarda em arquivo.
///
/// O que está aqui e não está no banco local conta como apagado pelo usuário e não volta. Por isso: grave este registro
/// e o cursor antes de fechar a transação do plano no banco local (se a gravação falhar, o plano é desfeito); e tire daqui,
/// antes de planejar, o que saiu do banco local sem ter sido apagado no app (backup restaurado, app zerado), pedindo
/// leitura completa.
class Registro {
  const Registro([this.importadas = const []]);

  factory Registro.fromJson(Map<String, dynamic> json) {
    if (json['versao'] != 1) {
      throw FormatException(
          'Versão do registro desconhecida: ${json['versao']}');
    }
    return Registro([
      for (final i in json['importadas'] as List<dynamic>)
        Importada.fromJson(i as Map<String, dynamic>),
    ]);
  }

  final List<Importada> importadas;

  Map<String, dynamic> toJson() => {
        'versao': 1,
        'importadas': [for (final i in importadas) i.toJson()],
      };
}
