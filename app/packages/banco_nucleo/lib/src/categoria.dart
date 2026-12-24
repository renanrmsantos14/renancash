import 'modelos.dart';
import 'resposta.dart';
import 'texto.dart';

/// Categoria do Cashew para ajuste de saldo e transferência: fora do gasto e da receita.
const categoriaAjuste = '0';

/// Categoria do que o usuário ainda não ensinou.
const categoriaAClassificar = 'mb:classificar';

// Mesma lista do CAT_FORA do servidor (apps/worker/public/regras.js), menos o imposto sobre investimento, que é gasto.
final _categoriaFora = RegExp(
  r'credit card payment|same person transfer|(?<!taxes on )investment|fixed income|mutual funds|variable income|savings|pension|margin',
  caseSensitive: false,
);

/// Só pelo que o banco informa em campo próprio; nunca pelo texto da descrição.
bool ehAjusteDeSaldo(TransacaoBanco t) =>
    t.entreMinhas || _categoriaFora.hasMatch(t.category ?? '');

/// Categoria de uma transação nova. Entre títulos do mesmo tamanho vale o primeiro da lista.
String categoriaPara(TransacaoBanco t, List<TituloAssociado> titulos) {
  if (ehAjusteDeSaldo(t)) return categoriaAjuste;
  final descricao = normalizar(t.descricao);
  var categoria = categoriaAClassificar;
  var maior = 0;
  for (final titulo in titulos) {
    // "A classificar" é a falta de categoria: um título apontando para ela não ensina nada.
    if (titulo.categoria == categoriaAClassificar) continue;
    final texto = normalizar(titulo.titulo);
    if (texto.length > maior && descricao.contains(texto)) {
      maior = texto.length;
      categoria = titulo.categoria;
    }
  }
  return categoria;
}
