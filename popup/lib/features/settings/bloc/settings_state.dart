part of 'settings_bloc.dart';

enum SettingsStatus { loading, ready, failure }

@immutable
class SettingsNotice {
  const SettingsNotice(this.message, this.seq, {this.isError = false});
  final String message;
  final int seq;
  final bool isError;

  @override
  bool operator ==(Object other) =>
      other is SettingsNotice &&
      other.message == message &&
      other.seq == seq &&
      other.isError == isError;

  @override
  int get hashCode => Object.hash(message, seq, isError);
}

@immutable
class SettingsState {
  const SettingsState({
    this.status = SettingsStatus.loading,
    this.profile = Profile.empty,
    this.sources = const [],
    this.settings = const RadarSettings(),
    this.meta = const RadarMeta(),
    this.rates = ExchangeRates.none,
    this.loadError,
    this.notice,
  });

  final SettingsStatus status;
  final Profile profile;
  final List<FeedSource> sources;
  final RadarSettings settings;
  final RadarMeta meta;
  final ExchangeRates rates;
  final String? loadError;
  final SettingsNotice? notice;

  SettingsState copyWith({
    SettingsStatus? status,
    Profile? profile,
    List<FeedSource>? sources,
    RadarSettings? settings,
    RadarMeta? meta,
    ExchangeRates? rates,
    String? loadError,
    SettingsNotice? notice,
  }) =>
      SettingsState(
        status: status ?? this.status,
        profile: profile ?? this.profile,
        sources: sources ?? this.sources,
        settings: settings ?? this.settings,
        meta: meta ?? this.meta,
        rates: rates ?? this.rates,
        loadError: loadError ?? this.loadError,
        notice: notice ?? this.notice,
      );
}
