/// Text and URL normalization shared by every adapter.
library;

import 'dart:convert';

import 'package:xml/xml.dart';

const _entities = XmlDefaultEntityMapping.html5();

final _dropBlocks = RegExp(
    r'<(script|style|noscript|template|head)\b[^>]*>[\s\S]*?</\1\s*>',
    caseSensitive: false);
final _comments = RegExp(r'<!--[\s\S]*?-->');
final _cdata = RegExp(r'<!\[CDATA\[([\s\S]*?)\]\]>');
final _blockTag = RegExp(
    r'</?(?:p|div|br|li|ul|ol|h[1-6]|tr|table|section|article|header|footer|'
    r'blockquote|pre|hr|dd|dt|dl)\b[^>]*>',
    caseSensitive: false);
final _anyTag = RegExp(r'</?[a-zA-Z][^>]*>|<![^>]*>');
final _looksLikeHtml = RegExp(r'</?[a-zA-Z][a-zA-Z0-9]*(?:\s[^>]*)?/?>');
// Any whitespace except line breaks (JS `\s` already covers NBSP and the
// Unicode spaces); zero-width spaces are treated as whitespace too.
final _horizontalSpace = RegExp(r'(?:[^\S\r\n]|\u200B)+');
final _anySpace = RegExp(r'(?:\s|\u200B)+');

/// Strips tags and entities from [html] and collapses whitespace.
///
/// Block-level boundaries (`<p>`, `<br>`, `<li>`, headings…) become a single
/// `\n` so sentences and bullet points stay separable; every other run of
/// whitespace becomes one space. Feeds that double-escape their HTML
/// (`&lt;p&gt;`) are handled by stripping a second time after decoding.
String stripHtml(String? html) {
  if (html == null || html.isEmpty) return '';
  var text = _stripOnce(html);
  final decoded = _entities.decode(text);
  // Double-escaped HTML only reveals its tags after one decode pass.
  text = _looksLikeHtml.hasMatch(decoded)
      ? _entities.decode(_stripOnce(decoded))
      : decoded;
  return normalizeWhitespace(text, keepNewlines: true);
}

String _stripOnce(String html) => html
    .replaceAllMapped(_cdata, (m) => m[1]!)
    .replaceAll(_comments, ' ')
    .replaceAll(_dropBlocks, ' ')
    .replaceAll(_blockTag, '\n')
    .replaceAll(_anyTag, ' ');

/// Decodes entities and collapses all whitespace (including newlines) to
/// single spaces. Use for one-line fields like title, company and location.
String cleanInline(String? text) {
  if (text == null || text.isEmpty) return '';
  final stripped = _looksLikeHtml.hasMatch(text) ? stripHtml(text) : text;
  return normalizeWhitespace(_entities.decode(stripped));
}

/// Collapses whitespace runs to one space and trims.
///
/// With [keepNewlines], line breaks survive as single `\n` (blank lines and
/// whitespace-only lines are dropped).
String normalizeWhitespace(String text, {bool keepNewlines = false}) {
  if (!keepNewlines) {
    return text.replaceAll(_anySpace, ' ').trim();
  }
  return text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n')
      .map((line) => line.replaceAll(_horizontalSpace, ' ').trim())
      .where((line) => line.isNotEmpty)
      .join('\n');
}

/// Lowercases, trims, collapses whitespace and de-duplicates [tags],
/// preserving first-seen order and dropping empties.
List<String> normalizeTags(Iterable<String?> tags) {
  final seen = <String>{};
  for (final tag in tags) {
    final t = cleanInline(tag).toLowerCase();
    if (t.isNotEmpty) seen.add(t);
  }
  return List.unmodifiable(seen);
}

/// Exact query keys treated as tracking parameters (compared lowercase).
const Set<String> trackingParams = {
  'fbclid',
  'gclid',
  'dclid',
  'gbraid',
  'wbraid',
  'msclkid',
  'yclid',
  'igshid',
  'mc_cid',
  'mc_eid',
  '_hsenc',
  '_hsmi',
  'mkt_tok',
  'ref',
  'ref_src',
  'referrer',
  'trk',
  'trackingid',
  'src',
};

/// Query key prefixes treated as tracking parameters.
const List<String> trackingParamPrefixes = ['utm_', 'pk_', 'mtm_'];

bool _isTracking(String key) {
  final k = key.toLowerCase();
  return trackingParams.contains(k) || trackingParamPrefixes.any(k.startsWith);
}

/// Canonical form of a job URL, used for display and for the dedupe key.
///
/// Lowercases scheme and host, drops the default port, `utm_*` and other
/// tracking parameters, the fragment and any trailing slash, and sorts the
/// remaining query parameters. Non-HTTP(S) or unparsable input is returned
/// trimmed but otherwise unchanged.
String canonicalizeUrl(String? raw) {
  final input = (raw ?? '').trim();
  final uri = Uri.tryParse(input);
  if (uri == null ||
      !(uri.isScheme('http') || uri.isScheme('https')) ||
      uri.host.isEmpty) {
    return input;
  }

  final params = <MapEntry<String, String>>[];
  if (uri.hasQuery) {
    for (final pair in uri.query.split('&')) {
      if (pair.isEmpty) continue;
      final eq = pair.indexOf('=');
      final key = eq < 0 ? pair : pair.substring(0, eq);
      if (_isTracking(Uri.decodeQueryComponent(key))) continue;
      params.add(MapEntry(key, eq < 0 ? '' : pair.substring(eq + 1)));
    }
    // Stable order so `?a=1&b=2` and `?b=2&a=1` dedupe together.
    params.sort((a, b) {
      final byKey = a.key.compareTo(b.key);
      return byKey != 0 ? byKey : a.value.compareTo(b.value);
    });
  }

  var path = uri.path;
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }

  final scheme = uri.scheme.toLowerCase();
  final defaultPort = scheme == 'https' ? 443 : 80;
  final port = uri.hasPort && uri.port != defaultPort ? ':${uri.port}' : '';
  final query = params.isEmpty
      ? ''
      : '?${params.map((e) => e.value.isEmpty ? e.key : '${e.key}=${e.value}').join('&')}';
  return '$scheme://${uri.host.toLowerCase()}$port$path$query';
}

// Windows-1252 code points for bytes 0x80–0x9F (where it differs from
// Latin-1), keyed by the Unicode character they decode to.
const Map<int, int> _cp1252Reverse = {
  0x20AC: 0x80,
  0x201A: 0x82,
  0x0192: 0x83,
  0x201E: 0x84,
  0x2026: 0x85,
  0x2020: 0x86,
  0x2021: 0x87,
  0x02C6: 0x88,
  0x2030: 0x89,
  0x0160: 0x8A,
  0x2039: 0x8B,
  0x0152: 0x8C,
  0x017D: 0x8E,
  0x2018: 0x91,
  0x2019: 0x92,
  0x201C: 0x93,
  0x201D: 0x94,
  0x2022: 0x95,
  0x2013: 0x96,
  0x2014: 0x97,
  0x02DC: 0x98,
  0x2122: 0x99,
  0x0161: 0x9A,
  0x203A: 0x9B,
  0x0153: 0x9C,
  0x017E: 0x9E,
  0x0178: 0x9F,
};

// A UTF-8 lead byte (Â–ô) read as Latin-1/CP1252, followed by what was a
// continuation byte.
final _mojibake = RegExp('[Â-ô][\u0080-¿€‚ƒ„…†'
    '‡ˆ‰Š‹ŒŽ‘’“”'
    '•–—˜™š›œžŸ]');

/// Repairs text that was UTF-8 encoded and then decoded as Windows-1252
/// ("Â ", "â€™"), as some feeds (RemoteOK) do. Text that doesn't look
/// double-encoded, or doesn't re-decode as valid UTF-8, is returned as is.
String fixMojibake(String text) {
  if (!_mojibake.hasMatch(text)) return text;
  final bytes = <int>[];
  for (final rune in text.runes) {
    if (rune <= 0xFF) {
      bytes.add(rune);
    } else if (_cp1252Reverse[rune] case final b?) {
      bytes.add(b);
    } else {
      return text; // A real non-Latin character: not mojibake.
    }
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return text;
  }
}
