import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:job_radar_popup/app/glyphs.dart';
import 'package:job_radar_popup/data/radar_repository.dart';
import 'package:job_core/job_core.dart';

import 'helpers.dart';

void main() {
  group('renderable', () {
    test('keeps Latin, German, French, Cyrillic, Greek and punctuation', () {
      const text = 'Entwickler (m/w/d) – Café · Разработчик Ωmega “quoted” …';
      expect(renderable(text), same(text));
    });

    test('drops emoji and CJK, tidying the spaces left behind', () {
      expect(renderable('🚀 Senior  Dev 🔥'), 'Senior Dev');
      expect(renderable('Flutter 工程师'), 'Flutter');
      expect(renderable('k8s → kubernetes'), 'k8s kubernetes');
    });

    test('keeps newlines and tabs', () {
      expect(renderable('a\nb\tc'), 'a\nb\tc');
    });

    test('formatter strips undrawable input', () {
      const f = RenderableTextFormatter();
      final out = f.formatEditUpdate(
          TextEditingValue.empty, const TextEditingValue(text: 'Dart 🎯'));
      expect(out.text, 'Dart ');
    });
  });

  test('every UI string in strings.dart is drawable by the bundled font', () {
    final src = File('lib/app/strings.dart').readAsStringSync();
    final bad = {
      for (final r in src.runes)
        if (!canRender(r)) String.fromCharCode(r),
    };
    expect(bad, isEmpty);
  });

  test('repository cleans job text on load', () async {
    final job = cachedJob('🚀 Flutter Dev', company: 'Acme 株式会社');
    final cleaned = RadarRepository.displayable(job.copyWith(
      scored: ScoredJob(
        job: job.scored.job.copyWith(tags: ['dart 🎯']),
        score: 40,
        matchedSkills: const ['Dart'],
        matchedNegatives: const [],
        summary: const JobSummary(lead: 'Join us ✨', highlights: ['Fun 🎉']),
      ),
    ));
    final j = cleaned.scored.job;
    expect(j.title, 'Flutter Dev');
    expect(j.company, 'Acme');
    expect(j.tags, ['dart']);
    expect(cleaned.scored.summary.lead, 'Join us');
    expect(cleaned.scored.summary.highlights, ['Fun']);
    expect(j.url, job.scored.job.url);
    expect(cleaned.id, job.id);

    final api = apiWith([job]);
    final loaded = await repo(api).load();
    expect(loaded.jobs.single.scored.job.title, 'Flutter Dev');
  });
}
