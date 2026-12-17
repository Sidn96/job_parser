part of 'settings_bloc.dart';

sealed class SettingsEvent {
  const SettingsEvent();
}

final class SettingsStarted extends SettingsEvent {
  const SettingsStarted();
}

final class _SettingsStorageChanged extends SettingsEvent {
  const _SettingsStorageChanged();
}

/// Any direct profile edit: weight/penalty change, removal, toggles,
/// location preference.
final class ProfileChanged extends SettingsEvent {
  const ProfileChanged(this.profile);
  final Profile profile;
}

final class SkillAdded extends SettingsEvent {
  const SkillAdded(this.keyword, {this.weight = 5});
  final String keyword;
  final int weight;
}

final class NegativeAdded extends SettingsEvent {
  const NegativeAdded(this.keyword,
      {this.penalty = NegativeKeyword.defaultPenalty});
  final String keyword;
  final double penalty;
}

final class SynonymAdded extends SettingsEvent {
  const SynonymAdded(this.alias, this.canonical);
  final String alias;
  final String canonical;
}

final class PreferencesChanged extends SettingsEvent {
  const PreferencesChanged(this.settings);
  final RadarSettings settings;
}

final class SourceToggled extends SettingsEvent {
  const SourceToggled(this.id, {required this.enabled});
  final String id;
  final bool enabled;
}

final class SourceAdded extends SettingsEvent {
  const SourceAdded(this.url);
  final String url;
}

final class SourceRemoved extends SettingsEvent {
  const SourceRemoved(this.id);
  final String id;
}

final class ProfileImported extends SettingsEvent {
  const ProfileImported(this.json);
  final String json;
}

final class ProfileExportRequested extends SettingsEvent {
  const ProfileExportRequested();
}
