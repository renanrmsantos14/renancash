/// Conta como o servidor manda: o que o importador usa, mais o saldo para a tela de contas.
class ContaBanco {
  const ContaBanco({
    required this.id,
    required this.type,
    this.subtype,
    this.name,
    this.bank,
    this.balance,
    this.atualizada,
    this.removida = false,
  });

  factory ContaBanco.fromJson(Map<String, dynamic> json) => ContaBanco(
        id: json['id'] as String,
        type: json['type'] as String,
        subtype: json['subtype'] as String?,
        name: json['name'] as String?,
        bank: json['bank'] as String?,
        balance: (json['balance'] as num?)?.toDouble(),
        atualizada: DateTime.tryParse(json['updated_at'] as String? ?? ''),
        removida: json['removida'] == 1,
      );

  final String id;

  /// `BANK` ou `CREDIT`.
  final String type;
  final String? subtype;
  final String? name;
  final String? bank;
  final double? balance;

  /// Início da sincronização do servidor que gravou a conta, e o saldo dela, pela última vez.
  final DateTime? atualizada;

  /// A conexão foi removida no servidor; as transações antigas continuam lá.
  final bool removida;
}

/// Transação como o servidor manda. `amount` com o sinal do servidor (no cartão, compra é positiva).
class TransacaoBanco {
  const TransacaoBanco({
    required this.id,
    required this.contaId,
    required this.data,
    required this.descricao,
    required this.amount,
    this.status,
    this.category,
    this.scheduled = false,
    this.entreMinhas = false,
    this.contraparte,
  });

  factory TransacaoBanco.fromJson(Map<String, dynamic> json) => TransacaoBanco(
        id: json['id'] as String,
        contaId: json['account_id'] as String,
        data: json['date'] as String,
        descricao: json['description'] as String? ?? '',
        amount: json['amount'] as num,
        status: json['status'] as String?,
        category: json['category'] as String?,
        scheduled: json['scheduled'] == 1,
        entreMinhas: json['entre_minhas'] == 1,
        contraparte: json['contraparte'] as String?,
      );

  final String id;
  final String contaId;

  /// `AAAA-MM-DD`, dia de São Paulo.
  final String data;
  final String descricao;
  final num amount;
  final String? status;
  final String? category;
  final bool scheduled;
  final bool entreMinhas;

  /// Nome de quem pagou ou recebeu, quando o banco informa (Pix, transferência).
  final String? contraparte;

  bool get efetivada => status != 'PENDING' && !scheduled;
}

/// Resposta de `GET /api/sync?desde=`.
class RespostaBanco {
  const RespostaBanco({
    required this.agora,
    required this.completa,
    this.contas = const [],
    this.transacoes = const [],
    this.removidas = const [],
    this.sincronizada,
  });

  factory RespostaBanco.fromJson(Map<String, dynamic> json) => RespostaBanco(
        agora: json['agora'] as String,
        completa: json['completo'] as bool,
        contas: [
          for (final c in json['contas'] as List<dynamic>)
            ContaBanco.fromJson(c as Map<String, dynamic>),
        ],
        transacoes: [
          for (final t in json['transacoes'] as List<dynamic>)
            TransacaoBanco.fromJson(t as Map<String, dynamic>),
        ],
        removidas: [
          for (final id in json['removidas'] as List<dynamic>) id as String,
        ],
        sincronizada:
            DateTime.tryParse(json['sincronizado_em'] as String? ?? ''),
      );

  /// Cursor do servidor para o próximo `desde`.
  final String agora;

  /// Leitura sem `desde`: traz todas as transações que o servidor tem. `contas` vem inteira sempre.
  final bool completa;
  final List<ContaBanco> contas;
  final List<TransacaoBanco> transacoes;
  final List<String> removidas;

  /// Fim da última sincronização do servidor que deu certo.
  final DateTime? sincronizada;

  /// Saldo da conta em centavos; nulo quando o servidor não o informa ou ainda não terminou a sincronização que o
  /// gravou. O servidor grava o saldo de todas as contas antes de importar as transações: até terminar, o saldo já
  /// conta transações que esta resposta não traz.
  int? saldoDe(ContaBanco conta) {
    final saldo = conta.balance, gravada = conta.atualizada, fim = sincronizada;
    if (saldo == null ||
        gravada == null ||
        fim == null ||
        gravada.isAfter(fim)) {
      return null;
    }
    return (saldo * 100).round();
  }
}
