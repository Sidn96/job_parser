import 'dart:convert';

import 'package:job_core/job_core.dart';

import 'memory_extension_api.dart';

/// Sample data for running the UI outside an extension
/// (`flutter run -d chrome`) and for widget tests. Never used inside the
/// extension, where `chrome` APIs exist. The jobs are made up, so Apply
/// links go to real searches for that kind of job on each source.
List<JobItem> demoJobItems(DateTime now) {
  JobItem job(
    String title,
    String company, {
    required String source,
    String location = '',
    bool? remote,
    List<String> tags = const [],
    required String description,
    required Duration age,
    required String url,
    Salary? salary,
  }) {
    return JobItem(
      id: jobIdForUrl(url),
      sourceId: source,
      title: title,
      company: company,
      location: location,
      remote: remote,
      tags: tags,
      descriptionText: description,
      url: url,
      publishedAt: now.subtract(age),
      fetchedAt: now,
      salary: salary,
    );
  }

  return [
    job('Senior Flutter Engineer', 'Acme Mobile',
        source: 'remotive',
        url:
            'https://remotive.com/remote-jobs/software-development?query=flutter',
        location: 'Europe',
        remote: true,
        tags: ['flutter', 'dart', 'firebase'],
        description: 'Build our Flutter apps for iOS and Android. '
            'You know Dart well and have shipped apps with Firebase. '
            'Experience with CI/CD for mobile is a plus.',
        age: const Duration(hours: 5),
        salary: const Salary(currency: 'EUR', min: 70000, max: 90000)),
    job('Mobile Developer (Flutter/Dart)', 'Globex',
        source: 'weworkremotely',
        url: 'https://weworkremotely.com/remote-jobs/search?term=flutter',
        location: 'Anywhere',
        remote: true,
        tags: ['mobile'],
        description: 'Join a small team shipping a Flutter app to millions. '
            'We use Dart on the backend too.',
        age: const Duration(days: 2),
        salary: const Salary(
            currency: 'USD', min: 45, max: 60, period: SalaryPeriod.hour)),
    job('Dart Backend Developer', 'Initech',
        source: 'arbeitnow',
        url: 'https://www.arbeitnow.com/?search=dart',
        location: 'Berlin',
        remote: false,
        tags: ['dart', 'postgres'],
        description: 'Server-side Dart with shelf and PostgreSQL.',
        age: const Duration(days: 6)),
    job('Firebase Consultant', 'Hooli',
        source: 'remoteok',
        url: 'https://remoteok.com/remote-firebase-jobs',
        remote: true,
        tags: ['firebase', 'gcp'],
        description: 'Help clients design Firestore data models.',
        age: const Duration(days: 12),
        salary: const Salary(currency: 'USD', min: 120000, max: 150000)),
  ];
}

/// Approximate ECB rates per US dollar, for the demo only.
ExchangeRates demoRates(DateTime now) => ExchangeRates(
      rates: const {'INR': 92.0, 'EUR': 0.93, 'GBP': 0.78, 'CAD': 1.44},
      date: '${now.year}-${'${now.month}'.padLeft(2, '0')}-'
          '${'${now.day}'.padLeft(2, '0')}',
      fetchedAt: now,
    );

/// A [MemoryExtensionApi] seeded like a fresh install that has fetched once.
MemoryExtensionApi demoExtensionApi(
    {DateTime? now, void Function(String url)? openTab}) {
  final t = (now ?? DateTime.now()).toUtc();
  final scorer = Scorer(starterProfile);
  final jobs = [
    for (final s in scorer.scoreAll(demoJobItems(t), now: t))
      CachedJob(scored: s, seen: false, saved: false),
  ];
  return MemoryExtensionApi(onOpenTab: openTab, data: {
    StorageKeys.profile: jsonEncode(starterProfile.toJson()),
    StorageKeys.sources:
        jsonEncode([for (final s in defaultSources) s.toJson()]),
    StorageKeys.settings: jsonEncode(const RadarSettings().toJson()),
    StorageKeys.jobs: jsonEncode([for (final j in jobs) j.toJson()]),
    StorageKeys.seen: jsonEncode(const SeenIds().toJson()),
    StorageKeys.rates: jsonEncode(demoRates(t).toJson()),
    StorageKeys.meta: jsonEncode(RadarMeta(
      schemaVersion: storageSchemaVersion,
      lastRunAt: t.subtract(const Duration(minutes: 12)),
      sourceStatus: {
        for (final s in defaultSources)
          s.id: s.id == 'remoteok'
              ? SourceStatus(
                  lastAttempt: t,
                  lastError: 'Timed out after 15s',
                  lastErrorAt: t)
              : SourceStatus(lastAttempt: t, lastSuccess: t, lastItemCount: 25),
      },
    ).toJson()),
  });
}
