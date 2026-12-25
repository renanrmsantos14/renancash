import 'resposta.dart';

/// Prefixo das chaves que o importador cria no app (carteira, transação e a categoria "A classificar").
const prefixoBanco = 'mb:';

/// Chave da carteira de uma conta do banco.
String carteiraDaConta(String contaId) => '$prefixoBanco$contaId';

/// Conta do banco que o usuário escolheu, com a carteira onde ela lança. O app guarda e devolve a cada plano.
class ContaEscolhida {
  const ContaEscolhida({
    required this.id,
    required this.carteira,
    required this.type,
    this.subtype,
    this.name,
    this.bank,
    this.idsAnteriores = const [],
  });

  /// Escolha feita na tela. `carteira` só muda do padrão se o usuário disser que a conta continua uma carteira que já existe.
  factory ContaEscolhida.deConta(ContaBanco conta, {String? carteira}) =>
      ContaEscolhida(
        id: conta.id,
        carteira: carteira ?? carteiraDaConta(conta.id),
        type: conta.type,
        subtype: conta.subtype,
        name: conta.name,
        bank: conta.bank,
      );

  factory ContaEscolhida.fromJson(Map<String, dynamic> json) => ContaEscolhida(
        id: json['id'] as String,
        carteira: json['carteira'] as String,
        type: json['type'] as String,
        subtype: json['subtype'] as String?,
        name: json['name'] as String?,
        bank: json['bank'] as String?,
        idsAnteriores: [
          for (final id in json['idsAnteriores'] as List<dynamic>) id as String,
        ],
      );

  /// Id atual no banco; muda quando uma conta sucessora assume a carteira.
  final String id;
  final String carteira;
  final String type;
  final String? subtype;
  final String? name;
  final String? bank;

  /// Ids que esta conta já teve, antes de reconectar o banco.
  final List<String> idsAnteriores;

  /// O id atual e os que a conta já teve.
  List<String> get ids => [id, ...idsAnteriores];

  ContaEscolhida com({String? carteira, List<String>? idsAnteriores}) =>
      ContaEscolhida(
        id: id,
        carteira: carteira ?? this.carteira,
        type: type,
        subtype: subtype,
        name: name,
        bank: bank,
        idsAnteriores: idsAnteriores ?? this.idsAnteriores,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'carteira': carteira,
        'type': type,
        'subtype': subtype,
        'name': name,
        'bank': bank,
        'idsAnteriores': idsAnteriores,
      };
}

/// Título associado do app: o que o usuário ensinou.
class TituloAssociado {
  const TituloAssociado(this.titulo, this.categoria);

  final String titulo;
  final String categoria;
}

/// Transação de chave `mb:` como está agora no banco local do app.
class TransacaoLocal {
  const TransacaoLocal({
    required this.chave,
    required this.carteira,
    required this.nome,
    required this.centavos,
    required this.data,
    required this.categoria,
    required this.outraEdicao,
  });

  final String chave;
  final String carteira;
  final String nome;
  final int centavos;

  /// `AAAA-MM-DD`.
  final String data;
  final String categoria;

  /// O usuário mexeu em algo que o núcleo não vê (nota, subcategoria, meta, anexo).
  final bool outraEdicao;
}

/// Transação nova a gravar no app.
class Lancamento {
  const Lancamento({
    required this.chave,
    required this.carteira,
    required this.nome,
    required this.centavos,
    required this.data,
    required this.categoria,
  });

  final String chave;
  final String carteira;

  /// Descrição do banco, sem espaços nas pontas e com até 250 caracteres. Vazio quando o banco não manda descrição.
  final String nome;

  /// Com o sinal do app: negativo = despesa.
  final int centavos;

  /// `AAAA-MM-DD`.
  final String data;
  final String categoria;

  double get valor => centavos / 100;
  bool get receita => centavos > 0;
}
