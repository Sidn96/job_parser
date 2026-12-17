part of 'jobs_bloc.dart';

enum JobsStatus { loading, ready, failure }

/// A one-off message for a snackbar; [seq] makes repeats of the same text
/// distinct so each is shown.
@immutable
class JobsNotice {
  const JobsNotice(this.message, this.seq);
  final String message;
  final int seq;

  @override
  bool operator ==(Object other) =>
      other is JobsNotice && other.message == message && other.seq == seq;

  @override
  int get hashCode => Object.hash(message, seq);
}

@immutable
class JobsState {
  const JobsState({
    this.status = JobsStatus.loading,
    this.jobs = const [],
    this.sources = const [],
    this.meta = const RadarMeta(),
    this.settings = const RadarSettings(),
    this.rates = ExchangeRates.none,
    this.filters = const JobFilters(),
    this.newIds = const {},
    this.refreshing = false,
    this.loadError,
    this.notice,
  });

  final JobsStatus status;

  /// All cached jobs, ranked.
  final List<CachedJob> jobs;
  final List<FeedSource> sources;
  final RadarMeta meta;
  final RadarSettings settings;
  final ExchangeRates rates;
  final JobFilters filters;

  /// Jobs that were unseen when the popup opened (shown with a "New" label).
  final Set<String> newIds;

  /// A refresh requested from this popup is in flight.
  final bool refreshing;
  final String? loadError;
  final JobsNotice? notice;

  List<CachedJob> get visibleJobs =>
      jobs.where(filters.matches).toList(growable: false);

  /// Enabled sources whose last fetch failed, with their error.
  List<(FeedSource, String)> get failingSources => [
        for (final s in sources)
          if (s.enabled)
            if (meta.sourceStatus[s.id]?.lastError case final error?)
              (s, error),
      ];

  /// Refreshing here, or the worker is mid-refresh (e.g. an alarm fired).
  bool isRefreshing(DateTime now) => refreshing || meta.isRefreshing(now);

  /// [job]'s salary for display: converted to the chosen currency when
  /// rates allow, with the listing's own wording kept for a tooltip.
  ({String text, String? original})? salaryOf(CachedJob job) {
    final salary = job.scored.job.salary;
    if (salary == null) return null;
    final shown = displaySalary(salary, settings.salaryCurrency, rates);
    return (
      text: shown.text,
      original: shown.converted ? formatSalary(salary) : null,
    );
  }

  String sourceName(String id) =>
      renderable(sources.where((s) => s.id == id).firstOrNull?.name ?? id);

  JobsState copyWith({
    JobsStatus? status,
    List<CachedJob>? jobs,
    List<FeedSource>? sources,
    RadarMeta? meta,
    RadarSettings? settings,
    ExchangeRates? rates,
    JobFilters? filters,
    Set<String>? newIds,
    bool? refreshing,
    String? loadError,
    JobsNotice? notice,
  }) =>
      JobsState(
        status: status ?? this.status,
        jobs: jobs ?? this.jobs,
        sources: sources ?? this.sources,
        meta: meta ?? this.meta,
        settings: settings ?? this.settings,
        rates: rates ?? this.rates,
        filters: filters ?? this.filters,
        newIds: newIds ?? this.newIds,
        refreshing: refreshing ?? this.refreshing,
        loadError: loadError ?? this.loadError,
        notice: notice ?? this.notice,
      );
}
