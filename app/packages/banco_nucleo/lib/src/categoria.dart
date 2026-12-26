import 'modelos.dart';
import 'resposta.dart';
import 'texto.dart';

/// Categoria do Cashew para ajuste de saldo e transferência: fora do gasto e da receita.
const categoriaAjuste = '0';

/// Categoria do que o usuário ainda não ensinou.
const categoriaAClassificar = '${prefixoBanco}classificar';

/// Categoria do que o usuário olhou e disse que não sabe o que é.
const categoriaNaoSei = '${prefixoBanco}nao-sei';

// Mesma lista do CAT_FORA do servidor (apps/worker/public/regras.js), menos o imposto sobre investimento, que é gasto.
final _categoriaFora = RegExp(
  r'credit card payment|same person transfer|(?<!taxes on )investment|fixed income|mutual funds|variable income|savings|pension|margin',
  caseSensitive: false,
);

// Pagamento de fatura costuma chegar sem categoria. As duas expressões vêm do servidor (regras.js): na conta, o texto da
// fatura; no cartão, todo crédito que começa com "pagamento" (estorno traz o nome da loja).
final _faturaNaConta = RegExp(
  r'pagamento (de |da )?fatura|pgto\.? ?fatura',
  caseSensitive: false,
);
final _pagamentoNoCartao =
    RegExp(r'^\s*(pagamento|pagto|pgto)\b', caseSensitive: false);

/// Pelo que o banco informa em campo próprio. Pelo texto da descrição, só o pagamento de fatura.
bool ehAjusteDeSaldo(TransacaoBanco t, {required bool cartao}) =>
    t.entreMinhas ||
    _categoriaFora.hasMatch(t.category ?? '') ||
    (cartao
        ? t.amount < 0 && _pagamentoNoCartao.hasMatch(t.descricao)
        : _faturaNaConta.hasMatch(t.descricao));

// Parcela ("2/5") ou dia ("12/12") no fim do título. O Cashew guarda como título o nome inteiro da transação corrigida,
// e esse final muda a cada lançamento do mesmo lugar.
final _finalQueMuda = RegExp(r'\s\d{1,2}/\d{1,2}$');

/// Títulos prontos para comparar, normalizados uma vez por plano. "A classificar" é a falta de categoria: um título
/// apontando para ela não ensina nada. Nem o que aponta para o ajuste: salvar um Pix que "não conta" ensinaria o nome
/// genérico dele, e os próximos deixariam de contar sem o usuário ver.
List<TituloAssociado> normalizarTitulos(List<TituloAssociado> titulos) => [
      for (final t in titulos)
        if (t.categoria != categoriaAClassificar &&
            t.categoria != categoriaNaoSei &&
            t.categoria != categoriaAjuste)
          TituloAssociado(
            normalizar(t.titulo).replaceFirst(_finalQueMuda, ''),
            t.categoria,
          ),
    ];

/// Categoria de uma transação nova. `titulos` vem de `normalizarTitulos`; entre os do mesmo tamanho vale o primeiro.
String categoriaPara(
  TransacaoBanco t,
  List<TituloAssociado> titulos, {
  required bool cartao,
}) {
  if (ehAjusteDeSaldo(t, cartao: cartao)) return categoriaAjuste;
  final descricao = normalizar(t.descricao);
  var categoria = categoriaAClassificar;
  var maior = 0;
  for (final titulo in titulos) {
    if (titulo.titulo.length > maior && descricao.contains(titulo.titulo)) {
      maior = titulo.titulo.length;
      categoria = titulo.categoria;
    }
  }
  return categoria;
}
