import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:job_core/job_core.dart';
import 'package:job_radar_popup/app/app.dart';
import 'package:job_radar_popup/app/strings.dart';
import 'package:job_radar_popup/data/demo_data.dart';
import 'package:job_radar_popup/data/memory_extension_api.dart';
import 'package:job_radar_popup/features/jobs/view/job_card.dart';
import 'package:job_radar_popup/features/settings/view/settings_page.dart';

import 'helpers.dart';

Finder cardFor(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(JobCard));

Finder inCard(String title, Finder f) =>
    find.descendant(of: cardFor(title), matching: f);

void main() {
  group('states', () {
    testWidgets('loading shows a spinner until storage answers',
        (tester) async {
      final api = _SlowApi(seededApi());
      tester.view.physicalSize = const Size(400, 580);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester
          .pumpWidget(JobRadarApp(repository: repo(api), clock: () => now));
      await tester.pump();
      expect(find.bySemanticsLabel(AppStrings.loadingJobs), findsOneWidget);
      expect(find.byType(JobCard), findsNothing);

      api.release.complete();
      await tester.pumpAndSettle();
      expect(find.byType(JobCard), findsWidgets);
    });

    testWidgets('success: ranked cards with score, skills, summary, age',
        (tester) async {
      await pumpApp(tester, seededApi());
      final titles = tester
          .widgetList<JobCard>(find.byType(JobCard))
          .map((c) => c.job.scored.job.title)
          .toList();
      expect(titles.first, 'Senior Flutter Engineer');
      final scores = tester
          .widgetList<JobCard>(find.byType(JobCard))
          .map((c) => c.job.scored.score)
          .toList();
      expect(scores, [...scores]..sort((a, b) => b.compareTo(a)));

      const t = 'Senior Flutter Engineer';
      expect(inCard(t, find.text('Acme Mobile · Europe')), findsOneWidget);
      expect(inCard(t, find.byType(ScoreChip)), findsOneWidget);
      expect(inCard(t, find.text('Flutter')), findsOneWidget);
      expect(inCard(t, find.text(AppStrings.remote)), findsOneWidget);
      expect(inCard(t, find.text(AppStrings.newLabel)), findsOneWidget);
      expect(inCard(t, find.textContaining('Posted 5h ago')), findsOneWidget);
      expect(inCard(t, find.textContaining('Build our Flutter apps')),
          findsOneWidget);
      expect(find.textContaining('4 jobs'), findsOneWidget);
      expect(find.textContaining('Updated 12m ago'), findsOneWidget);
    });

    testWidgets('empty cache explains and offers refresh + settings',
        (tester) async {
      await pumpApp(tester, apiWith([]));
      expect(find.text(AppStrings.noJobsTitle), findsOneWidget);
      expect(find.widgetWithText(FilledButton, AppStrings.refresh),
          findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, AppStrings.openSettings),
          findsOneWidget);
    });

    testWidgets('read failure shows error with retry', (tester) async {
      final api = _FlakyApi(seededApi());
      await pumpApp(tester, api);
      expect(find.text(AppStrings.loadFailedTitle), findsOneWidget);
      expect(find.textContaining('corrupt'), findsOneWidget);

      api.failing = false;
      await tester.tap(find.text(AppStrings.retry));
      await tester.pumpAndSettle();
      expect(find.byType(JobCard), findsWidgets);
    });

    testWidgets('per-source failures are listed in a banner', (tester) async {
      await pumpApp(tester, seededApi());
      expect(find.text(AppStrings.sourcesFailing(1)), findsOneWidget);
      await tester.tap(find.text(AppStrings.sourcesFailing(1)));
      await tester.pumpAndSettle();
      expect(find.text('RemoteOK: Timed out after 15s'), findsOneWidget);
    });

    testWidgets('no failures, no banner', (tester) async {
      final api = apiWith([cachedJob('Only')],
          meta: RadarMeta(schemaVersion: 1, lastRunAt: now));
      await pumpApp(tester, api);
      expect(find.textContaining('failed'), findsNothing);
    });
  });

  group('card actions', () {
    testWidgets('apply opens the job and marks it applied', (tester) async {
      final api = seededApi();
      await pumpApp(tester, api);
      const t = 'Senior Flutter Engineer';
      await tester.tap(inCard(t, find.text(AppStrings.apply)));
      await tester.pumpAndSettle();
      expect(api.openedTabs.single,
          'https://remotive.com/remote-jobs/software-development?query=flutter');
      expect(api.sent.last.command, WorkerCommand.markApplied);
      expect(inCard(t, find.text(AppStrings.applied)), findsNWidgets(2));
    });

    testWidgets('save toggles the bookmark', (tester) async {
      final api = seededApi();
      await pumpApp(tester, api);
      const t = 'Senior Flutter Engineer';
      await tester.tap(inCard(t, find.byTooltip(AppStrings.save)));
      await tester.pumpAndSettle();
      expect(api.sent.last.command, WorkerCommand.setSaved);
      expect(inCard(t, find.byTooltip(AppStrings.unsave)), findsOneWidget);
      expect(inCard(t, find.byIcon(Icons.bookmark)), findsOneWidget);
    });

    testWidgets('dismiss removes the card and confirms', (tester) async {
      final api = seededApi();
      await pumpApp(tester, api);
      const t = 'Senior Flutter Engineer';
      await tester.tap(inCard(t, find.byTooltip(AppStrings.dismiss)));
      await tester.pumpAndSettle();
      expect(find.text(t), findsNothing);
      expect(find.text(AppStrings.dismissed), findsOneWidget);
      expect(api.sent.last.command, WorkerCommand.dismiss);
    });

    testWidgets('show more reveals highlights', (tester) async {
      final api = seededApi();
      final jobs = api.jobs;
      api.jobs = [
        jobs.first.copyWith(
            scored: ScoredJob(
          job: jobs.first.scored.job,
          score: 90,
          matchedSkills: const ['Flutter'],
          matchedNegatives: const [],
          summary: const JobSummary(
              lead: 'Lead sentence.', highlights: ['A highlight with Dart.']),
        )),
      ];
      await pumpApp(tester, api);
      expect(find.text('A highlight with Dart.'), findsNothing);
      await tester.tap(find.text(AppStrings.showMore));
      await tester.pumpAndSettle();
      expect(find.text('A highlight with Dart.'), findsOneWidget);
    });

    testWidgets('refresh button asks the worker and reports', (tester) async {
      final api = seededApi()
        ..responder = (r, _) async => const WorkerResponse.ok(newJobs: 2);
      await pumpApp(tester, api);
      await tester.tap(find.byTooltip(AppStrings.refresh));
      await tester.pumpAndSettle();
      expect(api.sent.last.command, WorkerCommand.refreshNow);
      expect(find.text(AppStrings.refreshDone(2)), findsOneWidget);
    });
  });

  group('salary', () {
    testWidgets('shown in the listing\'s currency by default', (tester) async {
      await pumpApp(tester, seededApi());
      expect(inCard('Senior Flutter Engineer', find.text('€70k – €90k /yr')),
          findsOneWidget);
      expect(
          inCard(
              'Mobile Developer (Flutter/Dart)', find.text('\$45 – \$60 /hr')),
          findsOneWidget);
      expect(
          inCard(
              'Dart Backend Developer', find.byIcon(Icons.payments_outlined)),
          findsNothing);
    });

    testWidgets('converted to the chosen currency, original in a tooltip',
        (tester) async {
      final api = seededApi();
      api.data[StorageKeys.settings] =
          jsonEncode(const RadarSettings(salaryCurrency: 'INR').toJson());
      await pumpApp(tester, api);
      const listed = Salary(currency: 'EUR', min: 70000, max: 90000);
      final shown = displaySalary(listed, 'INR', demoRates(now));
      expect(shown.text, startsWith('≈ ₹'));
      expect(shown.text, endsWith('L /yr'));
      expect(inCard('Senior Flutter Engineer', find.text(shown.text)),
          findsOneWidget);
      expect(find.byTooltip(AppStrings.salaryOriginal('€70k – €90k /yr')),
          findsOneWidget);
    });

    testWidgets('without rates, salaries stay in their own currency',
        (tester) async {
      final api = seededApi();
      api.data.remove(StorageKeys.rates);
      api.data[StorageKeys.settings] =
          jsonEncode(const RadarSettings(salaryCurrency: 'INR').toJson());
      await pumpApp(tester, api);
      expect(find.text('€70k – €90k /yr'), findsOneWidget);
    });
  });

  group('search and filters', () {
    testWidgets('search narrows by title or company', (tester) async {
      await pumpApp(tester, seededApi());
      await tester.enterText(find.byType(TextField), 'hooli');
      await tester.pumpAndSettle();
      expect(find.byType(JobCard), findsOneWidget);
      expect(find.text('Firebase Consultant'), findsOneWidget);
      expect(find.textContaining('1 of 4 jobs'), findsOneWidget);
    });

    testWidgets('remote-only chip and clearing filters', (tester) async {
      await pumpApp(tester, seededApi());
      await tester.tap(find.byTooltip(AppStrings.showFilters));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.remoteOnly));
      await tester.pumpAndSettle();
      expect(find.text('Dart Backend Developer'), findsNothing);

      await tester.tap(find.text('Remotive'));
      await tester.pumpAndSettle();
      expect(find.byType(JobCard), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.noFilteredJobsTitle), findsOneWidget);
      await tester.ensureVisible(find.text(AppStrings.clearFilters));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.clearFilters));
      await tester.pumpAndSettle();
      expect(find.textContaining(AppStrings.jobCount(4, 4)), findsOneWidget);
    });

    testWidgets('with-salary chip hides jobs without one', (tester) async {
      await pumpApp(tester, seededApi());
      await tester.tap(find.byTooltip(AppStrings.showFilters));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.withSalary));
      await tester.pumpAndSettle();
      expect(find.text('Dart Backend Developer'), findsNothing);
      expect(find.textContaining(AppStrings.jobCount(3, 4)), findsOneWidget);
    });

    testWidgets('min-score slider hides lower scores', (tester) async {
      final api = seededApi();
      await pumpApp(tester, api);
      await tester.tap(find.byTooltip(AppStrings.showFilters));
      await tester.pumpAndSettle();
      final slider = find.byType(Slider);
      // Drag to the far right: only jobs scoring 100 remain.
      await tester.drag(slider, const Offset(400, 0));
      await tester.tap(find.byTooltip(AppStrings.hideFilters));
      await tester.pumpAndSettle();
      final perfect = api.jobs.where((j) => j.scored.score >= 100).length;
      expect(find.byType(JobCard), findsNWidgets(perfect));
      expect(perfect, lessThan(4));
    });
  });

  group('navigation & accessibility', () {
    testWidgets('settings button opens settings; back returns', (tester) async {
      await pumpApp(tester, seededApi());
      await tester.tap(find.byTooltip(AppStrings.openSettings));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);
      await tester.tap(find.byTooltip(AppStrings.back));
      await tester.pumpAndSettle();
      expect(find.byType(JobCard), findsWidgets);
    });

    testWidgets('cards expose one descriptive semantics label', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, seededApi());
      expect(
        find.bySemanticsLabel(
            RegExp(r'^Senior Flutter Engineer at Acme Mobile, score [\d.]+, '
                r'Salary €70k – €90k /yr, Posted 5h ago\b')),
        findsOneWidget,
      );
      expect(
          find.bySemanticsLabel(
              RegExp(r'^Score [\d.]+\nNew\nRemote\nMatches Flutter')),
          findsWidgets);
      handle.dispose();
    });

    testWidgets('meets tap-target, label and contrast guidelines',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, seededApi());
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });

    testWidgets('keyboard: Tab reaches the first card\'s Apply button',
        (tester) async {
      await pumpApp(tester, seededApi());
      for (var i = 0; i < 30; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final focused = FocusManager.instance.primaryFocus?.context?.widget;
        if (focused != null &&
            find
                .descendant(
                    of: find.byWidget(focused),
                    matching: find.text(AppStrings.apply))
                .evaluate()
                .isNotEmpty) {
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          return;
        }
      }
      fail('Apply was not reachable by keyboard');
    });

    testWidgets('dark theme renders', (tester) async {
      tester.view.physicalSize = const Size(400, 580);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(JobRadarApp(
          repository: repo(seededApi()),
          clock: () => now,
          themeMode: ThemeMode.dark));
      await tester.pumpAndSettle();
      final ctx = tester.element(find.byType(JobCard).first);
      expect(Theme.of(ctx).brightness, Brightness.dark);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no overflow at 400×580 with long content', (tester) async {
      final long = 'Very ' * 40;
      await pumpApp(
          tester,
          apiWith([
            cachedJob('$long title', company: '$long company', remote: true),
          ]));
      expect(tester.takeException(), isNull);
    });
  });

  test('storage seeding round-trips through MemoryExtensionApi', () {
    final api = seededApi();
    final jobs = jsonDecode(api.data[StorageKeys.jobs]!) as List;
    expect(jobs, hasLength(4));
  });
}

class _SlowApi extends MemoryExtensionApi {
  _SlowApi(MemoryExtensionApi seed) : super(data: seed.data);
  final release = Completer<void>();
  @override
  Future<Map<String, String>> read(List<String> keys) async {
    await release.future;
    return super.read(keys);
  }
}

class _FlakyApi extends MemoryExtensionApi {
  _FlakyApi(MemoryExtensionApi seed) : super(data: seed.data);
  bool failing = true;
  @override
  Future<Map<String, String>> read(List<String> keys) =>
      failing ? Future.error(StateError('corrupt')) : super.read(keys);
}
