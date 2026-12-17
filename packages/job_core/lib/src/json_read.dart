/// Small, strict helpers for reading our own persisted JSON (models'
/// `fromJson`). Feed payloads use the lenient helpers in `adapters/`.
library;

String readString(Map<String, Object?> json, String key,
    {String fallback = ''}) {
  final value = json[key];
  return value is String ? value : fallback;
}

int readInt(Map<String, Object?> json, String key, {int fallback = 0}) {
  final value = json[key];
  return value is num ? value.toInt() : fallback;
}

double readDouble(Map<String, Object?> json, String key,
    {double fallback = 0}) {
  final value = json[key];
  return value is num ? value.toDouble() : fallback;
}

bool readBool(Map<String, Object?> json, String key, {bool fallback = false}) {
  final value = json[key];
  return value is bool ? value : fallback;
}

List<String> readStringList(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! List) return const [];
  return List.unmodifiable(value.whereType<String>());
}

List<Map<String, Object?>> readObjectList(
    Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! List) return const [];
  return value.whereType<Map<String, Object?>>().toList(growable: false);
}

DateTime? readDateTime(Map<String, Object?> json, String key) {
  final value = json[key];
  return value is String ? DateTime.tryParse(value)?.toUtc() : null;
}
