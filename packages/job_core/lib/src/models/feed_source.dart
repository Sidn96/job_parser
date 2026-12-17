import 'package:meta/meta.dart';

import '../json_read.dart';

/// Which adapter parses a source's payload.
enum FeedKind {
  remotive,
  remoteOk,
  arbeitnow,
  weWorkRemotely,

  /// Generic RSS 2.0 or Atom.
  rss,

  /// Generic JSON: JSON Feed 1.x or an array of job-like objects.
  json,

  /// Sniff the payload: JSON if it starts with `{`/`[`, RSS/Atom otherwise.
  auto;

  static FeedKind parse(String? name) => FeedKind.values
      .firstWhere((k) => k.name == name, orElse: () => FeedKind.auto);
}

/// A configured feed.
@immutable
class FeedSource {
  const FeedSource({
    required this.id,
    required this.name,
    required this.url,
    required this.kind,
    this.enabled = true,
    this.builtIn = false,
  });

  factory FeedSource.fromJson(Map<String, Object?> json) => FeedSource(
        id: readString(json, 'id'),
        name: readString(json, 'name'),
        url: readString(json, 'url'),
        kind: FeedKind.parse(json['kind'] as String?),
        enabled: readBool(json, 'enabled', fallback: true),
        builtIn: readBool(json, 'builtIn'),
      );

  final String id;
  final String name;
  final String url;
  final FeedKind kind;
  final bool enabled;

  /// Built-in sources can be disabled but not deleted.
  final bool builtIn;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        'kind': kind.name,
        'enabled': enabled,
        'builtIn': builtIn,
      };

  FeedSource copyWith(
          {String? name, String? url, FeedKind? kind, bool? enabled}) =>
      FeedSource(
        id: id,
        name: name ?? this.name,
        url: url ?? this.url,
        kind: kind ?? this.kind,
        enabled: enabled ?? this.enabled,
        builtIn: builtIn,
      );

  @override
  bool operator ==(Object other) =>
      other is FeedSource &&
      other.id == id &&
      other.name == name &&
      other.url == url &&
      other.kind == kind &&
      other.enabled == enabled &&
      other.builtIn == builtIn;

  @override
  int get hashCode => Object.hash(id, name, url, kind, enabled, builtIn);

  @override
  String toString() => 'FeedSource($id, ${kind.name}, $url)';
}

/// The four built-in public feeds. Their hosts are the only
/// `host_permissions` in the manifest.
const List<FeedSource> defaultSources = [
  FeedSource(
    id: 'remotive',
    name: 'Remotive',
    url: 'https://remotive.com/api/remote-jobs',
    kind: FeedKind.remotive,
    builtIn: true,
  ),
  FeedSource(
    id: 'remoteok',
    name: 'RemoteOK',
    url: 'https://remoteok.com/api',
    kind: FeedKind.remoteOk,
    builtIn: true,
  ),
  FeedSource(
    id: 'arbeitnow',
    name: 'Arbeitnow',
    url: 'https://www.arbeitnow.com/api/job-board-api',
    kind: FeedKind.arbeitnow,
    builtIn: true,
  ),
  FeedSource(
    id: 'weworkremotely',
    name: 'We Work Remotely',
    url: 'https://weworkremotely.com/remote-jobs.rss',
    kind: FeedKind.weWorkRemotely,
    builtIn: true,
  ),
];
