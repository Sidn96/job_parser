import 'dart:async';
import 'dart:convert';

import 'package:job_core/job_core.dart';

import 'cache_policy.dart';
import 'ports.dart';

/// Result of one refresh.
class RefreshReport {
  const RefreshReport({required this.newJobs, required this.failedSources});

  /// Jobs added to the cache by this refresh.
  final int newJobs;

  /// Ids of sources whose fetch or parse failed.
  final List<String> failedSources;
}

class _SourceOutcome {
  _SourceOutcome.success(this.source, FeedParseResult this.result)
      : error = null;
  _SourceOutcome.failure(this.source, String this.error) : result = null;

  final FeedSource source;
  final FeedParseResult? result;
  final String? error;
}

/// The worker's behaviour, independent of Chrome.
///
/// The worker can be killed whenever it is idle, so nothing is kept in
/// memory between events: every operation reads storage, does its work and
/// writes back. Operations that change jobs run one at a time ([_exclusive])
/// so a refresh and a popup action can't overwrite each other's writes.
class RadarService {
  RadarService({
    required KeyValueStore store,
    required AlarmScheduler alarms,
    required BadgeView badge,
    required FeedFetcher fetcher,
    required HostPermissions permissions,
    required Logger logger,
    Clock? clock,
    this.fetchTimeout = const Duration(seconds: 15),
    this.maxJobs = maxCachedJobs,
    ScoringConfig scoring = const ScoringConfig(),
    Map<int, Migration>? migrations,
    int schemaVersion = storageSchemaVersion,
  })  : _store = RadarStore(store, logger,
            migrations: migrations, currentVersion: schemaVersion),
        _alarms = alarms,
        _badge = badge,
        _fetcher = fetcher,
        _permissions = permissions,
        _log = logger,
        _clock = clock ?? (() => DateTime.now().toUtc()),
        _scoring = scoring;

  static const String alarmName = 'job-radar-fetch';

  /// One-shot alarm that refetches after a profile change. Re-created on
  /// every change, so a burst of edits leads to a single fetch.
  static const String profileRefreshAlarm = 'job-radar-profile-refresh';

  /// Chrome's minimum alarm delay.
  static const double profileRefreshDelayMinutes = 0.5;

  /// Daily ECB reference rates (Frankfurter: free, no key, no tracking).
  /// Fetched only while a salary display currency is set.
  static const String ratesUrl =
      'https://api.frankfurter.dev/v1/latest?base=USD';
  static const Duration ratesMaxAge = Duration(hours: 12);

  final RadarStore _store;
  final AlarmScheduler _alarms;
  final BadgeView _badge;
  final FeedFetcher _fetcher;
  final HostPermissions _permissions;
  final Logger _log;
  final Clock _clock;
  final ScoringConfig _scoring;
  final Duration fetchTimeout;
  final int maxJobs;

  Future<void> _tail = Future.value();
  Future<void>? _schemaReady;

  /// Runs [action] after every previously queued action has finished.
  Future<T> _exclusive<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// Seeds/migrates storage once per worker lifetime.
  Future<void> _ready() => _schemaReady ??= _store.ensureSchema().catchError(
        (Object e) {
          _schemaReady = null; // retry on the next event
          throw e;
        },
      );

  // ---------------------------------------------------------------------------
  // Chrome events

  /// `runtime.onInstalled` (install, update, browser update).
  Future<void> onInstalled() async {
    await _ready();
    await syncAlarm(force: true);
    await refresh();
  }

  /// `runtime.onStartup`: alarms usually survive restarts, but make sure.
  Future<void> onStartup() async {
    await _ready();
    await syncAlarm();
    await updateBadge();
  }

  Future<void> onAlarm(String name) async {
    if (name != alarmName && name != profileRefreshAlarm) return;
    await _ready();
    await refresh();
  }

  /// `storage.onChanged` for the local area, with only the keys whose value
  /// really changed (see [updatedKeys]). The worker's own writes (`jobs`,
  /// `seen`, `meta`) are ignored, so this never loops.
  Future<void> onStorageChanged(Set<String> keys) async {
    await _ready();
    if (keys.contains(StorageKeys.profile)) await rescore();
    if (keys.contains(StorageKeys.settings)) {
      await syncAlarm();
      await updateBadge();
      await updateRates();
    }
    if (keys.contains(StorageKeys.sources)) await _refreshIfNeverFetched();
  }

  /// Handles a popup message. Never throws: failures become error responses.
  Future<WorkerResponse> handle(WorkerRequest request) async {
    try {
      await _ready();
      switch (request.command) {
        case WorkerCommand.refreshNow:
          final report = await refresh();
          return WorkerResponse.ok(
              newJobs: report.newJobs, failedSources: report.failedSources);
        case WorkerCommand.markSeen:
          final all = request.ids.isEmpty;
          final ids = request.ids.toSet();
          await _updateJobs((jobs) => [
                for (final j in jobs)
                  all || ids.contains(j.id) ? j.copyWith(seen: true) : j,
              ]);
        case WorkerCommand.markApplied:
          final ids = request.ids.toSet();
          final now = _clock();
          await _updateJobs((jobs) => [
                for (final j in jobs)
                  ids.contains(j.id)
                      ? j.copyWith(seen: true, appliedAt: j.appliedAt ?? now)
                      : j,
              ]);
        case WorkerCommand.setSaved:
          final saved = request.saved;
          if (saved == null) {
            return const WorkerResponse.error('setSaved needs "saved"');
          }
          final ids = request.ids.toSet();
          await _updateJobs((jobs) => [
                for (final j in jobs)
                  ids.contains(j.id) ? j.copyWith(saved: saved) : j,
              ]);
        case WorkerCommand.dismiss:
          await _dismiss(request.ids.toSet());
      }
      return const WorkerResponse.ok();
    } on Object catch (e, st) {
      _log.error('${request.command.name} failed', e, st);
      return WorkerResponse.error(e.toString());
    }
  }

  // ---------------------------------------------------------------------------
  // Operations

  /// Creates the fetch alarm, or replaces it when the configured interval
  /// differs from the existing one (or [force] is set).
  Future<void> syncAlarm({bool force = false}) async {
    final state = await _store.readAll();
    final period = state.settings.clampedIntervalMinutes;
    final current = await _alarms.periodOf(alarmName);
    if (force || current == null || current != period) {
      await _alarms.schedule(alarmName, periodMinutes: period);
      _log.info('Fetch alarm every $period min');
    }
  }

  /// Fetches every enabled source in parallel and merges new jobs.
  Future<RefreshReport> refresh() => _exclusive(_refresh);

  /// Downloads exchange rates if a salary currency is set and the stored
  /// rates are missing or stale. Failures are logged and keep old rates.
  Future<void> updateRates() => _exclusive(() async {
        final state = await _store.readAll();
        final rates = await _fetchRatesIfNeeded(state, _clock());
        if (rates != null) await _store.save(rates: rates);
      });

  Future<ExchangeRates?> _fetchRatesIfNeeded(
      RadarState state, DateTime now) async {
    if (state.settings.salaryCurrency == null ||
        !state.rates.isStale(now, ratesMaxAge)) {
      return null;
    }
    try {
      final body = await _fetcher.fetch(ratesUrl, timeout: fetchTimeout);
      final rates = ExchangeRates.fromFrankfurter(jsonDecode(body), now);
      if (rates == null) throw const FormatException('unexpected response');
      _log.info('Exchange rates updated (${rates.date})');
      return rates;
    } catch (e) {
      _log.error('Exchange rates unavailable', e);
      return null;
    }
  }

  /// Refreshes when an enabled source has never been fetched (the user just
  /// added or enabled it). Checked under the lock: the seeding write on
  /// install also changes `sources`, and by the time this runs the install
  /// refresh has recorded a status for every source, so it doesn't fetch
  /// twice.
  Future<void> _refreshIfNeverFetched() => _exclusive(() async {
        final state = await _store.readAll();
        final neverFetched = state.sources.any(
            (s) => s.enabled && !state.meta.sourceStatus.containsKey(s.id));
        if (neverFetched) await _refresh();
      });

  Future<RefreshReport> _refresh() async {
    final startedAt = _clock();
    final state = await _store.readAll();
    await _store.save(meta: state.meta.copyWith(refreshStartedAt: startedAt));

    try {
      final enabled = state.sources.where((s) => s.enabled).toList();
      final ratesFetch = _fetchRatesIfNeeded(state, startedAt);
      final outcomes =
          await Future.wait(enabled.map((s) => _fetchSource(s, startedAt)));
      final rates = await ratesFetch;

      // Every id still listed by its feed is refreshed in SeenIds; only ids
      // never met before are scored.
      final listedIds = <String>{};
      final fresh = <JobItem>[];
      for (final outcome in outcomes) {
        for (final item in outcome.result?.items ?? const <JobItem>[]) {
          listedIds.add(item.id);
          if (!state.seen.contains(item.id)) fresh.add(item);
        }
      }

      // Duplicates among the new items keep their earliest copy; a new item
      // duplicating a cached job (same URL or company + title) is dropped.
      final cachedIndex = DedupeIndex(state.jobs.map((j) => j.scored.job));
      final candidates = dedupeJobs(fresh)
          .where((item) => cachedIndex.duplicateOf(item) == null);

      final scorer = Scorer(state.profile, config: _scoring);
      final added = [
        for (final item in candidates)
          if (scorer.score(item, now: startedAt) case final s when !s.excluded)
            CachedJob(scored: s),
      ];

      final jobs = applyCachePolicy([...state.jobs, ...added],
          now: startedAt, maxJobs: maxJobs);
      final keptIds = {for (final j in jobs) j.id};
      final keptNew = added.where((j) => keptIds.contains(j.id)).toList();

      final status = _nextStatus(state, outcomes, keptNew, startedAt);
      final seen = state.seen
          .touch(listedIds, startedAt)
          .prune(startedAt, keep: keptIds);

      await _store.save(
        jobs: jobs,
        seen: seen,
        rates: rates,
        meta: state.meta.copyWith(
          lastRunAt: startedAt,
          clearRefresh: true,
          sourceStatus: status,
        ),
      );
      await _showBadge(jobs, state.settings);

      final failed = [
        for (final o in outcomes)
          if (o.error != null) o.source.id,
      ];
      _log.info('Refresh: ${keptNew.length} new, '
          '${jobs.length} cached, failed: ${failed.isEmpty ? 'none' : failed.join(', ')}');
      return RefreshReport(newJobs: keptNew.length, failedSources: failed);
    } catch (_) {
      // Don't leave the popup showing a spinner for a refresh that died.
      try {
        final latest = await _store.readAll();
        await _store.save(meta: latest.meta.copyWith(clearRefresh: true));
      } on Object catch (e, st) {
        _log.error('Could not clear refresh marker', e, st);
      }
      rethrow;
    }
  }

  Map<String, SourceStatus> _nextStatus(
    RadarState state,
    List<_SourceOutcome> outcomes,
    List<CachedJob> keptNew,
    DateTime now,
  ) {
    final configured = {for (final s in state.sources) s.id};
    final status = <String, SourceStatus>{
      // Keep status of disabled sources; drop sources that were deleted.
      for (final e in state.meta.sourceStatus.entries)
        if (configured.contains(e.key)) e.key: e.value,
    };
    for (final o in outcomes) {
      final previous = status[o.source.id] ?? const SourceStatus();
      final result = o.result;
      status[o.source.id] = result == null
          ? SourceStatus(
              lastAttempt: now,
              lastSuccess: previous.lastSuccess,
              lastError: o.error,
              lastErrorAt: now,
              lastItemCount: previous.lastItemCount,
            )
          : SourceStatus(
              lastAttempt: now,
              lastSuccess: now,
              lastItemCount: result.items.length,
              lastNewCount: keptNew
                  .where((j) => j.scored.job.sourceId == o.source.id)
                  .length,
              lastSkipped: result.skipped,
            );
    }
    return status;
  }

  /// Fetches and parses one source. Never throws: failures are returned so
  /// one bad source can't break the others.
  Future<_SourceOutcome> _fetchSource(FeedSource source, DateTime now) async {
    try {
      if (!source.builtIn && !await _permissions.has(source.url)) {
        return _SourceOutcome.failure(source,
            'Permission to access ${Uri.tryParse(source.url)?.host ?? source.url} was not granted');
      }
      // The fetcher enforces the timeout itself (and aborts the request);
      // this outer guard covers a fetcher that ignores it.
      final body = await _fetcher
          .fetch(source.url, timeout: fetchTimeout)
          .timeout(fetchTimeout + const Duration(seconds: 1));
      return _SourceOutcome.success(
          source, parseFeed(source, body, fetchedAt: now));
    } on TimeoutException {
      return _SourceOutcome.failure(
          source, 'Timed out after ${fetchTimeout.inSeconds}s');
    } on FetchException catch (e) {
      return _SourceOutcome.failure(source, e.message);
    } on FeedParseException catch (e) {
      return _SourceOutcome.failure(source, e.message);
    } on Object catch (e, st) {
      _log.error('Unexpected error fetching ${source.id}', e, st);
      return _SourceOutcome.failure(source, 'Unexpected error: $e');
    }
  }

  /// Re-scores every cached job against the current profile, keeping user
  /// flags; jobs that now match nothing or are excluded are dropped (unless
  /// pinned).
  ///
  /// Jobs that matched nothing before were never cached, so the cache alone
  /// can't surface them. This also forgets every uncached, undismissed id and
  /// schedules a fetch shortly after, which re-evaluates everything the
  /// feeds still list against the new profile.
  Future<void> rescore() => _exclusive(() async {
        final state = await _store.readAll();
        final now = _clock();
        final scorer = Scorer(state.profile, config: _scoring);
        final rescored = [
          for (final cached in state.jobs)
            if (scorer.score(cached.scored.job, now: now) case final s
                when !s.excluded || cached.pinned)
              cached.copyWith(scored: s),
        ];
        final jobs = applyCachePolicy(rescored, now: now, maxJobs: maxJobs);
        final seen = state.seen.forget(keep: {for (final j in jobs) j.id});
        await _store.save(jobs: jobs, seen: seen);
        await _showBadge(jobs, state.settings);
        await _alarms.scheduleOnce(profileRefreshAlarm,
            delayMinutes: profileRefreshDelayMinutes);
        _log.info('Rescored ${jobs.length} jobs; refetching in '
            '${(profileRefreshDelayMinutes * 60).round()}s');
      });

  /// Keys of a `storage.onChanged` event worth reacting to: values that were
  /// updated to something different. A key appearing for the first time
  /// (`old == null`) is the install-time seeding write, not a user edit.
  static Set<String> updatedKeys(Map<String, (String?, String?)> changes) => {
        for (final MapEntry(key: key, value: (old, current)) in changes.entries)
          if (old != null && old != current) key,
      };

  Future<void> _dismiss(Set<String> ids) => _exclusive(() async {
        final state = await _store.readAll();
        final jobs = state.jobs.where((j) => !ids.contains(j.id)).toList();
        await _store.save(
          jobs: jobs,
          seen: state.seen.dismiss(ids, _clock()),
        );
        await _showBadge(jobs, state.settings);
      });

  Future<void> _updateJobs(List<CachedJob> Function(List<CachedJob>) change) =>
      _exclusive(() async {
        final state = await _store.readAll();
        final jobs = change(state.jobs);
        await _store.save(jobs: jobs);
        await _showBadge(jobs, state.settings);
      });

  Future<void> updateBadge() async {
    final state = await _store.readAll();
    await _showBadge(state.jobs, state.settings);
  }

  Future<void> _showBadge(List<CachedJob> jobs, RadarSettings settings) =>
      _badge.show(
        badgeText(unseenMatchCount(jobs, settings.clampedThreshold)),
        color: badgeColor,
      );
}
