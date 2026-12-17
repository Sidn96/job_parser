import '../models/feed_source.dart';
import 'feed_adapter.dart';
import 'json_adapters.dart';
import 'xml_adapters.dart';

/// Picks JSON or XML parsing by sniffing the first non-whitespace character.
class AutoAdapter extends FeedAdapter {
  const AutoAdapter();

  @override
  FeedParseResult parse(String body,
      {required String sourceId, required DateTime fetchedAt}) {
    final start = body.trimLeft();
    final FeedAdapter delegate = start.startsWith('{') || start.startsWith('[')
        ? const GenericJsonAdapter()
        : const RssAdapter();
    return delegate.parse(body, sourceId: sourceId, fetchedAt: fetchedAt);
  }
}

/// The adapter for a source's [FeedKind].
FeedAdapter adapterFor(FeedKind kind) => switch (kind) {
      FeedKind.remotive => const RemotiveAdapter(),
      FeedKind.remoteOk => const RemoteOkAdapter(),
      FeedKind.arbeitnow => const ArbeitnowAdapter(),
      FeedKind.weWorkRemotely => const WeWorkRemotelyAdapter(),
      FeedKind.rss => const RssAdapter(),
      FeedKind.json => const GenericJsonAdapter(),
      FeedKind.auto => const AutoAdapter(),
    };

/// Parses [body] fetched from [source].
FeedParseResult parseFeed(FeedSource source, String body,
        {required DateTime fetchedAt}) =>
    adapterFor(source.kind)
        .parse(body, sourceId: source.id, fetchedAt: fetchedAt);
