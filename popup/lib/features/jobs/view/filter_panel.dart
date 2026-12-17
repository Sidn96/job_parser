import 'package:flutter/material.dart';
import 'package:job_core/job_core.dart';

import '../../../app/strings.dart';
import '../../../app/theme.dart';
import '../bloc/job_filters.dart';
import '../../../app/glyphs.dart';

class FilterPanel extends StatelessWidget {
  const FilterPanel({
    super.key,
    required this.filters,
    required this.sources,
    required this.onChanged,
  });

  final JobFilters filters;
  final List<FeedSource> sources;
  final ValueChanged<JobFilters> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.lg, 0, Gaps.lg, Gaps.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(AppStrings.minScore, style: theme.textTheme.labelLarge),
              Expanded(
                child: Slider(
                  value: filters.minScore.toDouble(),
                  max: 100,
                  divisions: 20,
                  label: AppStrings.minScoreValue(filters.minScore),
                  semanticFormatterCallback: (v) =>
                      AppStrings.minScoreValue(v.round()),
                  onChanged: (v) =>
                      onChanged(filters.copyWith(minScore: v.round())),
                ),
              ),
              SizedBox(
                width: 36,
                child: Text(AppStrings.minScoreValue(filters.minScore),
                    style: theme.textTheme.labelLarge),
              ),
            ],
          ),
          Wrap(
            spacing: Gaps.sm,
            runSpacing: Gaps.xs,
            children: [
              FilterChip(
                label: const Text(AppStrings.remoteOnly),
                selected: filters.remoteOnly,
                onSelected: (v) => onChanged(filters.copyWith(remoteOnly: v)),
              ),
              FilterChip(
                label: const Text(AppStrings.hideApplied),
                selected: filters.hideApplied,
                onSelected: (v) => onChanged(filters.copyWith(hideApplied: v)),
              ),
              FilterChip(
                label: const Text(AppStrings.savedOnly),
                selected: filters.savedOnly,
                onSelected: (v) => onChanged(filters.copyWith(savedOnly: v)),
              ),
              FilterChip(
                label: const Text(AppStrings.withSalary),
                selected: filters.withSalary,
                onSelected: (v) => onChanged(filters.copyWith(withSalary: v)),
              ),
            ],
          ),
          const SizedBox(height: Gaps.sm),
          Text(AppStrings.sources, style: theme.textTheme.labelLarge),
          const SizedBox(height: Gaps.xs),
          Wrap(
            spacing: Gaps.sm,
            runSpacing: Gaps.xs,
            children: [
              ChoiceChip(
                label: const Text(AppStrings.allSources),
                selected: filters.sources.isEmpty,
                onSelected: (_) => onChanged(filters.copyWith(sources: {})),
              ),
              for (final s in sources.where((s) => s.enabled))
                FilterChip(
                  label: Text(renderable(s.name)),
                  selected: filters.sources.contains(s.id),
                  onSelected: (on) => onChanged(filters.copyWith(
                    sources: on
                        ? {...filters.sources, s.id}
                        : ({...filters.sources}..remove(s.id)),
                  )),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Per-source fetch failures, collapsed to one line by default.
class SourceErrorsBanner extends StatelessWidget {
  const SourceErrorsBanner({super.key, required this.failures});

  final List<(FeedSource, String)> failures;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gaps.md, 0, Gaps.md, Gaps.sm),
      child: Material(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            iconColor: scheme.onErrorContainer,
            collapsedIconColor: scheme.onErrorContainer,
            leading: Icon(Icons.warning_amber_rounded,
                color: scheme.onErrorContainer),
            title: Text(AppStrings.sourcesFailing(failures.length),
                style:
                    text.labelLarge?.copyWith(color: scheme.onErrorContainer)),
            childrenPadding:
                const EdgeInsets.fromLTRB(Gaps.lg, 0, Gaps.lg, Gaps.md),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (source, error) in failures)
                Padding(
                  padding: const EdgeInsets.only(top: Gaps.xs),
                  child: Text(
                      renderable(AppStrings.sourceError(source.name, error)),
                      style: text.bodySmall
                          ?.copyWith(color: scheme.onErrorContainer)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
