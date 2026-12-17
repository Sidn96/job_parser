import 'package:flutter/material.dart';
import 'package:job_core/job_core.dart';

import '../../../app/format.dart';
import '../../../app/strings.dart';
import '../../../app/theme.dart';

/// One ranked job. Actions are callbacks so the card stays stateless about
/// data; only the "show more" expansion is local UI state.
class JobCard extends StatefulWidget {
  const JobCard({
    super.key,
    required this.job,
    required this.threshold,
    required this.now,
    required this.isNew,
    required this.sourceName,
    this.salary,
    required this.onApply,
    required this.onDismiss,
    required this.onToggleSave,
  });

  final CachedJob job;
  final int threshold;
  final DateTime now;
  final bool isNew;
  final String sourceName;

  /// Display text, plus the listing's own wording when converted.
  final ({String text, String? original})? salary;
  final VoidCallback onApply;
  final VoidCallback onDismiss;
  final VoidCallback onToggleSave;

  @override
  State<JobCard> createState() => _JobCardState();
}

class _JobCardState extends State<JobCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cached = widget.job;
    final scored = cached.scored;
    final job = scored.job;
    final company =
        job.company.isEmpty ? AppStrings.unknownCompany : job.company;
    final posted = job.publishedAt == null
        ? AppStrings.dateUnknown
        : AppStrings.postedAgo(timeAgo(job.publishedAt!, widget.now));
    final score = formatScore(scored.score);
    final summary = scored.summary;
    final canExpand = summary.highlights.isNotEmpty;

    return Semantics(
      container: true,
      label: AppStrings.cardSemantics(
          title: job.title,
          company: company,
          score: score,
          posted: posted,
          salary: widget.salary?.text),
      child: Card(
        child: Padding(
          padding:
              const EdgeInsets.fromLTRB(Gaps.md, Gaps.md, Gaps.sm, Gaps.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(job.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(
                            [company, if (job.location.isNotEmpty) job.location]
                                .join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: Gaps.sm),
                  ScoreChip(score: scored.score, threshold: widget.threshold),
                ],
              ),
              if (widget.salary case final salary?) ...[
                const SizedBox(height: Gaps.xs),
                ExcludeSemantics(child: _SalaryLine(salary)),
              ],
              const SizedBox(height: Gaps.sm),
              Wrap(
                spacing: Gaps.xs,
                runSpacing: Gaps.xs,
                children: [
                  if (widget.isNew)
                    _Tag(AppStrings.newLabel,
                        background: scheme.tertiary,
                        foreground: scheme.onTertiary),
                  if (job.remote != null)
                    _Tag(job.remote! ? AppStrings.remote : AppStrings.onSite,
                        background: scheme.surfaceContainerHighest,
                        foreground: scheme.onSurfaceVariant),
                  if (cached.applied)
                    _Tag(AppStrings.applied,
                        background: scheme.secondary,
                        foreground: scheme.onSecondary),
                  for (final skill in scored.matchedSkills.take(6))
                    _Tag(skill,
                        background: scheme.secondaryContainer,
                        foreground: scheme.onSecondaryContainer,
                        semanticsLabel: AppStrings.matchedSkills([skill])),
                ],
              ),
              if (summary.lead.isNotEmpty) ...[
                const SizedBox(height: Gaps.sm),
                Text(summary.lead,
                    maxLines: _expanded ? null : 3,
                    overflow: _expanded ? null : TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall),
              ],
              if (_expanded)
                for (final h in summary.highlights)
                  Padding(
                    padding: const EdgeInsets.only(top: Gaps.xs),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('• ', style: theme.textTheme.bodySmall),
                        Expanded(
                            child: Text(h, style: theme.textTheme.bodySmall)),
                      ],
                    ),
                  ),
              Row(
                children: [
                  Expanded(
                    child: ExcludeSemantics(
                      child: Text(
                        '$posted · ${widget.sourceName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                  if (canExpand)
                    TextButton(
                      onPressed: () => setState(() => _expanded = !_expanded),
                      child: Text(_expanded
                          ? AppStrings.showLess
                          : AppStrings.showMore),
                    )
                  else
                    const SizedBox(height: kMinInteractiveDimension),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: cached.saved ? AppStrings.unsave : AppStrings.save,
                    isSelected: cached.saved,
                    onPressed: widget.onToggleSave,
                    icon: const Icon(Icons.bookmark_border),
                    selectedIcon: const Icon(Icons.bookmark),
                  ),
                  IconButton(
                    tooltip: AppStrings.dismiss,
                    onPressed: widget.onDismiss,
                    icon: const Icon(Icons.close),
                  ),
                  const SizedBox(width: Gaps.xs),
                  FilledButton.tonalIcon(
                    onPressed: widget.onApply,
                    icon: Icon(cached.applied ? Icons.check : Icons.open_in_new,
                        size: 18),
                    label: Text(
                        cached.applied ? AppStrings.applied : AppStrings.apply),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SalaryLine extends StatelessWidget {
  const _SalaryLine(this.salary);

  final ({String text, String? original}) salary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.tertiary;
    final line = Row(
      children: [
        Icon(Icons.payments_outlined, size: 16, color: color),
        const SizedBox(width: Gaps.xs),
        Flexible(
          child: Text(
            salary.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelLarge
                ?.copyWith(color: color, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
    final original = salary.original;
    return original == null
        ? line
        : Tooltip(message: AppStrings.salaryOriginal(original), child: line);
  }
}

class ScoreChip extends StatelessWidget {
  const ScoreChip({super.key, required this.score, required this.threshold});

  final double score;
  final int threshold;

  @override
  Widget build(BuildContext context) {
    final colors =
        ScoreColors.of(Theme.of(context).colorScheme, score, threshold);
    final text = formatScore(score);
    return Semantics(
      label: AppStrings.scoreLabel(text),
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minWidth: 40),
        padding:
            const EdgeInsets.symmetric(horizontal: Gaps.sm, vertical: Gaps.xs),
        decoration: BoxDecoration(
          color: colors.background,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: Theme.of(context)
              .textTheme
              .labelLarge
              ?.copyWith(color: colors.foreground, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.label,
      {required this.background,
      required this.foreground,
      this.semanticsLabel});

  final String label;
  final Color background;
  final Color foreground;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: Gaps.sm, vertical: 2),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          semanticsLabel: semanticsLabel,
          style: Theme.of(context)
              .textTheme
              .labelSmall
              ?.copyWith(color: foreground),
        ),
      );
}
