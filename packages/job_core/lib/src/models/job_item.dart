import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../json_read.dart';
import 'salary.dart';

/// A single normalized job listing, independent of the feed it came from.
///
/// [id] is the SHA-1 hex digest of the canonical [url] (see `jobIdForUrl`).
@immutable
class JobItem {
  const JobItem({
    required this.id,
    required this.sourceId,
    required this.title,
    required this.company,
    required this.location,
    required this.remote,
    required this.tags,
    required this.descriptionText,
    required this.url,
    required this.publishedAt,
    required this.fetchedAt,
    this.salary,
  });

  factory JobItem.fromJson(Map<String, Object?> json) => JobItem(
        id: readString(json, 'id'),
        sourceId: readString(json, 'sourceId'),
        title: readString(json, 'title'),
        company: readString(json, 'company'),
        location: readString(json, 'location'),
        remote: json['remote'] as bool?,
        tags: readStringList(json, 'tags'),
        descriptionText: readString(json, 'descriptionText'),
        url: readString(json, 'url'),
        publishedAt: readDateTime(json, 'publishedAt'),
        fetchedAt: readDateTime(json, 'fetchedAt') ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        salary: json['salary'] is Map<String, Object?>
            ? Salary.fromJson(json['salary']! as Map<String, Object?>)
            : null,
      );

  final String id;
  final String sourceId;
  final String title;
  final String company;

  /// Free-text location as published by the source; empty when unknown.
  final String location;

  /// `true`/`false` when the source says so, `null` when it is unknown.
  final bool? remote;

  /// Lowercased, trimmed, de-duplicated tags.
  final List<String> tags;

  /// Description with HTML and entities stripped. Paragraph and list-item
  /// boundaries are kept as single `\n`; all other whitespace is collapsed.
  final String descriptionText;

  /// Canonical URL (tracking parameters, fragments and trailing slashes removed).
  final String url;

  /// When the source published the job, in UTC; `null` when unknown.
  final DateTime? publishedAt;

  /// When this item was fetched, in UTC.
  final DateTime fetchedAt;

  /// Pay as published (a structured field, or found in the description);
  /// `null` when the listing gives none.
  final Salary? salary;

  Map<String, Object?> toJson() => {
        'id': id,
        'sourceId': sourceId,
        'title': title,
        'company': company,
        'location': location,
        'remote': remote,
        'tags': tags,
        'descriptionText': descriptionText,
        'url': url,
        'publishedAt': publishedAt?.toUtc().toIso8601String(),
        'fetchedAt': fetchedAt.toUtc().toIso8601String(),
        if (salary != null) 'salary': salary!.toJson(),
      };

  JobItem copyWith({
    String? id,
    String? sourceId,
    String? title,
    String? company,
    String? location,
    bool? remote,
    List<String>? tags,
    String? descriptionText,
    String? url,
    DateTime? publishedAt,
    DateTime? fetchedAt,
    Salary? salary,
  }) =>
      JobItem(
        id: id ?? this.id,
        sourceId: sourceId ?? this.sourceId,
        title: title ?? this.title,
        company: company ?? this.company,
        location: location ?? this.location,
        remote: remote ?? this.remote,
        tags: tags ?? this.tags,
        descriptionText: descriptionText ?? this.descriptionText,
        url: url ?? this.url,
        publishedAt: publishedAt ?? this.publishedAt,
        fetchedAt: fetchedAt ?? this.fetchedAt,
        salary: salary ?? this.salary,
      );

  static const _listEq = ListEquality<String>();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is JobItem &&
          other.id == id &&
          other.sourceId == sourceId &&
          other.title == title &&
          other.company == company &&
          other.location == location &&
          other.remote == remote &&
          _listEq.equals(other.tags, tags) &&
          other.descriptionText == descriptionText &&
          other.url == url &&
          other.publishedAt == publishedAt &&
          other.fetchedAt == fetchedAt &&
          other.salary == salary;

  @override
  int get hashCode => Object.hash(
        id,
        sourceId,
        title,
        company,
        location,
        remote,
        _listEq.hash(tags),
        descriptionText,
        url,
        publishedAt,
        fetchedAt,
        salary,
      );

  @override
  String toString() => 'JobItem($id, "$title" @ "$company", $sourceId)';
}
