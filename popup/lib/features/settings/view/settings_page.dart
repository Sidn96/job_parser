import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:job_core/job_core.dart';

import '../../../app/format.dart';
import '../../../app/strings.dart';
import '../../../app/theme.dart';
import '../bloc/settings_bloc.dart';
import '../bloc/validation.dart';
import 'settings_widgets.dart';
import '../../../app/glyphs.dart';

/// Fetch intervals offered in the picker (minutes).
const intervalChoices = [1, 5, 15, 30, 60, 120, 360, 720, 1440];
const penaltyChoices = [5, 10, 20, 30, 50, 100];

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, this.showBack = true});

  /// False when opened as the extension's options page (no list to go back to).
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    return BlocListener<SettingsBloc, SettingsState>(
      listenWhen: (a, b) => b.notice != null && a.notice != b.notice,
      listener: (context, state) {
        final scheme = Theme.of(context).colorScheme;
        final notice = state.notice!;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(renderable(notice.message),
                style: notice.isError
                    ? TextStyle(color: scheme.onErrorContainer)
                    : null),
            backgroundColor: notice.isError ? scheme.errorContainer : null,
          ));
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: showBack && Navigator.of(context).canPop()
              ? IconButton(
                  tooltip: AppStrings.back,
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => Navigator.of(context).maybePop(),
                )
              : null,
          title: const Text(AppStrings.settingsTitle),
        ),
        body: BlocBuilder<SettingsBloc, SettingsState>(
          builder: (context, state) => switch (state.status) {
            SettingsStatus.loading =>
              const Center(child: CircularProgressIndicator()),
            SettingsStatus.failure => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(AppStrings.loadSettingsFailed),
                    if (state.loadError != null) Text(state.loadError!),
                    const SizedBox(height: Gaps.md),
                    FilledButton(
                      onPressed: () => context
                          .read<SettingsBloc>()
                          .add(const SettingsStarted()),
                      child: const Text(AppStrings.retry),
                    ),
                  ],
                ),
              ),
            SettingsStatus.ready => Center(
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: Gaps.maxContentWidth),
                  child: ListView(
                    padding: const EdgeInsets.all(Gaps.md),
                    children: [
                      _SkillsSection(profile: state.profile),
                      _NegativesSection(profile: state.profile),
                      _SynonymsSection(profile: state.profile),
                      _PreferencesSection(
                          profile: state.profile, settings: state.settings),
                      _SalarySection(
                          settings: state.settings, rates: state.rates),
                      _SourcesSection(sources: state.sources, meta: state.meta),
                      const _ProfileSection(),
                    ],
                  ),
                ),
              ),
          },
        ),
      ),
    );
  }
}

class _SkillsSection extends StatelessWidget {
  const _SkillsSection({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<SettingsBloc>();
    return SettingsSection(
      title: AppStrings.skillsSection,
      help: AppStrings.skillsHelp,
      children: [
        for (final (i, skill) in profile.skills.indexed)
          _KeywordRow(
            key: ValueKey('skill-${skill.keyword}'),
            keyword: skill.keyword,
            valueLabel: AppStrings.weight,
            value: skill.clampedWeight,
            choices: [
              for (var w = SkillKeyword.minWeight;
                  w <= SkillKeyword.maxWeight;
                  w++)
                w,
            ],
            format: AppStrings.weightValue,
            removeLabel: AppStrings.removeSkill,
            onChanged: (w) => bloc.add(ProfileChanged(profile.copyWith(
              skills: [...profile.skills]..[i] = SkillKeyword(skill.keyword, w),
            ))),
            onRemove: () => bloc.add(ProfileChanged(profile.copyWith(
              skills: [...profile.skills]..removeAt(i),
            ))),
          ),
        const SizedBox(height: Gaps.sm),
        AddRow(
          fieldKeys: const [Key('add-skill')],
          hints: const [AppStrings.skillHint],
          buttonLabel: AppStrings.addSkill,
          validate: (v) =>
              Validate.keyword(v[0], profile.skills.map((s) => s.keyword)),
          onAdd: (v) => bloc.add(SkillAdded(v[0])),
        ),
      ],
    );
  }
}

class _NegativesSection extends StatelessWidget {
  const _NegativesSection({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<SettingsBloc>();
    return SettingsSection(
      title: AppStrings.negativesSection,
      help: AppStrings.negativesHelp,
      children: [
        for (final (i, n) in profile.negatives.indexed)
          _KeywordRow(
            key: ValueKey('negative-${n.keyword}'),
            keyword: n.keyword,
            valueLabel: AppStrings.penalty,
            value: n.penalty.round(),
            choices: {...penaltyChoices, n.penalty.round()}.toList()..sort(),
            format: AppStrings.penaltyValue,
            removeLabel: AppStrings.removeNegative,
            onChanged: (p) => bloc.add(ProfileChanged(profile.copyWith(
              negatives: [...profile.negatives]..[i] =
                  NegativeKeyword(n.keyword, p.toDouble()),
            ))),
            onRemove: () => bloc.add(ProfileChanged(profile.copyWith(
              negatives: [...profile.negatives]..removeAt(i),
            ))),
          ),
        const SizedBox(height: Gaps.sm),
        AddRow(
          fieldKeys: const [Key('add-negative')],
          hints: const [AppStrings.negativeHint],
          buttonLabel: AppStrings.addNegative,
          validate: (v) =>
              Validate.keyword(v[0], profile.negatives.map((n) => n.keyword)),
          onAdd: (v) => bloc.add(NegativeAdded(v[0])),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text(AppStrings.excludeInTitle),
          value: profile.excludeNegativeInTitle,
          onChanged: (v) => bloc
              .add(ProfileChanged(profile.copyWith(excludeNegativeInTitle: v))),
        ),
      ],
    );
  }
}

class _SynonymsSection extends StatelessWidget {
  const _SynonymsSection({required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<SettingsBloc>();
    return SettingsSection(
      title: AppStrings.synonymsSection,
      help: AppStrings.synonymsHelp,
      children: [
        Wrap(
          spacing: Gaps.sm,
          runSpacing: Gaps.xs,
          children: [
            for (final e in profile.synonyms.entries)
              InputChip(
                label: Text(renderable(AppStrings.synonymRow(e.key, e.value))),
                deleteButtonTooltipMessage: AppStrings.removeSynonym,
                onDeleted: () => bloc.add(ProfileChanged(profile.copyWith(
                  synonyms: {...profile.synonyms}..remove(e.key),
                ))),
              ),
          ],
        ),
        const SizedBox(height: Gaps.sm),
        AddRow(
          fieldKeys: const [Key('add-alias'), Key('add-canonical')],
          hints: const [AppStrings.aliasHint, AppStrings.canonicalHint],
          buttonLabel: AppStrings.addSynonym,
          validate: (v) => Validate.synonym(v[0], v[1], profile.synonyms),
          onAdd: (v) => bloc.add(SynonymAdded(v[0], v[1])),
        ),
      ],
    );
  }
}

class _PreferencesSection extends StatelessWidget {
  const _PreferencesSection({required this.profile, required this.settings});

  final Profile profile;
  final RadarSettings settings;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<SettingsBloc>();
    final theme = Theme.of(context);
    final location = profile.location ?? const LocationPreference();
    final interval = settings.fetchIntervalMinutes;
    return SettingsSection(
      title: AppStrings.preferencesSection,
      children: [
        Text(AppStrings.thresholdLabel, style: theme.textTheme.labelLarge),
        Row(
          children: [
            Expanded(
              child: _ThresholdSlider(
                value: settings.clampedThreshold,
                onChangeEnd: (v) => bloc.add(
                    PreferencesChanged(settings.copyWith(scoreThreshold: v))),
              ),
            ),
          ],
        ),
        Text(AppStrings.thresholdHelp,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: Gaps.md),
        Row(
          children: [
            Expanded(
                child: Text(AppStrings.intervalLabel,
                    style: theme.textTheme.labelLarge)),
            DropdownButton<int>(
              key: const Key('interval'),
              value: interval,
              items: [
                for (final m in {...intervalChoices, interval}.toList()..sort())
                  DropdownMenuItem(
                      value: m, child: Text(AppStrings.intervalOption(m))),
              ],
              onChanged: (m) => bloc.add(PreferencesChanged(
                  settings.copyWith(fetchIntervalMinutes: m))),
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text(AppStrings.preferRemote),
          value: location.remoteOnly,
          onChanged: (v) => bloc.add(ProfileChanged(profile.copyWith(
            location: LocationPreference(
                remoteOnly: v,
                locations: location.locations,
                boost: location.boost),
          ))),
        ),
        const SizedBox(height: Gaps.sm),
        CommitField(
          key: const Key('locations'),
          value: renderable(location.locations.join(', ')),
          label: AppStrings.preferredLocations,
          hint: AppStrings.preferredLocationsHint,
          onCommit: (text) => bloc.add(ProfileChanged(profile.copyWith(
            location: LocationPreference(
              remoteOnly: location.remoteOnly,
              locations: [
                for (final l in text.split(','))
                  if (l.trim().isNotEmpty) l.trim(),
              ],
              boost: location.boost,
            ),
          ))),
        ),
      ],
    );
  }
}

/// Currencies offered for salaries: Indian rupee first, then the most used,
/// then the rest of the ECB set alphabetically.
List<String> salaryCurrencyChoices() {
  const first = ['INR', 'USD', 'EUR', 'GBP'];
  final rest = AppStrings.currencyNames.keys
      .where((c) => !first.contains(c))
      .toList()
    ..sort();
  return [...first, ...rest];
}

class _SalarySection extends StatelessWidget {
  const _SalarySection({required this.settings, required this.rates});

  final RadarSettings settings;
  final ExchangeRates rates;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<SettingsBloc>();
    final theme = Theme.of(context);
    final target = settings.salaryCurrency;
    final String? status;
    if (target == null || target == 'USD' && rates.isEmpty) {
      status = null;
    } else if (rates.isEmpty) {
      status = AppStrings.ratesMissing;
    } else {
      final perUsd = rates.convert(1, 'USD', target);
      status = perUsd == null
          ? AppStrings.ratesMissing
          : AppStrings.ratesInfo(
              '${formatAmount(1, 'USD')} = ${_exact(perUsd, target)}',
              rates.date);
    }
    return SettingsSection(
      title: AppStrings.salarySection,
      help: AppStrings.salaryHelp,
      children: [
        Text(AppStrings.salaryCurrencyLabel, style: theme.textTheme.labelLarge),
        DropdownButton<String>(
          key: const Key('salary-currency'),
          isExpanded: true,
          value: target ?? '',
          selectedItemBuilder: (context) => [
            const Text(AppStrings.originalCurrency),
            for (final c in salaryCurrencyChoices())
              Text(AppStrings.currencyOption(c, AppStrings.currencyNames[c]!),
                  overflow: TextOverflow.ellipsis),
          ],
          items: [
            const DropdownMenuItem(
                value: '', child: Text(AppStrings.originalCurrency)),
            for (final c in salaryCurrencyChoices())
              DropdownMenuItem(
                value: c,
                child: Text(
                    AppStrings.currencyOption(c, AppStrings.currencyNames[c]!)),
              ),
          ],
          onChanged: (c) => bloc
              .add(PreferencesChanged(settings.copyWith(salaryCurrency: c))),
        ),
        if (status != null)
          Text(status,
              key: const Key('rates-status'),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }

  /// A rate with two decimals and the currency's symbol: `₹92.00`.
  static String _exact(double v, String currency) {
    final compact = formatAmount(1000000, currency);
    final symbol = compact.substring(0, compact.indexOf(RegExp(r'\d')));
    return '$symbol${v.toStringAsFixed(2)}';
  }
}

/// Moves freely while dragging; saves once on release.
class _ThresholdSlider extends StatefulWidget {
  const _ThresholdSlider({required this.value, required this.onChangeEnd});

  final int value;
  final ValueChanged<int> onChangeEnd;

  @override
  State<_ThresholdSlider> createState() => _ThresholdSliderState();
}

class _ThresholdSliderState extends State<_ThresholdSlider> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final value = _dragging ?? widget.value.toDouble();
    return Row(
      children: [
        Expanded(
          child: Slider(
            key: const Key('threshold'),
            value: value,
            max: 100,
            divisions: 20,
            label: AppStrings.thresholdValue(value.round()),
            semanticFormatterCallback: (v) =>
                AppStrings.thresholdValue(v.round()),
            onChanged: (v) => setState(() => _dragging = v),
            onChangeEnd: (v) {
              setState(() => _dragging = null);
              widget.onChangeEnd(v.round());
            },
          ),
        ),
        SizedBox(
          width: 32,
          child: Text(AppStrings.thresholdValue(value.round()),
              style: Theme.of(context).textTheme.labelLarge),
        ),
      ],
    );
  }
}

class _SourcesSection extends StatelessWidget {
  const _SourcesSection({required this.sources, required this.meta});

  final List<FeedSource> sources;
  final RadarMeta meta;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<SettingsBloc>();
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now().toUtc();
    return SettingsSection(
      title: AppStrings.sourcesSection,
      children: [
        for (final s in sources)
          Builder(builder: (context) {
            final status = meta.sourceStatus[s.id];
            final error = status?.lastError;
            final subtitle = error != null
                ? AppStrings.sourceFailed(renderable(error))
                : status?.lastSuccess != null
                    ? AppStrings.sourceOk(timeAgo(status!.lastSuccess!, now),
                        status.lastItemCount)
                    : AppStrings.neverFetched;
            return SwitchListTile(
              key: ValueKey('source-${s.id}'),
              contentPadding: EdgeInsets.zero,
              title: Text(renderable(s.name)),
              subtitle: Text(
                renderable([
                  if (s.builtIn) AppStrings.builtIn else s.url,
                  subtitle
                ].join(' · ')),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: error != null ? TextStyle(color: scheme.error) : null,
              ),
              value: s.enabled,
              onChanged: (v) => bloc.add(SourceToggled(s.id, enabled: v)),
              secondary: s.builtIn
                  ? null
                  : IconButton(
                      tooltip: AppStrings.removeSource,
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => bloc.add(SourceRemoved(s.id)),
                    ),
            );
          }),
        const SizedBox(height: Gaps.sm),
        AddRow(
          fieldKeys: const [Key('add-source')],
          hints: const [AppStrings.sourceUrlHint],
          buttonLabel: AppStrings.addSource,
          validate: (v) => Validate.feedUrl(v[0], sources),
          onAdd: (v) => bloc.add(SourceAdded(v[0])),
        ),
      ],
    );
  }
}

class _ProfileSection extends StatelessWidget {
  const _ProfileSection();

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<SettingsBloc>();
    return SettingsSection(
      title: AppStrings.profileSection,
      children: [
        Wrap(
          spacing: Gaps.sm,
          children: [
            OutlinedButton.icon(
              onPressed: () => bloc.add(const ProfileExportRequested()),
              icon: const Icon(Icons.download),
              label: const Text(AppStrings.exportProfile),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                final text = await showDialog<String>(
                  context: context,
                  builder: (_) => const ImportDialog(),
                );
                if (text != null) bloc.add(ProfileImported(text));
              },
              icon: const Icon(Icons.upload),
              label: const Text(AppStrings.importProfile),
            ),
          ],
        ),
      ],
    );
  }
}

/// Paste-in import: works the same in the popup and the options page, and
/// needs no file-picker plumbing.
class ImportDialog extends StatefulWidget {
  const ImportDialog({super.key});

  @override
  State<ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<ImportDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (Validate.profileJson(_controller.text) == null) {
      setState(() => _error = AppStrings.invalidProfile);
      return;
    }
    Navigator.of(context).pop(_controller.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text(AppStrings.importTitle),
        content: SizedBox(
          width: 360,
          child: TextField(
            key: const Key('import-json'),
            inputFormatters: renderableInput,
            controller: _controller,
            autofocus: true,
            maxLines: 8,
            minLines: 4,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            decoration: InputDecoration(
              hintText: AppStrings.importHint,
              errorText: _error,
              errorMaxLines: 2,
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
              onPressed: _submit, child: const Text(AppStrings.import)),
        ],
      );
}

class _KeywordRow extends StatelessWidget {
  const _KeywordRow({
    super.key,
    required this.keyword,
    required this.valueLabel,
    required this.value,
    required this.choices,
    required this.format,
    required this.removeLabel,
    required this.onChanged,
    required this.onRemove,
  });

  final String keyword;
  final String valueLabel;
  final int value;
  final List<int> choices;
  final String Function(int) format;
  final String removeLabel;
  final ValueChanged<int> onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(renderable(keyword),
              style: Theme.of(context).textTheme.bodyLarge,
              overflow: TextOverflow.ellipsis),
        ),
        Semantics(
          label: '$valueLabel, ${renderable(keyword)}',
          child: DropdownButton<int>(
            value: value,
            underline: const SizedBox.shrink(),
            items: [
              for (final c in choices)
                DropdownMenuItem(value: c, child: Text(format(c))),
            ],
            onChanged: (v) {
              if (v != null && v != value) onChanged(v);
            },
          ),
        ),
        IconButton(
          tooltip: '$removeLabel ${renderable(keyword)}',
          icon: const Icon(Icons.close),
          onPressed: onRemove,
        ),
      ],
    );
  }
}
