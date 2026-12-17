import 'package:job_core/job_core.dart';

/// Everything the popup needs from the browser. Implemented over `chrome.*`
/// in `platform/chrome_extension_api.dart`, and in memory by
/// `MemoryExtensionApi` (tests, and the demo shown outside an extension).
abstract interface class ExtensionApi implements KeyValueStore {
  /// Keys of `chrome.storage.local` whose value really changed (first-time
  /// writes and unchanged re-saves are filtered out).
  Stream<Set<String>> get storageChanges;

  /// Sends a command to the background worker. Never throws: a worker that
  /// can't be reached yields an error response.
  Future<WorkerResponse> send(WorkerRequest request);

  /// Opens [url] in a new tab.
  Future<void> openTab(String url);

  /// Whether the extension may fetch from [originPattern]
  /// (e.g. `https://example.com/*`).
  Future<bool> hasHostPermission(String originPattern);

  /// Asks the user for [originPattern]. Must run while handling a click.
  Future<bool> requestHostPermission(String originPattern);

  /// Saves [text] as a downloaded file called [filename].
  Future<void> downloadText(String filename, String text);
}
