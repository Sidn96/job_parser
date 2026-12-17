import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../app/glyphs.dart';

/// A titled settings section with optional help text.
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    this.help,
    required this.children,
  });

  final String title;
  final String? help;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gaps.lg),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(Gaps.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(title,
                    style: theme.textTheme.titleMedium
                        ?.copyWith(color: theme.colorScheme.primary)),
              ),
              if (help != null) ...[
                const SizedBox(height: Gaps.xs),
                Text(help!,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
              const SizedBox(height: Gaps.sm),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// Text field(s) plus an add button with inline validation. Clears itself
/// after a successful add; Enter submits.
class AddRow extends StatefulWidget {
  const AddRow({
    super.key,
    required this.hints,
    required this.buttonLabel,
    required this.validate,
    required this.onAdd,
    this.fieldKeys,
  });

  /// One text field per hint.
  final List<String> hints;
  final String buttonLabel;
  final String? Function(List<String> values) validate;
  final void Function(List<String> values) onAdd;
  final List<Key>? fieldKeys;

  @override
  State<AddRow> createState() => _AddRowState();
}

class _AddRowState extends State<AddRow> {
  late final _controllers = [
    for (final _ in widget.hints) TextEditingController(),
  ];
  late final _focus = FocusNode();
  String? _error;

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final values = [for (final c in _controllers) c.text];
    final error = widget.validate(values);
    setState(() => _error = error);
    if (error != null) return;
    widget.onAdd(values);
    for (final c in _controllers) {
      c.clear();
    }
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < widget.hints.length; i++) ...[
          if (i > 0) const SizedBox(width: Gaps.sm),
          Expanded(
            child: TextField(
              key: widget.fieldKeys?[i],
              inputFormatters: renderableInput,
              controller: _controllers[i],
              focusNode: i == 0 ? _focus : null,
              onSubmitted: (_) => _submit(),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                labelText: widget.hints[i],
                errorText: i == 0 ? _error : null,
                errorMaxLines: 2,
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
        ],
        const SizedBox(width: Gaps.sm),
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: IconButton.filledTonal(
            tooltip: widget.buttonLabel,
            onPressed: _submit,
            icon: const Icon(Icons.add),
          ),
        ),
      ],
    );
  }
}

/// A text field that reports its value when editing finishes (Enter or
/// focus loss), not on every keystroke.
class CommitField extends StatefulWidget {
  const CommitField({
    super.key,
    required this.value,
    required this.label,
    this.hint,
    required this.onCommit,
  });

  final String value;
  final String label;
  final String? hint;
  final ValueChanged<String> onCommit;

  @override
  State<CommitField> createState() => _CommitFieldState();
}

class _CommitFieldState extends State<CommitField> {
  late final _controller = TextEditingController(text: widget.value);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(CommitField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && widget.value != _controller.text) {
      _controller.text = widget.value;
    }
  }

  void _commit() {
    if (_controller.text != widget.value) widget.onCommit(_controller.text);
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _controller,
        inputFormatters: renderableInput,
        focusNode: _focus,
        onSubmitted: (_) => _commit(),
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: widget.hint,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
      );
}
