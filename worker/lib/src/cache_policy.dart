/// Pure rules for what stays in the job cache and what the badge shows.
library;

import 'package:job_core/job_core.dart';

/// Maximum jobs kept in `v1.jobs`.
const int maxCachedJobs = 300;

/// Unpinned jobs older than this (by `publishedAt`, else `fetchedAt`) are
/// dropped even when there is room.
const Duration maxJobAge = Duration(days: 45);

/// The single badge color (Material blue 800; white text has 5.9:1 contrast).
const String badgeColor = '#1565C0';

/// Applies the cache rules and returns jobs in rank order:
///
/// 1. Saved and applied jobs ("pinned") are always kept.
/// 2. Other jobs that match nothing (score 0) or are older than [maxAge] are
///    dropped. Their ids stay in `SeenIds`, so they aren't re-scored on every
///    fetch; a profile change forgets them so they get another look.
/// 3. The rest fill the remaining room up to [maxJobs], best ranked first.
List<CachedJob> applyCachePolicy(
  Iterable<CachedJob> jobs, {
  required DateTime now,
  int maxJobs = maxCachedJobs,
  Duration maxAge = maxJobAge,
}) {
  final cutoff = now.subtract(maxAge);
  final pinned = <CachedJob>[];
  final rest = <CachedJob>[];
  for (final job in jobs) {
    if (job.pinned) {
      pinned.add(job);
    } else {
      final item = job.scored.job;
      if (job.scored.score > 0 &&
          !(item.publishedAt ?? item.fetchedAt).isBefore(cutoff)) {
        rest.add(job);
      }
    }
  }
  int byRank(CachedJob a, CachedJob b) => compareRanked(a.scored, b.scored);
  rest.sort(byRank);
  final room = maxJobs - pinned.length;
  return [...pinned, ...rest.take(room < 0 ? 0 : room)]..sort(byRank);
}

/// Jobs worth the user's attention: at or above [threshold], not yet seen,
/// not applied to.
int unseenMatchCount(Iterable<CachedJob> jobs, int threshold) => jobs
    .where((j) => !j.seen && !j.applied && j.scored.score >= threshold)
    .length;

/// Badge label for [count]: empty for zero, capped at "99+".
String badgeText(int count) => switch (count) {
      <= 0 => '',
      > 99 => '99+',
      _ => '$count',
    };
