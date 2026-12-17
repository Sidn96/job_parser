import 'package:job_core/job_core.dart';
import 'package:job_radar_worker/worker.dart';
import 'package:test/test.dart';

import 'fakes.dart';

CachedJob cached(String id, double score,
    {DateTime? publishedAt,
    bool saved = false,
    DateTime? appliedAt,
    bool seen = false}) {
  final job = JobItem(
    id: id,
    sourceId: 's',
    title: 'Job $id',
    company: 'C',
    location: '',
    remote: null,
    tags: const [],
    descriptionText: '',
    url: 'https://x.com/$id',
    publishedAt: publishedAt ?? t0,
    fetchedAt: t0,
  );
  return CachedJob(
    scored: ScoredJob(
      job: job,
      score: score,
      matchedSkills: const [],
      matchedNegatives: const [],
      summary: JobSummary.empty,
    ),
    saved: saved,
    appliedAt: appliedAt,
    seen: seen,
  );
}

void main() {
  group('applyCachePolicy', () {
    test('keeps the best ranked up to the cap, in rank order', () {
      final jobs = [
        cached('a', 10),
        cached('b', 90),
        cached('c', 50),
        cached('d', 70)
      ];
      final kept = applyCachePolicy(jobs, now: t0, maxJobs: 2);
      expect(kept.map((j) => j.id), ['b', 'd']);
    });

    test('pinned jobs are always kept and count toward the cap', () {
      final jobs = [
        cached('low-saved', 1, saved: true),
        cached('low-applied', 2, appliedAt: t0),
        cached('a', 90),
        cached('b', 80),
      ];
      final kept = applyCachePolicy(jobs, now: t0, maxJobs: 3);
      expect(kept.map((j) => j.id), ['a', 'low-applied', 'low-saved']);
      expect(applyCachePolicy(jobs, now: t0, maxJobs: 1).map((j) => j.id),
          unorderedEquals(['low-saved', 'low-applied']));
    });

    test('drops unpinned jobs that match nothing', () {
      final jobs = [
        cached('zero', 0),
        cached('zero-saved', 0, saved: true),
        cached('one', 0.1)
      ];
      expect(applyCachePolicy(jobs, now: t0).map((j) => j.id),
          unorderedEquals(['zero-saved', 'one']));
    });

    test('drops unpinned jobs older than the max age', () {
      final old = t0.subtract(const Duration(days: 46));
      final jobs = [
        cached('old', 99, publishedAt: old),
        cached('old-saved', 99, publishedAt: old, saved: true),
        cached('new', 1),
      ];
      expect(applyCachePolicy(jobs, now: t0).map((j) => j.id),
          unorderedEquals(['old-saved', 'new']));
    });
  });

  test('unseenMatchCount and badgeText', () {
    final jobs = [
      cached('a', 80),
      cached('b', 60),
      cached('c', 59.9),
      cached('d', 90, seen: true),
      cached('e', 90, appliedAt: t0),
    ];
    expect(unseenMatchCount(jobs, 60), 2);
    expect(badgeText(0), '');
    expect(badgeText(7), '7');
    expect(badgeText(99), '99');
    expect(badgeText(100), '99+');
  });

  group('RadarStore', () {
    test('readAll returns defaults for an empty store', () async {
      final store = RadarStore(FakeStore(), MemoryLogger());
      final s = await store.readAll();
      expect(s.profile, starterProfile);
      expect(s.sources, defaultSources);
      expect(s.settings, const RadarSettings());
      expect(s.meta.schemaVersion, 0);
      expect(s.jobs, isEmpty);
      expect(s.seen.length, 0);
    });

    test('corrupt values are logged and replaced by defaults', () async {
      final kv = FakeStore()
        ..data[StorageKeys.profile] = '{broken'
        ..data[StorageKeys.sources] = '{"not": "a list"}'
        ..data[StorageKeys.settings] = '[1, 2]'
        ..data[StorageKeys.jobs] = '[1, {"scored": {}}]';
      final log = MemoryLogger();
      final s = await RadarStore(kv, log).readAll();
      expect(s.profile, starterProfile);
      expect(s.sources, defaultSources);
      expect(s.settings, const RadarSettings());
      expect(s.jobs, hasLength(1)); // non-object entries skipped
      expect(log.errors, hasLength(3));
    });

    test('save writes only the given keys in one operation', () async {
      final kv = FakeStore();
      final store = RadarStore(kv, MemoryLogger());
      await store.save();
      expect(kv.writes, isEmpty);
      await store.save(
        profile: flutterProfile,
        sources: defaultSources,
        settings: const RadarSettings(),
      );
      expect(kv.writes.single,
          {StorageKeys.profile, StorageKeys.sources, StorageKeys.settings});
      final s = await store.readAll();
      expect(s.profile, flutterProfile);
    });

    test('ensureSchema is idempotent', () async {
      final kv = FakeStore();
      final store = RadarStore(kv, MemoryLogger());
      await store.ensureSchema();
      final snapshot = Map.of(kv.data);
      await store.ensureSchema();
      expect(kv.data, snapshot);
      expect(kv.writes, hasLength(1));
    });
  });
}
