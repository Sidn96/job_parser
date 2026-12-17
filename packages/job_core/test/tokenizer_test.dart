import 'package:job_core/job_core.dart';
import 'package:test/test.dart';

void main() {
  group('tokenize', () {
    test('lowercases and splits on non-alphanumerics', () {
      expect(
          tokenize('Flutter, DART; firebase!'), ['flutter', 'dart', 'firebas']);
    });

    test('preserves tech tokens', () {
      expect(tokenize('C++ and C# with .NET, Node.js and CI/CD'),
          ['c++', 'c#', '.net', 'node.js', 'ci/cd']);
      expect(tokenize('ASP.NET, F#, Vue.js, socket.io'),
          ['asp.net', 'f#', 'vue.js', 'socket.io']);
    });

    test('drops trailing punctuation after tech tokens', () {
      expect(tokenize('Node.js. And C#.'), ['node.js', 'c#']);
    });

    test('splits slashes and dots that are not tech tokens', () {
      expect(tokenize('frontend/backend'), ['frontend', 'backend']);
      expect(tokenize('end.Next'), ['end', 'next']);
      expect(tokenize('v2.5'), ['v2', '5']);
    });

    test('keeps a leading dot only for known tokens', () {
      expect(tokenize('.foo'), ['foo']);
    });

    test('strips + and # from non-language tokens', () {
      expect(tokenize('3+ years, #1 team, hello#'),
          ['3', 'year', '1', 'team', 'hello']);
    });

    test('removes English stopwords but keeps language names', () {
      expect(tokenize('The role is for a Go and R engineer'),
          ['role', 'go', 'r', 'engineer']);
    });

    test('returns nothing for empty or punctuation-only input', () {
      expect(tokenize(''), isEmpty);
      expect(tokenize('— !!! ...'), isEmpty);
    });

    test('keeps non-ASCII letters inside tokens', () {
      expect(tokenize('Remote möglich, Développeur'),
          ['remot', 'möglich', 'développeur']);
      expect(tokenize('разработчик Flutter'), ['разработчик', 'flutter']);
    });

    test('treats × ÷ and unsupported scripts as separators', () {
      expect(tokenize('2×3 a÷b'), ['2', '3', 'b']);
      expect(tokenize('Dart开发者Flutter'), ['dart', 'flutter']);
    });
  });

  group('stem', () {
    test('conflates inflections consistently', () {
      final forms =
          ['manage', 'manages', 'managed', 'managing'].map(stem).toSet();
      expect(forms, {'manag'});
      expect(stem('engineering'), 'engineer');
      expect(stem('engineers'), 'engineer');
      expect(stem('testing'), 'test');
    });

    test('handles ies, sses and protected endings', () {
      expect(stem('companies'), 'company');
      expect(stem('classes'), 'class');
      expect(stem('business'), 'business');
      expect(stem('status'), 'status');
      expect(stem('redis'), 'redis');
    });

    test('leaves short, numeric and symbol tokens alone', () {
      expect(stem('aws'), 'aws');
      expect(stem('ios'), 'ios');
      expect(stem('string'), 'string');
      expect(stem('speed'), 'speed');
      expect(stem('k8s'), 'k8s');
      expect(stem('node.js'), 'node.js');
    });
  });

  test('phraseOf normalizes keywords like job text', () {
    expect(phraseOf('Machine Learning'), 'machin learn');
    expect(phraseOf('Ruby on Rails'), 'ruby rail');
    expect(phraseOf('the'), '');
  });

  group('TokenizedText', () {
    test('indexes n-grams up to 3', () {
      final t = TokenizedText('React Native mobile apps');
      expect(
          t.ngrams,
          containsAll([
            phraseOf('react'),
            phraseOf('react native'),
            phraseOf('react native mobile')
          ]));
      expect(t.ngrams.contains(phraseOf('react native mobile apps')), isFalse);
      expect(t.ngrams, hasLength(9)); // 4 + 3 + 2
    });

    test('containsPhrase matches multi-word phrases across stopwords', () {
      final t =
          TokenizedText('Experience with machine learning and Ruby on Rails');
      expect(t.containsPhrase(phraseOf('machine learning')), isTrue);
      expect(t.containsPhrase(phraseOf('ruby on rails')), isTrue);
      expect(t.containsPhrase(phraseOf('deep learning')), isFalse);
      expect(t.containsPhrase(''), isFalse);
    });

    test('containsPhrase falls back to scanning for phrases over 3 tokens', () {
      final t = TokenizedText('we love test driven domain design here');
      expect(t.containsPhrase('love test driven domain'), isTrue);
      expect(t.containsPhrase('love test driven design'), isFalse);
      expect(t.containsPhrase('a b c d e f g h i j'), isFalse);
    });
  });
}
