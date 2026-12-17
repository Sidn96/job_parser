import 'dart:convert';

import 'package:job_core/job_core.dart';

import '../../../app/strings.dart';

/// Form validators shared by the settings widgets (inline errors) and the
/// bloc (which re-checks before saving). Each returns an error message, or
/// `null` when valid.
abstract final class Validate {
  static String? keyword(String input, Iterable<String> existing) {
    final k = input.trim();
    if (k.isEmpty) return AppStrings.emptyKeyword;
    final lower = k.toLowerCase();
    if (existing.any((e) => e.toLowerCase() == lower)) {
      return AppStrings.duplicateKeyword(k);
    }
    return null;
  }

  static String? synonym(
      String alias, String canonical, Map<String, String> existing) {
    final a = alias.trim();
    if (a.isEmpty || canonical.trim().isEmpty) return AppStrings.emptySynonym;
    if (existing.keys.any((e) => e.toLowerCase() == a.toLowerCase())) {
      return AppStrings.duplicateKeyword(a);
    }
    return null;
  }

  static String? feedUrl(String input, List<FeedSource> existing) {
    final uri = Uri.tryParse(input.trim());
    if (uri == null ||
        !(uri.isScheme('http') || uri.isScheme('https')) ||
        uri.host.isEmpty) {
      return AppStrings.invalidUrl;
    }
    final canonical = canonicalizeUrl(input.trim());
    if (existing.any((s) => canonicalizeUrl(s.url) == canonical)) {
      return AppStrings.duplicateSource;
    }
    return null;
  }

  /// Parses an exported profile; `null` if [text] isn't one.
  static Profile? profileJson(String text) {
    try {
      final json = jsonDecode(text);
      if (json is! Map<String, Object?> || json['skills'] is! List) return null;
      return Profile.fromJson(json);
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }
}
