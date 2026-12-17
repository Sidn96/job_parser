import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:job_core/job_core.dart';

import '../app/glyphs.dart';
import 'extension_api.dart';

/// Popup-side access to storage and the worker.
///
/// Storage ownership (see `StorageKeys`): the popup writes only `profile`,
/// `sources` and `settings`. Job state changes go through worker commands.
class RadarRepository {
  RadarRepository(this._api, {Logger? logger})
      : _store = RadarStore(_api, logger ?? const DebugLogger());

  final ExtensionApi _api;
  final RadarStore _store;

  /// Everything in storage. Job text is filtered to what the bundled font
  /// can draw (see `glyphs.dart`); the popup never writes jobs back.
  Future<RadarState> load() async {
    final s = await _store.readAll();
    return RadarState(
      profile: s.profile,
      sources: s.sources,
      settings: s.settings,
      meta: s.meta,
      jobs: [for (final j in s.jobs) displayable(j)],
      seen: s.seen,
      rates: s.rates,
    );
  }

  /// [job] with every displayed string passed through [renderable].
  static CachedJob displayable(CachedJob job) {
    final scored = job.scored;
    final item = scored.job;
    return job.copyWith(
      scored: ScoredJob(
        job: item.copyWith(
          title: renderable(item.title),
          company: renderable(item.company),
          location: renderable(item.location),
          tags: [for (final t in item.tags) renderable(t)],
        ),
        score: scored.score,
        matchedSkills: [for (final m in scored.matchedSkills) renderable(m)],
        matchedNegatives: scored.matchedNegatives,
        summary: JobSummary(
          lead: renderable(scored.summary.lead),
          highlights: [
            for (final h in scored.summary.highlights) renderable(h)
          ],
        ),
        excluded: scored.excluded,
      ),
    );
  }

  Stream<Set<String>> get changes => _api.storageChanges;

  Future<void> saveProfile(Profile profile) => _store.save(profile: profile);
  Future<void> saveSources(List<FeedSource> sources) =>
      _store.save(sources: sources);
  Future<void> saveSettings(RadarSettings settings) =>
      _store.save(settings: settings);

  Future<WorkerResponse> send(WorkerRequest request) => _api.send(request);
  Future<void> openTab(String url) => _api.openTab(url);

  /// Requests access to [url]'s host. Call straight from a click handler.
  Future<bool> requestAccess(String url) =>
      _api.requestHostPermission(originPattern(url));

  Future<void> exportProfile(Profile profile) => _api.downloadText(
        'job-radar-profile.json',
        const JsonEncoder.withIndent('  ').convert(profile.toJson()),
      );

  /// `https://host/*` for a feed URL.
  static String originPattern(String url) {
    final uri = Uri.parse(url);
    return '${uri.scheme}://${uri.host}/*';
  }
}

class DebugLogger implements Logger {
  const DebugLogger();

  @override
  void info(String message) => debugPrint('[job-radar] $message');

  @override
  void error(String message, [Object? error, StackTrace? stackTrace]) =>
      debugPrint(
          '[job-radar] ERROR $message ${error ?? ''}\n${stackTrace ?? ''}');
}
