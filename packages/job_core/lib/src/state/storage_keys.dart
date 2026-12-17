/// `chrome.storage.local` layout shared by the worker and the popup.
///
/// Every value is a JSON **string** (not a structured object): it survives
/// the JS ↔ Dart boundary without `dartify` number/map quirks and both sides
/// decode it with the same `fromJson`.
///
/// Ownership, to avoid lost updates between contexts:
/// * popup writes `profile`, `sources`, `settings`;
/// * worker writes `jobs`, `seen`, `meta`, `rates` (the popup changes jobs only by
///   sending a `WorkerRequest`).
library;

/// Current storage schema version, stored in [StorageKeys.meta].
const int storageSchemaVersion = 1;

abstract final class StorageKeys {
  static const String prefix = 'v1.';

  /// `List<CachedJob>`, ranked.
  static const String jobs = '${prefix}jobs';

  /// `Profile`.
  static const String profile = '${prefix}profile';

  /// `List<FeedSource>`.
  static const String sources = '${prefix}sources';

  /// `SeenIds`: every job id met in a feed, with when it was last met.
  static const String seen = '${prefix}seen';

  /// `RadarMeta`: schema version, per-source status, refresh state.
  static const String meta = '${prefix}meta';

  /// `RadarSettings`: threshold, fetch interval, salary currency.
  static const String settings = '${prefix}settings';

  /// `ExchangeRates`: daily reference rates for salary conversion.
  static const String rates = '${prefix}rates';

  static const List<String> all = [
    jobs,
    profile,
    sources,
    seen,
    meta,
    settings,
    rates,
  ];
}
