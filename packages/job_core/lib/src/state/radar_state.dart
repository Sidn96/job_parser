import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../json_read.dart';
import '../models/scored_job.dart';

/// User settings that are not part of the scoring profile.
@immutable
class RadarSettings {
  const RadarSettings({
    this.scoreThreshold = defaultThreshold,
    this.fetchIntervalMinutes = defaultIntervalMinutes,
    this.salaryCurrency,
  });

  factory RadarSettings.fromJson(Map<String, Object?> json) => RadarSettings(
        scoreThreshold:
            readInt(json, 'scoreThreshold', fallback: defaultThreshold),
        fetchIntervalMinutes: readInt(json, 'fetchIntervalMinutes',
            fallback: defaultIntervalMinutes),
        salaryCurrency: json['salaryCurrency'] as String?,
      );

  static const int defaultThreshold = 60;
  static const int defaultIntervalMinutes = 30;

  /// `chrome.alarms` refuses shorter periods for unpacked extensions too.
  static const int minIntervalMinutes = 1;
  static const int maxIntervalMinutes = 24 * 60;

  /// Jobs scoring at least this count toward the badge.
  final int scoreThreshold;
  final int fetchIntervalMinutes;

  /// ISO code salaries are shown in (converted with daily rates), or `null`
  /// to show them in the currency the listing uses.
  final String? salaryCurrency;

  int get clampedThreshold => scoreThreshold.clamp(0, 100);
  int get clampedIntervalMinutes =>
      fetchIntervalMinutes.clamp(minIntervalMinutes, maxIntervalMinutes);

  Map<String, Object?> toJson() => {
        'scoreThreshold': scoreThreshold,
        'fetchIntervalMinutes': fetchIntervalMinutes,
        'salaryCurrency': salaryCurrency,
      };

  /// [salaryCurrency]: pass `''` to switch back to original currencies.
  RadarSettings copyWith(
          {int? scoreThreshold,
          int? fetchIntervalMinutes,
          String? salaryCurrency}) =>
      RadarSettings(
        scoreThreshold: scoreThreshold ?? this.scoreThreshold,
        fetchIntervalMinutes: fetchIntervalMinutes ?? this.fetchIntervalMinutes,
        salaryCurrency: salaryCurrency == null
            ? this.salaryCurrency
            : (salaryCurrency.isEmpty ? null : salaryCurrency),
      );

  @override
  bool operator ==(Object other) =>
      other is RadarSettings &&
      other.scoreThreshold == scoreThreshold &&
      other.fetchIntervalMinutes == fetchIntervalMinutes &&
      other.salaryCurrency == salaryCurrency;

  @override
  int get hashCode =>
      Object.hash(scoreThreshold, fetchIntervalMinutes, salaryCurrency);
}

/// A scored job in the cache plus the user's state for it. Dismissed jobs
/// are removed from the cache (their id stays in `SeenIds`, so they never
/// come back).
@immutable
class CachedJob {
  const CachedJob({
    required this.scored,
    this.seen = false,
    this.saved = false,
    this.appliedAt,
  });

  factory CachedJob.fromJson(Map<String, Object?> json) {
    final scored = json['scored'];
    return CachedJob(
      scored: ScoredJob.fromJson(
          scored is Map<String, Object?> ? scored : const <String, Object?>{}),
      seen: readBool(json, 'seen'),
      saved: readBool(json, 'saved'),
      appliedAt: readDateTime(json, 'appliedAt'),
    );
  }

  final ScoredJob scored;

  /// The user has had the popup open while this job was listed.
  final bool seen;
  final bool saved;
  final DateTime? appliedAt;

  String get id => scored.job.id;
  bool get applied => appliedAt != null;

  /// Saved and applied jobs survive cache eviction.
  bool get pinned => saved || applied;

  Map<String, Object?> toJson() => {
        'scored': scored.toJson(),
        'seen': seen,
        'saved': saved,
        'appliedAt': appliedAt?.toUtc().toIso8601String(),
      };

  CachedJob copyWith({
    ScoredJob? scored,
    bool? seen,
    bool? saved,
    DateTime? appliedAt,
  }) =>
      CachedJob(
        scored: scored ?? this.scored,
        seen: seen ?? this.seen,
        saved: saved ?? this.saved,
        appliedAt: appliedAt ?? this.appliedAt,
      );

  @override
  bool operator ==(Object other) =>
      other is CachedJob &&
      other.scored == scored &&
      other.seen == seen &&
      other.saved == saved &&
      other.appliedAt == appliedAt;

  @override
  int get hashCode => Object.hash(scored, seen, saved, appliedAt);

  @override
  String toString() => 'CachedJob($id, ${scored.score}'
      '${seen ? ', seen' : ''}${saved ? ', saved' : ''}'
      '${applied ? ', applied' : ''})';
}

/// Outcome of the latest fetches of one source.
@immutable
class SourceStatus {
  const SourceStatus({
    this.lastAttempt,
    this.lastSuccess,
    this.lastError,
    this.lastErrorAt,
    this.lastItemCount = 0,
    this.lastNewCount = 0,
    this.lastSkipped = 0,
  });

  factory SourceStatus.fromJson(Map<String, Object?> json) => SourceStatus(
        lastAttempt: readDateTime(json, 'lastAttempt'),
        lastSuccess: readDateTime(json, 'lastSuccess'),
        lastError: json['lastError'] as String?,
        lastErrorAt: readDateTime(json, 'lastErrorAt'),
        lastItemCount: readInt(json, 'lastItemCount'),
        lastNewCount: readInt(json, 'lastNewCount'),
        lastSkipped: readInt(json, 'lastSkipped'),
      );

  final DateTime? lastAttempt;
  final DateTime? lastSuccess;

  /// Error of the latest attempt; `null` when it succeeded.
  final String? lastError;
  final DateTime? lastErrorAt;
  final int lastItemCount;
  final int lastNewCount;

  /// Feed entries the adapter could not use (no title or URL).
  final int lastSkipped;

  bool get failing => lastError != null;

  Map<String, Object?> toJson() => {
        'lastAttempt': lastAttempt?.toIso8601String(),
        'lastSuccess': lastSuccess?.toIso8601String(),
        'lastError': lastError,
        'lastErrorAt': lastErrorAt?.toIso8601String(),
        'lastItemCount': lastItemCount,
        'lastNewCount': lastNewCount,
        'lastSkipped': lastSkipped,
      };

  @override
  bool operator ==(Object other) =>
      other is SourceStatus &&
      other.lastAttempt == lastAttempt &&
      other.lastSuccess == lastSuccess &&
      other.lastError == lastError &&
      other.lastErrorAt == lastErrorAt &&
      other.lastItemCount == lastItemCount &&
      other.lastNewCount == lastNewCount &&
      other.lastSkipped == lastSkipped;

  @override
  int get hashCode => Object.hash(lastAttempt, lastSuccess, lastError,
      lastErrorAt, lastItemCount, lastNewCount, lastSkipped);
}

/// Worker bookkeeping.
@immutable
class RadarMeta {
  const RadarMeta({
    this.schemaVersion = 0,
    this.lastRunAt,
    this.refreshStartedAt,
    this.sourceStatus = const {},
  });

  factory RadarMeta.fromJson(Map<String, Object?> json) {
    final status = json['sourceStatus'];
    return RadarMeta(
      schemaVersion: readInt(json, 'schemaVersion'),
      lastRunAt: readDateTime(json, 'lastRunAt'),
      refreshStartedAt: readDateTime(json, 'refreshStartedAt'),
      sourceStatus: status is Map<String, Object?>
          ? {
              for (final e in status.entries)
                if (e.value is Map<String, Object?>)
                  e.key:
                      SourceStatus.fromJson(e.value! as Map<String, Object?>),
            }
          : const {},
    );
  }

  /// A refresh older than this is assumed to have died with its worker.
  static const Duration staleRefresh = Duration(minutes: 2);

  /// 0 means "never initialized".
  final int schemaVersion;
  final DateTime? lastRunAt;

  /// Set while a refresh runs; cleared when it finishes.
  final DateTime? refreshStartedAt;
  final Map<String, SourceStatus> sourceStatus;

  bool isRefreshing(DateTime now) {
    final started = refreshStartedAt;
    return started != null && now.difference(started) < staleRefresh;
  }

  Map<String, Object?> toJson() => {
        'schemaVersion': schemaVersion,
        'lastRunAt': lastRunAt?.toIso8601String(),
        'refreshStartedAt': refreshStartedAt?.toIso8601String(),
        'sourceStatus': {
          for (final e in sourceStatus.entries) e.key: e.value.toJson(),
        },
      };

  /// Copy with [refreshStartedAt] replaced (pass `null` explicitly to
  /// clear it via [clearRefresh]).
  RadarMeta copyWith({
    int? schemaVersion,
    DateTime? lastRunAt,
    DateTime? refreshStartedAt,
    bool clearRefresh = false,
    Map<String, SourceStatus>? sourceStatus,
  }) =>
      RadarMeta(
        schemaVersion: schemaVersion ?? this.schemaVersion,
        lastRunAt: lastRunAt ?? this.lastRunAt,
        refreshStartedAt:
            clearRefresh ? null : refreshStartedAt ?? this.refreshStartedAt,
        sourceStatus: sourceStatus ?? this.sourceStatus,
      );

  @override
  bool operator ==(Object other) =>
      other is RadarMeta &&
      other.schemaVersion == schemaVersion &&
      other.lastRunAt == lastRunAt &&
      other.refreshStartedAt == refreshStartedAt &&
      const MapEquality<String, SourceStatus>()
          .equals(other.sourceStatus, sourceStatus);

  @override
  int get hashCode => Object.hash(schemaVersion, lastRunAt, refreshStartedAt,
      const MapEquality<String, SourceStatus>().hash(sourceStatus));
}

/// Every job id met in any feed, with when it was last met there, plus the
/// ids the user dismissed.
///
/// An id is refreshed each time its feed still lists it, so pruning entries
/// older than [ttl] only forgets jobs that left their feed long ago: a
/// dismissed or evicted job that is still listed never comes back.
@immutable
class SeenIds {
  const SeenIds([this.lastSeen = const {}, this.dismissed = const {}]);

  /// Reads `{"lastSeen": {id: ms}, "dismissed": [id]}`.
  factory SeenIds.fromJson(Map<String, Object?> json) {
    final raw = json['lastSeen'];
    return SeenIds(
      {
        if (raw is Map<String, Object?>)
          for (final e in raw.entries)
            if (e.value is num) e.key: (e.value! as num).toInt(),
      },
      readStringList(json, 'dismissed').toSet(),
    );
  }

  static const Duration ttl = Duration(days: 30);

  /// Job id → epoch milliseconds when last met in a feed.
  final Map<String, int> lastSeen;

  /// Ids the user dismissed. Kept while they are in [lastSeen]; [forget]
  /// never drops them.
  final Set<String> dismissed;

  int get length => lastSeen.length;
  bool contains(String id) => lastSeen.containsKey(id);

  /// Copy with [ids] marked as met at [now].
  SeenIds touch(Iterable<String> ids, DateTime now) {
    final ms = now.millisecondsSinceEpoch;
    return SeenIds({...lastSeen, for (final id in ids) id: ms}, dismissed);
  }

  /// Copy with [ids] dismissed (and known, so fetches skip them).
  SeenIds dismiss(Iterable<String> ids, DateTime now) {
    final list = ids.toList();
    final known = touch(list.where((id) => !contains(id)), now);
    return SeenIds(known.lastSeen, {...dismissed, ...list});
  }

  /// Copy without entries older than [ttl], except [keep] (ids still cached).
  /// A dismissed id is dropped together with its [lastSeen] entry.
  SeenIds prune(DateTime now, {Set<String> keep = const {}}) {
    final cutoff = now.subtract(ttl).millisecondsSinceEpoch;
    final kept = {
      for (final e in lastSeen.entries)
        if (e.value >= cutoff || keep.contains(e.key)) e.key: e.value,
    };
    return SeenIds(kept, dismissed.where(kept.containsKey).toSet());
  }

  /// Copy that remembers only [keep] and dismissed ids, so the next fetch
  /// re-evaluates every other listed job (used after a profile change).
  SeenIds forget({required Set<String> keep}) => SeenIds({
        for (final e in lastSeen.entries)
          if (keep.contains(e.key) || dismissed.contains(e.key)) e.key: e.value,
      }, dismissed);

  Map<String, Object?> toJson() => {
        'lastSeen': lastSeen,
        'dismissed': dismissed.toList()..sort(),
      };

  @override
  bool operator ==(Object other) =>
      other is SeenIds &&
      const MapEquality<String, int>().equals(other.lastSeen, lastSeen) &&
      const SetEquality<String>().equals(other.dismissed, dismissed);

  @override
  int get hashCode => Object.hash(
        const MapEquality<String, int>().hash(lastSeen),
        const SetEquality<String>().hash(dismissed),
      );
}
