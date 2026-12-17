/// Typed `dart:js_interop` bindings for the `chrome.*` APIs the popup uses:
/// storage.local, runtime.sendMessage, tabs.create, permissions.
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('chrome')
external Chrome get chrome;

@JS('Object.keys')
external JSArray<JSString> objectKeys(JSObject object);

/// Whether this page runs inside the extension (vs. `flutter run`).
bool get hasChromeExtensionApis {
  if (!globalContext.has('chrome')) return false;
  final c = globalContext.getProperty<JSObject?>('chrome'.toJS);
  return c != null && c.has('storage') && c.has('runtime');
}

extension type Chrome._(JSObject _) implements JSObject {
  external ChromeStorage get storage;
  external ChromeRuntime get runtime;
  external ChromeTabs get tabs;
  external ChromePermissions get permissions;
}

extension type ChromeEvent._(JSObject _) implements JSObject {
  external void addListener(JSFunction callback);
  external void removeListener(JSFunction callback);
}

extension type ChromeStorage._(JSObject _) implements JSObject {
  external StorageArea get local;

  /// Listener: `(JSObject changes, JSString areaName)`.
  external ChromeEvent get onChanged;
}

extension type StorageArea._(JSObject _) implements JSObject {
  external JSPromise<JSObject> get(JSArray<JSString> keys);
  external JSPromise<JSAny?> set(JSObject items);
}

extension type StorageChange._(JSObject _) implements JSObject {
  external JSAny? get oldValue;
  external JSAny? get newValue;
}

extension type ChromeRuntime._(JSObject _) implements JSObject {
  /// MV3: resolves with the listener's `sendResponse` value.
  external JSPromise<JSAny?> sendMessage(JSAny? message);
}

extension type ChromeTabs._(JSObject _) implements JSObject {
  external JSPromise<JSAny?> create(TabCreateProperties properties);
}

extension type TabCreateProperties._(JSObject _) implements JSObject {
  external factory TabCreateProperties({required String url, bool active});
}

extension type ChromePermissions._(JSObject _) implements JSObject {
  external JSPromise<JSBoolean> contains(PermissionsQuery permissions);
  external JSPromise<JSBoolean> request(PermissionsQuery permissions);
}

extension type PermissionsQuery._(JSObject _) implements JSObject {
  external factory PermissionsQuery({required JSArray<JSString> origins});
}
