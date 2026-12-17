import '../dates.dart';
import '../models/job_item.dart';
import '../models/salary.dart';
import '../salary_text.dart';
import 'feed_adapter.dart';

/// Shared loop for JSON adapters: maps each object in [entries] with
/// [toJob], counting non-objects and unusable entries as skipped.
FeedParseResult _collect(
  Iterable<Object?> entries,
  JobItem? Function(Map<String, Object?> entry) toJob,
) {
  final items = <JobItem>[];
  var skipped = 0;
  for (final entry in entries) {
    final job = entry is Map<String, Object?> ? toJob(entry) : null;
    if (job == null) {
      skipped++;
    } else {
      items.add(job);
    }
  }
  return FeedParseResult(List.unmodifiable(items), skipped: skipped);
}

Map<String, Object?> _expectObject(Object? decoded, String source) {
  if (decoded is Map<String, Object?>) return decoded;
  throw FeedParseException('$source: expected a JSON object');
}

List<Object?> _expectList(Object? value, String what) {
  if (value is List<Object?>) return value;
  throw FeedParseException('$what: expected a JSON array');
}

/// Remotive — `https://remotive.com/api/remote-jobs`.
///
/// `{"jobs": [{id, url, title, company_name, category, tags, job_type,
/// publication_date, candidate_required_location, description}]}`.
/// Every listing is remote; `category` is added as a tag.
class RemotiveAdapter extends FeedAdapter {
  const RemotiveAdapter();

  @override
  FeedParseResult parse(String body,
      {required String sourceId, required DateTime fetchedAt}) {
    final root = _expectObject(decodeJson(body), 'Remotive');
    return _collect(
      _expectList(root['jobs'], 'Remotive "jobs"'),
      (e) => buildJob(
        sourceId: sourceId,
        fetchedAt: fetchedAt,
        title: asString(e['title']),
        url: asString(e['url']),
        company: asString(e['company_name']),
        location: asString(e['candidate_required_location']),
        remote: true,
        tags: [
          ...asTags(e['tags']),
          if (asString(e['category']) case final category?) category,
        ],
        descriptionHtml: asString(e['description']),
        publishedAt: parseFeedDate(e['publication_date']),
        salary: parseSalaryText(asString(e['salary'])),
      ),
    );
  }
}

/// RemoteOK — `https://remoteok.com/api`.
///
/// A JSON array whose first element is a legal notice (`{legal, ...}`), then
/// `{id, epoch, date, company, position, tags, description, location, url}`.
/// The notice is skipped without counting as a skipped job.
class RemoteOkAdapter extends FeedAdapter {
  const RemoteOkAdapter();

  @override
  FeedParseResult parse(String body,
      {required String sourceId, required DateTime fetchedAt}) {
    final entries = _expectList(decodeJson(body), 'RemoteOK');
    final jobs = entries.where((e) => !(e is Map<String, Object?> &&
        e.containsKey('legal') &&
        e['position'] == null));
    return _collect(
      jobs,
      (e) => buildJob(
        sourceId: sourceId,
        fetchedAt: fetchedAt,
        title: asString(e['position']),
        url: pickString(e, const ['url', 'apply_url']),
        company: asString(e['company']),
        location: asString(e['location']),
        remote: true,
        tags: asTags(e['tags']),
        descriptionHtml: asString(e['description']),
        publishedAt: parseFeedDate(e['date']) ?? parseFeedDate(e['epoch']),
        // RemoteOK publishes yearly USD bounds; 0 means "not given".
        salary: Salary.of(
          currency: 'USD',
          min: e['salary_min'] is num ? e['salary_min']! as num : null,
          max: e['salary_max'] is num ? e['salary_max']! as num : null,
        ),
      ),
    );
  }
}

/// Arbeitnow — `https://www.arbeitnow.com/api/job-board-api`.
///
/// `{"data": [{slug, company_name, title, description, remote, url, tags,
/// job_types, location, created_at}]}` with `created_at` in epoch seconds.
class ArbeitnowAdapter extends FeedAdapter {
  const ArbeitnowAdapter();

  @override
  FeedParseResult parse(String body,
      {required String sourceId, required DateTime fetchedAt}) {
    final root = _expectObject(decodeJson(body), 'Arbeitnow');
    return _collect(
      _expectList(root['data'], 'Arbeitnow "data"'),
      (e) => buildJob(
        sourceId: sourceId,
        fetchedAt: fetchedAt,
        title: asString(e['title']),
        url: asString(e['url']),
        company: asString(e['company_name']),
        location: asString(e['location']),
        remote: asBool(e['remote']),
        tags: asTags(e['tags']),
        descriptionHtml: asString(e['description']),
        publishedAt: parseFeedDate(e['created_at']),
      ),
    );
  }
}

/// Custom JSON feeds: JSON Feed 1.x (`{"items": [...]}`) or any array of
/// job-like objects, either at the top level or under one of [listKeys].
/// Fields are found by trying common key names in order.
class GenericJsonAdapter extends FeedAdapter {
  const GenericJsonAdapter();

  static const listKeys = ['items', 'jobs', 'data', 'results', 'listings'];
  static const titleKeys = ['title', 'position', 'job_title', 'name'];
  static const urlKeys = [
    'url',
    'link',
    'apply_url',
    'job_url',
    'external_url'
  ];
  static const companyKeys = [
    'company',
    'company_name',
    'companyName',
    'organization',
    'employer',
  ];
  static const locationKeys = [
    'location',
    'candidate_required_location',
    'region',
    'city',
  ];
  static const descriptionKeys = [
    'content_html',
    'description',
    'content_text',
    'content',
    'body',
    'summary',
  ];
  static const dateKeys = [
    'date_published',
    'publication_date',
    'published_at',
    'publishedAt',
    'created_at',
    'date',
    'pubDate',
    'epoch',
  ];
  static const tagKeys = ['tags', 'skills', 'categories', 'keywords'];

  @override
  FeedParseResult parse(String body,
      {required String sourceId, required DateTime fetchedAt}) {
    final decoded = decodeJson(body);
    final List<Object?> entries;
    if (decoded is List<Object?>) {
      entries = decoded;
    } else if (decoded is Map<String, Object?>) {
      final key = listKeys.firstWhere((k) => decoded[k] is List,
          orElse: () => throw FeedParseException(
              'JSON feed: no job array under ${listKeys.join('/')}'));
      entries = decoded[key]! as List<Object?>;
    } else {
      throw FeedParseException('JSON feed: expected an object or array');
    }

    return _collect(entries, (e) {
      final company = pickString(e, companyKeys) ?? _authorName(e);
      return buildJob(
        sourceId: sourceId,
        fetchedAt: fetchedAt,
        title: pickString(e, titleKeys),
        url: pickString(e, urlKeys),
        company: company,
        location: pickString(e, locationKeys),
        remote: asBool(e['remote']),
        tags: asTags(pickValue(e, tagKeys)),
        descriptionHtml: pickString(e, descriptionKeys),
        publishedAt: parseFeedDate(pickValue(e, dateKeys)),
        salary: _salary(e),
      );
    });
  }

  static const salaryKeys = ['salary', 'compensation', 'salary_range', 'pay'];

  /// `salary_min`/`salary_max` numbers, a salary string, or a
  /// `{min, max, currency}` object.
  static Salary? _salary(Map<String, Object?> e) {
    final currency = asString(e['salary_currency'] ?? e['currency']) ?? 'USD';
    if (e['salary_min'] is num || e['salary_max'] is num) {
      return Salary.of(
        currency: currency,
        min: e['salary_min'] is num ? e['salary_min']! as num : null,
        max: e['salary_max'] is num ? e['salary_max']! as num : null,
      );
    }
    final value = pickValue(e, salaryKeys);
    if (value is Map<String, Object?>) {
      final min = value['min'] ?? value['minimum'];
      final max = value['max'] ?? value['maximum'];
      return Salary.of(
        currency: asString(value['currency']) ?? currency,
        min: min is num ? min : null,
        max: max is num ? max : null,
      );
    }
    return parseSalaryText(asString(value), defaultCurrency: currency);
  }

  /// JSON Feed `authors: [{name}]` (1.1) or `author: {name}` (1.0).
  static String? _authorName(Map<String, Object?> e) {
    final authors = e['authors'];
    final first =
        authors is List && authors.isNotEmpty ? authors.first : e['author'];
    return first is Map<String, Object?> ? asString(first['name']) : null;
  }
}
