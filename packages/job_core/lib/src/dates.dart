/// Lenient date parsing for feed payloads. Every result is UTC.
library;

const _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

const _zones = {
  'ut': 0,
  'utc': 0,
  'gmt': 0,
  'z': 0,
  'est': -5 * 60,
  'edt': -4 * 60,
  'cst': -6 * 60,
  'cdt': -5 * 60,
  'mst': -7 * 60,
  'mdt': -6 * 60,
  'pst': -8 * 60,
  'pdt': -7 * 60,
};

final _rfc822 = RegExp(
  r'^(?:[a-z]{3},?\s+)?(\d{1,2})\s+([a-z]{3})[a-z]*\s+(\d{2,4})'
  r'(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?'
  r'(?:\s*([+-]\d{4}|[a-z]{1,4}))?$',
  caseSensitive: false,
);
final _digits = RegExp(r'^\d+$');

/// Parses [value] as a date: epoch seconds or milliseconds (number or
/// numeric string), ISO-8601 (no zone means UTC), or RFC-822 / RFC-2822
/// (RSS `pubDate`). Returns `null` for anything else.
DateTime? parseFeedDate(Object? value) {
  if (value is num) return _fromEpoch(value);
  if (value is! String) return null;
  final s = value.trim();
  if (s.isEmpty) return null;
  if (_digits.hasMatch(s)) return _fromEpoch(num.parse(s));

  final iso = DateTime.tryParse(s);
  if (iso != null) {
    // Dart returns a UTC DateTime exactly when the string carried a zone.
    if (iso.isUtc) return iso;
    // No zone given: Dart parsed it as local time; feeds mean UTC.
    return DateTime.utc(iso.year, iso.month, iso.day, iso.hour, iso.minute,
        iso.second, iso.millisecond, iso.microsecond);
  }
  return _parseRfc822(s);
}

DateTime? _fromEpoch(num value) {
  if (value <= 0) return null;
  // Anything past year ~33658 in seconds is really milliseconds.
  final ms = value >= 1e12 ? value.toInt() : (value * 1000).toInt();
  return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
}

DateTime? _parseRfc822(String s) {
  final m = _rfc822.firstMatch(s);
  if (m == null) return null;
  final month = _months[m[2]!.toLowerCase()];
  if (month == null) return null;
  var year = int.parse(m[3]!);
  if (year < 100) year += year < 50 ? 2000 : 1900;

  var offsetMinutes = 0;
  final zone = m[7];
  if (zone != null) {
    if (zone.startsWith('+') || zone.startsWith('-')) {
      final sign = zone.startsWith('-') ? -1 : 1;
      offsetMinutes = sign *
          (int.parse(zone.substring(1, 3)) * 60 + int.parse(zone.substring(3)));
    } else {
      final known = _zones[zone.toLowerCase()];
      if (known == null) return null;
      offsetMinutes = known;
    }
  }

  final local = DateTime.utc(
    year,
    month,
    int.parse(m[1]!),
    int.tryParse(m[4] ?? '') ?? 0,
    int.tryParse(m[5] ?? '') ?? 0,
    int.tryParse(m[6] ?? '') ?? 0,
  );
  return local.subtract(Duration(minutes: offsetMinutes));
}
