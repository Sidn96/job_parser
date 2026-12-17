import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:job_core/job_core.dart';
import 'package:job_radar_worker/worker.dart';

final DateTime t0 = DateTime.utc(2026, 12, 16, 12);

String coreFixture(String name) =>
    File('../packages/job_core/test/fixtures/$name').readAsStringSync();

/// Default feed URL → fixture body.
Map<String, String> defaultFeedBodies() => {
      'https://remotive.com/api/remote-jobs': coreFixture('remotive.json'),
      'https://remoteok.com/api': coreFixture('remoteok.json'),
      'https://www.arbeitnow.com/api/job-board-api':
          coreFixture('arbeitnow.json'),
      'https://weworkremotely.com/remote-jobs.rss':
          coreFixture('weworkremotely.rss'),
    };

class FakeStore implements KeyValueStore {
  final Map<String, String> data = {};
  final List<Set<String>> writes = [];

  /// When set, the next write throws this and clears it.
  Object? failNextWrite;

  @override
  Future<Map<String, String>> read(List<String> keys) async => {
        for (final k in keys)
          if (data[k] case final v?) k: v,
      };

  @override
  Future<void> write(Map<String, String> values) async {
    final failure = failNextWrite;
    if (failure != null) {
      failNextWrite = null;
      throw failure;
    }
    writes.add(values.keys.toSet());
    data.addAll(values);
  }

  Object? decoded(String key) =>
      data[key] == null ? null : jsonDecode(data[key]!);

  void put(String key, Object? json) => data[key] = jsonEncode(json);

  List<CachedJob> get jobs => [
        for (final j in (decoded(StorageKeys.jobs) as List?) ?? const [])
          CachedJob.fromJson(j as Map<String, Object?>),
      ];

  RadarMeta get meta => RadarMeta.fromJson(
      (decoded(StorageKeys.meta) as Map<String, Object?>?) ?? const {});

  SeenIds get seen => SeenIds.fromJson(
      (decoded(StorageKeys.seen) as Map<String, Object?>?) ?? const {});
}

class FakeAlarms implements AlarmScheduler {
  final Map<String, int> alarms = {};
  final Map<String, double> once = {};
  int scheduleCalls = 0;

  @override
  Future<void> scheduleOnce(String name,
          {required double delayMinutes}) async =>
      once[name] = delayMinutes;

  @override
  Future<double?> periodOf(String name) async => alarms[name]?.toDouble();

  @override
  Future<void> schedule(String name, {required int periodMinutes}) async {
    scheduleCalls++;
    alarms[name] = periodMinutes;
  }
}

class FakeBadge implements BadgeView {
  String text = '<unset>';
  String? color;
  int updates = 0;

  @override
  Future<void> show(String text, {required String color}) async {
    updates++;
    this.text = text;
    this.color = color;
  }
}

/// Serves bodies per URL. A URL may map to a body, an error to throw, or a
/// [Completer] whose future is awaited (to hang or delay a fetch).
class FakeFetcher implements FeedFetcher {
  FakeFetcher([Map<String, Object>? responses])
      : responses = responses ?? Map<String, Object>.of(defaultFeedBodies());

  final Map<String, Object> responses;
  final List<String> requested = [];
  final List<Duration> timeouts = [];

  @override
  Future<String> fetch(String url, {required Duration timeout}) async {
    requested.add(url);
    timeouts.add(timeout);
    final r = responses[url];
    return switch (r) {
      final String body => body,
      final Completer<String> c => c.future,
      null => throw FetchException('HTTP 404 Not Found'),
      final Object error => throw error,
    };
  }
}

class FakePermissions implements HostPermissions {
  final Set<String> grantedHosts = {};

  @override
  Future<bool> has(String url) async =>
      grantedHosts.contains(Uri.parse(url).host);
}

class MemoryLogger implements Logger {
  final List<String> infos = [];
  final List<String> errors = [];

  @override
  void info(String message) => infos.add(message);

  @override
  void error(String message, [Object? error, StackTrace? stackTrace]) =>
      errors.add(error == null ? message : '$message: $error');
}

/// A [RadarService] wired to fakes, with a settable clock.
class Harness {
  Harness({
    FakeFetcher? fetcher,
    this.fetchTimeout = const Duration(seconds: 15),
    this.maxJobs = maxCachedJobs,
    this.migrations,
    this.schemaVersion = storageSchemaVersion,
  }) : fetcher = fetcher ?? FakeFetcher() {
    // Default to a profile under which every fixture job is cached; tests
    // about seeding or other profiles overwrite or remove it.
    setProfile(flutterProfile);
  }

  final store = FakeStore();
  final alarms = FakeAlarms();
  final badge = FakeBadge();
  final FakeFetcher fetcher;
  final permissions = FakePermissions();
  final log = MemoryLogger();
  final Duration fetchTimeout;
  final int maxJobs;
  final Map<int, Migration>? migrations;
  final int schemaVersion;
  DateTime now = t0;

  late final RadarService service = RadarService(
    store: store,
    alarms: alarms,
    badge: badge,
    fetcher: fetcher,
    permissions: permissions,
    logger: log,
    clock: () => now,
    fetchTimeout: fetchTimeout,
    maxJobs: maxJobs,
    migrations: migrations,
    schemaVersion: schemaVersion,
  );

  /// A fresh service over the same storage, like a worker restart.
  RadarService restart() => RadarService(
        store: store,
        alarms: alarms,
        badge: badge,
        fetcher: fetcher,
        permissions: permissions,
        logger: log,
        clock: () => now,
        fetchTimeout: fetchTimeout,
        maxJobs: maxJobs,
      );

  void setProfile(Profile p) => store.put(StorageKeys.profile, p.toJson());
  void setSettings(RadarSettings s) =>
      store.put(StorageKeys.settings, s.toJson());
  void setSources(List<FeedSource> s) =>
      store.put(StorageKeys.sources, [for (final x in s) x.toJson()]);
}

/// A Flutter-heavy profile that still gives every fixture job a non-zero
/// score (jobs matching nothing are not cached), with a spread of scores.
const flutterProfile = Profile(
  skills: [
    SkillKeyword('Flutter', 10),
    SkillKeyword('Dart', 9),
    SkillKeyword('Firebase', 5),
    SkillKeyword('SQL', 1),
    SkillKeyword('PHP', 1),
    SkillKeyword('SEO', 1),
    SkillKeyword('design', 1),
  ],
);
