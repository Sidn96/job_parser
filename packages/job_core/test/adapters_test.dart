import 'package:job_core/job_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

FeedParseResult run(FeedAdapter adapter, String body,
        {String sourceId = 'src'}) =>
    adapter.parse(body, sourceId: sourceId, fetchedAt: fixedNow);

void main() {
  group('RemotiveAdapter', () {
    final result = run(const RemotiveAdapter(), fixture('remotive.json'),
        sourceId: 'remotive');

    test('maps jobs and skips entries without a URL', () {
      expect(result.items, hasLength(2));
      expect(result.skipped, 1);
    });

    test('normalizes every field', () {
      final job = result.items.first;
      expect(job.sourceId, 'remotive');
      expect(job.title, 'Senior Flutter Engineer');
      expect(job.company, 'Acme & Sons');
      expect(job.location, 'Europe, UK');
      expect(job.remote, isTrue);
      expect(job.tags, ['flutter', 'dart', 'firebase', 'software development']);
      expect(job.url,
          'https://remotive.com/remote-jobs/software-development/senior-flutter-engineer-2069746');
      expect(job.id, jobIdForUrl(job.url));
      expect(job.descriptionText,
          'We build mobile apps with Flutter and Dart.\nShip features weekly\nOwn CI/CD pipelines');
      expect(job.publishedAt, DateTime.utc(2026, 12, 14, 20, 34, 41));
      expect(job.fetchedAt, fixedNow);
    });

    test('rejects payloads of the wrong shape', () {
      expect(() => run(const RemotiveAdapter(), '[]'),
          throwsA(isA<FeedParseException>()));
      expect(() => run(const RemotiveAdapter(), '{"jobs": 3}'),
          throwsA(isA<FeedParseException>()));
      expect(
          () => run(const RemotiveAdapter(), '{not json'),
          throwsA(isA<FeedParseException>().having(
              (e) => e.toString(), 'message', contains('Invalid JSON'))));
    });
  });

  group('RemoteOkAdapter', () {
    final result = run(const RemoteOkAdapter(), fixture('remoteok.json'));

    test('skips the legal notice silently and counts non-objects as skipped',
        () {
      expect(result.items.map((j) => j.title),
          ['Senior Dart Developer', 'PHP Developer']);
      expect(result.skipped, 1);
    });

    test('repairs mojibake and canonicalizes the URL', () {
      final job = result.items.first;
      expect(job.descriptionText,
          'The Dart Developer builds our server. We’re remote-first.');
      expect(job.url,
          'https://remoteok.com/remote-jobs/remote-senior-dart-developer-globex-1139005');
      expect(job.company, 'Globex');
      expect(job.location, 'Worldwide');
      expect(job.remote, isTrue);
      expect(job.tags, ['dart', 'flutter', 'backend']);
      expect(job.publishedAt, DateTime.utc(2026, 12, 15, 13, 20, 14));
    });

    test(
        'falls back to epoch when date is missing and decodes double-escaped HTML',
        () {
      final job = result.items[1];
      expect(job.publishedAt,
          DateTime.fromMillisecondsSinceEpoch(1797254414000, isUtc: true));
      expect(job.descriptionText, 'Legacy PHP & Laravel.');
      expect(job.location, '');
    });

    test('rejects a non-array payload', () {
      expect(() => run(const RemoteOkAdapter(), '{}'),
          throwsA(isA<FeedParseException>()));
    });
  });

  group('ArbeitnowAdapter', () {
    final result = run(const ArbeitnowAdapter(), fixture('arbeitnow.json'));

    test('maps remote flag, epoch dates and drops URL fragments', () {
      expect(result.items, hasLength(2));
      final flutter = result.items.first;
      expect(flutter.title, 'Flutter Entwickler (m/w/d)');
      expect(flutter.remote, isTrue);
      expect(flutter.location, 'Berlin');
      expect(flutter.tags, ['software development', 'mobile']);
      expect(flutter.descriptionText,
          'Du entwickelst Apps mit Flutter.\nRemote möglich.');
      expect(flutter.publishedAt,
          DateTime.fromMillisecondsSinceEpoch(1797418852000, isUtc: true));

      final seo = result.items[1];
      expect(seo.remote, isFalse);
      expect(seo.url, isNot(contains('#')));
    });

    test('rejects a payload without data', () {
      expect(() => run(const ArbeitnowAdapter(), '{"links": {}}'),
          throwsA(isA<FeedParseException>()));
    });
  });

  group('WeWorkRemotelyAdapter', () {
    final result =
        run(const WeWorkRemotelyAdapter(), fixture('weworkremotely.rss'));

    test('splits "Company: Title" and maps WWR fields', () {
      final job = result.items.first;
      expect(job.company, 'Hooli');
      expect(job.title, 'Senior Mobile Engineer (Flutter)');
      expect(job.location, 'Anywhere in the World');
      expect(job.remote, isTrue);
      expect(job.tags, ['flutter', 'dart', 'ios', 'programming']);
      expect(job.url,
          'https://weworkremotely.com/remote-jobs/hooli-senior-mobile-engineer-flutter');
      expect(job.publishedAt, DateTime.utc(2026, 12, 16, 9, 40));
      expect(job.descriptionText,
          'Headquarters: Palo Alto\nWe are hiring a mobile engineer to lead our Flutter app. You will mentor engineers.');
    });

    test(
        'uses a permalink guid when <link> is missing; skips entries without any',
        () {
      expect(result.items, hasLength(2));
      final second = result.items[1];
      expect(second.company, '');
      expect(second.title, 'No company separator here');
      expect(
          second.url, 'https://weworkremotely.com/remote-jobs/design-things');
      expect(second.descriptionText, 'Design things.');
      expect(second.publishedAt, DateTime.utc(2026, 12, 15, 10));
      expect(result.skipped, 1);
    });

    test('splitCompanyTitle', () {
      expect(WeWorkRemotelyAdapter.splitCompanyTitle('A: B: C'), ('A', 'B: C'));
      expect(WeWorkRemotelyAdapter.splitCompanyTitle(': B'), ('', ': B'));
      expect(WeWorkRemotelyAdapter.splitCompanyTitle('Plain'), ('', 'Plain'));
    });
  });

  group('RssAdapter', () {
    test('parses Atom: alternate link, author, categories, html summary', () {
      final result = run(const RssAdapter(), fixture('atom.xml'));
      expect(result.items, hasLength(2));
      final job = result.items.first;
      expect(job.title, 'Backend Engineer & SRE');
      expect(job.url, 'https://jobs.example.com/jobs/1');
      expect(job.company, 'Example Corp');
      expect(job.tags, ['go', 'kubernetes']);
      expect(job.descriptionText, 'Run k8s clusters.');
      expect(job.publishedAt, DateTime.utc(2026, 12, 10, 12));
      expect(job.remote, isNull);
    });

    test(
        'Atom: falls back to a non-alternate link, prefers content, uses updated',
        () {
      final job = run(const RssAdapter(), fixture('atom.xml')).items[1];
      expect(job.url, 'https://jobs.example.com/jobs/2');
      expect(job.descriptionText, 'Content wins over summary.');
      expect(job.publishedAt, DateTime.utc(2026, 12, 9, 10));
    });

    test('generic RSS keeps the full title and reads region/categories', () {
      final job =
          run(const RssAdapter(), fixture('weworkremotely.rss')).items.first;
      expect(job.title, 'Hooli: Senior Mobile Engineer (Flutter)');
      expect(job.location, 'Anywhere in the World');
      expect(job.tags, ['programming']);
    });

    test('reads content:encoded, dc:creator and RDF feeds', () {
      const rdf = '''<?xml version="1.0"?>
<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"
         xmlns="http://purl.org/rss/1.0/"
         xmlns:dc="http://purl.org/dc/elements/1.1/"
         xmlns:content="http://purl.org/rss/1.0/modules/content/">
  <item>
    <title>Go Developer</title>
    <link>https://rdf.example.com/1</link>
    <description>short</description>
    <content:encoded><![CDATA[<p>Full body</p>]]></content:encoded>
    <dc:creator>RDF Co</dc:creator>
    <dc:date>2026-12-01</dc:date>
  </item>
</rdf:RDF>''';
      final job = run(const RssAdapter(), rdf).items.single;
      expect(job.descriptionText, 'Full body');
      expect(job.company, 'RDF Co');
      expect(job.publishedAt, DateTime.utc(2026, 12, 1));
    });

    test('rejects invalid XML and non-feed documents', () {
      expect(() => run(const RssAdapter(), '<rss><channel>'),
          throwsA(isA<FeedParseException>()));
      expect(
          () => run(const RssAdapter(), '<html><body/></html>'),
          throwsA(isA<FeedParseException>()
              .having((e) => e.message, 'message', contains('<html>'))));
    });

    test('drops javascript: links from hostile feeds', () {
      const rss = '<rss><channel><item><title>Evil</title>'
          '<link>javascript:alert(1)</link></item></channel></rss>';
      final result = run(const RssAdapter(), rss);
      expect(result.items, isEmpty);
      expect(result.skipped, 1);
    });
  });

  group('GenericJsonAdapter', () {
    test('parses JSON Feed 1.1 and 1.0 authors', () {
      final result = run(const GenericJsonAdapter(), fixture('jsonfeed.json'));
      expect(result.items, hasLength(2));
      expect(result.skipped, 1);
      final job = result.items.first;
      expect(job.title, 'React Native Developer');
      expect(job.company, 'Custom Co');
      expect(job.url, 'https://custom.example.org/jobs/1');
      expect(job.tags, ['react native', 'typescript']);
      expect(job.descriptionText, 'React Native and TypeScript.');
      expect(job.publishedAt, DateTime.utc(2026, 12, 12, 14));
      expect(result.items[1].company, 'Old Co');
      expect(result.items[1].descriptionText, 'Plain text body.');
    });

    test('parses a bare array with alternative key names', () {
      final job = run(const GenericJsonAdapter(), fixture('generic_array.json'))
          .items
          .single;
      expect(job.title, 'ML Engineer');
      expect(job.company, 'Deep Co');
      expect(job.url, 'https://deep.example.net/careers/ml?team=ai');
      expect(job.location, 'Remote - US');
      expect(job.remote, isTrue);
      expect(job.tags, ['python', 'machine learning', 'pytorch']);
      expect(job.publishedAt,
          DateTime.fromMillisecondsSinceEpoch(1797300000000, isUtc: true));
    });

    test('finds the job array under common keys and accepts tag objects', () {
      const body = '{"results": [{"name": "Dev", "url": "https://x.io/1", '
          '"categories": [{"name": "Rust"}, "Go", 7, {"x": 1}], "remote": 0}]}';
      final job = run(const GenericJsonAdapter(), body).items.single;
      expect(job.title, 'Dev');
      expect(job.tags, ['rust', 'go', '7']);
      expect(job.remote, isFalse);
    });

    test('rejects payloads without a job array', () {
      expect(() => run(const GenericJsonAdapter(), '{"foo": 1}'),
          throwsA(isA<FeedParseException>()));
      expect(() => run(const GenericJsonAdapter(), '"text"'),
          throwsA(isA<FeedParseException>()));
    });
  });

  group('registry', () {
    test('every FeedKind has an adapter', () {
      expect(adapterFor(FeedKind.remotive), isA<RemotiveAdapter>());
      expect(adapterFor(FeedKind.remoteOk), isA<RemoteOkAdapter>());
      expect(adapterFor(FeedKind.arbeitnow), isA<ArbeitnowAdapter>());
      expect(adapterFor(FeedKind.weWorkRemotely), isA<WeWorkRemotelyAdapter>());
      expect(adapterFor(FeedKind.rss), isA<RssAdapter>());
      expect(adapterFor(FeedKind.json), isA<GenericJsonAdapter>());
      expect(adapterFor(FeedKind.auto), isA<AutoAdapter>());
    });

    test('AutoAdapter sniffs JSON vs XML', () {
      expect(run(const AutoAdapter(), '  ${fixture('jsonfeed.json')}').items,
          hasLength(2));
      expect(run(const AutoAdapter(), fixture('generic_array.json')).items,
          hasLength(1));
      expect(run(const AutoAdapter(), fixture('atom.xml')).items, hasLength(2));
    });

    test('parseFeed uses the source id and kind', () {
      final source =
          defaultSources.firstWhere((s) => s.kind == FeedKind.remotive);
      final result =
          parseFeed(source, fixture('remotive.json'), fetchedAt: fixedNow);
      expect(result.items.every((j) => j.sourceId == 'remotive'), isTrue);
    });
  });
}
