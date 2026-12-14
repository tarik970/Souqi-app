import 'package:material_ui/material_ui.dart';

import '../../core/widgets/sideways.dart';
import '../../l10n/generated/app_localizations.dart';

/// "Delete this expense?" and its like: a question with Cancel and one
/// action. Pops true when the action was chosen.
class ExpenseConfirmDialog extends StatelessWidget {
  const ExpenseConfirmDialog({
    super.key,
    required this.title,
    this.message,
    required this.confirmLabel,
  });

  final String title;
  final String? message;
  final String confirmLabel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(title),
      content: message == null
          ? null
          : SingleChildScrollView(child: Text(message!)),
      actions: [
        TextButton(
          key: const ValueKey('expense-confirm-cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('expense-confirm-ok'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    );
  }
}

/// The name of a category: a new one, or a rename. Pops the trimmed name —
/// possibly empty for a PRESET, which then gets its built-in name back.
///
/// Owns its text controller (a controller disposed by whoever opened the
/// dialog dies while the dialog is still animating out).
class ExpenseCategoryNameDialog extends StatefulWidget {
  const ExpenseCategoryNameDialog({
    super.key,
    required this.title,
    this.initialName = '',
    this.presetName,
    this.takenNames = const {},
  });

  final String title;
  final String initialName;

  /// The built-in name of the preset being renamed; null for a category of
  /// the shop's own (which cannot be left without a name).
  final String? presetName;

  /// The names of the other categories, lower-cased: two categories with
  /// one name could not be told apart.
  final Set<String> takenNames;

  @override
  State<ExpenseCategoryNameDialog> createState() =>
      _ExpenseCategoryNameDialogState();
}

class _ExpenseCategoryNameDialogState extends State<ExpenseCategoryNameDialog> {
  late final TextEditingController _name =
      TextEditingController(text: widget.initialName);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = AppLocalizations.of(context);
    final name = _name.text.trim();
    final preset = widget.presetName;
    String? error;
    if (name.isEmpty && preset == null) {
      error = l10n.expenseCategoryNameRequired;
    } else if (widget.takenNames
        .contains((name.isEmpty ? preset! : name).toLowerCase())) {
      error = l10n.expenseCategoryNameExists;
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final preset = widget.presetName;
    return AlertDialog(
      // A phone held sideways with the keyboard up leaves a dialog 124 dp:
      // the title scrolls there with the field, the buttons stay.
      scrollable: isSidewaysPhone(context),
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: TextField(
          key: const ValueKey('expense-category-name'),
          controller: _name,
          autofocus: true,
          textInputAction: TextInputAction.done,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: l10n.expenseCategoryNameLabel,
            helperText:
                preset == null ? null : l10n.expenseCategoryPresetHint(preset),
            helperMaxLines: 3,
            errorText: _error,
            errorMaxLines: 3,
            border: const OutlineInputBorder(),
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('expense-category-name-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('expense-category-name-save'),
          onPressed: _submit,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
