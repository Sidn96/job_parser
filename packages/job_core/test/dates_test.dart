import 'package:job_core/job_core.dart';
import 'package:test/test.dart';

void main() {
  group('parseFeedDate', () {
    test('epoch seconds and milliseconds, as numbers or strings', () {
      final expected = DateTime.utc(2026, 12, 16, 12);
      final seconds = expected.millisecondsSinceEpoch ~/ 1000;
      expect(parseFeedDate(seconds), expected);
      expect(parseFeedDate(expected.millisecondsSinceEpoch), expected);
      expect(parseFeedDate('$seconds'), expected);
      expect(parseFeedDate(seconds.toDouble()), expected);
    });

    test('ISO-8601 without a zone is UTC', () {
      expect(parseFeedDate('2026-12-14T20:34:41'),
          DateTime.utc(2026, 12, 14, 20, 34, 41));
      expect(parseFeedDate('2026-12-14'), DateTime.utc(2026, 12, 14));
      expect(parseFeedDate('2026-12-14T20:34:41')!.isUtc, isTrue);
    });

    test('ISO-8601 with a zone converts to UTC', () {
      expect(parseFeedDate('2026-12-15T13:20:14+00:00'),
          DateTime.utc(2026, 12, 15, 13, 20, 14));
      expect(parseFeedDate('2026-12-12T09:00:00-05:00'),
          DateTime.utc(2026, 12, 12, 14));
      expect(
          parseFeedDate('2026-12-12T09:00:00Z'), DateTime.utc(2026, 12, 12, 9));
    });

    test('RFC-822 with numeric offsets and named zones', () {
      expect(parseFeedDate('Wed, 16 Dec 2026 09:40:00 +0000'),
          DateTime.utc(2026, 12, 16, 9, 40));
      expect(parseFeedDate('Wed, 16 Dec 2026 09:40:00 +0530'),
          DateTime.utc(2026, 12, 16, 4, 10));
      expect(parseFeedDate('16 Dec 2026 09:40:00 -0800'),
          DateTime.utc(2026, 12, 16, 17, 40));
      expect(parseFeedDate('Tue, 15 Dec 2026 10:00:00 GMT'),
          DateTime.utc(2026, 12, 15, 10));
      expect(parseFeedDate('Tue, 15 Dec 2026 10:00:00 EST'),
          DateTime.utc(2026, 12, 15, 15));
      expect(parseFeedDate('Tue, 15 December 2026 10:00 PDT'),
          DateTime.utc(2026, 12, 15, 17));
    });

    test('RFC-822 date-only and two-digit years', () {
      expect(parseFeedDate('1 Jan 26'), DateTime.utc(2026, 1, 1));
      expect(parseFeedDate('1 Jan 99'), DateTime.utc(1999, 1, 1));
    });

    test('returns null for unparseable input', () {
      expect(parseFeedDate(null), isNull);
      expect(parseFeedDate(''), isNull);
      expect(parseFeedDate('yesterday'), isNull);
      expect(parseFeedDate('16 Foo 2026'), isNull);
      expect(parseFeedDate('16 Dec 2026 10:00 XYZ'), isNull);
      expect(parseFeedDate(0), isNull);
      expect(parseFeedDate(true), isNull);
    });
  });
}
