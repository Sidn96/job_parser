import 'dart:convert';

import '../models/feed_source.dart';
import '../models/profile.dart';
import '../models/salary.dart';
import 'defaults.dart';
import 'radar_state.dart';
import 'storage_keys.dart';
import 'storage_port.dart';

/// Everything in storage, decoded.
class RadarState {
  const RadarState({
    required this.profile,
    required this.sources,
    required this.settings,
    required this.meta,
    required this.jobs,
    required this.seen,
    this.rates = ExchangeRates.none,
  });

  final Profile profile;
  final List<FeedSource> sources;
  final RadarSettings settings;
  final RadarMeta meta;
  final List<CachedJob> jobs;
  final SeenIds seen;
  final ExchangeRates rates;
}

typedef Migration = Future<void> Function(RadarStore store);

/// Typed access to the `v1.*` keys over a [KeyValueStore]. Used by both the
/// worker (all keys, seeding, migrations) and the popup (reads; writes only
/// the keys it owns, see `StorageKeys`).
///
/// Values that fail to decode are logged and replaced by defaults rather
/// than crashing every later wake-up of the worker.
class RadarStore {
  RadarStore(
    this._kv,
    this._log, {
    Map<int, Migration>? migrations,
    this.currentVersion = storageSchemaVersion,
  }) : _migrations = migrations ?? const {};

  /// Schema version this build writes; overridable so tests can exercise
  /// the migration path.
  final int currentVersion;

  final KeyValueStore _kv;
  final Logger _log;

  /// Upgrade steps keyed by the version they upgrade *from*. A step must
  /// leave data valid for version `from + 1`; [ensureSchema] then records it.
  final Map<int, Migration> _migrations;

  Future<RadarState> readAll() async {
    final raw = await _kv.read(StorageKeys.all);
    return RadarState(
      profile: _decode(raw, StorageKeys.profile, Profile.fromJson,
          fallback: starterProfile),
      sources: _decodeList(raw, StorageKeys.sources, FeedSource.fromJson,
          fallback: defaultSources),
      settings: _decode(raw, StorageKeys.settings, RadarSettings.fromJson,
          fallback: const RadarSettings()),
      meta: _decode(raw, StorageKeys.meta, RadarMeta.fromJson,
          fallback: const RadarMeta()),
      jobs: _decodeList(raw, StorageKeys.jobs, CachedJob.fromJson,
          fallback: const []),
      seen: _decode(raw, StorageKeys.seen, SeenIds.fromJson,
          fallback: const SeenIds()),
      rates: _decode(raw, StorageKeys.rates, ExchangeRates.fromJson,
          fallback: ExchangeRates.none),
    );
  }

  /// Writes only the parts given, in one storage operation.
  Future<void> save({
    List<CachedJob>? jobs,
    SeenIds? seen,
    RadarMeta? meta,
    Profile? profile,
    List<FeedSource>? sources,
    RadarSettings? settings,
    ExchangeRates? rates,
  }) {
    final values = <String, String>{
      if (jobs != null)
        StorageKeys.jobs: jsonEncode([for (final j in jobs) j.toJson()]),
      if (seen != null) StorageKeys.seen: jsonEncode(seen.toJson()),
      if (meta != null) StorageKeys.meta: jsonEncode(meta.toJson()),
      if (profile != null) StorageKeys.profile: jsonEncode(profile.toJson()),
      if (sources != null)
        StorageKeys.sources: jsonEncode([for (final s in sources) s.toJson()]),
      if (settings != null) StorageKeys.settings: jsonEncode(settings.toJson()),
      if (rates != null) StorageKeys.rates: jsonEncode(rates.toJson()),
    };
    return values.isEmpty ? Future.value() : _kv.write(values);
  }

  /// Seeds a fresh install and runs pending migrations. Idempotent.
  ///
  /// Seeding writes defaults only for keys that are absent, so user data
  /// left by an earlier install is kept.
  Future<void> ensureSchema() async {
    final raw = await _kv.read(StorageKeys.all);
    var meta = _decode(raw, StorageKeys.meta, RadarMeta.fromJson,
        fallback: const RadarMeta());

    if (meta.schemaVersion == 0) {
      _log.info('Seeding defaults');
      await _kv.write({
        if (!raw.containsKey(StorageKeys.profile))
          StorageKeys.profile: jsonEncode(starterProfile.toJson()),
        if (!raw.containsKey(StorageKeys.sources))
          StorageKeys.sources:
              jsonEncode([for (final s in defaultSources) s.toJson()]),
        if (!raw.containsKey(StorageKeys.settings))
          StorageKeys.settings: jsonEncode(const RadarSettings().toJson()),
        StorageKeys.meta:
            jsonEncode(meta.copyWith(schemaVersion: currentVersion).toJson()),
      });
      return;
    }

    if (meta.schemaVersion > currentVersion) {
      _log.error('Storage schema v${meta.schemaVersion} is newer than this '
          'build (v$currentVersion); leaving it untouched');
      return;
    }

    while (meta.schemaVersion < currentVersion) {
      final from = meta.schemaVersion;
      final step = _migrations[from];
      if (step == null) {
        throw StateError('No migration from storage schema v$from');
      }
      _log.info('Migrating storage v$from → v${from + 1}');
      await step(this);
      meta = (await readAll()).meta.copyWith(schemaVersion: from + 1);
      await save(meta: meta);
    }
  }

  T _decode<T>(
    Map<String, String> raw,
    String key,
    T Function(Map<String, Object?>) fromJson, {
    required T fallback,
  }) {
    final value = raw[key];
    if (value == null) return fallback;
    try {
      final json = jsonDecode(value);
      if (json is Map<String, Object?>) return fromJson(json);
      _log.error('Ignoring $key: expected a JSON object');
    } on Object catch (e, st) {
      _log.error('Ignoring corrupt $key', e, st);
    }
    return fallback;
  }

  List<T> _decodeList<T>(
    Map<String, String> raw,
    String key,
    T Function(Map<String, Object?>) fromJson, {
    required List<T> fallback,
  }) {
    final value = raw[key];
    if (value == null) return fallback;
    try {
      final json = jsonDecode(value);
      if (json is List) {
        return [
          for (final item in json)
            if (item is Map<String, Object?>) fromJson(item),
        ];
      }
      _log.error('Ignoring $key: expected a JSON array');
    } on Object catch (e, st) {
      _log.error('Ignoring corrupt $key', e, st);
    }
    return fallback;
  }
}
