/// Deterministic, local scoring of jobs against a [Profile].
library;

import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'models/job_item.dart';
import 'models/profile.dart';
import 'models/scored_job.dart';
import 'summary.dart';
import 'tokenizer.dart';

/// Tunable constants of the scoring formula. The defaults are the documented
/// behaviour; see the README's "How scoring works".
@immutable
class ScoringConfig {
  const ScoringConfig({
    this.titleMultiplier = 3,
    this.tagsMultiplier = 2,
    this.descriptionMultiplier = 1,
    this.saturationSkills = 3,
    this.saturationFieldWeight = 4,
    this.maxRecencyBoost = 0.10,
    this.recencyWindow = const Duration(days: 14),
  });

  final int titleMultiplier;
  final int tagsMultiplier;
  final int descriptionMultiplier;

  /// The raw score that maps to 100 is the sum of the weights of the
  /// [saturationSkills] heaviest skills times [saturationFieldWeight].
  /// With the defaults: matching your three top skills in title + description
  /// (3 + 1 = 4) is a perfect 100.
  final int saturationSkills;
  final int saturationFieldWeight;

  /// Boost for a job published today, decaying linearly to 0 over
  /// [recencyWindow].
  final double maxRecencyBoost;
  final Duration recencyWindow;
}

class _Term {
  _Term(this.label, this.variants);

  /// The keyword as the user wrote it.
  final String label;

  /// Phrase forms (see [phraseOf]) that count as this term: its canonical
  /// form plus every synonym alias of it.
  final Set<String> variants;
}

class _Skill extends _Term {
  _Skill(super.label, super.variants, this.weight);
  final int weight;
}

class _Negative extends _Term {
  _Negative(super.label, super.variants, this.penalty);
  final double penalty;
}

/// A job's fields, tokenized once. Tags and description lines are indexed
/// separately so a phrase never spans two tags or two paragraphs.
class _Fields {
  _Fields(JobItem job)
      : title = [TokenizedText(job.title)],
        tags = [for (final t in job.tags) TokenizedText(t)],
        description = [
          for (final line in job.descriptionText.split('\n'))
            TokenizedText(line),
        ];

  final List<TokenizedText> title;
  final List<TokenizedText> tags;
  final List<TokenizedText> description;

  static bool _has(List<TokenizedText> field, Set<String> variants) =>
      field.any((t) => variants.any(t.containsPhrase));

  bool inTitle(_Term term) => _has(title, term.variants);
  bool inTags(_Term term) => _has(tags, term.variants);
  bool inDescription(_Term term) => _has(description, term.variants);
}

/// Scores jobs against one profile. Build once per profile and reuse: the
/// profile's keywords and synonyms are compiled in the constructor.
class Scorer {
  Scorer(this.profile, {this.config = const ScoringConfig()}) {
    final synonyms = <String, String>{};
    profile.synonyms.forEach((alias, canonical) {
      final a = phraseOf(alias);
      final c = phraseOf(canonical);
      if (a.isNotEmpty && c.isNotEmpty && a != c) synonyms[a] = c;
    });

    Set<String>? variantsOf(String keyword) {
      final phrase = phraseOf(keyword);
      if (phrase.isEmpty) return null;
      final canonical = synonyms[phrase] ?? phrase;
      return {
        canonical,
        for (final e in synonyms.entries)
          if (e.value == canonical) e.key,
      };
    }

    // One entry per canonical term; the heaviest duplicate wins.
    final skillsByCanonical = <String, _Skill>{};
    for (final s in profile.skills) {
      final variants = variantsOf(s.keyword);
      if (variants == null) continue;
      final key = variants.first;
      final existing = skillsByCanonical[key];
      if (existing == null || s.clampedWeight > existing.weight) {
        skillsByCanonical[key] =
            _Skill(s.keyword.trim(), variants, s.clampedWeight);
      }
    }
    _skills = skillsByCanonical.values.toList()
      ..sort((a, b) {
        final byWeight = b.weight.compareTo(a.weight);
        return byWeight != 0 ? byWeight : a.label.compareTo(b.label);
      });

    _negatives = [
      for (final n in profile.negatives)
        if (variantsOf(n.keyword) case final v?)
          _Negative(n.keyword.trim(), v, math.max(0, n.penalty)),
    ];

    final top = _skills.take(config.saturationSkills);
    _saturation = top.fold<int>(0, (sum, s) => sum + s.weight) *
        config.saturationFieldWeight;
  }

  final Profile profile;
  final ScoringConfig config;

  late final List<_Skill> _skills;
  late final List<_Negative> _negatives;
  late final int _saturation;

  /// Scores [job] as of [now] (injected so scoring stays deterministic).
  ///
  /// 1. `raw = Σ weight × (3·inTitle + 2·inTags + 1·inDescription)`, each
  ///    skill counted at most once per field.
  /// 2. `base = min(100, raw / saturation × 100)`.
  /// 3. `× (1 + recency)`, recency decaying linearly from +10% today to 0 at
  ///    14 days; `× (1 + location boost)` when the location preference
  ///    matches; capped at 100.
  /// 4. Minus each matched negative's penalty (tags/description, or title
  ///    when title exclusion is off), floored at 0, rounded to 0.1.
  ///
  /// Hard exclusions (negative in title, or `remote: false` with a
  /// remote-only preference) return score 0 and `excluded: true`.
  ScoredJob score(JobItem job, {required DateTime now}) {
    final fields = _Fields(job);

    var raw = 0;
    final matched = <_Skill>[];
    for (final skill in _skills) {
      final points = (fields.inTitle(skill) ? config.titleMultiplier : 0) +
          (fields.inTags(skill) ? config.tagsMultiplier : 0) +
          (fields.inDescription(skill) ? config.descriptionMultiplier : 0);
      if (points > 0) {
        raw += skill.weight * points;
        matched.add(skill);
      }
    }

    var excluded = false;
    var penalty = 0.0;
    final matchedNegatives = <String>[];
    for (final neg in _negatives) {
      final inTitle = fields.inTitle(neg);
      if (inTitle && profile.excludeNegativeInTitle) {
        excluded = true;
        matchedNegatives.add(neg.label);
      } else if (inTitle || fields.inTags(neg) || fields.inDescription(neg)) {
        penalty += neg.penalty;
        matchedNegatives.add(neg.label);
      }
    }

    final pref = profile.location;
    if (pref != null && pref.remoteOnly && job.remote == false) {
      excluded = true;
    }

    final matchedSkills =
        List<String>.unmodifiable(matched.map((s) => s.label));
    if (excluded) {
      return ScoredJob(
        job: job,
        score: 0,
        matchedSkills: matchedSkills,
        matchedNegatives: List.unmodifiable(matchedNegatives),
        summary: JobSummary.empty,
        excluded: true,
      );
    }

    var value =
        _saturation == 0 ? 0.0 : math.min(100.0, raw / _saturation * 100);
    value *= 1 + recencyBoost(job.publishedAt, now);
    if (pref != null && _locationMatches(pref, job)) {
      value *= 1 + pref.boost;
    }
    value = math.min(100.0, value) - penalty;
    value = (math.max(0.0, value) * 10).roundToDouble() / 10;

    return ScoredJob(
      job: job,
      score: value,
      matchedSkills: matchedSkills,
      matchedNegatives: List.unmodifiable(matchedNegatives),
      summary: summarize(
        job.descriptionText,
        skillVariants: [for (final s in matched) s.variants],
      ),
    );
  }

  /// Scores every job and returns them ranked: score descending, then newest
  /// first, then by id. Excluded jobs are dropped unless [includeExcluded].
  List<ScoredJob> scoreAll(
    Iterable<JobItem> jobs, {
    required DateTime now,
    bool includeExcluded = false,
  }) {
    final scored = [
      for (final job in jobs)
        if (score(job, now: now) case final s
            when includeExcluded || !s.excluded)
          s,
    ];
    return scored..sort(compareRanked);
  }

  /// Multiplicative recency boost in `[0, maxRecencyBoost]`.
  double recencyBoost(DateTime? publishedAt, DateTime now) {
    if (publishedAt == null) return 0;
    final windowMs = config.recencyWindow.inMilliseconds;
    if (windowMs <= 0) return 0;
    final ageMs = math.max(0, now.difference(publishedAt).inMilliseconds);
    final remaining = 1 - ageMs / windowMs;
    return remaining <= 0 ? 0 : config.maxRecencyBoost * remaining;
  }

  static bool _locationMatches(LocationPreference pref, JobItem job) {
    final location = job.location.toLowerCase();
    for (final raw in pref.locations) {
      final want = raw.trim().toLowerCase();
      if (want.isEmpty) continue;
      if (want == 'remote' && job.remote == true) return true;
      if (location.contains(want)) return true;
    }
    return false;
  }
}

/// Ranking order: score descending, then `publishedAt` descending (unknown
/// last), then id ascending, so equal inputs always sort the same way.
int compareRanked(ScoredJob a, ScoredJob b) {
  final byScore = b.score.compareTo(a.score);
  if (byScore != 0) return byScore;
  final pa = a.job.publishedAt;
  final pb = b.job.publishedAt;
  if (pa != pb) {
    if (pa == null) return 1;
    if (pb == null) return -1;
    return pb.compareTo(pa);
  }
  return a.job.id.compareTo(b.job.id);
}
