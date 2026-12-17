import 'package:job_core/job_core.dart';
import 'package:test/test.dart';

void main() {
  group('splitSentences', () {
    test('splits on terminal punctuation followed by a capital or digit', () {
      expect(splitSentences('One. Two! Three? 4 is a number. "Quoted" too.'),
          ['One.', 'Two!', 'Three?', '4 is a number.', '"Quoted" too.']);
    });

    test('does not split before lowercase (e.g. abbreviations)', () {
      expect(splitSentences('Use e.g. dart. Then ship.'),
          ['Use e.g. dart.', 'Then ship.']);
    });

    test('treats each line as its own sentence group', () {
      expect(splitSentences('Requirements\nFlutter 3+ years\n\nDart'),
          ['Requirements', 'Flutter 3+ years', 'Dart']);
    });

    test('returns nothing for blank text', () {
      expect(splitSentences('  \n  '), isEmpty);
    });
  });

  group('truncate', () {
    test('returns short text unchanged', () {
      expect(truncate('short', 10), 'short');
      expect(truncate('exactly10!', 10), 'exactly10!');
    });

    test('cuts at a word boundary and appends an ellipsis within the limit',
        () {
      final out = truncate('The quick brown fox jumps over the lazy dog', 20);
      expect(out, 'The quick brown fox…');
      expect(out.length, lessThanOrEqualTo(20));
    });

    test('hard-cuts a single long word', () {
      final out = truncate('a' * 50, 10);
      expect(out, '${'a' * 9}…');
      expect(out.length, 10);
    });

    test('strips trailing punctuation before the ellipsis', () {
      expect(truncate('Alpha beta, gamma delta epsilon', 13), 'Alpha beta…');
    });
  });

  group('summarize', () {
    test('lead is the first two sentences', () {
      final s = summarize('First. Second. Third.');
      expect(s.lead, 'First. Second.');
      expect(s.highlights, isEmpty);
      expect(s.text, 'First. Second.');
    });

    test('lead is truncated to 220 characters', () {
      final long = '${'word ' * 60}end.';
      final s = summarize('$long Second.');
      expect(s.lead.length, lessThanOrEqualTo(maxSummaryChars));
      expect(s.lead, endsWith('…'));
    });

    test('empty description gives an empty summary', () {
      expect(summarize('').isEmpty, isTrue);
      expect(summarize('').text, '');
    });

    test(
        'picks up to 3 highlight sentences by skill priority, in document order',
        () {
      const text = 'Intro one. Intro two. '
          'We use Kotlin. '
          'Docker everywhere. '
          'Dart on the server. '
          'Flutter on mobile. '
          'Flutter again here.';
      final s = summarize(text, skillVariants: [
        {phraseOf('flutter')},
        {phraseOf('dart')},
        {phraseOf('docker')},
        {phraseOf('kotlin')}, // fourth priority: over the limit
      ]);
      expect(s.highlights,
          ['Docker everywhere.', 'Dart on the server.', 'Flutter on mobile.']);
      expect(s.text.split('\n'), hasLength(4));
    });

    test('never repeats a lead sentence or reuses a highlight', () {
      const text = 'Flutter in the lead. Second. Flutter and Dart here.';
      final s = summarize(text, skillVariants: [
        {phraseOf('flutter')},
        {phraseOf('dart')},
      ]);
      expect(s.highlights, ['Flutter and Dart here.']);
    });

    test('matches skill variants (synonyms)', () {
      final s = summarize('A. B. We ship JS daily.', skillVariants: [
        {phraseOf('javascript'), phraseOf('js')}
      ]);
      expect(s.highlights, ['We ship JS daily.']);
    });

    test('truncates long highlight sentences', () {
      final s = summarize('A. B. Flutter ${'x ' * 200}end.', skillVariants: [
        {phraseOf('flutter')}
      ]);
      expect(s.highlights.single.length, lessThanOrEqualTo(maxSummaryChars));
    });
  });

  test('JobSummary JSON round-trips', () {
    const s = JobSummary(lead: 'Lead.', highlights: ['One.', 'Two.']);
    expect(JobSummary.fromJson(s.toJson()), s);
    expect(s.hashCode, JobSummary.fromJson(s.toJson()).hashCode);
    expect(s.toString(), contains('Lead.'));
  });
}
