import 'package:flutter/foundation.dart';
import 'package:job_core/job_core.dart';

/// View filters for the job list. Not persisted: every popup opens with all
/// jobs shown.
@immutable
class JobFilters {
  const JobFilters({
    this.query = '',
    this.minScore = 0,
    this.remoteOnly = false,
    this.hideApplied = false,
    this.savedOnly = false,
    this.withSalary = false,
    this.sources = const {},
  });

  /// Case-insensitive substring over title and company.
  final String query;
  final int minScore;
  final bool remoteOnly;
  final bool hideApplied;
  final bool savedOnly;
  final bool withSalary;

  /// Source ids to show; empty means all.
  final Set<String> sources;

  /// Whether any filter (other than the search query) is narrowing the list.
  bool get isNarrowing =>
      minScore > 0 ||
      remoteOnly ||
      hideApplied ||
      savedOnly ||
      withSalary ||
      sources.isNotEmpty;

  bool get isActive => isNarrowing || query.trim().isNotEmpty;

  bool matches(CachedJob cached) {
    final job = cached.scored.job;
    if (cached.scored.score < minScore) return false;
    if (remoteOnly && job.remote != true) return false;
    if (hideApplied && cached.applied) return false;
    if (savedOnly && !cached.saved) return false;
    if (withSalary && job.salary == null) return false;
    if (sources.isNotEmpty && !sources.contains(job.sourceId)) return false;
    final q = query.trim().toLowerCase();
    if (q.isNotEmpty &&
        !job.title.toLowerCase().contains(q) &&
        !job.company.toLowerCase().contains(q)) {
      return false;
    }
    return true;
  }

  JobFilters copyWith({
    String? query,
    int? minScore,
    bool? remoteOnly,
    bool? hideApplied,
    bool? savedOnly,
    bool? withSalary,
    Set<String>? sources,
  }) =>
      JobFilters(
        query: query ?? this.query,
        minScore: minScore ?? this.minScore,
        remoteOnly: remoteOnly ?? this.remoteOnly,
        hideApplied: hideApplied ?? this.hideApplied,
        savedOnly: savedOnly ?? this.savedOnly,
        withSalary: withSalary ?? this.withSalary,
        sources: sources ?? this.sources,
      );

  @override
  bool operator ==(Object other) =>
      other is JobFilters &&
      other.query == query &&
      other.minScore == minScore &&
      other.remoteOnly == remoteOnly &&
      other.hideApplied == hideApplied &&
      other.savedOnly == savedOnly &&
      other.withSalary == withSalary &&
      setEquals(other.sources, sources);

  @override
  int get hashCode => Object.hash(query, minScore, remoteOnly, hideApplied,
      savedOnly, withSalary, Object.hashAllUnordered(sources));
}
