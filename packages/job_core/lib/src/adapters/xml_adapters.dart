import 'package:meta/meta.dart';
import 'package:xml/xml.dart';

import '../dates.dart';
import '../models/job_item.dart';
import 'feed_adapter.dart';

/// One RSS `<item>` or Atom `<entry>`, reduced to the fields adapters need.
/// Element names are matched by local name, so namespace prefixes
/// (`content:encoded`, `dc:date`) don't matter.
@immutable
class FeedEntry {
  const FeedEntry({
    required this.title,
    required this.link,
    required this.html,
    required this.published,
    required this.categories,
    required this.author,
    required this.fields,
  });

  final String? title;
  final String? link;

  /// `content:encoded` / Atom `content` if present, else `description` /
  /// `summary`.
  final String? html;
  final DateTime? published;
  final List<String> categories;
  final String? author;

  /// Text of every direct child element by local name (first occurrence),
  /// for source-specific fields such as WWR's `<region>`.
  final Map<String, String> fields;
}

/// Generic RSS 2.0 / Atom 1.0 adapter (used for custom feeds). Subclasses
/// override [toJob] for source-specific mapping.
class RssAdapter extends FeedAdapter {
  const RssAdapter();

  @override
  FeedParseResult parse(String body,
      {required String sourceId, required DateTime fetchedAt}) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(body.trimLeft());
    } on XmlException catch (e) {
      throw FeedParseException('Invalid XML', e.message);
    }

    final root = doc.rootElement;
    final Iterable<XmlElement> nodes = switch (root.name.local) {
      'rss' ||
      'RDF' =>
        root.descendantElements.where((e) => e.name.local == 'item'),
      'feed' => _children(root, 'entry'),
      _ => throw FeedParseException(
          'Not an RSS or Atom feed (root <${root.name.qualified}>)'),
    };

    final items = <JobItem>[];
    var skipped = 0;
    for (final node in nodes) {
      final job =
          toJob(_entryOf(node), sourceId: sourceId, fetchedAt: fetchedAt);
      if (job == null) {
        skipped++;
      } else {
        items.add(job);
      }
    }
    return FeedParseResult(List.unmodifiable(items), skipped: skipped);
  }

  /// Maps an entry to a job. The default takes the company from a
  /// `<company>` element or the entry author, and tags from categories.
  @protected
  JobItem? toJob(FeedEntry entry,
          {required String sourceId, required DateTime fetchedAt}) =>
      buildJob(
        sourceId: sourceId,
        fetchedAt: fetchedAt,
        title: entry.title,
        url: entry.link,
        company: entry.fields['company'] ?? entry.author,
        location: entry.fields['location'] ?? entry.fields['region'],
        remote: asBool(entry.fields['remote']),
        tags: entry.categories,
        descriptionHtml: entry.html,
        publishedAt: entry.published,
      );

  static Iterable<XmlElement> _children(XmlElement e, String local) =>
      e.childElements.where((c) => c.name.local == local);

  static String? _text(XmlElement e, String local) {
    for (final c in _children(e, local)) {
      final t = c.innerText.trim();
      if (t.isNotEmpty) return t;
    }
    return null;
  }

  static FeedEntry _entryOf(XmlElement node) {
    final fields = <String, String>{};
    for (final c in node.childElements) {
      final text = c.innerText.trim();
      if (text.isNotEmpty) fields.putIfAbsent(c.name.local, () => text);
    }

    return FeedEntry(
      title: _text(node, 'title'),
      link: _linkOf(node),
      html: _text(node, 'encoded') ??
          _text(node, 'content') ??
          _text(node, 'description') ??
          _text(node, 'summary'),
      published: parseFeedDate(_text(node, 'pubDate') ??
          _text(node, 'published') ??
          _text(node, 'date') ??
          _text(node, 'updated')),
      categories: [
        for (final c in _children(node, 'category'))
          if ((c.getAttribute('term') ?? c.innerText).trim() case final t
              when t.isNotEmpty)
            t,
      ],
      author: _children(node, 'author')
              .map((a) => _text(a, 'name') ?? a.innerText.trim())
              .where((s) => s.isNotEmpty)
              .firstOrNull ??
          _text(node, 'creator'),
      fields: fields,
    );
  }

  /// RSS `<link>text</link>`, Atom `<link rel="alternate" href>` (or a link
  /// with no `rel`), falling back to a permalink `<guid>`.
  static String? _linkOf(XmlElement node) {
    String? fallback;
    for (final link in _children(node, 'link')) {
      final href = link.getAttribute('href');
      if (href == null) {
        final text = link.innerText.trim();
        if (text.isNotEmpty) return text;
        continue;
      }
      final rel = link.getAttribute('rel');
      if (rel == null || rel == 'alternate') return href;
      fallback ??= href;
    }
    final guid = _children(node, 'guid').firstOrNull;
    if (guid != null && guid.getAttribute('isPermaLink') != 'false') {
      final text = guid.innerText.trim();
      if (text.startsWith('http')) return text;
    }
    return fallback;
  }
}

/// We Work Remotely — `https://weworkremotely.com/remote-jobs.rss`.
///
/// Titles are `"Company: Job Title"`; `<region>` is the location; `<skills>`
/// (comma-separated) and `<category>` become tags. Every listing is remote.
class WeWorkRemotelyAdapter extends RssAdapter {
  const WeWorkRemotelyAdapter();

  @override
  JobItem? toJob(FeedEntry entry,
      {required String sourceId, required DateTime fetchedAt}) {
    final (company, title) = splitCompanyTitle(entry.title ?? '');
    return buildJob(
      sourceId: sourceId,
      fetchedAt: fetchedAt,
      title: title,
      url: entry.link,
      company: company,
      location: entry.fields['region'],
      remote: true,
      tags: [
        ...?entry.fields['skills']?.split(','),
        ...entry.categories,
      ],
      descriptionHtml: entry.html,
      publishedAt: entry.published,
    );
  }

  /// `"Acme: Senior Dev"` → `("Acme", "Senior Dev")`. Without a `": "`
  /// separator the whole string is the title.
  static (String, String) splitCompanyTitle(String raw) {
    final i = raw.indexOf(': ');
    if (i <= 0) return ('', raw);
    return (raw.substring(0, i), raw.substring(i + 2));
  }
}
