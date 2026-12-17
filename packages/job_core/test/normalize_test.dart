import 'package:job_core/job_core.dart';
import 'package:test/test.dart';

void main() {
  group('stripHtml', () {
    test('returns empty for null and empty input', () {
      expect(stripHtml(null), '');
      expect(stripHtml(''), '');
    });

    test('removes tags and decodes named and numeric entities', () {
      expect(stripHtml('<b>Fish</b> &amp; chips &#8212; &#x2713; &nbsp;ok'),
          'Fish & chips — ✓ ok');
    });

    test('keeps block boundaries as single newlines', () {
      expect(
        stripHtml(
            '<p>One</p><p>Two<br/>Three</p><ul><li>A</li><li>B</li></ul>'),
        'One\nTwo\nThree\nA\nB',
      );
    });

    test('drops script, style and comments with their content', () {
      expect(
        stripHtml('<style>p{color:red}</style>Hi<script>alert("x")</script>'
            '<!-- secret --> there'),
        'Hi there',
      );
    });

    test('unwraps CDATA', () {
      expect(stripHtml('<![CDATA[<p>Inside</p>]]>'), 'Inside');
    });

    test('handles double-escaped HTML', () {
      expect(stripHtml('&lt;p&gt;Legacy PHP &amp;amp; Laravel.&lt;/p&gt;'),
          'Legacy PHP & Laravel.');
    });

    test('does not treat a literal less-than as a tag', () {
      expect(stripHtml('Salary &lt; 100k and 3 &gt; 2'),
          'Salary < 100k and 3 > 2');
    });

    test('collapses whitespace inside lines', () {
      expect(stripHtml('  a \t  b  \n\n\n  c  '), 'a b\nc');
    });
  });

  group('cleanInline', () {
    test('decodes entities and collapses all whitespace', () {
      expect(cleanInline(' Acme &amp;\n Sons '), 'Acme & Sons');
      expect(cleanInline(null), '');
    });

    test('strips HTML when present', () {
      expect(cleanInline('<b>Senior</b>\n<i>Dev</i>'), 'Senior Dev');
    });
  });

  test('normalizeWhitespace handles CRLF and zero-width spaces', () {
    expect(normalizeWhitespace('a\r\nb\rc', keepNewlines: true), 'a\nb\nc');
    expect(normalizeWhitespace('a​​b'), 'a b');
  });

  test('normalizeTags lowercases, trims, de-duplicates and drops empties', () {
    expect(normalizeTags(['Flutter', ' flutter ', 'Dart', '', null, 'C&amp;C']),
        ['flutter', 'dart', 'c&c']);
  });

  group('canonicalizeUrl', () {
    test('drops utm and other tracking parameters', () {
      expect(
        canonicalizeUrl(
            'https://x.com/jobs/1?utm_source=rss&utm_medium=feed&id=7&fbclid=z&gclid=q&ref=hn'),
        'https://x.com/jobs/1?id=7',
      );
    });

    test('drops fragments and trailing slashes', () {
      expect(canonicalizeUrl('https://x.com/jobs/1/#apply'),
          'https://x.com/jobs/1');
      expect(canonicalizeUrl('https://x.com/'), 'https://x.com');
      expect(canonicalizeUrl('https://x.com//a//'), 'https://x.com//a');
    });

    test('lowercases scheme and host but not path', () {
      expect(canonicalizeUrl('HTTPS://RemoteOK.com/Remote-Jobs/X'),
          'https://remoteok.com/Remote-Jobs/X');
    });

    test('drops default ports, keeps others', () {
      expect(canonicalizeUrl('https://x.com:443/a'), 'https://x.com/a');
      expect(canonicalizeUrl('http://x.com:80/a'), 'http://x.com/a');
      expect(canonicalizeUrl('http://x.com:8080/a'), 'http://x.com:8080/a');
    });

    test('sorts remaining query parameters for stable keys', () {
      expect(canonicalizeUrl('https://x.com/?b=2&a=1&flag'),
          canonicalizeUrl('https://x.com?flag&a=1&b=2'));
      expect(canonicalizeUrl('https://x.com/?b=2&a=1&flag'),
          'https://x.com?a=1&b=2&flag');
    });

    test('drops an empty query entirely', () {
      expect(
          canonicalizeUrl('https://x.com/a?utm_source=x&&'), 'https://x.com/a');
    });

    test('returns non-http input trimmed and unchanged', () {
      expect(canonicalizeUrl('  mailto:a@b.c '), 'mailto:a@b.c');
      expect(canonicalizeUrl('not a url'), 'not a url');
      expect(canonicalizeUrl(null), '');
      expect(canonicalizeUrl('https://'), 'https://');
    });
  });

  group('fixMojibake', () {
    test('repairs UTF-8 that was decoded as Windows-1252', () {
      expect(fixMojibake('Weâ€™re'), 'We’re');
      expect(fixMojibake('TheÂ job'), 'The job');
    });

    test('repairs UTF-8 that was decoded as Latin-1', () {
      expect(fixMojibake('Weâ\u0080\u0099re'), 'We’re');
    });

    test('leaves clean text alone', () {
      expect(fixMojibake('Café — naïve'), 'Café — naïve');
      expect(fixMojibake('plain'), 'plain');
    });

    test('leaves text alone when it does not re-decode as UTF-8', () {
      // "Ã" followed by "©" looks like mojibake, but the lone "é" makes the
      // bytes invalid UTF-8.
      expect(fixMojibake('Ã© and é'), 'Ã© and é');
    });

    test('leaves text with real non-Latin characters alone', () {
      expect(fixMojibake('Â 日本'), 'Â 日本');
    });
  });
}
