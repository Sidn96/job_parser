/// Interfaces for the storage the worker and the popup share. Each runtime
/// supplies its own implementation (`chrome.storage.local`, or in-memory
/// fakes in tests).
library;

/// String key → string value storage (`chrome.storage.local`).
abstract interface class KeyValueStore {
  /// Values of the [keys] that exist; missing keys are absent from the map.
  Future<Map<String, String>> read(List<String> keys);

  /// Writes all [values] in one operation.
  Future<void> write(Map<String, String> values);
}

abstract interface class Logger {
  void info(String message);
  void error(String message, [Object? error, StackTrace? stackTrace]);
}
