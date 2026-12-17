import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:job_core/job_core.dart';

import '../../../app/strings.dart';
import '../../../data/radar_repository.dart';
import 'validation.dart';

part 'settings_event.dart';
part 'settings_state.dart';

const _watchedKeys = {
  StorageKeys.profile,
  StorageKeys.sources,
  StorageKeys.settings,
  StorageKeys.meta,
  StorageKeys.rates,
};

/// Profile, sources and preferences. Every change is saved immediately;
/// the worker reacts to the storage change (rescore, reschedule, fetch).
class SettingsBloc extends Bloc<SettingsEvent, SettingsState> {
  SettingsBloc(this._repository) : super(const SettingsState()) {
    on<SettingsStarted>(_onStarted);
    on<_SettingsStorageChanged>(_onStorageChanged);
    on<ProfileChanged>(_onProfileChanged);
    on<SkillAdded>(_onSkillAdded);
    on<NegativeAdded>(_onNegativeAdded);
    on<SynonymAdded>(_onSynonymAdded);
    on<PreferencesChanged>(_onPreferencesChanged);
    on<SourceToggled>(_onSourceToggled);
    on<SourceRemoved>(_onSourceRemoved);
    on<SourceAdded>(_onSourceAdded);
    on<ProfileImported>(_onImported);
    on<ProfileExportRequested>(_onExport);
  }

  final RadarRepository _repository;
  StreamSubscription<Set<String>>? _subscription;
  int _noticeSeq = 0;

  SettingsNotice _notice(String message, {bool error = false}) =>
      SettingsNotice(message, ++_noticeSeq, isError: error);

  Future<void> _onStarted(
      SettingsStarted event, Emitter<SettingsState> emit) async {
    _subscription ??= _repository.changes.listen((keys) {
      if (keys.any(_watchedKeys.contains)) add(const _SettingsStorageChanged());
    });
    await _reload(emit,
        onError: (e) =>
            state.copyWith(status: SettingsStatus.failure, loadError: '$e'));
  }

  Future<void> _onStorageChanged(
          _SettingsStorageChanged event, Emitter<SettingsState> emit) =>
      _reload(emit,
          onError: (e) => state.copyWith(
              notice: _notice(AppStrings.actionFailed('$e'), error: true)));

  Future<void> _reload(Emitter<SettingsState> emit,
      {required SettingsState Function(Object) onError}) async {
    try {
      final data = await _repository.load();
      emit(state.copyWith(
        status: SettingsStatus.ready,
        profile: data.profile,
        sources: data.sources,
        settings: data.settings,
        meta: data.meta,
        rates: data.rates,
      ));
    } catch (e) {
      emit(onError(e));
    }
  }

  /// Emits [profile] then persists it; reverts on failure.
  Future<void> _saveProfile(Emitter<SettingsState> emit, Profile profile,
      {String? success}) async {
    final before = state.profile;
    emit(state.copyWith(profile: profile));
    try {
      await _repository.saveProfile(profile);
      if (success != null) emit(state.copyWith(notice: _notice(success)));
    } catch (e) {
      emit(state.copyWith(
          profile: before,
          notice: _notice(AppStrings.actionFailed('$e'), error: true)));
    }
  }

  Future<void> _saveSources(
      Emitter<SettingsState> emit, List<FeedSource> sources) async {
    final before = state.sources;
    emit(state.copyWith(sources: sources));
    try {
      await _repository.saveSources(sources);
    } catch (e) {
      emit(state.copyWith(
          sources: before,
          notice: _notice(AppStrings.actionFailed('$e'), error: true)));
    }
  }

  Future<void> _onProfileChanged(
          ProfileChanged event, Emitter<SettingsState> emit) =>
      _saveProfile(emit, event.profile);

  Future<void> _onSkillAdded(SkillAdded event, Emitter<SettingsState> emit) {
    final p = state.profile;
    final error =
        Validate.keyword(event.keyword, p.skills.map((s) => s.keyword));
    if (error != null) {
      emit(state.copyWith(notice: _notice(error, error: true)));
      return Future.value();
    }
    return _saveProfile(
        emit,
        p.copyWith(skills: [
          ...p.skills,
          SkillKeyword(event.keyword.trim(), event.weight),
        ]));
  }

  Future<void> _onNegativeAdded(
      NegativeAdded event, Emitter<SettingsState> emit) {
    final p = state.profile;
    final error =
        Validate.keyword(event.keyword, p.negatives.map((n) => n.keyword));
    if (error != null) {
      emit(state.copyWith(notice: _notice(error, error: true)));
      return Future.value();
    }
    return _saveProfile(
        emit,
        p.copyWith(negatives: [
          ...p.negatives,
          NegativeKeyword(event.keyword.trim(), event.penalty),
        ]));
  }

  Future<void> _onSynonymAdded(
      SynonymAdded event, Emitter<SettingsState> emit) {
    final p = state.profile;
    final error = Validate.synonym(event.alias, event.canonical, p.synonyms);
    if (error != null) {
      emit(state.copyWith(notice: _notice(error, error: true)));
      return Future.value();
    }
    return _saveProfile(
        emit,
        p.copyWith(synonyms: {
          ...p.synonyms,
          event.alias.trim().toLowerCase():
              event.canonical.trim().toLowerCase(),
        }));
  }

  Future<void> _onPreferencesChanged(
      PreferencesChanged event, Emitter<SettingsState> emit) async {
    final before = state.settings;
    final next = event.settings;
    if (next == before) return;
    emit(state.copyWith(settings: next));
    try {
      await _repository.saveSettings(next);
    } catch (e) {
      emit(state.copyWith(
          settings: before,
          notice: _notice(AppStrings.actionFailed('$e'), error: true)));
    }
  }

  Future<void> _onSourceToggled(
          SourceToggled event, Emitter<SettingsState> emit) =>
      _saveSources(emit, [
        for (final s in state.sources)
          s.id == event.id ? s.copyWith(enabled: event.enabled) : s,
      ]);

  Future<void> _onSourceRemoved(
          SourceRemoved event, Emitter<SettingsState> emit) =>
      _saveSources(emit, [
        for (final s in state.sources)
          if (s.id != event.id || s.builtIn) s,
      ]);

  Future<void> _onSourceAdded(
      SourceAdded event, Emitter<SettingsState> emit) async {
    final error = Validate.feedUrl(event.url, state.sources);
    if (error != null) {
      emit(state.copyWith(notice: _notice(error, error: true)));
      return;
    }
    final url = event.url.trim();
    // First await of the handler, so it still runs in the click's
    // user-activation window that chrome.permissions.request requires.
    final bool granted;
    try {
      granted = await _repository.requestAccess(url);
    } catch (e) {
      emit(state.copyWith(
          notice: _notice(AppStrings.actionFailed('$e'), error: true)));
      return;
    }
    if (!granted) {
      emit(state.copyWith(
          notice: _notice(AppStrings.permissionDenied, error: true)));
      return;
    }
    final source = FeedSource(
      id: customSourceId(url),
      name: Uri.parse(url).host.replaceFirst(RegExp(r'^www\.'), ''),
      url: url,
      kind: FeedKind.auto,
    );
    await _saveSources(emit, [...state.sources, source]);
  }

  Future<void> _onImported(
      ProfileImported event, Emitter<SettingsState> emit) async {
    final profile = Validate.profileJson(event.json);
    if (profile == null) {
      emit(state.copyWith(
          notice: _notice(AppStrings.invalidProfile, error: true)));
      return;
    }
    await _saveProfile(emit, profile, success: AppStrings.imported);
  }

  Future<void> _onExport(
      ProfileExportRequested event, Emitter<SettingsState> emit) async {
    try {
      await _repository.exportProfile(state.profile);
      emit(state.copyWith(notice: _notice(AppStrings.exported)));
    } catch (e) {
      emit(state.copyWith(
          notice: _notice(AppStrings.actionFailed('$e'), error: true)));
    }
  }

  /// Stable id for a custom feed, derived from its canonical URL.
  static String customSourceId(String url) =>
      'custom-${jobIdForUrl(url).substring(0, 12)}';

  @override
  Future<void> close() async {
    await _subscription?.cancel();
    return super.close();
  }
}
