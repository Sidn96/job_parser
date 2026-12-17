import 'dart:async';

import 'package:job_core/job_core.dart';
import 'package:job_radar_worker/worker.dart';
import 'package:test/test.dart';

import 'fakes.dart';

/// Total usable jobs across the four fixture feeds (2 + 2 + 2 + 2).
const fixtureJobs = 8;

/// Matches both entries of the Atom fixture.
const atomProfile = Profile(
    skills: [SkillKeyword('Kubernetes', 5), SkillKeyword('content', 1)]);

void main() {
  group('onInstalled', () {
    test('seeds defaults, creates the alarm and fetches immediately', () async {
      final h = Harness();
      await h.service.onInstalled();

      // Rates appear only once a salary currency is chosen.
      expect(h.store.data.keys,
          containsAll(StorageKeys.all.where((k) => k != StorageKeys.rates)));
      expect(h.store.data.keys, isNot(contains(StorageKeys.rates)));
      expect(h.store.meta.schemaVersion, storageSchemaVersion);
      expect(h.alarms.alarms, {RadarService.alarmName: 30});
      expect(h.fetcher.requested.toSet(), defaultFeedBodies().keys.toSet());
      expect(h.fetcher.timeouts.toSet(), {const Duration(seconds: 15)});

      expect(h.store.jobs, hasLength(fixtureJobs));
      expect(h.store.seen.length, fixtureJobs);
      expect(h.store.meta.lastRunAt, t0);
      expect(h.store.meta.refreshStartedAt, isNull);
      expect(h.badge.color, badgeColor);
      for (final s in defaultSources) {
        final status = h.store.meta.sourceStatus[s.id]!;
        expect(status.lastSuccess, t0, reason: s.id);
        expect(status.lastError, isNull, reason: s.id);
      }
      expect(h.store.meta.sourceStatus['remotive']!.lastSkipped, 1);
    });

    test('keeps a profile left by a previous install', () async {
      const mine = Profile(skills: [SkillKeyword('SEO', 7)]);
      final h = Harness()..setProfile(mine);
      await h.service.onInstalled();
      expect(h.store.decoded(StorageKeys.profile), mine.toJson());
    });

    test('a fresh install uses the starter profile and caches only matches',
        () async {
      final h = Harness();
      h.store.data.remove(StorageKeys.profile);
      await h.service.onInstalled();
      expect(h.store.decoded(StorageKeys.profile), starterProfile.toJson());
      final titles = h.store.jobs.map((j) => j.scored.job.title).toSet();
      expect(titles, contains('Senior Flutter Engineer'));
      expect(titles, isNot(contains('SEO Manager'))); // matches nothing
      expect(h.store.jobs.every((j) => j.scored.score > 0), isTrue);
      // Unmatched jobs are still remembered, so they aren't re-scored.
      expect(h.store.seen.length, fixtureJobs);
    });

    test('re-running (extension update) does not reseed or duplicate',
        () async {
      final h = Harness()..setProfile(flutterProfile);
      await h.service.onInstalled();
      h.setSettings(const RadarSettings(fetchIntervalMinutes: 5));
      await h.restart().onInstalled();
      expect(h.store.jobs, hasLength(fixtureJobs));
      expect(h.alarms.alarms[RadarService.alarmName], 5);
      expect(h.store.decoded(StorageKeys.settings),
          const RadarSettings(fetchIntervalMinutes: 5).toJson());
    });
    test('install-time storage events do not fetch twice', () async {
      final h = Harness();
      // In Chrome, the seeding write fires storage.onChanged for these keys
      // while onInstalled is still running.
      final install = h.service.onInstalled();
      final events = h.service.onStorageChanged(
          {StorageKeys.profile, StorageKeys.sources, StorageKeys.settings});
      await Future.wait([install, events]);
      expect(h.fetcher.requested, hasLength(4));
      expect(h.store.jobs, hasLength(fixtureJobs));
    });
  });

  group('refresh', () {
    test('one failing source does not break the others', () async {
      final bodies = defaultFeedBodies();
      final h = Harness(
        fetcher: FakeFetcher({
          ...bodies,
          'https://remoteok.com/api':
              FetchException('HTTP 503 Service Unavailable'),
          'https://www.arbeitnow.com/api/job-board-api': '{not json',
        }),
      );
      await h.service.onInstalled();

      final ids = h.store.jobs.map((j) => j.scored.job.sourceId).toSet();
      expect(ids, {'remotive', 'weworkremotely'});
      final status = h.store.meta.sourceStatus;
      expect(status['remoteok']!.lastError, 'HTTP 503 Service Unavailable');
      expect(status['remoteok']!.lastSuccess, isNull);
      expect(status['arbeitnow']!.lastError, 'Invalid JSON');
      expect(status['remotive']!.failing, isFalse);
    });

    test('a hanging source times out without blocking the rest', () async {
      final h = Harness(
        fetchTimeout: const Duration(milliseconds: 20),
        fetcher: FakeFetcher({
          ...defaultFeedBodies(),
          'https://remotive.com/api/remote-jobs': Completer<String>(),
        }),
      );
      await h.service.onInstalled();
      expect(h.store.meta.sourceStatus['remotive']!.lastError,
          'Timed out after 0s');
      expect(h.store.jobs, hasLength(fixtureJobs - 2));
    });

    test('unexpected errors are logged and reported per source', () async {
      final h = Harness(
        fetcher: FakeFetcher({
          ...defaultFeedBodies(),
          'https://remoteok.com/api': StateError('boom'),
        }),
      );
      await h.service.onInstalled();
      final report = await h.service.refresh();
      expect(report.failedSources, ['remoteok']);
      expect(
          h.store.meta.sourceStatus['remoteok']!.lastError, contains('boom'));
      expect(h.log.errors,
          contains(contains('Unexpected error fetching remoteok')));
    });

    test('keeps lastSuccess and item count when a later fetch fails', () async {
      final fetcher = FakeFetcher();
      final h = Harness(fetcher: fetcher);
      await h.service.onInstalled();

      h.now = t0.add(const Duration(hours: 1));
      fetcher.responses['https://remoteok.com/api'] =
          FetchException('HTTP 500');
      await h.service.refresh();

      final s = h.store.meta.sourceStatus['remoteok']!;
      expect(s.lastSuccess, t0);
      expect(s.lastError, 'HTTP 500');
      expect(s.lastErrorAt, h.now);
      expect(s.lastItemCount, 2);
    });

    test('already-seen ids are not re-added or re-scored', () async {
      final h = Harness();
      await h.service.onInstalled();
      final before = h.store.jobs;

      h.now = t0.add(const Duration(hours: 1));
      final report = await h.service.refresh();
      expect(report.newJobs, 0);
      expect(h.store.jobs, before); // scores (incl. recency) untouched
      expect(h.store.meta.sourceStatus['remotive']!.lastNewCount, 0);
      // ...but their last-seen time is refreshed.
      expect(
          h.store.seen.lastSeen.values.toSet(), {h.now.millisecondsSinceEpoch});
    });

    test('new items arriving later are added and counted', () async {
      final fetcher = FakeFetcher({
        ...defaultFeedBodies(),
        'https://remotive.com/api/remote-jobs': '{"jobs": []}',
      });
      final h = Harness(fetcher: fetcher);
      await h.service.onInstalled();
      expect(h.store.jobs, hasLength(fixtureJobs - 2));

      fetcher.responses['https://remotive.com/api/remote-jobs'] =
          coreFixture('remotive.json');
      final report = await h.service.refresh();
      expect(report.newJobs, 2);
      expect(h.store.jobs, hasLength(fixtureJobs));
      expect(h.store.meta.sourceStatus['remotive']!.lastNewCount, 2);
    });

    test('drops new items that duplicate a cached job by company + title',
        () async {
      final fetcher = FakeFetcher({
        ...defaultFeedBodies(),
        'https://custom.example.org/feed': '[{"title": "Senior Flutter Engineer", '
            '"company": "Acme & Sons", "url": "https://other.example/flutter"}]',
      });
      final h = Harness(fetcher: fetcher);
      await h.service.onInstalled();

      h.permissions.grantedHosts.add('custom.example.org');
      h.setSources([
        ...defaultSources,
        const FeedSource(
            id: 'custom',
            name: 'Custom',
            url: 'https://custom.example.org/feed',
            kind: FeedKind.json),
      ]);
      final report = await h.service.refresh();
      expect(report.newJobs, 0);
      expect(h.store.jobs.where((j) => j.scored.job.sourceId == 'custom'),
          isEmpty);
      // It is still remembered, so it is skipped without work next time.
      expect(h.store.seen.length, fixtureJobs + 1);
    });

    test('custom sources need a granted host permission', () async {
      final fetcher = FakeFetcher({
        'https://jobs.example.net/rss': coreFixture('atom.xml'),
      });
      final h = Harness(fetcher: fetcher)..setProfile(atomProfile);
      h.setSources(const [
        FeedSource(
            id: 'mine',
            name: 'Mine',
            url: 'https://jobs.example.net/rss',
            kind: FeedKind.auto),
      ]);
      await h.service.onInstalled();
      expect(fetcher.requested, isEmpty);
      expect(h.store.meta.sourceStatus['mine']!.lastError,
          'Permission to access jobs.example.net was not granted');

      h.permissions.grantedHosts.add('jobs.example.net');
      final report = await h.service.refresh();
      expect(report.newJobs, 2);
    });

    test('disabled sources are skipped; deleted sources lose their status',
        () async {
      final h = Harness();
      await h.service.onInstalled();
      h.setSources([
        defaultSources[0].copyWith(enabled: false),
        defaultSources[1],
      ]);
      h.fetcher.requested.clear();
      await h.service.refresh();
      expect(h.fetcher.requested, ['https://remoteok.com/api']);
      expect(h.store.meta.sourceStatus.keys,
          unorderedEquals(['remotive', 'remoteok']));
    });

    test('jobs excluded by the profile are not cached', () async {
      final h = Harness()
        ..setProfile(flutterProfile
            .copyWith(negatives: const [NegativeKeyword('php', 10)]));
      await h.service.onInstalled();
      expect(h.store.jobs.map((j) => j.scored.job.title),
          isNot(contains('PHP Developer')));
      // ...but are remembered, so they aren't re-scored every run.
      expect(h.store.seen.length, fixtureJobs);
    });

    test('caps the cache at maxJobs, keeping the best ranked', () async {
      final h = Harness(maxJobs: 3)..setProfile(flutterProfile);
      await h.service.onInstalled();
      final jobs = h.store.jobs;
      expect(jobs, hasLength(3));
      final scores = [for (final j in jobs) j.scored.score];
      final sorted = [...scores]..sort((a, b) => b.compareTo(a));
      expect(scores, orderedEquals(sorted));
      expect(jobs.first.scored.job.title, contains('Flutter'));
    });

    test('evicted and dismissed jobs never come back while still listed',
        () async {
      final h = Harness(maxJobs: 3)..setProfile(flutterProfile);
      await h.service.onInstalled();
      final top = h.store.jobs.first.id;
      await h.service.handle(WorkerRequest(WorkerCommand.dismiss, ids: [top]));

      h.now = t0.add(const Duration(days: 1));
      await h.service.refresh();
      expect(h.store.jobs.map((j) => j.id), isNot(contains(top)));
      expect(h.store.jobs, hasLength(2)); // evicted ones were not re-added
    });

    test('prunes seen ids not listed for 30 days, keeping cached ones',
        () async {
      final h = Harness()..setProfile(flutterProfile);
      h.store.put(
          StorageKeys.seen,
          SeenIds({
            'gone':
                t0.subtract(const Duration(days: 31)).millisecondsSinceEpoch,
            'recent':
                t0.subtract(const Duration(days: 2)).millisecondsSinceEpoch,
          }).toJson());
      await h.service.onInstalled();
      final seen = h.store.seen;
      expect(seen.contains('gone'), isFalse);
      expect(seen.contains('recent'), isTrue);
      expect(seen.length, fixtureJobs + 1);
    });

    test('clears the refresh marker when saving fails', () async {
      final h = Harness();
      await h.service.onInstalled();
      // Hold one fetch open until the "started" marker is written, then make
      // the results write fail.
      final gate = Completer<String>();
      h.fetcher.responses['https://remoteok.com/api'] = gate;
      final refresh = h.service.refresh();
      await pumpEventQueue();
      expect(h.store.meta.refreshStartedAt, isNotNull);
      h.store.failNextWrite = StateError('quota exceeded');
      gate.complete(coreFixture('remoteok.json'));
      await expectLater(refresh, throwsStateError);
      expect(h.store.meta.refreshStartedAt, isNull);
    });

    test('marks the refresh as running while fetching', () async {
      final gate = Completer<String>();
      final h = Harness(
        fetcher: FakeFetcher(
            {...defaultFeedBodies(), 'https://remoteok.com/api': gate}),
      );
      final running = h.service.onInstalled();
      await pumpEventQueue();
      expect(h.store.meta.isRefreshing(t0), isTrue);
      gate.complete('[]');
      await running;
      expect(h.store.meta.isRefreshing(t0), isFalse);
    });
  });

  group('rescoring', () {
    test('profile change rescores cached jobs and keeps user flags', () async {
      final h = Harness()
        ..setProfile(const Profile(
            skills: [SkillKeyword('SEO', 10), SkillKeyword('Flutter', 1)]));
      await h.service.onInstalled();
      final flutterJob = h.store.jobs
          .firstWhere((j) => j.scored.job.title == 'Senior Flutter Engineer');
      expect(flutterJob.scored.score, lessThan(20));
      await h.service.handle(WorkerRequest(WorkerCommand.setSaved,
          ids: [flutterJob.id], saved: true));

      h.setProfile(flutterProfile);
      await h.service.onStorageChanged({StorageKeys.profile});

      final after = h.store.jobs.firstWhere((j) => j.id == flutterJob.id);
      expect(after.scored.score, greaterThan(50));
      expect(after.scored.matchedSkills, contains('Flutter'));
      expect(after.saved, isTrue);
      expect(h.store.jobs.first.id, flutterJob.id); // re-ranked
      expect(h.fetcher.requested, hasLength(4)); // no immediate refetch...
      expect(h.alarms.once, {RadarService.profileRefreshAlarm: 0.5}); // ...soon
    });

    test('after a profile change, jobs that matched nothing get another look',
        () async {
      final h = Harness()
        ..setProfile(const Profile(skills: [SkillKeyword('Flutter', 10)]));
      await h.service.onInstalled();
      String idOf(String title) =>
          h.store.jobs.firstWhere((j) => j.scored.job.title == title).id;
      Set<String> titles() =>
          h.store.jobs.map((j) => j.scored.job.title).toSet();
      expect(titles(), isNot(contains('Data Analyst')));
      await h.service.handle(WorkerRequest(WorkerCommand.dismiss,
          ids: [idOf('Senior Flutter Engineer')]));

      h.setProfile(const Profile(
          skills: [SkillKeyword('SQL', 10), SkillKeyword('Flutter', 5)]));
      await h.service.onStorageChanged({StorageKeys.profile});
      expect(titles(), isNot(contains('Data Analyst'))); // not fetched yet

      await h.service.onAlarm(RadarService.profileRefreshAlarm);
      expect(titles(), contains('Data Analyst'));
      expect(titles(), isNot(contains('Senior Flutter Engineer'))); // dismissed
      expect(h.store.seen.dismissed, hasLength(1));
    });

    test('updatedKeys ignores first writes and unchanged values', () {
      expect(
        RadarService.updatedKeys({
          'v1.profile': ('old', 'new'),
          'v1.sources': (null, 'seeded'),
          'v1.settings': ('same', 'same'),
          'v1.jobs': ('a', null),
        }),
        {'v1.profile', 'v1.jobs'},
      );
    });

    test('newly excluded jobs are dropped unless pinned', () async {
      final h = Harness()..setProfile(flutterProfile);
      await h.service.onInstalled();
      final jobs = h.store.jobs;
      final php = jobs.firstWhere((j) => j.scored.job.title == 'PHP Developer');
      final seo = jobs.firstWhere((j) => j.scored.job.title == 'SEO Manager');
      await h.service
          .handle(WorkerRequest(WorkerCommand.markApplied, ids: [seo.id]));

      h.setProfile(flutterProfile.copyWith(negatives: const [
        NegativeKeyword('PHP', 10),
        NegativeKeyword('SEO', 10)
      ]));
      await h.service.onStorageChanged({StorageKeys.profile});

      final ids = h.store.jobs.map((j) => j.id);
      expect(ids, isNot(contains(php.id)));
      final kept = h.store.jobs.firstWhere((j) => j.id == seo.id);
      expect(kept.scored.excluded, isTrue);
      expect(kept.applied, isTrue);
    });

    test("the worker's own writes do not trigger work", () async {
      final h = Harness();
      await h.service.onInstalled();
      final writes = h.store.writes.length;
      await h.service.onStorageChanged(
          {StorageKeys.jobs, StorageKeys.seen, StorageKeys.meta});
      expect(h.store.writes.length, writes);
      expect(h.fetcher.requested, hasLength(4));
    });
  });

  group('badge', () {
    test('counts unseen jobs at or above the threshold', () async {
      final h = Harness()
        ..setProfile(flutterProfile)
        ..setSettings(const RadarSettings(scoreThreshold: 50));
      await h.service.onInstalled();
      final expected = h.store.jobs.where((j) => j.scored.score >= 50).length;
      expect(expected, greaterThan(0));
      expect(h.badge.text, '$expected');
    });

    test('markSeen without ids (popup opened) clears it', () async {
      final h = Harness()
        ..setProfile(flutterProfile)
        ..setSettings(const RadarSettings(scoreThreshold: 1));
      await h.service.onInstalled();
      expect(h.badge.text, isNot(''));
      final r =
          await h.service.handle(const WorkerRequest(WorkerCommand.markSeen));
      expect(r.ok, isTrue);
      expect(h.badge.text, '');
      expect(h.store.jobs.every((j) => j.seen), isTrue);
    });

    test('markSeen with ids only marks those', () async {
      final h = Harness()
        ..setProfile(flutterProfile)
        ..setSettings(const RadarSettings(scoreThreshold: 0));
      await h.service.onInstalled();
      final first = h.store.jobs.first.id;
      await h.service
          .handle(WorkerRequest(WorkerCommand.markSeen, ids: [first]));
      expect(h.badge.text, '${fixtureJobs - 1}');
      expect(h.store.jobs.where((j) => j.seen).map((j) => j.id), [first]);
    });

    test('threshold change recomputes it; interval change reschedules',
        () async {
      final h = Harness()..setProfile(flutterProfile);
      await h.service.onInstalled();
      final calls = h.alarms.scheduleCalls;

      h.setSettings(const RadarSettings(scoreThreshold: 0));
      await h.service.onStorageChanged({StorageKeys.settings});
      expect(h.badge.text, '$fixtureJobs');
      expect(h.alarms.scheduleCalls, calls); // same interval: untouched

      h.setSettings(
          const RadarSettings(scoreThreshold: 0, fetchIntervalMinutes: 0));
      await h.service.onStorageChanged({StorageKeys.settings});
      expect(h.alarms.alarms[RadarService.alarmName], 1); // clamped to 1 min
    });

    test('onStartup restores a missing alarm and the badge', () async {
      final h = Harness()
        ..setProfile(flutterProfile)
        ..setSettings(const RadarSettings(scoreThreshold: 0));
      await h.service.onInstalled();
      h.alarms.alarms.clear();
      h.badge.text = '';
      await h.restart().onStartup();
      expect(h.alarms.alarms[RadarService.alarmName], 30);
      expect(h.badge.text, '$fixtureJobs');
    });
  });

  group('alarm', () {
    test('fires a refresh; other alarm names are ignored', () async {
      final h = Harness();
      await h.service.onAlarm('something-else');
      expect(h.fetcher.requested, isEmpty);
      await h.service.onAlarm(RadarService.alarmName);
      expect(h.fetcher.requested, hasLength(4));
      expect(h.store.jobs, hasLength(fixtureJobs));
    });
  });

  group('messages', () {
    late Harness h;
    late String id;

    setUp(() async {
      h = Harness()..setProfile(flutterProfile);
      await h.service.onInstalled();
      id = h.store.jobs.first.id;
    });

    test('refreshNow reports new jobs and failed sources', () async {
      h.fetcher.responses['https://remoteok.com/api'] =
          FetchException('HTTP 500');
      final r =
          await h.service.handle(const WorkerRequest(WorkerCommand.refreshNow));
      expect(r.ok, isTrue);
      expect(r.newJobs, 0);
      expect(r.failedSources, ['remoteok']);
    });

    test('markApplied sets appliedAt once and marks seen', () async {
      await h.service
          .handle(WorkerRequest(WorkerCommand.markApplied, ids: [id]));
      var job = h.store.jobs.firstWhere((j) => j.id == id);
      expect(job.appliedAt, t0);
      expect(job.seen, isTrue);

      h.now = t0.add(const Duration(days: 1));
      await h.service
          .handle(WorkerRequest(WorkerCommand.markApplied, ids: [id]));
      job = h.store.jobs.firstWhere((j) => j.id == id);
      expect(job.appliedAt, t0);
    });

    test('setSaved toggles and requires a value', () async {
      await h.service.handle(
          WorkerRequest(WorkerCommand.setSaved, ids: [id], saved: true));
      expect(h.store.jobs.firstWhere((j) => j.id == id).saved, isTrue);
      await h.service.handle(
          WorkerRequest(WorkerCommand.setSaved, ids: [id], saved: false));
      expect(h.store.jobs.firstWhere((j) => j.id == id).saved, isFalse);

      final r = await h.service
          .handle(WorkerRequest(WorkerCommand.setSaved, ids: [id]));
      expect(r.ok, isFalse);
      expect(r.error, contains('saved'));
    });

    test('dismiss removes the job and remembers its id', () async {
      await h.service.handle(
          const WorkerRequest(WorkerCommand.dismiss, ids: ['not-in-seen']));
      await h.service.handle(WorkerRequest(WorkerCommand.dismiss, ids: [id]));
      expect(h.store.jobs.map((j) => j.id), isNot(contains(id)));
      expect(h.store.seen.contains(id), isTrue);
      expect(h.store.seen.contains('not-in-seen'), isTrue);
    });

    test('storage failures become error responses and are logged', () async {
      h.store.failNextWrite = StateError('disk full');
      final r = await h.service
          .handle(WorkerRequest(WorkerCommand.markSeen, ids: [id]));
      expect(r.ok, isFalse);
      expect(r.error, contains('disk full'));
      expect(h.log.errors, contains(contains('markSeen failed')));
    });

    test('a popup action during a refresh is not lost', () async {
      final gate = Completer<String>();
      h.fetcher.responses['https://remoteok.com/api'] = gate;
      final refresh = h.service.refresh();
      final applied =
          h.service.handle(WorkerRequest(WorkerCommand.markApplied, ids: [id]));
      await pumpEventQueue();
      gate.complete(coreFixture('remoteok.json'));
      await Future.wait([refresh, applied]);
      expect(h.store.jobs.firstWhere((j) => j.id == id).applied, isTrue);
      expect(h.store.meta.refreshStartedAt, isNull);
    });
  });

  group('sources change', () {
    test('a newly added enabled source triggers a refresh', () async {
      final h = Harness(
        fetcher: FakeFetcher({
          ...defaultFeedBodies(),
          'https://jobs.example.net/a': coreFixture('atom.xml')
        }),
      );
      h.setProfile(flutterProfile
          .copyWith(skills: [...flutterProfile.skills, ...atomProfile.skills]));
      await h.service.onInstalled();
      h.permissions.grantedHosts.add('jobs.example.net');
      h.setSources([
        ...defaultSources,
        const FeedSource(
            id: 'a',
            name: 'A',
            url: 'https://jobs.example.net/a',
            kind: FeedKind.rss),
      ]);
      await h.service.onStorageChanged({StorageKeys.sources});
      expect(h.fetcher.requested, contains('https://jobs.example.net/a'));
      expect(h.store.jobs, hasLength(fixtureJobs + 2));
    });

    test('disabling a source does not refetch', () async {
      final h = Harness();
      await h.service.onInstalled();
      h.setSources([
        defaultSources[0].copyWith(enabled: false),
        ...defaultSources.skip(1)
      ]);
      await h.service.onStorageChanged({StorageKeys.sources});
      expect(h.fetcher.requested, hasLength(4));
    });
  });

  group('schema', () {
    test('runs migrations from older versions', () async {
      final ran = <int>[];
      final h = Harness(
        schemaVersion: 3,
        migrations: {
          1: (store) async => ran.add(1),
          2: (store) async => ran.add(2),
        },
      );
      h.store.put(StorageKeys.meta, const RadarMeta(schemaVersion: 1).toJson());
      await h.service.onStartup();
      expect(ran, [1, 2]);
      expect(h.store.meta.schemaVersion, 3);
    });

    test('a missing migration step fails loudly and is retried later',
        () async {
      final h = Harness(schemaVersion: 2);
      h.store.put(StorageKeys.meta, const RadarMeta(schemaVersion: 1).toJson());
      await expectLater(h.service.onStartup(), throwsStateError);
      await expectLater(h.service.onStartup(), throwsStateError);
    });

    test('newer storage than the build is left untouched', () async {
      final h = Harness();
      h.store.put(StorageKeys.meta, const RadarMeta(schemaVersion: 9).toJson());
      await h.service.onStartup();
      expect(h.store.meta.schemaVersion, 9);
      expect(h.log.errors, contains(contains('newer than this build')));
    });
  });

  group('exchange rates', () {
    const ratesBody = '{"amount":1.0,"base":"USD","date":"2026-12-15",'
        '"rates":{"EUR":0.93,"INR":92.0}}';
    ExchangeRates? stored(Harness h) =>
        h.store.decoded(StorageKeys.rates) is Map<String, Object?>
            ? ExchangeRates.fromJson(
                h.store.decoded(StorageKeys.rates)! as Map<String, Object?>)
            : null;

    test('not fetched while salaries show in their own currency', () async {
      final h = Harness();
      h.fetcher.responses[RadarService.ratesUrl] = ratesBody;
      await h.service.refresh();
      expect(h.fetcher.requested, isNot(contains(RadarService.ratesUrl)));
      expect(stored(h), isNull);
    });

    test('fetched with the refresh once a currency is chosen', () async {
      final h = Harness()
        ..setSettings(const RadarSettings(salaryCurrency: 'INR'));
      h.fetcher.responses[RadarService.ratesUrl] = ratesBody;
      await h.service.refresh();
      final r = stored(h)!;
      expect(r.rateOf('INR'), 92);
      expect(r.date, '2026-12-15');
      expect(r.fetchedAt, t0);

      // Fresh rates are not refetched; stale ones are.
      h.fetcher.requested.clear();
      h.now = t0.add(const Duration(hours: 2));
      await h.service.refresh();
      expect(h.fetcher.requested, isNot(contains(RadarService.ratesUrl)));
      h.now = t0.add(const Duration(hours: 13));
      await h.service.refresh();
      expect(h.fetcher.requested, contains(RadarService.ratesUrl));
    });

    test('choosing a currency in settings fetches rates right away', () async {
      final h = Harness();
      h.fetcher.responses[RadarService.ratesUrl] = ratesBody;
      h.setSettings(const RadarSettings(salaryCurrency: 'INR'));
      await h.service.onStorageChanged({StorageKeys.settings});
      expect(stored(h)?.rateOf('INR'), 92);
    });

    test('a failed or malformed rates response keeps jobs and old rates',
        () async {
      final h = Harness()
        ..setSettings(const RadarSettings(salaryCurrency: 'INR'));
      h.fetcher.responses[RadarService.ratesUrl] = 'not json';
      final report = await h.service.refresh();
      expect(report.failedSources, isEmpty);
      expect(h.store.jobs, isNotEmpty);
      expect(stored(h), isNull);
      expect(h.log.errors, contains(contains('Exchange rates unavailable')));

      h.fetcher.responses[RadarService.ratesUrl] = ratesBody;
      await h.service.updateRates();
      h.fetcher.responses.remove(RadarService.ratesUrl); // now 404s
      h.now = t0.add(const Duration(days: 1));
      await h.service.updateRates();
      expect(stored(h)?.rateOf('INR'), 92);
    });

    test('job salaries survive the cache round-trip', () async {
      final h = Harness();
      await h.service.refresh();
      final withSalary =
          h.store.jobs.where((j) => j.scored.job.salary != null).toList();
      expect(withSalary, isNotEmpty);
    });
  });
}
