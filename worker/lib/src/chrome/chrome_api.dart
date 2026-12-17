/// Typed `dart:js_interop` bindings for exactly the `chrome.*` APIs the
/// worker uses: storage.local, alarms, action, runtime, permissions.
///
/// MV3 APIs return Promises when called without a callback, so methods here
/// return `JSPromise` and callers `await promise.toDart`.
library;

import 'dart:js_interop';

@JS('chrome')
external Chrome get chrome;

/// `Object.keys`, for reading `storage.onChanged` change sets.
@JS('Object.keys')
external JSArray<JSString> objectKeys(JSObject object);

extension type Chrome._(JSObject _) implements JSObject {
  external ChromeStorage get storage;
  external ChromeAlarms get alarms;
  external ChromeAction get action;
  external ChromeRuntime get runtime;
  external ChromePermissions get permissions;
}

/// A `chrome.events.Event`.
extension type ChromeEvent._(JSObject _) implements JSObject {
  external void addListener(JSFunction callback);
}

// --- storage -----------------------------------------------------------------

extension type ChromeStorage._(JSObject _) implements JSObject {
  external StorageArea get local;

  /// Listener: `(JSObject changes, JSString areaName)`; `changes` is keyed by
  /// storage key.
  external ChromeEvent get onChanged;
}

/// One entry of a `storage.onChanged` change set. Both values are
/// `undefined` (Dart `null`) when absent.
extension type StorageChange._(JSObject _) implements JSObject {
  external JSAny? get oldValue;
  external JSAny? get newValue;
}

extension type StorageArea._(JSObject _) implements JSObject {
  external JSPromise<JSObject> get(JSArray<JSString> keys);
  external JSPromise<JSAny?> set(JSObject items);
}

// --- alarms ------------------------------------------------------------------

extension type ChromeAlarms._(JSObject _) implements JSObject {
  external JSPromise<JSAny?> create(String name, AlarmCreateInfo info);

  /// Resolves to `undefined` when no such alarm exists.
  external JSPromise<Alarm?> get(String name);

  /// Listener: `(Alarm alarm)`.
  external ChromeEvent get onAlarm;
}

extension type AlarmCreateInfo._(JSObject _) implements JSObject {
  external factory AlarmCreateInfo({
    double delayInMinutes,
    double periodInMinutes,
  });
}

extension type Alarm._(JSObject _) implements JSObject {
  external String get name;
  external double? get periodInMinutes;
}

// --- action ------------------------------------------------------------------

extension type ChromeAction._(JSObject _) implements JSObject {
  external JSPromise<JSAny?> setBadgeText(BadgeTextDetails details);
  external JSPromise<JSAny?> setBadgeBackgroundColor(BadgeColorDetails details);
  external JSPromise<JSAny?> setBadgeTextColor(BadgeColorDetails details);
}

extension type BadgeTextDetails._(JSObject _) implements JSObject {
  external factory BadgeTextDetails({required String text});
}

extension type BadgeColorDetails._(JSObject _) implements JSObject {
  external factory BadgeColorDetails({required String color});
}

// --- runtime -----------------------------------------------------------------

extension type ChromeRuntime._(JSObject _) implements JSObject {
  /// Listener: `(InstalledDetails details)`.
  external ChromeEvent get onInstalled;

  /// Listener: `()`.
  external ChromeEvent get onStartup;

  /// Listener: `(JSAny? message, MessageSender sender, JSFunction
  /// sendResponse) → bool`; return `true` to respond asynchronously.
  external ChromeEvent get onMessage;

  external String get id;
}

extension type InstalledDetails._(JSObject _) implements JSObject {
  /// `install`, `update`, `chrome_update` or `shared_module_update`.
  external String get reason;
}

extension type MessageSender._(JSObject _) implements JSObject {
  external String? get id;
}

// --- permissions -------------------------------------------------------------

extension type ChromePermissions._(JSObject _) implements JSObject {
  external JSPromise<JSBoolean> contains(PermissionsQuery permissions);
}

extension type PermissionsQuery._(JSObject _) implements JSObject {
  external factory PermissionsQuery({required JSArray<JSString> origins});
}
