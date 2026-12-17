/// Popup → worker messages over `chrome.runtime.sendMessage`. Both request
/// and response travel as JSON strings.
library;

import 'dart:convert';

import 'package:meta/meta.dart';

import '../json_read.dart';

enum WorkerCommand {
  /// Fetch all enabled sources now.
  refreshNow,

  /// Mark [WorkerRequest.ids] as seen; no ids means every cached job (sent
  /// when the popup opens, which clears the badge).
  markSeen,

  /// Mark [WorkerRequest.ids] as applied (also marks them seen).
  markApplied,

  /// Remove [WorkerRequest.ids] from the cache for good.
  dismiss,

  /// Set saved to [WorkerRequest.saved] for [WorkerRequest.ids].
  setSaved,
}

@immutable
class WorkerRequest {
  const WorkerRequest(this.command, {this.ids = const [], this.saved});

  /// Parses a message; returns `null` for anything that is not a well-formed
  /// request (messages from other extension code are ignored, not crashed on).
  static WorkerRequest? tryDecode(Object? message) {
    if (message is! String) return null;
    final Object? json;
    try {
      json = jsonDecode(message);
    } on FormatException {
      return null;
    }
    if (json is! Map<String, Object?>) return null;
    final name = json['type'];
    final command =
        WorkerCommand.values.where((c) => c.name == name).firstOrNull;
    if (command == null) return null;
    return WorkerRequest(
      command,
      ids: readStringList(json, 'ids'),
      saved: json['saved'] as bool?,
    );
  }

  final WorkerCommand command;
  final List<String> ids;
  final bool? saved;

  String encode() => jsonEncode({
        'type': command.name,
        if (ids.isNotEmpty) 'ids': ids,
        if (saved != null) 'saved': saved,
      });

  @override
  String toString() => 'WorkerRequest(${command.name}, $ids)';
}

@immutable
class WorkerResponse {
  const WorkerResponse.ok({this.newJobs = 0, this.failedSources = const []})
      : ok = true,
        error = null;

  const WorkerResponse.error(String this.error)
      : ok = false,
        newJobs = 0,
        failedSources = const [];

  static WorkerResponse decode(Object? message) {
    if (message is! String) {
      return const WorkerResponse.error('No response from background worker');
    }
    try {
      final json = jsonDecode(message);
      if (json is Map<String, Object?>) {
        return readBool(json, 'ok')
            ? WorkerResponse.ok(
                newJobs: readInt(json, 'newJobs'),
                failedSources: readStringList(json, 'failedSources'),
              )
            : WorkerResponse.error(
                readString(json, 'error', fallback: 'Unknown error'));
      }
    } on FormatException {
      // Falls through to the malformed-response error below.
    }
    return const WorkerResponse.error('Malformed response from worker');
  }

  final bool ok;
  final String? error;

  /// For `refreshNow`: jobs added to the cache.
  final int newJobs;

  /// For `refreshNow`: ids of sources whose fetch failed.
  final List<String> failedSources;

  String encode() => jsonEncode(ok
      ? {'ok': true, 'newJobs': newJobs, 'failedSources': failedSources}
      : {'ok': false, 'error': error});
}
