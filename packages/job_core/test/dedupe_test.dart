import 'package:job_core/job_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('jobIdForUrl', () {
    test('is a 40-char SHA-1 hex digest', () {
      expect(
          jobIdForUrl('https://x.com/a'), matches(RegExp(r'^[0-9a-f]{40}$')));
    });

    test('is the same for URLs that canonicalize the same', () {
      expect(jobIdForUrl('https://X.com/a/?utm_source=rss#top'),
          jobIdForUrl('https://x.com/a'));
      expect(jobIdForUrl('https://x.com/a'),
          isNot(jobIdForUrl('https://x.com/b')));
    });
  });

  group('fuzzyKey', () {
    test('lowercases and removes punctuation', () {
      expect(fuzzyKey('Acme, Inc.', 'Sr. Flutter Dev!'),
          fuzzyKey('acme inc', 'sr flutter   dev'));
      expect(fuzzyKey('Acme, Inc.', 'Sr. Flutter Dev!'),
          'acme inc|sr flutter dev');
    });

    test('is null when company or title is empty', () {
      expect(fuzzyKey('', 'Engineer'), isNull);
      expect(fuzzyKey('Acme', '  ...'), isNull);
    });
  });

  group('dedupeJobs', () {
    final early = DateTime.utc(2026, 12, 1);
    final late = DateTime.utc(2026, 12, 10);

    test('merges same canonical URL, keeping the earliest publishedAt', () {
      final a =
          makeJob(url: 'https://x.com/a', sourceId: 's1', publishedAt: late);
      final b =
          makeJob(url: 'https://x.com/a', sourceId: 's2', publishedAt: early);
      expect(dedupeJobs([a, b]), [b]);
      expect(dedupeJobs([b, a]), [b]);
    });

    test('merges same company + title across different URLs', () {
      final a = makeJob(
          url: 'https://a.com/1',
          company: 'Acme Inc.',
          title: 'Flutter Dev',
          publishedAt: late);
      final b = makeJob(
          url: 'https://b.com/2',
          company: 'acme inc',
          title: 'flutter dev',
          publishedAt: early);
      expect(dedupeJobs([a, b]), [b]);
    });

    test('a known date beats an unknown one; ties keep the first seen', () {
      final undated = makeJob(url: 'https://x.com/a', sourceId: 'undated');
      final dated =
          makeJob(url: 'https://x.com/a', sourceId: 'dated', publishedAt: late);
      expect(dedupeJobs([undated, dated]).single.sourceId, 'dated');
      expect(dedupeJobs([dated, undated]).single.sourceId, 'dated');

      final first =
          makeJob(url: 'https://x.com/a', sourceId: 'first', publishedAt: late);
      final second = makeJob(
          url: 'https://x.com/a', sourceId: 'second', publishedAt: late);
      expect(dedupeJobs([first, second]).single.sourceId, 'first');
    });

    test('does not fuzzy-merge jobs without a company', () {
      final a = makeJob(url: 'https://a.com/1', company: '', title: 'Engineer');
      final b = makeJob(url: 'https://b.com/2', company: '', title: 'Engineer');
      expect(dedupeJobs([a, b]), hasLength(2));
    });

    test('chains: a third copy matching either key of a merged pair is caught',
        () {
      final a = makeJob(
          url: 'https://a.com/1',
          company: 'Acme',
          title: 'Dev',
          publishedAt: late);
      final b = makeJob(
          url: 'https://b.com/2',
          company: 'Acme',
          title: 'Dev',
          publishedAt: early);
      // Same URL as b but a different title: matches only through b's id.
      final c =
          makeJob(url: 'https://b.com/2', company: 'Other', title: 'Other');
      expect(dedupeJobs([a, b, c]), [b]);
    });

    test('preserves first-seen order of distinct jobs', () {
      final jobs = [
        for (var i = 0; i < 5; i++)
          makeJob(url: 'https://x.com/$i', title: 'Job $i'),
      ];
      expect(dedupeJobs(jobs), jobs);
    });
  });

  group('DedupeIndex', () {
    test('seeded with cached jobs, reports duplicates of new items', () {
      final cached =
          makeJob(url: 'https://x.com/a', title: 'Dev', company: 'Acme');
      final index = DedupeIndex([cached]);
      expect(index.length, 1);

      final sameUrl = makeJob(
          url: 'https://x.com/a?utm_campaign=z', title: 'X', company: 'Y');
      expect(index.duplicateOf(sameUrl), cached);
      expect(index.duplicateOf(makeJob(url: 'https://x.com/new')), isNull);

      expect(index.add(sameUrl), isFalse);
      expect(
          index.add(makeJob(url: 'https://x.com/new', title: 'New')), isTrue);
      expect(index.length, 2);
      expect(index.jobs, hasLength(2));
    });

    test('add returns true when an earlier copy replaces the kept one', () {
      final index = DedupeIndex();
      expect(
          index.add(makeJob(
              url: 'https://x.com/a', publishedAt: DateTime.utc(2026, 12, 9))),
          isTrue);
      final earlier = makeJob(
          url: 'https://x.com/a', publishedAt: DateTime.utc(2026, 12, 1));
      expect(index.add(earlier), isTrue);
      expect(index.jobs, [earlier]);
    });
  });
}
