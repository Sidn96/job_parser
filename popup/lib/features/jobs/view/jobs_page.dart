import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/format.dart';
import '../../../app/routes.dart';
import '../../../app/strings.dart';
import '../../../app/theme.dart';
import '../bloc/job_filters.dart';
import '../bloc/jobs_bloc.dart';
import 'filter_panel.dart';
import 'job_card.dart';
import '../../../app/glyphs.dart';

class JobsPage extends StatefulWidget {
  const JobsPage({super.key});

  @override
  State<JobsPage> createState() => _JobsPageState();
}

class _JobsPageState extends State<JobsPage> {
  final _search = TextEditingController();
  bool _showFilters = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setFilters(JobFilters filters) =>
      context.read<JobsBloc>().add(JobsFiltersChanged(filters));

  @override
  Widget build(BuildContext context) {
    return BlocListener<JobsBloc, JobsState>(
      listenWhen: (a, b) => b.notice != null && a.notice != b.notice,
      listener: (context, state) => ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
            SnackBar(content: Text(renderable(state.notice!.message)))),
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: Gaps.maxContentWidth),
              child: BlocBuilder<JobsBloc, JobsState>(
                builder: (context, state) => Column(
                  children: [
                    _Header(state: state),
                    if (state.status == JobsStatus.ready) ...[
                      _SearchRow(
                        controller: _search,
                        filters: state.filters,
                        filtersOpen: _showFilters,
                        onToggleFilters: () =>
                            setState(() => _showFilters = !_showFilters),
                        onQuery: (q) =>
                            _setFilters(state.filters.copyWith(query: q)),
                      ),
                    ],
                    Expanded(
                      child: _Body(
                        state: state,
                        // Scroll with the list, so the 580px popup keeps
                        // room for jobs when filters are open.
                        leading: [
                          if (_showFilters)
                            FilterPanel(
                              filters: state.filters,
                              sources: state.sources,
                              onChanged: _setFilters,
                            ),
                          if (state.failingSources.isNotEmpty)
                            SourceErrorsBanner(failures: state.failingSources),
                        ],
                        onClearFilters: () {
                          _search.clear();
                          _setFilters(const JobFilters());
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.state});

  final JobsState state;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<JobsBloc>();
    final now = bloc.now();
    final theme = Theme.of(context);
    final lastRun = state.meta.lastRunAt;
    final subtitle = state.status != JobsStatus.ready
        ? null
        : [
            lastRun == null
                ? AppStrings.neverUpdated
                : AppStrings.updatedAgo(timeAgo(lastRun, now)),
            AppStrings.jobCount(state.visibleJobs.length, state.jobs.length),
          ].join(' · ');
    final refreshing = state.isRefreshing(now);

    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.lg, Gaps.sm, Gaps.xs, Gaps.xs),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(AppStrings.appTitle,
                      style: theme.textTheme.titleLarge
                          ?.copyWith(color: theme.colorScheme.primary)),
                ),
                if (subtitle != null)
                  Text(subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
          if (refreshing)
            const Padding(
              padding: EdgeInsets.all(Gaps.md),
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                    strokeWidth: 2.5, semanticsLabel: AppStrings.refreshing),
              ),
            )
          else
            IconButton(
              tooltip: AppStrings.refresh,
              onPressed: state.status == JobsStatus.loading
                  ? null
                  : () => bloc.add(const JobsRefreshRequested()),
              icon: const Icon(Icons.refresh),
            ),
          IconButton(
            tooltip: AppStrings.openSettings,
            onPressed: () => Navigator.of(context).pushNamed(Routes.settings),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
    );
  }
}

class _SearchRow extends StatelessWidget {
  const _SearchRow({
    required this.controller,
    required this.filters,
    required this.filtersOpen,
    required this.onToggleFilters,
    required this.onQuery,
  });

  final TextEditingController controller;
  final JobFilters filters;
  final bool filtersOpen;
  final VoidCallback onToggleFilters;
  final ValueChanged<String> onQuery;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.lg, 0, Gaps.sm, Gaps.sm),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              inputFormatters: renderableInput,
              onChanged: onQuery,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: AppStrings.searchHint,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: filters.query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: AppStrings.clearSearch,
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          controller.clear();
                          onQuery('');
                        },
                      ),
                isDense: true,
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip:
                filtersOpen ? AppStrings.hideFilters : AppStrings.showFilters,
            isSelected: filtersOpen,
            onPressed: onToggleFilters,
            icon: Badge(
              isLabelVisible: filters.isNarrowing,
              smallSize: 8,
              child: const Icon(Icons.tune),
            ),
          ),
        ],
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.state,
    required this.leading,
    required this.onClearFilters,
  });

  final JobsState state;

  /// Shown above the list (or message) and scrolled with it.
  final List<Widget> leading;
  final VoidCallback onClearFilters;

  Widget _scroll(List<Widget> slivers) => CustomScrollView(slivers: [
        for (final w in leading) SliverToBoxAdapter(child: w),
        ...slivers,
      ]);

  Widget _message(_Message message) => _scroll([
        SliverFillRemaining(hasScrollBody: false, child: message),
      ]);

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<JobsBloc>();
    switch (state.status) {
      case JobsStatus.loading:
        return const Center(
          child:
              CircularProgressIndicator(semanticsLabel: AppStrings.loadingJobs),
        );
      case JobsStatus.failure:
        return _Message(
          icon: Icons.error_outline,
          title: AppStrings.loadFailedTitle,
          body: state.loadError,
          action: FilledButton(
            onPressed: () => bloc.add(const JobsStarted()),
            child: const Text(AppStrings.retry),
          ),
        );
      case JobsStatus.ready:
        if (state.jobs.isEmpty) {
          return _message(_Message(
            icon: Icons.travel_explore,
            title: AppStrings.noJobsTitle,
            body: AppStrings.noJobsBody,
            action: Wrap(
              spacing: Gaps.sm,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.tonal(
                  onPressed: state.isRefreshing(bloc.now())
                      ? null
                      : () => bloc.add(const JobsRefreshRequested()),
                  child: const Text(AppStrings.refresh),
                ),
                OutlinedButton(
                  onPressed: () =>
                      Navigator.of(context).pushNamed(Routes.settings),
                  child: const Text(AppStrings.openSettings),
                ),
              ],
            ),
          ));
        }
        final visible = state.visibleJobs;
        if (visible.isEmpty) {
          return _message(_Message(
            icon: Icons.filter_alt_off_outlined,
            title: AppStrings.noFilteredJobsTitle,
            action: OutlinedButton(
              onPressed: onClearFilters,
              child: const Text(AppStrings.clearFilters),
            ),
          ));
        }
        final now = bloc.now();
        return _scroll([
          SliverPadding(
            padding:
                const EdgeInsets.fromLTRB(Gaps.md, Gaps.xs, Gaps.md, Gaps.lg),
            sliver: SliverList.separated(
              itemCount: visible.length,
              separatorBuilder: (_, __) => const SizedBox(height: Gaps.sm),
              itemBuilder: (context, i) {
                final job = visible[i];
                return JobCard(
                  key: ValueKey(job.id),
                  job: job,
                  threshold: state.settings.clampedThreshold,
                  now: now,
                  isNew: state.newIds.contains(job.id),
                  sourceName: state.sourceName(job.scored.job.sourceId),
                  salary: state.salaryOf(job),
                  onApply: () => bloc.add(JobApplyPressed(job.id)),
                  onDismiss: () => bloc.add(JobDismissed(job.id)),
                  onToggleSave: () => bloc.add(JobSaveToggled(job.id)),
                );
              },
            ),
          ),
        ]);
    }
  }
}

class _Message extends StatelessWidget {
  const _Message(
      {required this.icon, required this.title, this.body, this.action});

  final IconData icon;
  final String title;
  final String? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Gaps.lg * 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: Gaps.md),
            Text(title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium),
            if (body != null) ...[
              const SizedBox(height: Gaps.sm),
              Text(body!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
            if (action != null) ...[
              const SizedBox(height: Gaps.lg),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
