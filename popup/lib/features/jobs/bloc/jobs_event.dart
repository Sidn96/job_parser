part of 'jobs_bloc.dart';

sealed class JobsEvent {
  const JobsEvent();
}

/// Popup opened: read the cache, clear the badge, start listening.
final class JobsStarted extends JobsEvent {
  const JobsStarted();
}

/// Storage changed (worker refresh, rescore, or another page's edit).
final class _JobsStorageChanged extends JobsEvent {
  const _JobsStorageChanged(this.keys);
  final Set<String> keys;
}

final class JobsRefreshRequested extends JobsEvent {
  const JobsRefreshRequested();
}

final class JobApplyPressed extends JobsEvent {
  const JobApplyPressed(this.id);
  final String id;
}

final class JobDismissed extends JobsEvent {
  const JobDismissed(this.id);
  final String id;
}

final class JobSaveToggled extends JobsEvent {
  const JobSaveToggled(this.id);
  final String id;
}

final class JobsFiltersChanged extends JobsEvent {
  const JobsFiltersChanged(this.filters);
  final JobFilters filters;
}
