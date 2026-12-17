/// MV3 service worker entrypoint, compiled with
/// `dart compile js -O2 bin/background.dart -o background.js`.
///
/// Chrome only delivers an event to a listener registered during the
/// script's first synchronous run, so every listener is added in `main`
/// before any `await`. No state is kept here between events.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:job_core/job_core.dart';
import 'package:job_radar_worker/chrome.dart';
import 'package:job_radar_worker/worker.dart';

void main() {
  const logger = ConsoleLogger();
  final service = RadarService(
    store: const ChromeKeyValueStore(),
    alarms: const ChromeAlarmScheduler(),
    badge: const ChromeBadgeView(),
    fetcher: const HttpFeedFetcher(),
    permissions: const ChromeHostPermissions(),
    logger: logger,
  );

  void run(String what, Future<void> Function() action) {
    unawaited(Future.sync(action).catchError((Object e, StackTrace st) {
      logger.error('$what failed', e, st);
    }));
  }

  chrome.runtime.onInstalled.addListener((InstalledDetails details) {
    run('onInstalled(${details.reason})', service.onInstalled);
  }.toJS);

  chrome.runtime.onStartup.addListener(() {
    run('onStartup', service.onStartup);
  }.toJS);

  chrome.alarms.onAlarm.addListener((Alarm alarm) {
    run('onAlarm(${alarm.name})', () => service.onAlarm(alarm.name));
  }.toJS);

  chrome.storage.onChanged.addListener((JSObject changes, JSString area) {
    if (area.toDart != 'local') return;
    String? text(JSAny? v) =>
        v != null && v.typeofEquals('string') ? (v as JSString).toDart : null;
    final keys = RadarService.updatedKeys({
      for (final k in objectKeys(changes).toDart)
        k.toDart: (
          text(changes.getProperty<StorageChange>(k).oldValue),
          text(changes.getProperty<StorageChange>(k).newValue),
        ),
    });
    if (keys.isEmpty) return;
    run('onStorageChanged($keys)', () => service.onStorageChanged(keys));
  }.toJS);

  chrome.runtime.onMessage.addListener(
      (JSAny? message, MessageSender sender, JSFunction sendResponse) {
    // Only our own pages (popup/options) may drive the worker.
    if (sender.id != chrome.runtime.id) return false.toJS;
    final request = WorkerRequest.tryDecode(
        message != null && message.typeofEquals('string')
            ? (message as JSString).toDart
            : null);
    if (request == null) return false.toJS;

    unawaited(service.handle(request).then((response) {
      sendResponse.callAsFunction(null, response.encode().toJS);
    }));
    return true.toJS; // keep the channel open for the async response
  }.toJS);
}
