import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// MV3's CSP (`script-src 'self'`) rejects inline scripts and handlers;
/// these checks keep `web/` loadable as an extension page.
void main() {
  final html = File('web/index.html').readAsStringSync();

  test('index.html has no inline script or event-handler attributes', () {
    final scripts = RegExp(r'<script\b([^>]*)>([\s\S]*?)</script>')
        .allMatches(html)
        .toList();
    expect(scripts, isNotEmpty);
    for (final m in scripts) {
      expect(m.group(1), contains('src='), reason: m.group(0));
      expect(m.group(2)!.trim(), isEmpty, reason: m.group(0));
    }
    expect(RegExp(r'\son[a-z]+\s*=', caseSensitive: false).hasMatch(html),
        isFalse);
    expect(html, isNot(contains('javascript:')));
  });

  test('loads flutter_bootstrap.js and the native skeleton', () {
    expect(html, contains('src="flutter_bootstrap.js"'));
    expect(html, contains('id="skeleton"'));
    expect(html, contains('href="skeleton.css"'));
  });

  test('no remote resources in the shell', () {
    for (final f in [
      'web/index.html',
      'web/skeleton.css',
      'web/boot.js',
      'web/flutter_bootstrap.js'
    ]) {
      expect(File(f).readAsStringSync(), isNot(matches(RegExp('https?://'))),
          reason: f);
    }
  });
}
