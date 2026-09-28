/// How a typed query is matched against the rooms on the air.
///
/// Pure Dart on purpose: the browser filters on every keystroke, and the rule
/// for what counts as a match is the kind of thing that is only ever right if
/// it can be tested without a phone in the room.
library;

/// Normalizes text for search: lowercases and strips diacritics so a query
/// matches regardless of case OR accents ("zabava" finds "Žabava", "cafe"
/// finds "café"). Covers common Latin accents plus Slovenian/Croatian
/// č/š/ž/ć/đ.
String foldForSearch(String input) {
  final lower = input.trim().toLowerCase();
  final buf = StringBuffer();
  for (final ch in lower.split('')) {
    buf.write(_diacritics[ch] ?? ch);
  }
  return buf.toString();
}

const Map<String, String> _diacritics = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'ā': 'a',
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e',
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', 'ø': 'o', 'ō': 'o',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u',
  'ç': 'c', 'č': 'c', 'ć': 'c',
  'š': 's', 'ž': 'z', 'đ': 'd', 'ñ': 'n',
};

/// How many single-character mistakes a query of this length may carry.
///
/// Zero under four characters: at two or three letters almost every room in
/// the list is one edit away, and a filter that matches everything is the same
/// as no filter. The guest is still typing at that point anyway.
int typoTolerance(int queryLength) {
  if (queryLength >= 6) return 2;
  if (queryLength >= 4) return 1;
  return 0;
}

/// True if [text] should stay in the list for [query] — a plain substring hit,
/// or a word that is within [typoTolerance] edits of what was typed.
///
/// The comparison is per word and against the word's *prefix*, so a query is
/// allowed to be shorter than the word it matches ("zabva" keeps "Zabava na
/// vrtu"). Trailing characters the guest never typed are not counted as
/// mistakes; characters they got wrong are.
bool roomMatchesQuery(String text, String query) {
  final q = foldForSearch(query);
  if (q.isEmpty) return true;
  final hay = foldForSearch(text);
  if (hay.contains(q)) return true;

  final tol = typoTolerance(q.length);
  if (tol == 0) return false;

  for (final word in hay.split(RegExp(r'[^a-z0-9]+'))) {
    if (word.isEmpty) continue;
    final cut = word.length > q.length + tol
        ? word.substring(0, q.length + tol)
        : word;
    if (_editDistance(cut, q) <= tol) return true;
  }
  return false;
}

/// Levenshtein distance, two rows deep. Both strings are a room name or a
/// typed query, so nothing here is long enough to need better.
int _editDistance(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;

  var prev = List<int>.generate(b.length + 1, (i) => i);
  final cur = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    cur[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final sub = prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
      final del = prev[j] + 1;
      final ins = cur[j - 1] + 1;
      cur[j] = sub < del ? (sub < ins ? sub : ins) : (del < ins ? del : ins);
    }
    prev = List<int>.of(cur);
  }
  return prev[b.length];
}
