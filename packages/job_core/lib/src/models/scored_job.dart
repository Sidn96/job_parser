import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../json_read.dart';
import 'job_item.dart';

/// Extractive summary: the opening of the description plus the sentences
/// that mention the user's most important matched skills.
@immutable
class JobSummary {
  const JobSummary({this.lead = '', this.highlights = const []});

  factory JobSummary.fromJson(Map<String, Object?> json) => JobSummary(
        lead: readString(json, 'lead'),
        highlights: readStringList(json, 'highlights'),
      );

  static const JobSummary empty = JobSummary();

  /// First two sentences of the description, at most 220 characters.
  final String lead;

  /// Up to three further sentences containing high-weight matched skills.
  final List<String> highlights;

  bool get isEmpty => lead.isEmpty && highlights.isEmpty;

  /// Lead and highlights joined with newlines.
  String get text => [if (lead.isNotEmpty) lead, ...highlights].join('\n');

  Map<String, Object?> toJson() => {'lead': lead, 'highlights': highlights};

  @override
  bool operator ==(Object other) =>
      other is JobSummary &&
      other.lead == lead &&
      const ListEquality<String>().equals(other.highlights, highlights);

  @override
  int get hashCode =>
      Object.hash(lead, const ListEquality<String>().hash(highlights));

  @override
  String toString() => 'JobSummary($text)';
}

/// A [JobItem] scored against a profile.
@immutable
class ScoredJob {
  const ScoredJob({
    required this.job,
    required this.score,
    required this.matchedSkills,
    required this.matchedNegatives,
    required this.summary,
    this.excluded = false,
  });

  factory ScoredJob.fromJson(Map<String, Object?> json) {
    final job = json['job'];
    final summary = json['summary'];
    return ScoredJob(
      job: JobItem.fromJson(
          job is Map<String, Object?> ? job : const <String, Object?>{}),
      score: readDouble(json, 'score'),
      matchedSkills: readStringList(json, 'matchedSkills'),
      matchedNegatives: readStringList(json, 'matchedNegatives'),
      summary: summary is Map<String, Object?>
          ? JobSummary.fromJson(summary)
          : JobSummary.empty,
      excluded: readBool(json, 'excluded'),
    );
  }

  final JobItem job;

  /// 0–100, rounded to one decimal place. Always 0 when [excluded].
  final double score;

  /// Matched profile skills as the user wrote them, highest weight first.
  final List<String> matchedSkills;

  /// Matched negative keywords as the user wrote them.
  final List<String> matchedNegatives;

  final JobSummary summary;

  /// `true` when a hard rule (negative keyword in title, remote-only
  /// preference) removed the job regardless of its score.
  final bool excluded;

  Map<String, Object?> toJson() => {
        'job': job.toJson(),
        'score': score,
        'matchedSkills': matchedSkills,
        'matchedNegatives': matchedNegatives,
        'summary': summary.toJson(),
        'excluded': excluded,
      };

  static const _listEq = ListEquality<String>();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScoredJob &&
          other.job == job &&
          other.score == score &&
          _listEq.equals(other.matchedSkills, matchedSkills) &&
          _listEq.equals(other.matchedNegatives, matchedNegatives) &&
          other.summary == summary &&
          other.excluded == excluded;

  @override
  int get hashCode => Object.hash(job, score, _listEq.hash(matchedSkills),
      _listEq.hash(matchedNegatives), summary, excluded);

  @override
  String toString() =>
      'ScoredJob(${job.title}, $score${excluded ? ', excluded' : ''})';
}
