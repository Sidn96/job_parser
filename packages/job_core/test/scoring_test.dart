import 'package:job_core/job_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  // Saturation with defaults: top-3 weights (10 + 5 + 5) × 4 = 80.
  const profile = Profile(skills: [
    SkillKeyword('Flutter', 10),
    SkillKeyword('Dart', 5),
    SkillKeyword('Firebase', 5),
    SkillKeyword('Kotlin', 2),
  ]);
  final old = fixedNow.subtract(const Duration(days: 30)); // no recency boost

  ScoredJob score(Profile p, JobItem job) =>
      Scorer(p).score(job, now: fixedNow);

  group('field multipliers', () {
    test('title ×3, tags ×2, description ×1, normalized to saturation', () {
      // Flutter: title + tags + desc = 10 × 6 = 60 → 60 / 80 = 75.
      final s = score(
        profile,
        makeJob(
          title: 'Flutter Engineer',
          tags: ['flutter'],
          description: 'Build with Flutter.',
          publishedAt: old,
        ),
      );
      expect(s.score, 75);
      expect(s.matchedSkills, ['Flutter']);
      expect(s.excluded, isFalse);
    });

    test('each keyword counts once per field', () {
      final once =
          score(profile, makeJob(description: 'Flutter', publishedAt: old));
      final many = score(
          profile,
          makeJob(
              description: 'Flutter flutter FLUTTER.\nFlutter again',
              publishedAt: old));
      expect(once.score, 12.5); // 10 / 80
      expect(many.score, once.score);
    });

    test('caps at 100 and orders matched skills by weight then name', () {
      final s = score(
        profile,
        makeJob(
          title: 'Flutter Dart Firebase Kotlin',
          description: 'Flutter Dart Firebase Kotlin',
          publishedAt: old,
        ),
      );
      expect(s.score, 100);
      expect(s.matchedSkills, ['Flutter', 'Dart', 'Firebase', 'Kotlin']);
    });

    test('a phrase never spans two tags', () {
      const p = Profile(skills: [SkillKeyword('react native', 10)]);
      final split =
          score(p, makeJob(tags: ['react', 'native'], publishedAt: old));
      final whole = score(p, makeJob(tags: ['react native'], publishedAt: old));
      expect(split.matchedSkills, isEmpty);
      expect(whole.matchedSkills, ['react native']);
    });
  });

  test('no matches and empty profiles score 0', () {
    expect(score(profile, makeJob(title: 'Chef', publishedAt: old)).score, 0);
    expect(
        score(Profile.empty, makeJob(title: 'Flutter', publishedAt: fixedNow))
            .score,
        0);
  });

  group('negatives', () {
    const withNegatives = Profile(
      skills: [SkillKeyword('Flutter', 10)],
      negatives: [NegativeKeyword('PHP', 15), NegativeKeyword('on-site', 10)],
    );

    test('a negative in the title excludes the job', () {
      final s = score(withNegatives,
          makeJob(title: 'Flutter + PHP Developer', publishedAt: old));
      expect(s.excluded, isTrue);
      expect(s.score, 0);
      expect(s.matchedNegatives, ['PHP']);
      expect(s.summary, JobSummary.empty);
    });

    test('title exclusion can be turned off, then it is a penalty', () {
      final s = score(withNegatives.copyWith(excludeNegativeInTitle: false),
          makeJob(title: 'Flutter PHP Developer', publishedAt: old));
      // Flutter in title: 30 / 40 = 75, minus 15.
      expect(s.excluded, isFalse);
      expect(s.score, 60);
    });

    test('negatives in tags or description subtract their penalty once', () {
      final s = score(
        withNegatives,
        makeJob(
          title: 'Flutter Developer',
          tags: ['php'],
          description: 'Some PHP. More PHP. Strictly on-site.',
          publishedAt: old,
        ),
      );
      expect(s.score, 75 - 15 - 10);
      expect(s.matchedNegatives, ['PHP', 'on-site']);
    });

    test('score never goes below 0', () {
      const p = Profile(
          skills: [SkillKeyword('Flutter', 10)],
          negatives: [NegativeKeyword('php', 500)]);
      expect(
          score(p, makeJob(description: 'Flutter and php', publishedAt: old))
              .score,
          0);
    });

    test('negative penalties are clamped to be non-negative', () {
      const p = Profile(
          skills: [SkillKeyword('Flutter', 10)],
          negatives: [NegativeKeyword('php', -50)]);
      expect(
          score(p, makeJob(description: 'Flutter and php', publishedAt: old))
              .score,
          25);
    });
  });

  group('synonyms', () {
    const p = Profile(
      skills: [SkillKeyword('JavaScript', 8), SkillKeyword('k8s', 6)],
      synonyms: {'js': 'javascript', 'k8s': 'kubernetes', 'JS': 'JavaScript'},
    );

    test('a skill matches its aliases', () {
      final s =
          score(p, makeJob(title: 'Senior JS Engineer', publishedAt: old));
      expect(s.matchedSkills, ['JavaScript']);
    });

    test('a skill written as an alias matches the canonical term', () {
      final s = score(
          p, makeJob(description: 'We run Kubernetes.', publishedAt: old));
      expect(s.matchedSkills, ['k8s']);
    });

    test('ignores self-referencing and empty synonyms', () {
      const q = Profile(
          skills: [SkillKeyword('go', 5)],
          synonyms: {'go': 'go', 'the': 'golang'});
      expect(score(q, makeJob(title: 'Go dev', publishedAt: old)).matchedSkills,
          ['go']);
    });
  });

  group('multi-word phrases', () {
    const p = Profile(skills: [
      SkillKeyword('machine learning', 9),
      SkillKeyword('Ruby on Rails', 7),
    ]);

    test('match as contiguous phrases with inflections and stopwords', () {
      final s = score(
          p,
          makeJob(
              description: 'Machine-learning models served by Ruby on Rails.',
              publishedAt: old));
      expect(s.matchedSkills, ['machine learning', 'Ruby on Rails']);
    });

    test('do not match when the words are apart', () {
      final s = score(
          p,
          makeJob(
              description: 'Machine shop. Learning is fun.', publishedAt: old));
      expect(s.matchedSkills, isEmpty);
    });
  });

  test('duplicate skills keep the heaviest weight', () {
    const p =
        Profile(skills: [SkillKeyword('Dart', 2), SkillKeyword('dart', 8)]);
    final s = score(p, makeJob(title: 'Dart', publishedAt: old));
    expect(s.matchedSkills, ['dart']);
    expect(s.score, 75); // 8 × 3 / (8 × 4)
  });

  test('weights are clamped to 1..10 and blank keywords ignored', () {
    const p =
        Profile(skills: [SkillKeyword('Dart', 99), SkillKeyword('  ', 5)]);
    final s = score(p, makeJob(description: 'Dart', publishedAt: old));
    expect(s.score, 25); // 10 / 40
  });

  group('recency', () {
    final scorer = Scorer(profile);

    test('boost decays linearly from 10% to 0 over 14 days', () {
      expect(scorer.recencyBoost(fixedNow, fixedNow), closeTo(0.10, 1e-9));
      expect(
          scorer.recencyBoost(
              fixedNow.subtract(const Duration(days: 7)), fixedNow),
          closeTo(0.05, 1e-9));
      expect(
          scorer.recencyBoost(
              fixedNow.subtract(const Duration(days: 14)), fixedNow),
          0);
      expect(scorer.recencyBoost(old, fixedNow), 0);
      expect(scorer.recencyBoost(null, fixedNow), 0);
    });

    test('future dates get the full boost', () {
      expect(
          scorer.recencyBoost(fixedNow.add(const Duration(days: 2)), fixedNow),
          closeTo(0.10, 1e-9));
    });

    test('applies to the score', () {
      final today = score(
          profile, makeJob(description: 'Flutter', publishedAt: fixedNow));
      final week = score(
          profile,
          makeJob(
              description: 'Flutter',
              publishedAt: fixedNow.subtract(const Duration(days: 7))));
      expect(today.score, 13.8); // 12.5 × 1.10 = 13.75 → 13.8
      expect(week.score, 13.1); // 12.5 × 1.05 = 13.125 → 13.1
    });

    test('a zero window disables the boost', () {
      final s = Scorer(profile,
          config: const ScoringConfig(recencyWindow: Duration.zero));
      expect(s.recencyBoost(fixedNow, fixedNow), 0);
    });
  });

  group('location preference', () {
    test('remote-only excludes explicit on-site jobs but keeps unknown', () {
      const p = Profile(
          skills: [SkillKeyword('Flutter', 10)],
          location: LocationPreference(remoteOnly: true));
      expect(
          score(p, makeJob(title: 'Flutter', remote: false, publishedAt: old))
              .excluded,
          isTrue);
      expect(score(p, makeJob(title: 'Flutter', publishedAt: old)).excluded,
          isFalse);
      expect(
          score(p, makeJob(title: 'Flutter', remote: true, publishedAt: old))
              .excluded,
          isFalse);
    });

    test('matching locations get a boost', () {
      const p = Profile(
        skills: [SkillKeyword('Flutter', 10)],
        location: LocationPreference(locations: ['Europe', ' ', 'remote']),
      );
      final base = score(p,
          makeJob(description: 'Flutter', location: 'USA', publishedAt: old));
      final eu = score(
          p,
          makeJob(
              description: 'Flutter',
              location: 'Europe, UK',
              publishedAt: old));
      final remote = score(
          p, makeJob(description: 'Flutter', remote: true, publishedAt: old));
      expect(base.score, 25);
      expect(eu.score, 27.5);
      expect(remote.score, 27.5);
    });
  });

  group('scoreAll', () {
    test('ranks by score, then newest, then id; drops excluded by default', () {
      const p = Profile(
          skills: [SkillKeyword('Flutter', 10), SkillKeyword('Dart', 10)],
          negatives: [NegativeKeyword('php', 10)]);
      final a =
          makeJob(url: 'https://x.com/a', title: 'Dart', publishedAt: old);
      final b = makeJob(
          url: 'https://x.com/b', title: 'Flutter Dart', publishedAt: old);
      final c = makeJob(
          url: 'https://x.com/c',
          title: 'Dart',
          publishedAt: old.add(const Duration(hours: 1)));
      final d = makeJob(url: 'https://x.com/d', title: 'PHP Dart');
      final e = makeJob(url: 'https://x.com/e', title: 'Dart');

      final ranked = Scorer(p).scoreAll([a, b, c, d, e], now: fixedNow);
      expect(ranked, hasLength(4));
      expect(ranked.first.job, b);
      expect(ranked[1].job, c); // same score as a, newer
      expect(ranked[2].job, a);
      expect(ranked[3].job, e); // undated sorts after dated

      final all =
          Scorer(p).scoreAll([a, d], now: fixedNow, includeExcluded: true);
      expect(all, hasLength(2));
      expect(all.last.excluded, isTrue);
    });

    test('equal score and date tie-break on id', () {
      final x = makeJob(
          id: 'b', url: 'https://x.com/1', title: 'Flutter', publishedAt: old);
      final y = makeJob(
          id: 'a', url: 'https://x.com/2', title: 'Flutter', publishedAt: old);
      final ranked = Scorer(profile).scoreAll([x, y], now: fixedNow);
      expect(ranked.map((s) => s.job.id), ['a', 'b']);
    });
  });

  test('scoring is deterministic', () {
    final job = makeJob(
        title: 'Flutter',
        description: 'Dart and Firebase.',
        publishedAt: fixedNow);
    expect(score(profile, job), score(profile, job));
  });

  test('summary highlights matched skills', () {
    final s = score(
      profile,
      makeJob(
        title: 'Engineer',
        description:
            'We are a team. We like coffee. Our backend uses Firebase. '
            'The app is built in Flutter.',
        publishedAt: old,
      ),
    );
    expect(s.summary.lead, 'We are a team. We like coffee.');
    expect(s.summary.highlights,
        ['Our backend uses Firebase.', 'The app is built in Flutter.']);
  });
}
