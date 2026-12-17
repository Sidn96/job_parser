import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:job_core/job_core.dart';
import 'package:web/web.dart' as web;

import '../data/extension_api.dart';
import 'chrome_api.dart';

/// [ExtensionApi] over the real `chrome.*` APIs.
class ChromeExtensionApi implements ExtensionApi {
  ChromeExtensionApi() {
    _controller = StreamController<Set<String>>.broadcast(
      onListen: () => chrome.storage.onChanged.addListener(_listener),
      onCancel: () => chrome.storage.onChanged.removeListener(_listener),
    );
  }

  late final StreamController<Set<String>> _controller;

  late final JSFunction _listener = (JSObject changes, JSString area) {
    if (area.toDart != 'local') return;
    String? text(JSAny? v) =>
        v != null && v.typeofEquals('string') ? (v as JSString).toDart : null;
    final keys = {
      for (final k in objectKeys(changes).toDart)
        if (changes.getProperty<StorageChange>(k) case final c
            when text(c.oldValue) != null &&
                text(c.oldValue) != text(c.newValue))
          k.toDart,
    };
    if (keys.isNotEmpty) _controller.add(keys);
  }.toJS;

  @override
  Stream<Set<String>> get storageChanges => _controller.stream;

  @override
  Future<Map<String, String>> read(List<String> keys) async {
    final result = await chrome.storage.local
        .get([for (final k in keys) k.toJS].toJS)
        .toDart;
    return {
      for (final key in keys)
        if (result.getProperty<JSAny?>(key.toJS) case final value?
            when value.typeofEquals('string'))
          key: (value as JSString).toDart,
    };
  }

  @override
  Future<void> write(Map<String, String> values) async {
    final items = JSObject();
    values.forEach((k, v) => items.setProperty(k.toJS, v.toJS));
    await chrome.storage.local.set(items).toDart;
  }

  @override
  Future<WorkerResponse> send(WorkerRequest request) async {
    try {
      final response =
          await chrome.runtime.sendMessage(request.encode().toJS).toDart;
      return WorkerResponse.decode(
          response != null && response.typeofEquals('string')
              ? (response as JSString).toDart
              : null);
    } catch (e) {
      // e.g. "Could not establish connection. Receiving end does not exist."
      return WorkerResponse.error('Background worker unavailable: $e');
    }
  }

  @override
  Future<void> openTab(String url) async {
    await chrome.tabs
        .create(TabCreateProperties(url: url, active: true))
        .toDart;
  }

  @override
  Future<bool> hasHostPermission(String originPattern) async =>
      (await chrome.permissions
              .contains(PermissionsQuery(origins: [originPattern.toJS].toJS))
              .toDart)
          .toDart;

  @override
  Future<bool> requestHostPermission(String originPattern) async =>
      (await chrome.permissions
              .request(PermissionsQuery(origins: [originPattern.toJS].toJS))
              .toDart)
          .toDart;

  @override
  Future<void> downloadText(String filename, String text) async {
    final blob = web.Blob(
      [text.toJS].toJS,
      web.BlobPropertyBag(type: 'application/json'),
    );
    final url = web.URL.createObjectURL(blob);
    final anchor = web.document.createElement('a') as web.HTMLAnchorElement
      ..href = url
      ..download = filename;
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    web.URL.revokeObjectURL(url);
  }
}

/// Removes the native HTML skeleton from `index.html`.
void removeSkeleton() => web.document.getElementById('skeleton')?.remove();
