import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:job_core/job_core.dart';

import '../../../app/glyphs.dart';
import '../../../app/strings.dart';
import '../../../data/radar_repository.dart';
import 'job_filters.dart';

part 'jobs_event.dart';
part 'jobs_state.dart';

/// Keys whose change means the list must be re-read.
const _watchedKeys = {
  StorageKeys.jobs,
  StorageKeys.meta,
  StorageKeys.sources,
  StorageKeys.settings,
  StorageKeys.rates,
};

/// The job list. Reads cached results only: opening the popup never fetches.
/// Job state changes are optimistic, then confirmed by the worker; on
/// failure they are rolled back and a notice is shown.
class JobsBloc extends Bloc<JobsEvent, JobsState> {
  JobsBloc(this._repository, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now,
        super(const JobsState()) {
    on<JobsStarted>(_onStarted);
    on<_JobsStorageChanged>(_onStorageChanged);
    on<JobsRefreshRequested>(_onRefresh);
    on<JobApplyPressed>(_onApply);
    on<JobDismissed>(_onDismiss);
    on<JobSaveToggled>(_onSaveToggled);
    on<JobsFiltersChanged>(
        (e, emit) => emit(state.copyWith(filters: e.filters)));
  }

  final RadarRepository _repository;
  final DateTime Function() _clock;
  StreamSubscription<Set<String>>? _subscription;
  int _noticeSeq = 0;

  DateTime now() => _clock().toUtc();

  JobsNotice _notice(String message) => JobsNotice(message, ++_noticeSeq);

  Future<void> _onStarted(JobsStarted event, Emitter<JobsState> emit) async {
    _subscription ??= _repository.changes.listen((keys) {
      if (keys.any(_watchedKeys.contains)) add(_JobsStorageChanged(keys));
    });
    try {
      final data = await _repository.load();
      emit(_withData(state, data).copyWith(
        status: JobsStatus.ready,
        newIds: {
          for (final j in data.jobs)
            if (!j.seen) j.id
        },
      ));
    } catch (e) {
      emit(state.copyWith(status: JobsStatus.failure, loadError: '$e'));
      return;
    }
    // Opening the popup counts as seeing every job: clears the badge.
    final response =
        await _repository.send(const WorkerRequest(WorkerCommand.markSeen));
    if (!response.ok) {
      emit(state.copyWith(
          notice: _notice(AppStrings.actionFailed(response.error!))));
    }
  }

  JobsState _withData(JobsState s, RadarState data) => s.copyWith(
        jobs: data.jobs,
        sources: data.sources,
        meta: data.meta,
        settings: data.settings,
        rates: data.rates,
      );

  Future<void> _onStorageChanged(
      _JobsStorageChanged event, Emitter<JobsState> emit) async {
    try {
      final data = await _repository.load();
      emit(_withData(state, data).copyWith(status: JobsStatus.ready));
    } catch (e) {
      emit(state.copyWith(notice: _notice(AppStrings.actionFailed('$e'))));
    }
  }

  Future<void> _onRefresh(
      JobsRefreshRequested event, Emitter<JobsState> emit) async {
    if (state.refreshing) return;
    emit(state.copyWith(refreshing: true));
    final r =
        await _repository.send(const WorkerRequest(WorkerCommand.refreshNow));
    final message = !r.ok
        ? AppStrings.actionFailed(r.error!)
        : r.failedSources.isEmpty
            ? AppStrings.refreshDone(r.newJobs)
            : AppStrings.refreshPartial(
                r.newJobs, r.failedSources.map(state.sourceName).toList());
    emit(state.copyWith(refreshing: false, notice: _notice(message)));
  }

  Future<void> _onApply(JobApplyPressed event, Emitter<JobsState> emit) async {
    final job = _find(event.id);
    if (job == null) return;
    final url = job.scored.job.url;
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
      emit(state.copyWith(notice: _notice(AppStrings.badJobLink)));
      return;
    }
    // Record the application first: Chrome closes the toolbar popup as soon
    // as the new tab takes focus, which would cut off a later message.
    await _optimistic(
      emit,
      (j) => j.id == event.id ? j.copyWith(seen: true, appliedAt: now()) : j,
      WorkerRequest(WorkerCommand.markApplied, ids: [event.id]),
    );
    try {
      await _repository.openTab(url);
    } catch (e) {
      emit(state.copyWith(notice: _notice(AppStrings.actionFailed('$e'))));
    }
  }

  Future<void> _onDismiss(JobDismissed event, Emitter<JobsState> emit) async {
    final before = state.jobs;
    emit(state.copyWith(
      jobs: [
        for (final j in before)
          if (j.id != event.id) j
      ],
      notice: _notice(AppStrings.dismissed),
    ));
    final r = await _repository
        .send(WorkerRequest(WorkerCommand.dismiss, ids: [event.id]));
    if (!r.ok) {
      emit(state.copyWith(
          jobs: before, notice: _notice(AppStrings.actionFailed(r.error!))));
    }
  }

  Future<void> _onSaveToggled(
      JobSaveToggled event, Emitter<JobsState> emit) async {
    final job = _find(event.id);
    if (job == null) return;
    final saved = !job.saved;
    await _optimistic(
      emit,
      (j) => j.id == event.id ? j.copyWith(saved: saved) : j,
      WorkerRequest(WorkerCommand.setSaved, ids: [event.id], saved: saved),
    );
  }

  Future<void> _optimistic(
    Emitter<JobsState> emit,
    CachedJob Function(CachedJob) change,
    WorkerRequest request,
  ) async {
    final before = state.jobs;
    emit(state.copyWith(jobs: [for (final j in before) change(j)]));
    final r = await _repository.send(request);
    if (!r.ok) {
      emit(state.copyWith(
          jobs: before, notice: _notice(AppStrings.actionFailed(r.error!))));
    }
  }

  CachedJob? _find(String id) => state.jobs.firstWhereOrNull((j) => j.id == id);

  @override
  Future<void> close() async {
    await _subscription?.cancel();
    return super.close();
  }
}
