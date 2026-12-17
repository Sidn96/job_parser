import 'dart:convert';

import 'package:job_core/job_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

Map<String, Object?> viaJson(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  final scored = ScoredJob(
    job: makeJob(title: 'Flutter Dev', publishedAt: fixedNow),
    score: 80,
    matchedSkills: const ['Flutter'],
    matchedNegatives: const [],
    summary: const JobSummary(lead: 'Lead.'),
  );

  group('RadarSettings', () {
    test('defaults, clamping and JSON round-trip', () {
      const s = RadarSettings();
      expect(s.scoreThreshold, 60);
      expect(s.fetchIntervalMinutes, 30);
      expect(RadarSettings.fromJson(viaJson(s.toJson())), s);
      expect(RadarSettings.fromJson(const {}), s);
      expect(
          const RadarSettings(fetchIntervalMinutes: 0).clampedIntervalMinutes,
          1);
      expect(
          const RadarSettings(fetchIntervalMinutes: 99999)
              .clampedIntervalMinutes,
          1440);
      expect(const RadarSettings(scoreThreshold: 140).clampedThreshold, 100);
      expect(s.copyWith(scoreThreshold: 70).scoreThreshold, 70);
      expect(s.copyWith(fetchIntervalMinutes: 5).fetchIntervalMinutes, 5);
      expect(s.hashCode, const RadarSettings().hashCode);
    });
  });

  group('CachedJob', () {
    test('JSON round-trips with flags', () {
      final c = CachedJob(
          scored: scored, seen: true, saved: true, appliedAt: fixedNow);
      final back = CachedJob.fromJson(viaJson(c.toJson()));
      expect(back, c);
      expect(back.hashCode, c.hashCode);
      expect(back.applied, isTrue);
      expect(back.pinned, isTrue);
      expect(back.id, scored.job.id);
      expect(c.toString(),
          allOf(contains('seen'), contains('saved'), contains('applied')));
    });

    test('defaults and copyWith', () {
      final c = CachedJob(scored: scored);
      expect(c.pinned, isFalse);
      expect(c.copyWith(saved: true).pinned, isTrue);
      expect(c.copyWith(appliedAt: fixedNow).applied, isTrue);
      expect(c.copyWith(seen: true).seen, isTrue);
      expect(c.copyWith(scored: scored).scored, scored);
      expect(CachedJob.fromJson(const {}).scored.score, 0);
    });
  });

  group('RadarMeta', () {
    test('JSON round-trips with source status', () {
      final meta = RadarMeta(
        schemaVersion: 1,
        lastRunAt: fixedNow,
        refreshStartedAt: fixedNow,
        sourceStatus: {
          'remotive': SourceStatus(
            lastAttempt: fixedNow,
            lastSuccess: fixedNow,
            lastItemCount: 10,
            lastNewCount: 2,
            lastSkipped: 1,
          ),
          'bad': SourceStatus(
              lastAttempt: fixedNow,
              lastError: 'HTTP 500',
              lastErrorAt: fixedNow),
        },
      );
      final back = RadarMeta.fromJson(viaJson(meta.toJson()));
      expect(back, meta);
      expect(back.hashCode, meta.hashCode);
      expect(back.sourceStatus['bad']!.failing, isTrue);
      expect(back.sourceStatus['remotive']!.failing, isFalse);
      expect(
          back.sourceStatus['bad'].hashCode, meta.sourceStatus['bad'].hashCode);
    });

    test('ignores malformed status entries', () {
      final m = RadarMeta.fromJson(const {
        'sourceStatus': {'a': 3, 'b': <String, Object?>{}},
      });
      expect(m.sourceStatus.keys, ['b']);
      expect(RadarMeta.fromJson(const {}).schemaVersion, 0);
    });

    test('isRefreshing goes stale after two minutes', () {
      final m = RadarMeta(refreshStartedAt: fixedNow);
      expect(m.isRefreshing(fixedNow.add(const Duration(minutes: 1))), isTrue);
      expect(m.isRefreshing(fixedNow.add(const Duration(minutes: 3))), isFalse);
      expect(const RadarMeta().isRefreshing(fixedNow), isFalse);
    });

    test('copyWith can clear the refresh marker', () {
      final m = RadarMeta(refreshStartedAt: fixedNow);
      expect(m.copyWith(clearRefresh: true).refreshStartedAt, isNull);
      expect(m.copyWith(schemaVersion: 2).refreshStartedAt, fixedNow);
      expect(m.copyWith(lastRunAt: fixedNow).lastRunAt, fixedNow);
    });
  });

  group('SeenIds', () {
    test('touch, contains and JSON round-trip', () {
      final s = const SeenIds().touch(['a', 'b'], fixedNow);
      expect(s.contains('a'), isTrue);
      expect(s.contains('z'), isFalse);
      expect(s.length, 2);
      final back = SeenIds.fromJson(viaJson(s.toJson()));
      expect(back, s);
      expect(back.hashCode, s.hashCode);
      expect(
          SeenIds.fromJson(const {
            'lastSeen': {'x': 'bad'}
          }).length,
          0);
      expect(SeenIds.fromJson(const {}).length, 0);
    });

    test('prune drops entries older than 30 days unless kept', () {
      final old = fixedNow.subtract(const Duration(days: 31));
      final s = const SeenIds().touch(['old', 'kept'], old).touch(
          ['fresh'], fixedNow.subtract(const Duration(days: 29)));
      final pruned = s.prune(fixedNow, keep: {'kept'});
      expect(pruned.lastSeen.keys, unorderedEquals(['kept', 'fresh']));
    });

    test('dismissed ids survive forget and round-trip', () {
      final s = const SeenIds()
          .touch(['a', 'b', 'c'], fixedNow).dismiss(['b', 'new'], fixedNow);
      expect(s.dismissed, {'b', 'new'});
      expect(s.contains('new'), isTrue);
      final back = SeenIds.fromJson(viaJson(s.toJson()));
      expect(back, s);
      expect(back.hashCode, s.hashCode);

      final forgotten = s.forget(keep: {'a'});
      expect(forgotten.lastSeen.keys, unorderedEquals(['a', 'b', 'new']));
      expect(forgotten.dismissed, {'b', 'new'});
    });

    test('prune drops a dismissed id with its last-seen entry', () {
      final old = fixedNow.subtract(const Duration(days: 31));
      final s =
          const SeenIds().dismiss(['gone'], old).dismiss(['kept'], fixedNow);
      final pruned = s.prune(fixedNow);
      expect(pruned.dismissed, {'kept'});
      expect(pruned.contains('gone'), isFalse);
    });

    test('touch refreshes an existing id', () {
      final old = fixedNow.subtract(const Duration(days: 40));
      final s = const SeenIds().touch(['a'], old).touch(['a'], fixedNow);
      expect(s.prune(fixedNow).contains('a'), isTrue);
    });
  });

  group('messages', () {
    test('requests round-trip', () {
      const r = WorkerRequest(WorkerCommand.setSaved, ids: ['a'], saved: true);
      final back = WorkerRequest.tryDecode(r.encode())!;
      expect(back.command, WorkerCommand.setSaved);
      expect(back.ids, ['a']);
      expect(back.saved, isTrue);
      expect(back.toString(), contains('setSaved'));
      final bare = WorkerRequest.tryDecode(
          const WorkerRequest(WorkerCommand.markSeen).encode())!;
      expect(bare.ids, isEmpty);
      expect(bare.saved, isNull);
    });

    test('tryDecode ignores foreign or malformed messages', () {
      expect(WorkerRequest.tryDecode(null), isNull);
      expect(WorkerRequest.tryDecode(42), isNull);
      expect(WorkerRequest.tryDecode('{bad'), isNull);
      expect(WorkerRequest.tryDecode('[1]'), isNull);
      expect(WorkerRequest.tryDecode('{"type":"launchMissiles"}'), isNull);
    });

    test('responses round-trip', () {
      const ok = WorkerResponse.ok(newJobs: 3, failedSources: ['remoteok']);
      final back = WorkerResponse.decode(ok.encode());
      expect(back.ok, isTrue);
      expect(back.newJobs, 3);
      expect(back.failedSources, ['remoteok']);

      final err =
          WorkerResponse.decode(const WorkerResponse.error('boom').encode());
      expect(err.ok, isFalse);
      expect(err.error, 'boom');
    });

    test('decode reports missing or malformed responses as errors', () {
      expect(WorkerResponse.decode(null).error, contains('No response'));
      expect(WorkerResponse.decode('{bad').error, contains('Malformed'));
      expect(WorkerResponse.decode('[]').error, contains('Malformed'));
      expect(WorkerResponse.decode('{"ok":false}').error, 'Unknown error');
    });
  });

  test('storage keys are versioned', () {
    expect(StorageKeys.all, everyElement(startsWith('v1.')));
    expect(StorageKeys.all.toSet(), hasLength(7));
    expect(storageSchemaVersion, 1);
  });

  test('starter profile is usable', () {
    expect(starterProfile.skills, isNotEmpty);
    expect(Profile.fromJson(viaJson(starterProfile.toJson())), starterProfile);
  });
}
