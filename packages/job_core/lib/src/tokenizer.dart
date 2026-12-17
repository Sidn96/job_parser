/// Tokenizer shared by scoring and summarization. Profile keywords and job
/// text go through the same pipeline, so stems only need to be consistent,
/// not linguistically correct.
library;

import 'stopwords.dart';

/// Multi-part technology tokens kept whole instead of being split on `.`/`/`.
const Set<String> techTokens = {
  'ci/cd',
  'pl/sql',
  'tcp/ip',
  'ui/ux',
  'a/b',
  '.net',
  'asp.net',
  'ado.net',
  'vb.net',
  'socket.io',
};

/// Longest phrase (in tokens) indexed by [TokenizedText.ngrams].
const int maxNgram = 3;

// Word characters: ASCII letters/digits, Latin-1 and Latin Extended letters
// (minus × and ÷), Greek and Cyrillic. Explicit ranges instead of
// `\p{L}` with `unicode: true`, which the Dart VM runs ~30× slower on text
// containing any non-ASCII character. Other scripts (e.g. CJK) act as
// separators.
const _word =
    r'a-z0-9\u00C0-\u00D6\u00D8-\u00F6\u00F8-\u024F\u0370-\u03FF\u0400-\u04FF';

// A run of word characters, optionally joined by single `.` or `/` to more,
// with an optional leading `.` (".net") and trailing `+`/`#` ("c++", "c#").
final _tokenPattern = RegExp('\\.?[$_word]+(?:[./][$_word]+)*[+#]*');
final _splitJoiners = RegExp(r'[./]');
final _jsLike = RegExp('^[$_word]+\\.js\$');
final _shortLangWithSuffix = RegExp(r'^[a-z]{1,2}[+#]+$');

const _dot = 0x2E, _slash = 0x2F, _plus = 0x2B, _hash = 0x23;
const _lowerA = 0x61, _lowerZ = 0x7A;

/// Splits [text] into normalized tokens: lowercased, technology tokens
/// preserved, stopwords removed, simple suffix stemming applied.
List<String> tokenize(String text) {
  final out = <String>[];
  for (final match in _tokenPattern.allMatches(text.toLowerCase())) {
    final token = match[0]!;
    if (_isPlain(token)) {
      // Fast path for the vast majority of tokens: no `.`, `/`, `+`, `#`.
      _emit(token, out);
    } else {
      _explode(token, out);
    }
  }
  return out;
}

bool _isPlain(String token) {
  for (var i = 0; i < token.length; i++) {
    final c = token.codeUnitAt(i);
    if (c == _dot || c == _slash || c == _plus || c == _hash) return false;
  }
  return true;
}

void _emit(String raw, List<String> out) {
  if (raw.isEmpty || englishStopwords.contains(raw)) return;
  out.add(stem(raw));
}

/// Breaks a token containing `.`, `/`, `+` or `#` into final tokens, keeping
/// known tech tokens whole.
void _explode(String token, List<String> out) {
  var t = token;
  // A leading dot only belongs to ".net"-style tokens.
  if (t.startsWith('.') && !techTokens.contains(t)) t = t.substring(1);

  if (techTokens.contains(t) || _jsLike.hasMatch(t)) {
    out.add(t);
    return;
  }
  if (t.contains(_splitJoiners)) {
    // "frontend/backend", "end.Next" (missing space), "v2.5": split up, and
    // re-check each piece for `+`/`#` suffix rules.
    for (final part in t.split(_splitJoiners)) {
      _explode(part, out);
    }
    return;
  }
  _emit(_trimSuffix(t), out);
}

/// Keeps `+`/`#` only on short language names ("c++", "c#", "f#"); "3+"
/// becomes "3".
String _trimSuffix(String t) {
  if (!t.endsWith('+') && !t.endsWith('#')) return t;
  if (_shortLangWithSuffix.hasMatch(t)) return t;
  return t.replaceAll(RegExp(r'[+#]+$'), '');
}

/// Light English suffix stemmer for purely ASCII-alphabetic tokens of 4+
/// letters; other tokens are returned unchanged.
///
/// `ies→y`, `sses→ss`, plural `s`, then `ing`/`ed`, then a trailing `e`, so
/// "manage", "manages", "managed" and "managing" all become "manag".
String stem(String token) {
  if (token.length < 4 || !_isAsciiAlpha(token)) return token;
  var t = token;
  if (t.endsWith('ies') && t.length > 4) {
    t = '${t.substring(0, t.length - 3)}y';
  } else if (t.endsWith('sses')) {
    t = t.substring(0, t.length - 2);
  } else if (t.endsWith('s') &&
      !t.endsWith('ss') &&
      !t.endsWith('us') &&
      !t.endsWith('is')) {
    t = t.substring(0, t.length - 1);
  }
  if (t.endsWith('ing') && t.length - 3 >= 4) {
    t = t.substring(0, t.length - 3);
  } else if (t.endsWith('ed') && t.length - 2 >= 4) {
    t = t.substring(0, t.length - 2);
  }
  if (t.endsWith('e') && t.length > 4) {
    t = t.substring(0, t.length - 1);
  }
  return t;
}

bool _isAsciiAlpha(String token) {
  for (var i = 0; i < token.length; i++) {
    final c = token.codeUnitAt(i);
    if (c < _lowerA || c > _lowerZ) return false;
  }
  return true;
}

/// Normalized phrase form of a keyword: its tokens joined by single spaces.
/// "Machine Learning" → "machine learn"; "Node.js" → "node.js".
String phraseOf(String keyword) => tokenize(keyword).join(' ');

/// Tokens of a text plus every n-gram up to [maxNgram], for O(1) phrase
/// lookup.
class TokenizedText {
  factory TokenizedText(String text) =>
      TokenizedText.fromTokens(tokenize(text));

  TokenizedText.fromTokens(List<String> tokens)
      : tokens = List.unmodifiable(tokens),
        ngrams = _buildNgrams(tokens);

  final List<String> tokens;

  /// Every contiguous run of 1..[maxNgram] tokens, joined by spaces.
  final Set<String> ngrams;

  static Set<String> _buildNgrams(List<String> tokens) {
    final out = <String>{};
    for (var i = 0; i < tokens.length; i++) {
      final buf = StringBuffer();
      for (var n = 0; n < maxNgram && i + n < tokens.length; n++) {
        if (n > 0) buf.write(' ');
        buf.write(tokens[i + n]);
        out.add(buf.toString());
      }
    }
    return out;
  }

  /// Whether [phrase] (already in [phraseOf] form) occurs as a contiguous
  /// token run. Phrases longer than [maxNgram] fall back to a linear scan.
  bool containsPhrase(String phrase) {
    if (phrase.isEmpty) return false;
    if (ngrams.contains(phrase)) return true;
    final parts = phrase.split(' ');
    if (parts.length <= maxNgram) return false;
    outer:
    for (var i = 0; i + parts.length <= tokens.length; i++) {
      for (var j = 0; j < parts.length; j++) {
        if (tokens[i + j] != parts[j]) continue outer;
      }
      return true;
    }
    return false;
  }
}
