import 'dart:convert';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:job_core/job_core.dart';
import 'package:job_radar_popup/app/strings.dart';
import 'package:job_radar_popup/data/memory_extension_api.dart';
import 'package:job_radar_popup/features/settings/bloc/settings_bloc.dart';
import 'package:job_radar_popup/features/settings/bloc/validation.dart';

import 'helpers.dart';

void main() {
  late MemoryExtensionApi api;
  setUp(() => api = seededApi());

  Profile storedProfile() => Profile.fromJson(
      jsonDecode(api.data[StorageKeys.profile]!) as Map<String, Object?>);
  List<FeedSource> storedSources() => [
        for (final s in jsonDecode(api.data[StorageKeys.sources]!) as List)
          FeedSource.fromJson(s as Map<String, Object?>),
      ];
  RadarSettings storedSettings() => RadarSettings.fromJson(
      jsonDecode(api.data[StorageKeys.settings]!) as Map<String, Object?>);

  Future<SettingsBloc> started() async {
    final bloc = SettingsBloc(repo(api))..add(const SettingsStarted());
    await bloc.stream.firstWhere((s) => s.status == SettingsStatus.ready);
    return bloc;
  }

  Future<SettingsState> next(SettingsBloc bloc, SettingsEvent e,
      [bool Function(SettingsState)? until]) async {
    final f = until == null ? bloc.stream.first : bloc.stream.firstWhere(until);
    bloc.add(e);
    final s = await f;
    await pumpEventQueue();
    return s;
  }

  blocTest<SettingsBloc, SettingsState>(
    'loads profile, sources, settings and status',
    build: () => SettingsBloc(repo(api)),
    act: (b) => b.add(const SettingsStarted()),
    expect: () => [
      isA<SettingsState>()
          .having((s) => s.status, 'status', SettingsStatus.ready)
          .having((s) => s.profile, 'profile', starterProfile)
          .having((s) => s.sources.length, 'sources', 4)
          .having((s) => s.meta.sourceStatus['remoteok']?.lastError, 'error',
              isNotNull),
    ],
  );

  test('skills: add, change weight, remove — each saved', () async {
    final bloc = await started();
    await next(bloc, const SkillAdded(' Kotlin ', weight: 7));
    expect(storedProfile().skills.last, const SkillKeyword('Kotlin', 7));

    final p = bloc.state.profile;
    await next(
        bloc,
        ProfileChanged(p.copyWith(
            skills: [...p.skills]..last = const SkillKeyword('Kotlin', 2))));
    expect(storedProfile().skills.last.weight, 2);

    await next(
        bloc, ProfileChanged(p.copyWith(skills: [...p.skills]..removeLast())));
    expect(storedProfile().skills.map((s) => s.keyword),
        isNot(contains('Kotlin')));
    await bloc.close();
  });

  test('duplicate or empty skill is rejected without saving', () async {
    final bloc = await started();
    final before = api.data[StorageKeys.profile];
    var s = await next(bloc, const SkillAdded('flutter'));
    expect(s.notice?.message, AppStrings.duplicateKeyword('flutter'));
    expect(s.notice?.isError, isTrue);
    s = await next(bloc, const SkillAdded('   '));
    expect(s.notice?.message, AppStrings.emptyKeyword);
    expect(api.data[StorageKeys.profile], before);
    await bloc.close();
  });

  test('negatives and synonyms', () async {
    final bloc = await started();
    await next(bloc, const NegativeAdded('PHP', penalty: 50));
    expect(storedProfile().negatives.last, const NegativeKeyword('PHP', 50));

    await next(bloc, const SynonymAdded('RN', 'React Native'));
    expect(storedProfile().synonyms['rn'], 'react native');

    final s = await next(bloc, const SynonymAdded('k8s', 'x'));
    expect(s.notice?.message, AppStrings.duplicateKeyword('k8s'));
    await bloc.close();
  });

  test('preferences save; identical values are not rewritten', () async {
    final bloc = await started();
    await next(bloc,
        PreferencesChanged(bloc.state.settings.copyWith(scoreThreshold: 30)));
    expect(storedSettings().scoreThreshold, 30);

    final writes = api.data[StorageKeys.settings];
    bloc.add(PreferencesChanged(bloc.state.settings));
    await pumpEventQueue();
    expect(api.data[StorageKeys.settings], same(writes));
    await bloc.close();
  });

  group('sources', () {
    test('toggle saves', () async {
      final bloc = await started();
      await next(bloc, const SourceToggled('arbeitnow', enabled: false));
      expect(storedSources().firstWhere((s) => s.id == 'arbeitnow').enabled,
          isFalse);
      await bloc.close();
    });

    test('adding a custom feed requests host permission first', () async {
      final bloc = await started();
      await next(bloc, const SourceAdded('https://www.example.org/jobs.rss'),
          (s) => s.sources.length == 5);
      expect(api.grantedOrigins, {'https://www.example.org/*'});
      final added = storedSources().last;
      expect(added.name, 'example.org');
      expect(added.kind, FeedKind.auto);
      expect(added.builtIn, isFalse);
      expect(added.id, startsWith('custom-'));
      await bloc.close();
    });

    test('denied permission adds nothing', () async {
      api.grantPermissions = false;
      final bloc = await started();
      final s = await next(bloc, const SourceAdded('https://example.org/feed'));
      expect(s.notice?.message, AppStrings.permissionDenied);
      expect(storedSources(), hasLength(4));
      await bloc.close();
    });

    test('invalid and duplicate URLs are rejected before asking', () async {
      final bloc = await started();
      var s = await next(bloc, const SourceAdded('ftp://example.org/x'));
      expect(s.notice?.message, AppStrings.invalidUrl);
      s = await next(
          bloc,
          const SourceAdded(
              'https://remotive.com/api/remote-jobs?utm_source=x'));
      expect(s.notice?.message, AppStrings.duplicateSource);
      expect(api.grantedOrigins, isEmpty);
      await bloc.close();
    });

    test('custom sources can be removed, built-in ones cannot', () async {
      final bloc = await started();
      await next(bloc, const SourceAdded('https://example.org/feed'),
          (s) => s.sources.length == 5);
      final id = bloc.state.sources.last.id;
      await next(bloc, SourceRemoved(id));
      expect(storedSources().map((s) => s.id), isNot(contains(id)));

      bloc.add(const SourceRemoved('remotive'));
      await pumpEventQueue();
      expect(storedSources(), hasLength(4));
      await bloc.close();
    });
  });

  group('import / export', () {
    test('export downloads the profile as JSON', () async {
      final bloc = await started();
      final s = await next(bloc, const ProfileExportRequested());
      expect(s.notice?.message, AppStrings.exported);
      final text = api.downloads['job-radar-profile.json']!;
      expect(Profile.fromJson(jsonDecode(text) as Map<String, Object?>),
          starterProfile);
      await bloc.close();
    });

    test('import round-trips an exported profile', () async {
      const imported = Profile(
        skills: [SkillKeyword('Rust', 9)],
        synonyms: {'rs': 'rust'},
      );
      final bloc = await started();
      final s = await next(bloc, ProfileImported(jsonEncode(imported.toJson())),
          (s) => s.notice != null);
      expect(s.notice?.message, AppStrings.imported);
      expect(storedProfile(), imported);
      await bloc.close();
    });

    test('invalid JSON is rejected', () async {
      final bloc = await started();
      for (final bad in ['nope', '[]', '{"skills": 3}']) {
        final s = await next(bloc, ProfileImported(bad));
        expect(s.notice?.message, AppStrings.invalidProfile);
      }
      expect(storedProfile(), starterProfile);
      await bloc.close();
    });
  });

  test('reloads when another page changes storage', () async {
    final bloc = await started();
    await api.externalWrite({
      StorageKeys.settings:
          jsonEncode(const RadarSettings(fetchIntervalMinutes: 5).toJson()),
    });
    final s = await bloc.stream.first;
    expect(s.settings.fetchIntervalMinutes, 5);
    await bloc.close();
  });

  test('a failed save reverts and reports', () async {
    final failing = _FailingWrites(seededApi());
    final bloc = SettingsBloc(repo(failing))..add(const SettingsStarted());
    await bloc.stream.firstWhere((s) => s.status == SettingsStatus.ready);
    bloc.add(const SkillAdded('Go'));
    final states = await bloc.stream.take(2).toList();
    expect(states[0].profile.skills.last.keyword, 'Go');
    expect(states[1].profile, starterProfile);
    expect(states[1].notice?.isError, isTrue);
    await bloc.close();
  });

  group('Validate', () {
    test('keyword is trimmed and case-insensitive', () {
      expect(Validate.keyword(' Dart ', ['flutter']), isNull);
      expect(Validate.keyword('DART', ['dart']), isNotNull);
    });
    test('feed URL needs http(s) and a host', () {
      expect(Validate.feedUrl('https://a.io/feed', const []), isNull);
      expect(Validate.feedUrl('javascript:alert(1)', const []), isNotNull);
      expect(Validate.feedUrl('https://', const []), isNotNull);
      expect(Validate.feedUrl('not a url', const []), isNotNull);
    });
    test('custom source ids are stable per canonical URL', () {
      expect(SettingsBloc.customSourceId('https://A.io/feed/?utm_source=x'),
          SettingsBloc.customSourceId('https://a.io/feed'));
    });
  });
}

class _FailingWrites extends MemoryExtensionApi {
  _FailingWrites(MemoryExtensionApi seed) : super(data: seed.data);
  @override
  Future<void> write(Map<String, String> values) =>
      Future.error(StateError('quota'));
}
