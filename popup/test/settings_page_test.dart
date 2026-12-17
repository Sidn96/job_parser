import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:job_core/job_core.dart';
import 'package:job_radar_popup/app/routes.dart';
import 'package:job_radar_popup/app/strings.dart';
import 'package:job_radar_popup/data/memory_extension_api.dart';
import 'package:job_radar_popup/features/settings/view/settings_page.dart';

import 'helpers.dart';

void main() {
  late MemoryExtensionApi api;
  setUp(() => api = seededApi());

  Profile profile() => Profile.fromJson(
      jsonDecode(api.data[StorageKeys.profile]!) as Map<String, Object?>);
  List<FeedSource> sources() => [
        for (final s in jsonDecode(api.data[StorageKeys.sources]!) as List)
          FeedSource.fromJson(s as Map<String, Object?>),
      ];
  RadarSettings settings() => RadarSettings.fromJson(
      jsonDecode(api.data[StorageKeys.settings]!) as Map<String, Object?>);

  Future<void> open(WidgetTester tester, {Size size = const Size(400, 580)}) =>
      pumpApp(tester, api, route: Routes.settings, size: size);

  Future<void> scrollTo(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(f, 200,
        scrollable: find
            .descendant(
                of: find.byType(SettingsPage),
                matching: find.byType(Scrollable))
            .first);
    await tester.pumpAndSettle();
  }

  testWidgets('#/settings opens straight on the settings page', (tester) async {
    await open(tester);
    expect(find.text(AppStrings.settingsTitle), findsOneWidget);
    expect(find.text('Flutter'), findsOneWidget);
  });

  group('skills form', () {
    testWidgets('add by typing + Enter, saved and listed', (tester) async {
      await open(tester);
      await tester.enterText(find.byKey(const Key('add-skill')), 'Kotlin');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(profile().skills.map((s) => s.keyword), contains('Kotlin'));
      expect(find.text('Kotlin'), findsOneWidget);
      // Field cleared for the next entry.
      expect(
          tester
              .widget<TextField>(find.byKey(const Key('add-skill')))
              .controller!
              .text,
          isEmpty);
    });

    testWidgets('duplicate shows an inline error and saves nothing',
        (tester) async {
      await open(tester);
      final before = api.data[StorageKeys.profile];
      await tester.enterText(find.byKey(const Key('add-skill')), 'dart');
      await tester.tap(find.byTooltip(AppStrings.addSkill));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.duplicateKeyword('dart')), findsOneWidget);
      expect(api.data[StorageKeys.profile], before);

      // Typing clears the error.
      await tester.enterText(find.byKey(const Key('add-skill')), 'dartx');
      await tester.pump();
      expect(find.text(AppStrings.duplicateKeyword('dart')), findsNothing);
    });

    testWidgets('change weight from the dropdown', (tester) async {
      await open(tester);
      await tester.tap(find.text('10').first); // Flutter's weight
      await tester.pumpAndSettle();
      await tester.tap(find.text('3').last);
      await tester.pumpAndSettle();
      expect(profile().skills.first, const SkillKeyword('Flutter', 3));
    });

    testWidgets('remove a skill', (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('${AppStrings.removeSkill} Firebase'));
      await tester.pumpAndSettle();
      expect(
          profile().skills.map((s) => s.keyword), isNot(contains('Firebase')));
      expect(find.text('Firebase'), findsNothing);
    });
  });

  testWidgets('negative keyword + exclude-in-title switch', (tester) async {
    await open(tester);
    await scrollTo(tester, find.byKey(const Key('add-negative')));
    await tester.enterText(find.byKey(const Key('add-negative')), 'PHP');
    await tester.tap(find.byTooltip(AppStrings.addNegative));
    await tester.pumpAndSettle();
    expect(profile().negatives.map((n) => n.keyword), contains('PHP'));

    await scrollTo(tester, find.text(AppStrings.excludeInTitle));
    await tester.tap(find.text(AppStrings.excludeInTitle));
    await tester.pumpAndSettle();
    expect(profile().excludeNegativeInTitle, isFalse);
  });

  testWidgets('synonym add and delete', (tester) async {
    await open(tester);
    await scrollTo(tester, find.byKey(const Key('add-canonical')));
    await tester.enterText(find.byKey(const Key('add-alias')), 'RN');
    await tester.enterText(
        find.byKey(const Key('add-canonical')), 'React Native');
    await tester.ensureVisible(find.byTooltip(AppStrings.addSynonym));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(AppStrings.addSynonym));
    await tester.pumpAndSettle();
    expect(profile().synonyms['rn'], 'react native');

    final chip = find.text(AppStrings.synonymRow('k8s', 'kubernetes'));
    await scrollTo(tester, chip);
    await tester.tap(find.descendant(
        of: find.ancestor(of: chip, matching: find.byType(InputChip)),
        matching: find.byTooltip(AppStrings.removeSynonym)));
    await tester.pumpAndSettle();
    expect(profile().synonyms.containsKey('k8s'), isFalse);
  });

  group('preferences', () {
    testWidgets('interval dropdown', (tester) async {
      await open(tester);
      await scrollTo(tester, find.byKey(const Key('interval')));
      await tester.tap(find.byKey(const Key('interval')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.intervalOption(120)).last);
      await tester.pumpAndSettle();
      expect(settings().fetchIntervalMinutes, 120);
    });

    testWidgets('threshold slider saves once on release', (tester) async {
      await open(tester);
      await scrollTo(tester, find.byKey(const Key('threshold')));
      await tester.drag(
          find.byKey(const Key('threshold')), const Offset(-1000, 0));
      await tester.pumpAndSettle();
      expect(settings().scoreThreshold, 0);
    });

    testWidgets('preferred locations commit on Enter', (tester) async {
      await open(tester);
      await scrollTo(tester, find.byKey(const Key('locations')));
      await tester.enterText(
          find.byKey(const Key('locations')), 'Europe,  remote , ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(profile().location?.locations, ['Europe', 'remote']);
    });
  });

  group('salary', () {
    testWidgets('choose a currency: saved, rate shown; back to original',
        (tester) async {
      await open(tester);
      await scrollTo(tester, find.byKey(const Key('salary-currency')));
      expect(find.byKey(const Key('rates-status')), findsNothing);
      await tester.tap(find.byKey(const Key('salary-currency')));
      await tester.pumpAndSettle();
      await tester.tap(
          find.text(AppStrings.currencyOption('INR', 'Indian rupee')).last);
      await tester.pumpAndSettle();
      expect(settings().salaryCurrency, 'INR');
      expect(find.text(AppStrings.ratesInfo('\$1 = ₹92.00', '2026-12-16')),
          findsOneWidget);

      await tester.tap(find.byKey(const Key('salary-currency')));
      await tester.pumpAndSettle();
      // The open menu is scrolled to INR; bring "Original" into view.
      final original = find.text(AppStrings.originalCurrency).last;
      await tester.ensureVisible(original);
      await tester.pumpAndSettle();
      await tester.tap(original);
      await tester.pumpAndSettle();
      expect(settings().salaryCurrency, isNull);
    });

    testWidgets('explains when rates are not downloaded yet', (tester) async {
      api.data.remove(StorageKeys.rates);
      api.data[StorageKeys.settings] =
          jsonEncode(const RadarSettings(salaryCurrency: 'GBP').toJson());
      await open(tester);
      await scrollTo(tester, find.byKey(const Key('rates-status')));
      expect(find.text(AppStrings.ratesMissing), findsOneWidget);
    });

    test('INR is offered first, every option has a name', () {
      final choices = salaryCurrencyChoices();
      expect(choices.take(4), ['INR', 'USD', 'EUR', 'GBP']);
      expect(choices.toSet(), AppStrings.currencyNames.keys.toSet());
    });
  });

  group('sources form', () {
    testWidgets('lists built-ins with status, failing one in error colour',
        (tester) async {
      await open(tester);
      await scrollTo(tester, find.textContaining('Timed out after 15s'));
      expect(
          find.textContaining(AppStrings.sourceFailed('Timed out after 15s')),
          findsOneWidget);
    });

    testWidgets('toggle a source off', (tester) async {
      await open(tester);
      final tile = find.byKey(const ValueKey('source-arbeitnow'));
      await scrollTo(tester, tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(sources().firstWhere((s) => s.id == 'arbeitnow').enabled, isFalse);
    });

    testWidgets('add custom feed asks permission, then lists it',
        (tester) async {
      await open(tester);
      await scrollTo(tester, find.byKey(const Key('add-source')));
      await tester.enterText(find.byKey(const Key('add-source')),
          'https://jobs.example.org/feed.xml');
      await tester.tap(find.byTooltip(AppStrings.addSource));
      await tester.pumpAndSettle();
      expect(api.grantedOrigins, {'https://jobs.example.org/*'});
      expect(sources().last.url, 'https://jobs.example.org/feed.xml');
      expect(find.text('jobs.example.org'), findsOneWidget);
    });

    testWidgets('invalid URL is caught inline', (tester) async {
      await open(tester);
      await scrollTo(tester, find.byKey(const Key('add-source')));
      await tester.enterText(find.byKey(const Key('add-source')), 'example');
      await tester.tap(find.byTooltip(AppStrings.addSource));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.invalidUrl), findsOneWidget);
      expect(api.grantedOrigins, isEmpty);
    });

    testWidgets('denied permission shows an error snackbar', (tester) async {
      api.grantPermissions = false;
      await open(tester);
      await scrollTo(tester, find.byKey(const Key('add-source')));
      await tester.enterText(
          find.byKey(const Key('add-source')), 'https://example.org/rss');
      await tester.tap(find.byTooltip(AppStrings.addSource));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.permissionDenied), findsOneWidget);
      expect(sources(), hasLength(4));
    });
  });

  group('import / export', () {
    testWidgets('export downloads JSON', (tester) async {
      await open(tester);
      await scrollTo(tester, find.text(AppStrings.exportProfile));
      await tester.tap(find.text(AppStrings.exportProfile));
      await tester.pumpAndSettle();
      expect(api.downloads.keys, ['job-radar-profile.json']);
      expect(find.text(AppStrings.exported), findsOneWidget);
    });

    testWidgets('import dialog validates, then replaces the profile',
        (tester) async {
      await open(tester);
      await scrollTo(tester, find.text(AppStrings.importProfile));
      await tester.tap(find.text(AppStrings.importProfile));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('import-json')), '{oops');
      await tester.tap(find.text(AppStrings.import));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.invalidProfile), findsOneWidget);

      const next = Profile(skills: [SkillKeyword('Rust', 8)]);
      await tester.enterText(
          find.byKey(const Key('import-json')), jsonEncode(next.toJson()));
      await tester.tap(find.text(AppStrings.import));
      await tester.pumpAndSettle();
      expect(profile(), next);
      expect(find.text(AppStrings.imported), findsOneWidget);
    });
  });

  testWidgets('options page width: content is centred and capped',
      (tester) async {
    await open(tester, size: const Size(1280, 900));
    final list = tester.getRect(find.descendant(
        of: find.byType(SettingsPage), matching: find.byType(ListView)));
    expect(list.width, lessThanOrEqualTo(720));
    expect(list.center.dx, closeTo(640, 1));
  });

  testWidgets('settings meets tap-target and label guidelines', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });
}
