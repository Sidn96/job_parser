import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:job_core/job_core.dart';
import 'package:job_radar_popup/app/app.dart';
import 'package:job_radar_popup/data/demo_data.dart';
import 'package:job_radar_popup/data/memory_extension_api.dart';
import 'package:job_radar_popup/data/radar_repository.dart';

final now = DateTime.utc(2026, 12, 16, 12);

class SilentLogger implements Logger {
  final errors = <String>[];
  @override
  void info(String message) {}
  @override
  void error(String message, [Object? error, StackTrace? stackTrace]) =>
      errors.add(message);
}

/// The demo data set at [now]: 4 ranked jobs (Senior Flutter Engineer first),
/// all unseen; RemoteOK failing.
MemoryExtensionApi seededApi() => demoExtensionApi(now: now);

RadarRepository repo(MemoryExtensionApi api) =>
    RadarRepository(api, logger: SilentLogger());

CachedJob cachedJob(String title,
    {String source = 'remotive',
    double score = 50,
    bool? remote,
    bool seen = false,
    bool saved = false,
    DateTime? appliedAt,
    String company = 'Acme'}) {
  final url = 'https://example.com/$title';
  return CachedJob(
    scored: ScoredJob(
      job: JobItem(
        id: jobIdForUrl(url),
        sourceId: source,
        title: title,
        company: company,
        location: '',
        remote: remote,
        tags: const [],
        descriptionText: '',
        url: url,
        publishedAt: now,
        fetchedAt: now,
      ),
      score: score,
      matchedSkills: const [],
      matchedNegatives: const [],
      summary: JobSummary.empty,
    ),
    seen: seen,
    saved: saved,
    appliedAt: appliedAt,
  );
}

/// An API holding exactly [jobs] (plus defaults for everything else).
MemoryExtensionApi apiWith(List<CachedJob> jobs, {RadarMeta? meta}) {
  final api = seededApi();
  api.jobs = jobs;
  if (meta != null) api.data[StorageKeys.meta] = jsonEncode(meta.toJson());
  return api;
}

Future<void> pumpApp(WidgetTester tester, MemoryExtensionApi api,
    {String? route, Size size = const Size(400, 580)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(JobRadarApp(
    repository: repo(api),
    initialRoute: route,
    clock: () => now,
    themeMode: ThemeMode.light,
  ));
  await tester.pumpAndSettle();
}
