import 'dart:convert';

import 'package:job_core/job_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// Encodes to a JSON string and back, as `chrome.storage` effectively does.
Map<String, Object?> viaJson(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  final job = makeJob(
    title: 'Flutter Dev',
    location: 'EU',
    remote: true,
    tags: ['flutter', 'dart'],
    description: 'Line one.\nLine two.',
    publishedAt: DateTime.utc(2026, 12, 1, 8),
  );

  group('JobItem', () {
    test('JSON round-trips', () {
      final back = JobItem.fromJson(viaJson(job.toJson()));
      expect(back, job);
      expect(back.hashCode, job.hashCode);
    });

    test('round-trips null remote and publishedAt', () {
      final j = makeJob(remote: null, publishedAt: null);
      expect(JobItem.fromJson(viaJson(j.toJson())), j);
    });

    test('fromJson tolerates missing and mistyped fields', () {
      final j = JobItem.fromJson(const {
        'title': 5,
        'tags': ['a', 1]
      });
      expect(j.title, '');
      expect(j.tags, ['a']);
      expect(j.fetchedAt, DateTime.fromMillisecondsSinceEpoch(0, isUtc: true));
    });

    test('copyWith replaces only given fields', () {
      final c = job.copyWith(title: 'Other', remote: false);
      expect(c.title, 'Other');
      expect(c.remote, isFalse);
      expect(c.company, job.company);
      expect(c, isNot(job));
      expect(job.copyWith(), job);
      final all = job.copyWith(
        id: 'i',
        sourceId: 's',
        company: 'c',
        location: 'l',
        tags: ['t'],
        descriptionText: 'd',
        url: 'u',
        publishedAt: DateTime.utc(2000),
        fetchedAt: DateTime.utc(2001),
      );
      expect(all.toJson()['url'], 'u');
      expect(all.toJson()['fetchedAt'], '2001-01-01T00:00:00.000Z');
    });

    test('toString names the job', () {
      expect(job.toString(), contains('Flutter Dev'));
    });
  });

  group('Profile', () {
    const profile = Profile(
      skills: [SkillKeyword('Flutter', 10), SkillKeyword('Dart', 8)],
      negatives: [NegativeKeyword('PHP', 25)],
      synonyms: {'js': 'javascript'},
      excludeNegativeInTitle: false,
      location: LocationPreference(
          remoteOnly: true, locations: ['Europe'], boost: 0.2),
    );

    test('JSON round-trips', () {
      final back = Profile.fromJson(viaJson(profile.toJson()));
      expect(back, profile);
      expect(back.hashCode, profile.hashCode);
    });

    test('fromJson applies defaults for missing fields', () {
      final p = Profile.fromJson(const {
        'skills': [
          {'keyword': 'Go'},
        ],
        'negatives': [
          {'keyword': 'Java'},
        ],
        'synonyms': {'a': 'b', 'c': 3},
      });
      expect(p.skills.single, const SkillKeyword('Go', 1));
      expect(p.negatives.single.penalty, NegativeKeyword.defaultPenalty);
      expect(p.synonyms, {'a': 'b'});
      expect(p.excludeNegativeInTitle, isTrue);
      expect(p.location, isNull);
      expect(Profile.fromJson(const {}), Profile.empty);
    });

    test('copyWith', () {
      final p = profile.copyWith(skills: const [], synonyms: const {});
      expect(p.skills, isEmpty);
      expect(p.negatives, profile.negatives);
      expect(profile.copyWith(), profile);
      expect(
        Profile.empty.copyWith(
          negatives: const [NegativeKeyword('x', 1)],
          excludeNegativeInTitle: false,
          location: const LocationPreference(),
        ).location,
        const LocationPreference(),
      );
    });

    test('keyword value types', () {
      expect(const SkillKeyword('a', 0).clampedWeight, 1);
      expect(const SkillKeyword('a', 11).clampedWeight, 10);
      expect(const SkillKeyword('a', 2).toString(), contains('a'));
      expect(const NegativeKeyword('a', 2).toString(), contains('a'));
      expect(const SkillKeyword('a', 2).hashCode,
          const SkillKeyword('a', 2).hashCode);
      expect(const NegativeKeyword('a', 2).hashCode,
          const NegativeKeyword('a', 2).hashCode);
      expect(const LocationPreference().hashCode,
          const LocationPreference().hashCode);
    });
  });

  group('ScoredJob', () {
    test('JSON round-trips', () {
      final scored = ScoredJob(
        job: job,
        score: 72.5,
        matchedSkills: const ['Flutter'],
        matchedNegatives: const ['PHP'],
        summary: const JobSummary(lead: 'Lead.', highlights: ['Flutter here.']),
      );
      final back = ScoredJob.fromJson(viaJson(scored.toJson()));
      expect(back, scored);
      expect(back.hashCode, scored.hashCode);
      expect(scored.toString(), contains('72.5'));
    });

    test('fromJson tolerates a missing job and summary', () {
      final s = ScoredJob.fromJson(const {'score': 3, 'excluded': true});
      expect(s.score, 3.0);
      expect(s.excluded, isTrue);
      expect(s.summary, JobSummary.empty);
      expect(s.toString(), contains('excluded'));
    });
  });

  group('FeedSource', () {
    test('JSON round-trips and parses unknown kinds as auto', () {
      final source = defaultSources.first.copyWith(enabled: false);
      final back = FeedSource.fromJson(viaJson(source.toJson()));
      expect(back, source);
      expect(back.hashCode, source.hashCode);
      expect(back.builtIn, isTrue);
      expect(FeedSource.fromJson(const {'kind': 'nope'}).kind, FeedKind.auto);
      expect(source.toString(), contains('remotive'));
    });

    test('copyWith keeps id and builtIn', () {
      final c = defaultSources.first
          .copyWith(name: 'R', url: 'https://r.example', kind: FeedKind.json);
      expect(c.id, 'remotive');
      expect(c.builtIn, isTrue);
      expect(c.kind, FeedKind.json);
    });

    test('defaults cover the four public feeds over https', () {
      expect(defaultSources.map((s) => s.id),
          ['remotive', 'remoteok', 'arbeitnow', 'weworkremotely']);
      expect(defaultSources.every((s) => s.url.startsWith('https://')), isTrue);
      expect(defaultSources.every((s) => s.enabled && s.builtIn), isTrue);
    });
  });
}
