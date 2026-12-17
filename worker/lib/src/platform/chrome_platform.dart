/// Chrome-backed implementations of the worker's ports.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../chrome/chrome_api.dart';
import '../ports.dart';

class ChromeKeyValueStore implements KeyValueStore {
  const ChromeKeyValueStore();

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
}

class ChromeAlarmScheduler implements AlarmScheduler {
  const ChromeAlarmScheduler();

  @override
  Future<double?> periodOf(String name) async =>
      (await chrome.alarms.get(name).toDart)?.periodInMinutes;

  @override
  Future<void> schedule(String name, {required int periodMinutes}) async {
    final minutes = periodMinutes.toDouble();
    await chrome.alarms
        .create(name,
            AlarmCreateInfo(delayInMinutes: minutes, periodInMinutes: minutes))
        .toDart;
  }

  @override
  Future<void> scheduleOnce(String name, {required double delayMinutes}) async {
    await chrome.alarms
        .create(name, AlarmCreateInfo(delayInMinutes: delayMinutes))
        .toDart;
  }
}

class ChromeBadgeView implements BadgeView {
  const ChromeBadgeView();

  @override
  Future<void> show(String text, {required String color}) async {
    await chrome.action
        .setBadgeBackgroundColor(BadgeColorDetails(color: color))
        .toDart;
    await chrome.action
        .setBadgeTextColor(BadgeColorDetails(color: '#FFFFFF'))
        .toDart;
    await chrome.action.setBadgeText(BadgeTextDetails(text: text)).toDart;
  }
}

class ChromeHostPermissions implements HostPermissions {
  const ChromeHostPermissions();

  @override
  Future<bool> has(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return false;
    final origin = '${uri.scheme}://${uri.host}/*';
    final granted = await chrome.permissions
        .contains(PermissionsQuery(origins: [origin.toJS].toJS))
        .toDart;
    return granted.toDart;
  }
}

/// The global `fetch` (there is no `window` in a service worker).
@JS('fetch')
external JSPromise<web.Response> _fetch(String url, web.RequestInit init);

/// `fetch` with an `AbortController` deadline. Requests are sent without
/// cookies: feeds are public and job sites must not see the user's session.
class HttpFeedFetcher implements FeedFetcher {
  const HttpFeedFetcher();

  @override
  Future<String> fetch(String url, {required Duration timeout}) async {
    final controller = web.AbortController();
    var timedOut = false;
    final timer = Timer(timeout, () {
      timedOut = true;
      controller.abort();
    });
    try {
      final headers = JSObject()
        ..setProperty(
            'Accept'.toJS,
            'application/json, application/rss+xml, application/atom+xml, '
                    'application/xml;q=0.9, */*;q=0.8'
                .toJS);
      final response = await _fetch(
        url,
        web.RequestInit(
          signal: controller.signal,
          credentials: 'omit',
          cache: 'no-cache',
          headers: headers,
        ),
      ).toDart;
      if (!response.ok) {
        throw FetchException(
            'HTTP ${response.status}${response.statusText.isEmpty ? '' : ' ${response.statusText}'}');
      }
      return (await response.text().toDart).toDart;
    } on FetchException {
      rethrow;
    } catch (e) {
      if (timedOut) {
        throw FetchException('Timed out after ${timeout.inSeconds}s');
      }
      // A JS TypeError from fetch: DNS failure, offline, CORS, blocked host.
      throw FetchException('Network error: $e');
    } finally {
      timer.cancel();
    }
  }
}

/// Logs to the service worker console (chrome://extensions → "service
/// worker").
class ConsoleLogger implements Logger {
  const ConsoleLogger();

  @override
  void info(String message) => web.console.info('[job-radar] $message'.toJS);

  @override
  void error(String message, [Object? error, StackTrace? stackTrace]) =>
      web.console.error([
        '[job-radar] $message',
        if (error != null) '$error',
        if (stackTrace != null) '$stackTrace',
      ].join('\n').toJS);
}
