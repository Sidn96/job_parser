import 'dart:async';
import 'dart:convert';

import 'package:job_core/job_core.dart';

import 'extension_api.dart';

typedef WorkerResponder = Future<WorkerResponse> Function(
    WorkerRequest request, MemoryExtensionApi api);

/// In-memory [ExtensionApi]: used by tests, and as a demo backend when the
/// app runs outside an extension (`flutter run -d chrome`).
///
/// Worker commands are handled by [responder]; the default applies
/// `markSeen`/`markApplied`/`setSaved`/`dismiss` to the stored jobs like the
/// real worker does, and answers `refreshNow` with no new jobs.
class MemoryExtensionApi implements ExtensionApi {
  MemoryExtensionApi({
    Map<String, String>? data,
    WorkerResponder? responder,
    this.grantPermissions = true,
    DateTime Function()? clock,
    this.onOpenTab,
  })  : data = data ?? {},
        _clock = clock ?? DateTime.now,
        responder = responder ?? simulateWorker;

  final Map<String, String> data;
  final DateTime Function() _clock;
  WorkerResponder responder;
  bool grantPermissions;

  final List<WorkerRequest> sent = [];
  final List<String> openedTabs = [];
  final Set<String> grantedOrigins = {};
  final Map<String, String> downloads = {};

  final _changes = StreamController<Set<String>>.broadcast();

  @override
  Stream<Set<String>> get storageChanges => _changes.stream;

  @override
  Future<Map<String, String>> read(List<String> keys) async => {
        for (final k in keys)
          if (data[k] case final v?) k: v,
      };

  @override
  Future<void> write(Map<String, String> values) async {
    final changed = {
      for (final e in values.entries)
        if (data.containsKey(e.key) && data[e.key] != e.value) e.key,
    };
    data.addAll(values);
    if (changed.isNotEmpty) _changes.add(changed);
  }

  /// Simulates a write by the worker (e.g. a background refresh).
  Future<void> externalWrite(Map<String, String> values) => write(values);

  @override
  Future<WorkerResponse> send(WorkerRequest request) async {
    sent.add(request);
    return responder(request, this);
  }

  @override
  Future<void> openTab(String url) async {
    openedTabs.add(url);
    onOpenTab?.call(url);
  }

  /// Opens links for real in the demo (a browser tab); tests leave it null.
  final void Function(String url)? onOpenTab;

  @override
  Future<bool> hasHostPermission(String originPattern) async =>
      grantedOrigins.contains(originPattern);

  @override
  Future<bool> requestHostPermission(String originPattern) async {
    if (grantPermissions) grantedOrigins.add(originPattern);
    return grantPermissions;
  }

  @override
  Future<void> downloadText(String filename, String text) async =>
      downloads[filename] = text;

  List<CachedJob> get jobs => [
        for (final j in (jsonDecode(data[StorageKeys.jobs] ?? '[]') as List))
          CachedJob.fromJson(j as Map<String, Object?>),
      ];

  set jobs(List<CachedJob> jobs) =>
      data[StorageKeys.jobs] = jsonEncode([for (final j in jobs) j.toJson()]);

  Future<void> dispose() => _changes.close();

  /// Default responder: mirrors the worker's job-state commands.
  static Future<WorkerResponse> simulateWorker(
      WorkerRequest request, MemoryExtensionApi api) async {
    final ids = request.ids.toSet();
    List<CachedJob> update(CachedJob Function(CachedJob) f,
            {bool all = false}) =>
        [for (final j in api.jobs) all || ids.contains(j.id) ? f(j) : j];
    final List<CachedJob> next;
    switch (request.command) {
      case WorkerCommand.refreshNow:
        return const WorkerResponse.ok();
      case WorkerCommand.markSeen:
        next = update((j) => j.copyWith(seen: true), all: ids.isEmpty);
      case WorkerCommand.markApplied:
        next = update((j) =>
            j.copyWith(seen: true, appliedAt: j.appliedAt ?? api._clock()));
      case WorkerCommand.setSaved:
        next = update((j) => j.copyWith(saved: request.saved));
      case WorkerCommand.dismiss:
        next = [
          for (final j in api.jobs)
            if (!ids.contains(j.id)) j
        ];
    }
    await api.write({
      StorageKeys.jobs: jsonEncode([for (final j in next) j.toJson()]),
    });
    return const WorkerResponse.ok();
  }
}
