import 'dart:convert';

import 'package:meta/meta.dart';

import '../dedupe.dart';
import '../models/job_item.dart';
import '../models/salary.dart';
import '../normalize.dart';
import '../salary_text.dart';

/// The payload as a whole could not be parsed (bad JSON/XML, wrong shape).
class FeedParseException implements Exception {
  FeedParseException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() =>
      'FeedParseException: $message${cause == null ? '' : ' ($cause)'}';
}

/// Parsed jobs plus how many entries were skipped (missing title or URL).
@immutable
class FeedParseResult {
  const FeedParseResult(this.items, {this.skipped = 0});

  final List<JobItem> items;
  final int skipped;
}

/// Maps one source's raw payload to [JobItem]s.
///
/// Adapters are pure: no I/O, no clock. Whole-payload failures throw
/// [FeedParseException]; individual unusable entries are counted in
/// [FeedParseResult.skipped] so the worker can surface them.
abstract class FeedAdapter {
  const FeedAdapter();

  FeedParseResult parse(
    String body, {
    required String sourceId,
    required DateTime fetchedAt,
  });
}

/// Builds a normalized [JobItem], or returns `null` when [title] or [url] is
/// missing after cleaning or the URL is not http(s). Text fields get mojibake repair, entity decoding
/// and whitespace cleanup; the description is HTML-stripped.
JobItem? buildJob({
  required String sourceId,
  required DateTime fetchedAt,
  required String? title,
  required String? url,
  String? company,
  String? location,
  bool? remote,
  Iterable<String?> tags = const [],
  String? descriptionHtml,
  DateTime? publishedAt,
  Salary? salary,
}) {
  String? repair(String? s) => s == null ? null : fixMojibake(s);
  final cleanTitle = cleanInline(repair(title));
  final canonical = canonicalizeUrl(url);
  // Only http(s) links: the popup opens this URL in a tab, so `javascript:`
  // or `data:` URLs from a hostile feed must never get through.
  if (cleanTitle.isEmpty || !_isWebUrl(canonical)) return null;
  final description = stripHtml(repair(descriptionHtml));
  return JobItem(
    id: jobIdForUrl(canonical),
    sourceId: sourceId,
    title: cleanTitle,
    company: cleanInline(repair(company)),
    location: cleanInline(repair(location)),
    remote: remote,
    tags: normalizeTags(tags.map(repair)),
    descriptionText: description,
    url: canonical,
    publishedAt: publishedAt?.toUtc(),
    fetchedAt: fetchedAt.toUtc(),
    salary: salary ?? salaryFromDescription(description),
  );
}

bool _isWebUrl(String url) =>
    url.startsWith('https://') || url.startsWith('http://');

/// Decodes [body] as JSON, wrapping failures in [FeedParseException].
Object? decodeJson(String body) {
  try {
    return jsonDecode(body);
  } on FormatException catch (e) {
    throw FeedParseException('Invalid JSON', e.message);
  }
}

/// [value] as a string: strings as-is, numbers/bools via `toString`.
String? asString(Object? value) => switch (value) {
      final String s => s,
      final num n => n.toString(),
      final bool b => b.toString(),
      _ => null,
    };

/// First non-empty string among [keys] of [map].
String? pickString(Map<String, Object?> map, List<String> keys) {
  for (final key in keys) {
    final s = asString(map[key]);
    if (s != null && s.trim().isNotEmpty) return s;
  }
  return null;
}

/// First non-null value among [keys] of [map].
Object? pickValue(Map<String, Object?> map, List<String> keys) {
  for (final key in keys) {
    final v = map[key];
    if (v != null) return v;
  }
  return null;
}

/// Tags from a JSON list of strings (or of `{name: ...}` objects), or a
/// comma-separated string.
List<String> asTags(Object? value) => switch (value) {
      final List<Object?> list => [
          for (final item in list)
            if (asString(item) case final s?)
              s
            else if (item is Map<String, Object?>)
              if (pickString(item, const ['name', 'label', 'term'])
                  case final s?)
                s,
        ],
      final String s => s.split(','),
      _ => const [],
    };

/// [value] as a bool: JSON bools, `"true"/"false"`, `"yes"/"no"`, `1/0`.
bool? asBool(Object? value) => switch (value) {
      final bool b => b,
      final num n => n != 0,
      final String s => switch (s.trim().toLowerCase()) {
          'true' || 'yes' || '1' => true,
          'false' || 'no' || '0' => false,
          _ => null,
        },
      _ => null,
    };
