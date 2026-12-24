const _semAcento = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', //
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
  'ç': 'c', 'ñ': 'n', 'ý': 'y', 'ÿ': 'y',
};
final _acentuada = RegExp('[${_semAcento.keys.join()}]');
final _acentoSolto = RegExp('[\u0300-\u036f]');
final _espacos = RegExp(r'\s+');

/// Minúsculas, sem acento e com espaços simples. Só para comparar, nunca para mostrar.
String normalizar(String texto) => texto
    .toLowerCase()
    .replaceAll(_acentoSolto, '')
    .replaceAllMapped(_acentuada, (m) => _semAcento[m[0]]!)
    .replaceAll(_espacos, ' ')
    .trim();

/// Corta no limite do banco local sem partir um emoji ao meio.
String cortar(String texto, int limite) {
  if (texto.length <= limite) return texto;
  final ultima = texto.codeUnitAt(limite - 1);
  final parteDoisCodigos = ultima >= 0xD800 && ultima <= 0xDBFF;
  return texto.substring(0, parteDoisCodigos ? limite - 1 : limite);
}
