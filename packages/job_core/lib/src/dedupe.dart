/// Duplicate detection across and within feeds.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'models/job_item.dart';
import 'normalize.dart';

/// Primary dedupe key: SHA-1 hex digest of the canonical URL.
String jobIdForUrl(String url) =>
    sha1.convert(utf8.encode(canonicalizeUrl(url))).toString();

final _nonAlnum = RegExp(r'[^a-z0-9]+');

/// Secondary dedupe key: `company + title`, lowercased, punctuation removed.
///
/// Returns `null` when either part is empty: a bare title ("Senior Engineer")
/// is too generic to merge on.
String? fuzzyKey(String company, String title) {
  String norm(String s) => s.toLowerCase().replaceAll(_nonAlnum, ' ').trim();
  final c = norm(company);
  final t = norm(title);
  if (c.isEmpty || t.isEmpty) return null;
  return '$c|$t';
}

bool _isEarlier(JobItem a, JobItem b) {
  final pa = a.publishedAt;
  final pb = b.publishedAt;
  if (pa == null) return false; // unknown dates never win
  if (pb == null) return true;
  return pa.isBefore(pb);
}

/// Incremental duplicate index.
///
/// Two jobs are duplicates when they share an [JobItem.id] (canonical URL
/// hash) or a [fuzzyKey]. Of a duplicate pair the one with the earliest
/// `publishedAt` is kept; on a tie the one added first wins. The worker
/// seeds an index with cached jobs and feeds new items through [add].
class DedupeIndex {
  DedupeIndex([Iterable<JobItem> seed = const []]) {
    seed.forEach(add);
  }

  final _byId = <String, int>{};
  final _byFuzzy = <String, int>{};
  final _jobs = <JobItem>[];

  /// Kept jobs, in the order their first copy was added.
  List<JobItem> get jobs => List.unmodifiable(_jobs);

  /// Number of distinct jobs kept.
  int get length => _jobs.length;

  /// The kept job [job] duplicates, or `null` when it is new.
  JobItem? duplicateOf(JobItem job) {
    final slot = _slotOf(job);
    return slot == null ? null : _jobs[slot];
  }

  int? _slotOf(JobItem job) {
    final byId = _byId[job.id];
    if (byId != null) return byId;
    final key = fuzzyKey(job.company, job.title);
    return key == null ? null : _byFuzzy[key];
  }

  /// Adds [job]. Returns `true` when it is kept (new, or an earlier copy that
  /// replaced the existing one), `false` when it was dropped as a duplicate.
  bool add(JobItem job) {
    final key = fuzzyKey(job.company, job.title);
    final slot = _slotOf(job);
    if (slot == null) {
      final index = _jobs.length;
      _jobs.add(job);
      _byId[job.id] = index;
      if (key != null) _byFuzzy[key] = index;
      return true;
    }

    // Both keys of the incoming copy now point at the surviving slot, so a
    // third copy matching either one is caught too.
    _byId.putIfAbsent(job.id, () => slot);
    if (key != null) _byFuzzy.putIfAbsent(key, () => slot);

    final existing = _jobs[slot];
    if (_isEarlier(job, existing)) {
      _jobs[slot] = job;
      return true;
    }
    return false;
  }
}

/// Removes duplicates from [jobs] (see [DedupeIndex]), keeping first-seen
/// order.
List<JobItem> dedupeJobs(Iterable<JobItem> jobs) => DedupeIndex(jobs).jobs;
