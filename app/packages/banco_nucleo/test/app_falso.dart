import 'dart:convert';

import 'package:banco_nucleo/banco_nucleo.dart';

/// Linhas como o servidor manda (apps/worker/src/sync.js).
Map<String, dynamic> conta(
  String id, {
  String type = 'BANK',
  String subtype = 'CHECKING_ACCOUNT',
  String name = 'Conta Banco Inter',
  String bank = 'Banco Inter',
  int removida = 0,
  num? saldo,
  String atualizada = '2026-12-24T11:00:00.000Z',
}) =>
    {
      'id': id,
      'type': type,
      'subtype': subtype,
      'name': name,
      'bank': bank,
      'balance': saldo,
      'updated_at': atualizada,
      'removida': removida,
    };

Map<String, dynamic> cartao(String id, {int removida = 0}) => conta(
      id,
      type: 'CREDIT',
      subtype: 'CREDIT_CARD',
      name: 'Cartão Banco Inter',
      removida: removida,
    );

Map<String, dynamic> tx(
  String id,
  String contaId,
  String date,
  String? description,
  num amount, {
  String? status = 'POSTED',
  String? category,
  int scheduled = 0,
  int? entreMinhas,
}) =>
    {
      'id': id,
      'account_id': contaId,
      'date': date,
      'description': description,
      'amount': amount,
      'type': null,
      'status': status,
      'category': category,
      'scheduled': scheduled,
      'entre_minhas': entreMinhas,
    };

/// App de mentira: aplica cada plano no "banco local" e guarda registro e contas como texto JSON.
class AppFalso {
  AppFalso(
    List<Map<String, dynamic>> escolhidas, {
    this.dataInicio = '2026-12-01',
    this.titulos = const [],
  }) : _contas = jsonEncode([
          for (final c in escolhidas)
            ContaEscolhida.deConta(ContaBanco.fromJson(c)).toJson(),
        ]);

  String dataInicio;
  List<TituloAssociado> titulos;
  String _contas;
  String _registro = jsonEncode(const Registro().toJson());
  final locais = <String, TransacaoLocal>{};

  /// Total, em centavos, do que o usuário lançou à mão em cada carteira.
  final aMao = <String, int>{};

  List<ContaEscolhida> get contas => [
        for (final c in jsonDecode(_contas) as List<dynamic>)
          ContaEscolhida.fromJson(c as Map<String, dynamic>),
      ];

  void perderRegistro() => _registro = jsonEncode(const Registro().toJson());

  void _trocar(
    ContaEscolhida Function(ContaEscolhida) conta,
    Importada Function(Importada) importada,
  ) {
    final registro =
        Registro.fromJson(jsonDecode(_registro) as Map<String, dynamic>);
    _registro = jsonEncode(
        Registro([for (final i in registro.importadas) importada(i)]).toJson());
    _contas = jsonEncode([for (final c in contas) conta(c).toJson()]);
  }

  /// A conta é desmarcada e marcada de novo noutra carteira, como o serviço faz: o registro do que entrou por ela
  /// acompanha, e as transações ficam onde estão.
  void trocarCarteira(String conta, String destino) {
    final antes = contas.singleWhere((c) => c.id == conta);
    _trocar(
      (c) => c.id == conta ? c.com(carteira: destino) : c,
      (i) => i.carteira == antes.carteira &&
              i.vinculos.any((v) => antes.ids.contains(v.conta))
          ? i.naCarteira(destino)
          : i,
    );
  }

  /// O usuário junta a carteira `origem` na `destino`: transações, contas e registro vão junto.
  void juntar(String origem, String destino) {
    for (final l in locais.values.toList()) {
      if (l.carteira == origem) mover(l.chave, destino);
    }
    _trocar(
      (c) => c.carteira == origem ? c.com(carteira: destino) : c,
      (i) => i.carteira == origem ? i.naCarteira(destino, levada: true) : i,
    );
  }

  /// O usuário escolhe mais uma conta; `carteira` quando ela continua uma carteira que já existe. A tela não garante
  /// a ordem da lista: `primeira` põe a conta antes das outras.
  void escolher(
    Map<String, dynamic> conta, {
    String? carteira,
    bool primeira = false,
  }) {
    final nova =
        ContaEscolhida.deConta(ContaBanco.fromJson(conta), carteira: carteira);
    _contas = jsonEncode([
      for (final c in primeira ? [nova, ...contas] : [...contas, nova])
        c.toJson(),
    ]);
  }

  void apagar(String chave) => locais.remove(chave);

  /// Total de cada carteira, como o app soma: o que veio do banco e o que foi lançado à mão.
  Map<String, int> total() {
    final totais = {...aMao};
    for (final l in locais.values) {
      totais[l.carteira] = (totais[l.carteira] ?? 0) + l.centavos;
    }
    return totais;
  }

  void mover(String chave, String carteira) {
    final l = locais[chave]!;
    locais[chave] = TransacaoLocal(
      chave: chave,
      carteira: carteira,
      nome: l.nome,
      centavos: l.centavos,
      data: l.data,
      categoria: l.categoria,
      outraEdicao: l.outraEdicao,
    );
  }

  void editar(
    String chave, {
    String? nome,
    int? centavos,
    String? categoria,
    bool? outraEdicao,
  }) {
    final l = locais[chave]!;
    locais[chave] = TransacaoLocal(
      chave: chave,
      carteira: l.carteira,
      nome: nome ?? l.nome,
      centavos: centavos ?? l.centavos,
      data: l.data,
      categoria: categoria ?? l.categoria,
      outraEdicao: outraEdicao ?? l.outraEdicao,
    );
  }

  PlanoImportacao sincronizar(
    List<Map<String, dynamic>> contasDoBanco,
    List<Map<String, dynamic>> transacoes, {
    List<String> removidas = const [],
    bool completa = true,
    String? sincronizada = '2026-12-24T11:00:30.000Z',
  }) {
    final resposta = jsonDecode(jsonEncode({
      'agora': '2026-12-24T12:00:00.000Z',
      'completo': completa,
      'sincronizado_em': sincronizada,
      'contas': contasDoBanco,
      'transacoes': transacoes,
      'removidas': removidas,
    })) as Map<String, dynamic>;
    final plano = planejarImportacao(
      resposta: RespostaBanco.fromJson(resposta),
      contas: contas,
      dataInicio: dataInicio,
      registro:
          Registro.fromJson(jsonDecode(_registro) as Map<String, dynamic>),
      locais: locais.values.toList(),
      titulos: titulos,
      totais: total(),
    );
    for (final l in plano.inserir) {
      if (locais.containsKey(l.chave)) {
        throw StateError('Chave repetida no banco local: ${l.chave}');
      }
      locais[l.chave] = TransacaoLocal(
        chave: l.chave,
        carteira: l.carteira,
        // O Cashew apara o nome ao gravar (createOrUpdateTransaction).
        nome: l.nome.trim(),
        centavos: l.centavos,
        data: l.data,
        categoria: l.categoria,
        outraEdicao: false,
      );
    }
    for (final chave in plano.remover) {
      if (locais.remove(chave) == null) {
        throw StateError('Remoção do que não existe: $chave');
      }
    }
    _registro = jsonEncode(plano.registro.toJson());
    _contas = jsonEncode([for (final c in plano.contas) c.toJson()]);
    return plano;
  }
}
