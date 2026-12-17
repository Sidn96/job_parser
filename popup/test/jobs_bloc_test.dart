import 'dart:convert';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:job_core/job_core.dart';
import 'package:job_radar_popup/app/strings.dart';
import 'package:job_radar_popup/data/demo_data.dart';
import 'package:job_radar_popup/data/memory_extension_api.dart';
import 'package:job_radar_popup/features/jobs/bloc/job_filters.dart';
import 'package:job_radar_popup/features/jobs/bloc/jobs_bloc.dart';

import 'helpers.dart';

void main() {
  late MemoryExtensionApi api;
  setUp(() => api = seededApi());

  JobsBloc build() => JobsBloc(repo(api), clock: () => now);

  Future<JobsBloc> started() async {
    final bloc = build()..add(const JobsStarted());
    await bloc.stream.firstWhere((s) => s.status == JobsStatus.ready);
    await pumpEventQueue();
    return bloc;
  }

  group('start', () {
    blocTest<JobsBloc, JobsState>(
      'loads ranked cache, remembers unseen ids, then marks all seen',
      build: build,
      act: (b) => b.add(const JobsStarted()),
      verify: (b) {
        expect(b.state.status, JobsStatus.ready);
        expect(b.state.jobs.map((j) => j.scored.job.title).first,
            'Senior Flutter Engineer');
        expect(b.state.newIds, hasLength(4));
        expect(api.sent.single.command, WorkerCommand.markSeen);
        expect(api.sent.single.ids, isEmpty);
        expect(api.jobs.every((j) => j.seen), isTrue);
        // Never fetches on open.
        expect(api.sent.any((r) => r.command == WorkerCommand.refreshNow),
            isFalse);
      },
    );

    blocTest<JobsBloc, JobsState>(
      'reports failing enabled sources',
      build: build,
      act: (b) => b.add(const JobsStarted()),
      verify: (b) {
        final failing = b.state.failingSources;
        expect(failing.single.$1.id, 'remoteok');
        expect(failing.single.$2, 'Timed out after 15s');
      },
    );

    blocTest<JobsBloc, JobsState>(
      'empty cache is ready with no jobs',
      build: () {
        api = apiWith([]);
        return build();
      },
      act: (b) => b.add(const JobsStarted()),
      verify: (b) {
        expect(b.state.status, JobsStatus.ready);
        expect(b.state.jobs, isEmpty);
      },
    );

    blocTest<JobsBloc, JobsState>(
      'storage read failure gives the failure state',
      build: () => JobsBloc(repo(_ThrowingApi()), clock: () => now),
      act: (b) => b.add(const JobsStarted()),
      expect: () => [
        isA<JobsState>()
            .having((s) => s.status, 'status', JobsStatus.failure)
            .having((s) => s.loadError, 'error', contains('disk on fire')),
      ],
    );

    blocTest<JobsBloc, JobsState>(
      'unreachable worker on markSeen shows a notice but keeps the list',
      build: () {
        api.responder = (_, __) async =>
            const WorkerResponse.error('Background worker unavailable');
        return build();
      },
      act: (b) => b.add(const JobsStarted()),
      verify: (b) {
        expect(b.state.status, JobsStatus.ready);
        expect(b.state.notice?.message, contains('unavailable'));
      },
    );
  });

  test('reloads when the worker writes new jobs', () async {
    final bloc = await started();
    await api.externalWrite({
      StorageKeys.jobs: jsonEncode([cachedJob('Fresh one').toJson()]),
    });
    await bloc.stream.first;
    expect(bloc.state.jobs.single.scored.job.title, 'Fresh one');
    await bloc.close();
  });

  group('refresh', () {
    test('reports new jobs and clears the flag', () async {
      api.responder = (r, _) async => const WorkerResponse.ok(newJobs: 3);
      final bloc = await started();
      bloc.add(const JobsRefreshRequested());
      final states = await bloc.stream.take(2).toList();
      expect(states[0].refreshing, isTrue);
      expect(states[1].refreshing, isFalse);
      expect(states[1].notice?.message, AppStrings.refreshDone(3));
      await bloc.close();
    });

    test('names failed sources', () async {
      api.responder = (r, _) async => r.command == WorkerCommand.refreshNow
          ? const WorkerResponse.ok(failedSources: ['remoteok'])
          : const WorkerResponse.ok();
      final bloc = await started();
      bloc.add(const JobsRefreshRequested());
      final s = await bloc.stream.firstWhere((s) => !s.refreshing);
      expect(s.notice?.message, contains('RemoteOK'));
      await bloc.close();
    });

    test('worker error becomes a notice', () async {
      final bloc = await started();
      api.responder = (_, __) async => const WorkerResponse.error('boom');
      bloc.add(const JobsRefreshRequested());
      final s = await bloc.stream.firstWhere((s) => !s.refreshing);
      expect(s.notice?.message, AppStrings.actionFailed('boom'));
      await bloc.close();
    });
  });

  group('card actions', () {
    test('apply marks applied, then opens the tab', () async {
      final bloc = await started();
      final job = bloc.state.jobs.first;
      bloc.add(JobApplyPressed(job.id));
      await bloc.stream.firstWhere((s) => s.jobs.first.applied);
      await pumpEventQueue();
      expect(api.openedTabs, [job.scored.job.url]);
      expect(api.sent.last.command, WorkerCommand.markApplied);
      expect(api.sent.last.ids, [job.id]);
      expect(api.jobs.firstWhere((j) => j.id == job.id).applied, isTrue);
      await bloc.close();
    });

    test('save toggles optimistically and rolls back on failure', () async {
      final bloc = await started();
      final id = bloc.state.jobs.first.id;
      bloc.add(JobSaveToggled(id));
      await bloc.stream.firstWhere((s) => s.jobs.first.saved);
      await pumpEventQueue();
      expect(api.sent.last.saved, isTrue);

      api.responder = (_, __) async => const WorkerResponse.error('nope');
      bloc.add(JobSaveToggled(id));
      final states = await bloc.stream.take(2).toList();
      expect(states[0].jobs.first.saved, isFalse); // optimistic
      expect(states[1].jobs.first.saved, isTrue); // rolled back
      expect(states[1].notice?.message, AppStrings.actionFailed('nope'));
      await bloc.close();
    });

    test('dismiss removes the job and tells the worker', () async {
      final bloc = await started();
      final id = bloc.state.jobs.first.id;
      bloc.add(JobDismissed(id));
      await bloc.stream.firstWhere((s) => s.jobs.length == 3);
      await pumpEventQueue();
      expect(api.sent.last.command, WorkerCommand.dismiss);
      expect(bloc.state.jobs.any((j) => j.id == id), isFalse);
      await bloc.close();
    });

    test('dismiss is restored when the worker fails', () async {
      final bloc = await started();
      api.responder = (_, __) async => const WorkerResponse.error('nope');
      bloc.add(JobDismissed(bloc.state.jobs.first.id));
      final states = await bloc.stream.take(2).toList();
      expect(states[0].jobs, hasLength(3));
      expect(states[1].jobs, hasLength(4));
      await bloc.close();
    });

    test('the applied mark reaches the worker before the tab opens', () async {
      // Opening the tab closes the real popup, so nothing after it is safe.
      final order = <String>[];
      api = demoExtensionApi(now: now, openTab: (_) => order.add('openTab'));
      api.responder = (r, a) {
        order.add(r.command.name);
        return MemoryExtensionApi.simulateWorker(r, a);
      };
      final bloc = await started();
      order.clear();
      bloc.add(JobApplyPressed(bloc.state.jobs.first.id));
      await bloc.stream.firstWhere((s) => s.jobs.first.applied);
      await pumpEventQueue();
      expect(order, ['markApplied', 'openTab']);
      await bloc.close();
    });

    test('a tab that fails to open is reported', () async {
      final failing = _FailingTabsApi(seededApi());
      api = failing;
      final bloc = await started();
      bloc.add(JobApplyPressed(bloc.state.jobs.first.id));
      final s = await bloc.stream.firstWhere((s) => s.notice != null);
      expect(s.notice?.message, contains('blocked'));
      await bloc.close();
    });

    test('a job without an http(s) link opens nothing', () async {
      final bad = cachedJob('Bad link');
      final broken = CachedJob(
          scored: ScoredJob(
              job: bad.scored.job.copyWith(url: 'javascript:alert(1)'),
              score: 50,
              matchedSkills: const [],
              matchedNegatives: const [],
              summary: JobSummary.empty));
      api.data[StorageKeys.jobs] = jsonEncode([broken.toJson()]);
      final bloc = await started();
      bloc.add(JobApplyPressed(broken.id));
      final s = await bloc.stream.firstWhere((s) => s.notice != null);
      expect(s.notice!.message, AppStrings.badJobLink);
      expect(api.openedTabs, isEmpty);
      expect(api.sent.where((r) => r.command == WorkerCommand.markApplied),
          isEmpty);
      await bloc.close();
    });
  });

  group('filters', () {
    final jobs = [
      cachedJob('Flutter Dev', score: 80, remote: true, source: 'remotive'),
      cachedJob('Dart Dev',
          score: 40, remote: false, source: 'arbeitnow', appliedAt: now),
      cachedJob('Mobile Lead',
          score: 20, source: 'remoteok', saved: true, company: 'Flutterly'),
    ];
    JobsState withFilters(JobFilters f) =>
        JobsState(status: JobsStatus.ready, jobs: jobs, filters: f);
    List<String> titles(JobFilters f) =>
        withFilters(f).visibleJobs.map((j) => j.scored.job.title).toList();

    test('min score', () {
      expect(
          titles(const JobFilters(minScore: 30)), ['Flutter Dev', 'Dart Dev']);
    });
    test('remote only excludes unknown and on-site', () {
      expect(titles(const JobFilters(remoteOnly: true)), ['Flutter Dev']);
    });
    test('hide applied / saved only', () {
      expect(titles(const JobFilters(hideApplied: true)),
          ['Flutter Dev', 'Mobile Lead']);
      expect(titles(const JobFilters(savedOnly: true)), ['Mobile Lead']);
    });
    test('source filter', () {
      expect(titles(const JobFilters(sources: {'arbeitnow', 'remoteok'})),
          ['Dart Dev', 'Mobile Lead']);
    });
    test('search covers title and company, case-insensitively', () {
      expect(titles(const JobFilters(query: 'FLUTTER')),
          ['Flutter Dev', 'Mobile Lead']);
      expect(titles(const JobFilters(query: '  ')), hasLength(3));
    });
    test('isNarrowing ignores the query', () {
      expect(const JobFilters(query: 'x').isNarrowing, isFalse);
      expect(const JobFilters(query: 'x').isActive, isTrue);
      expect(const JobFilters(minScore: 5).isNarrowing, isTrue);
    });

    blocTest<JobsBloc, JobsState>(
      'filter changes are emitted',
      build: build,
      act: (b) => b.add(const JobsFiltersChanged(JobFilters(minScore: 40))),
      expect: () => [
        isA<JobsState>().having((s) => s.filters.minScore, 'min', 40),
      ],
    );
  });
}

class _ThrowingApi extends MemoryExtensionApi {
  @override
  Future<Map<String, String>> read(List<String> keys) =>
      Future.error(StateError('disk on fire'));
}

class _FailingTabsApi extends MemoryExtensionApi {
  _FailingTabsApi(MemoryExtensionApi seed) : super(data: seed.data);
  @override
  Future<void> openTab(String url) => Future.error(StateError('blocked'));
}
