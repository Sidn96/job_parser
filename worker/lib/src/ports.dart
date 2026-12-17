/// Interfaces between the worker's logic and the browser. Chrome-backed
/// implementations live in `platform/`; tests use in-memory fakes.
library;

export 'package:job_core/job_core.dart' show KeyValueStore, Logger;

/// `chrome.alarms`.
abstract interface class AlarmScheduler {
  /// Period in minutes of the alarm called [name], or `null` if none exists.
  Future<double?> periodOf(String name);

  /// Creates or replaces [name], first firing after [periodMinutes] and then
  /// every [periodMinutes].
  Future<void> schedule(String name, {required int periodMinutes});

  /// Creates or replaces [name] to fire once after [delayMinutes]. Chrome
  /// enforces a minimum of 0.5 minutes.
  Future<void> scheduleOnce(String name, {required double delayMinutes});
}

/// The toolbar badge.
abstract interface class BadgeView {
  Future<void> show(String text, {required String color});
}

/// A failed fetch, with a message fit for the popup's error list.
class FetchException implements Exception {
  FetchException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Downloads a feed body. Throws [FetchException] on HTTP errors, network
/// errors or when [timeout] elapses.
abstract interface class FeedFetcher {
  Future<String> fetch(String url, {required Duration timeout});
}

/// Optional host permissions granted at runtime for custom feeds.
abstract interface class HostPermissions {
  Future<bool> has(String url);
}

typedef Clock = DateTime Function();
