import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../json_read.dart';

/// A skill the user wants to match, with an importance from 1 to 10.
@immutable
class SkillKeyword {
  const SkillKeyword(this.keyword, this.weight);

  factory SkillKeyword.fromJson(Map<String, Object?> json) => SkillKeyword(
        readString(json, 'keyword'),
        readInt(json, 'weight', fallback: minWeight),
      );

  static const int minWeight = 1;
  static const int maxWeight = 10;

  final String keyword;
  final int weight;

  /// [weight] clamped to `1..10`, so hand-edited or imported profiles can't
  /// skew scoring.
  int get clampedWeight => weight.clamp(minWeight, maxWeight);

  Map<String, Object?> toJson() => {'keyword': keyword, 'weight': weight};

  @override
  bool operator ==(Object other) =>
      other is SkillKeyword &&
      other.keyword == keyword &&
      other.weight == weight;

  @override
  int get hashCode => Object.hash(keyword, weight);

  @override
  String toString() => 'SkillKeyword($keyword, $weight)';
}

/// A keyword the user wants to avoid. [penalty] is subtracted from the final
/// 0–100 score when the keyword appears in tags or description.
@immutable
class NegativeKeyword {
  const NegativeKeyword(this.keyword, this.penalty);

  factory NegativeKeyword.fromJson(Map<String, Object?> json) =>
      NegativeKeyword(
        readString(json, 'keyword'),
        readDouble(json, 'penalty', fallback: defaultPenalty),
      );

  static const double defaultPenalty = 20;

  final String keyword;
  final double penalty;

  Map<String, Object?> toJson() => {'keyword': keyword, 'penalty': penalty};

  @override
  bool operator ==(Object other) =>
      other is NegativeKeyword &&
      other.keyword == keyword &&
      other.penalty == penalty;

  @override
  int get hashCode => Object.hash(keyword, penalty);

  @override
  String toString() => 'NegativeKeyword($keyword, -$penalty)';
}

/// Optional location / remote preference.
///
/// * [remoteOnly]: jobs whose source explicitly says `remote: false` are
///   excluded. Jobs with unknown remote status are kept.
/// * [locations]: case-insensitive substrings; a job whose location contains
///   any of them gets a multiplicative boost of [boost] (default +10%).
@immutable
class LocationPreference {
  const LocationPreference({
    this.remoteOnly = false,
    this.locations = const [],
    this.boost = defaultBoost,
  });

  factory LocationPreference.fromJson(Map<String, Object?> json) =>
      LocationPreference(
        remoteOnly: readBool(json, 'remoteOnly'),
        locations: readStringList(json, 'locations'),
        boost: readDouble(json, 'boost', fallback: defaultBoost),
      );

  static const double defaultBoost = 0.10;

  final bool remoteOnly;
  final List<String> locations;
  final double boost;

  Map<String, Object?> toJson() =>
      {'remoteOnly': remoteOnly, 'locations': locations, 'boost': boost};

  @override
  bool operator ==(Object other) =>
      other is LocationPreference &&
      other.remoteOnly == remoteOnly &&
      const ListEquality<String>().equals(other.locations, locations) &&
      other.boost == boost;

  @override
  int get hashCode => Object.hash(
      remoteOnly, const ListEquality<String>().hash(locations), boost);
}

/// Everything the scoring engine needs to know about the user.
@immutable
class Profile {
  const Profile({
    this.skills = const [],
    this.negatives = const [],
    this.synonyms = const {},
    this.excludeNegativeInTitle = true,
    this.location,
  });

  factory Profile.fromJson(Map<String, Object?> json) {
    final rawSynonyms = json['synonyms'];
    final location = json['location'];
    return Profile(
      skills: readObjectList(json, 'skills')
          .map(SkillKeyword.fromJson)
          .toList(growable: false),
      negatives: readObjectList(json, 'negatives')
          .map(NegativeKeyword.fromJson)
          .toList(growable: false),
      synonyms: rawSynonyms is Map
          ? {
              for (final e in rawSynonyms.entries)
                if (e.key is String && e.value is String)
                  e.key as String: e.value as String,
            }
          : const {},
      excludeNegativeInTitle:
          readBool(json, 'excludeNegativeInTitle', fallback: true),
      location: location is Map<String, Object?>
          ? LocationPreference.fromJson(location)
          : null,
    );
  }

  static const Profile empty = Profile();

  final List<SkillKeyword> skills;
  final List<NegativeKeyword> negatives;

  /// Alias → canonical term, e.g. `{'js': 'javascript', 'k8s': 'kubernetes'}`.
  /// A skill matches its canonical term and every alias of it.
  final Map<String, String> synonyms;

  /// When `true`, a negative keyword in the title excludes the job outright.
  /// When `false`, it is penalized like a negative anywhere else.
  final bool excludeNegativeInTitle;

  final LocationPreference? location;

  Map<String, Object?> toJson() => {
        'skills': [for (final s in skills) s.toJson()],
        'negatives': [for (final n in negatives) n.toJson()],
        'synonyms': synonyms,
        'excludeNegativeInTitle': excludeNegativeInTitle,
        'location': location?.toJson(),
      };

  Profile copyWith({
    List<SkillKeyword>? skills,
    List<NegativeKeyword>? negatives,
    Map<String, String>? synonyms,
    bool? excludeNegativeInTitle,
    LocationPreference? location,
  }) =>
      Profile(
        skills: skills ?? this.skills,
        negatives: negatives ?? this.negatives,
        synonyms: synonyms ?? this.synonyms,
        excludeNegativeInTitle:
            excludeNegativeInTitle ?? this.excludeNegativeInTitle,
        location: location ?? this.location,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Profile &&
          const ListEquality<SkillKeyword>().equals(other.skills, skills) &&
          const ListEquality<NegativeKeyword>()
              .equals(other.negatives, negatives) &&
          const MapEquality<String, String>()
              .equals(other.synonyms, synonyms) &&
          other.excludeNegativeInTitle == excludeNegativeInTitle &&
          other.location == location;

  @override
  int get hashCode => Object.hash(
        const ListEquality<SkillKeyword>().hash(skills),
        const ListEquality<NegativeKeyword>().hash(negatives),
        const MapEquality<String, String>().hash(synonyms),
        excludeNegativeInTitle,
        location,
      );
}
