import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/numeric_input.dart';
import '../../domain/models/stock.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_widgets.dart' show DateRow;
import 'stock_text.dart';

/// The dialogs of one product's stock (app 2.0.0). Each owns its fields and
/// pops what was typed; writing is the screen's.

/// What a quantity is typed in: whole pieces and fractions, the unit behind
/// it.
class StockQtyField extends StatelessWidget {
  const StockQtyField({
    super.key,
    required this.controller,
    required this.label,
    required this.unitName,
    this.errorText,
    this.autofocus = true,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final String unitName;
  final String? errorText;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => SelectAllOnFocus(
        controller: controller,
        child: TextField(
          controller: controller,
          autofocus: autofocus,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: onSubmitted == null
              ? TextInputAction.next
              : TextInputAction.done,
          onChanged: onChanged,
          onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
          decoration: InputDecoration(
            labelText: label,
            suffixText: unitName.isEmpty ? null : unitName,
            errorText: errorText,
            errorMaxLines: 3,
          ),
        ),
      );
}

/// A quantity typed by hand: null when it is none.
int? _typed(String text) {
  final qty = parseQuantityThousandths(text);
  return qty == null || qty < 0 ? null : qty;
}

/// What was counted, and the date on the packages.
class CountChoice {
  const CountChoice(this.qtyThousandths, {this.expiresAt});

  final int qtyThousandths;
  final DateTime? expiresAt;
}

/// "How many are there?" Pops a [CountChoice].
class StockCountDialog extends ConsumerStatefulWidget {
  const StockCountDialog({
    super.key,
    required this.name,
    required this.unitName,
    this.nowThousandths,
    this.message,
  });

  final String name;
  final String unitName;

  /// What the app says now; null = never counted.
  final int? nowThousandths;

  /// Why it is asked, instead of the product's name alone (a unit that was
  /// changed).
  final String? message;

  @override
  ConsumerState<StockCountDialog> createState() => _StockCountDialogState();
}

class _StockCountDialogState extends ConsumerState<StockCountDialog> {
  final _qty = TextEditingController();
  DateTime? _expires;
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  void _save() {
    final qty = _typed(_qty.text);
    if (qty == null) {
      setState(() => _error = AppLocalizations.of(context).stkQtyInvalid);
      return;
    }
    Navigator.of(context).pop(CountChoice(qty, expiresAt: _expires));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final now = widget.nowThousandths;
    return AlertDialog(
      key: const ValueKey('stock-count-dialog'),
      scrollable: true,
      title: Text(
        widget.message == null ? l10n.stkCountTitle : l10n.stkUnitChangedTitle,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.name, style: theme.textTheme.titleMedium),
          if (widget.message != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(widget.message!),
            )
          else if (now != null)
            Text(
              l10n.stkCountNow(stockQty(now, widget.unitName, locale: locale)),
              style: TextStyle(color: theme.colorScheme.outline),
            ),
          const SizedBox(height: 12),
          StockQtyField(
            key: const ValueKey('stock-count-qty'),
            controller: _qty,
            label: l10n.stkCountedLabel,
            unitName: widget.unitName,
            errorText: _error,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: _save,
          ),
          // The date on the packages (app 2.0.6, §11.3); nobody has to.
          if (widget.message == null) ...[
            const SizedBox(height: 16),
            DateRow(
              key: const ValueKey('stock-count-expires'),
              label: l10n.purExpires,
              value: _expires,
              placeholder: l10n.purNoDate,
              onChanged: (day) => setState(() => _expires = day),
              onCleared: () => setState(() => _expires = null),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('stock-count-save'),
          onPressed: _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

class WriteOffChoice {
  const WriteOffChoice({
    required this.qtyThousandths,
    required this.reason,
    this.note,
    this.locationId,
  });

  /// Where from, when the dialog asked.
  final int? locationId;
  final int qtyThousandths;
  final WriteOffReason reason;
  final String? note;
}

/// A place goods are written off from, and how many are there as it is read.
typedef WriteOffPlace = ({int id, String name, String have});

/// "Write off": how many, why, and a note. Pops a [WriteOffChoice].
///
/// From "Expires soon" (app 2.0.6) it opens with the quantity and the
/// reason, and — with goods at several [places] — asks from where.
class WriteOffDialog extends StatefulWidget {
  const WriteOffDialog({
    super.key,
    required this.name,
    required this.unitName,
    this.qtyThousandths,
    this.reason = WriteOffReason.damaged,
    this.places = const [],
  });

  final String name;
  final String unitName;
  final int? qtyThousandths;
  final WriteOffReason reason;

  /// The first one is chosen; one or none = nothing is asked.
  final List<WriteOffPlace> places;

  @override
  State<WriteOffDialog> createState() => _WriteOffDialogState();
}

class _WriteOffDialogState extends State<WriteOffDialog> {
  late final _qty = TextEditingController(
    text: widget.qtyThousandths == null
        ? ''
        : quantityToInputText(widget.qtyThousandths!),
  );
  final _note = TextEditingController();
  late WriteOffReason _reason = widget.reason;
  late int? _place = widget.places.firstOrNull?.id;
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  void _save() {
    final qty = _typed(_qty.text);
    if (qty == null || qty == 0) {
      setState(() => _error = AppLocalizations.of(context).stkQtyInvalid);
      return;
    }
    final note = _note.text.trim();
    Navigator.of(context).pop(
      WriteOffChoice(
        qtyThousandths: qty,
        reason: _reason,
        note: note.isEmpty ? null : note,
        locationId: _place,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('stock-write-off-dialog'),
      scrollable: true,
      title: Text(l10n.stkWriteOff),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.name, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          StockQtyField(
            key: const ValueKey('stock-write-off-qty'),
            controller: _qty,
            label: l10n.stkHowMany,
            unitName: widget.unitName,
            errorText: _error,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 16),
          if (widget.places.length > 1) ...[
            Text(l10n.expWhere, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final place in widget.places)
                  ChoiceChip(
                    key: ValueKey('stock-write-off-place-${place.id}'),
                    label: Text('${place.name} (${place.have})'),
                    selected: _place == place.id,
                    onSelected: (_) => setState(() => _place = place.id),
                  ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          Text(l10n.stkReason, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final reason in WriteOffReason.chosen)
                ChoiceChip(
                  key: ValueKey('stock-reason-${reason.name}'),
                  label: Text(writeOffReasonText(l10n, reason)),
                  selected: _reason == reason,
                  onSelected: (_) => setState(() => _reason = reason),
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('stock-write-off-note'),
            controller: _note,
            maxLength: 200,
            decoration: InputDecoration(
              labelText: l10n.stkNote,
              counterText: '',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('stock-write-off-save'),
          onPressed: _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

/// "Cancel the write-off": what comes back. Pops true.
class CancelWriteOffDialog extends StatelessWidget {
  const CancelWriteOffDialog({super.key, required this.qty});

  final String qty;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('stock-cancel-write-off-dialog'),
      scrollable: true,
      title: Text(l10n.stkCancelWriteOff),
      content: Text(l10n.stkCancelWriteOffText(qty)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('stock-cancel-write-off-yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.stkCancelWriteOff),
        ),
      ],
    );
  }
}

/// The minimum that was chosen; null in it = none.
class MinimumChoice {
  const MinimumChoice(this.minThousandths, {this.fillToThousandths});

  final int? minThousandths;

  /// "Fill up to" (app 2.0.6); null = worked out from the sales.
  final int? fillToThousandths;
}

/// "Minimum": from how many on the shop is told — and, where the shop orders
/// with the app ([withFill]), how many it wants there. Pops a
/// [MinimumChoice].
class StockMinimumDialog extends StatefulWidget {
  const StockMinimumDialog({
    super.key,
    required this.name,
    required this.unitName,
    this.minThousandths,
    this.fillToThousandths,
    this.withFill = false,
  });

  final String name;
  final String unitName;
  final int? minThousandths;
  final int? fillToThousandths;
  final bool withFill;

  @override
  State<StockMinimumDialog> createState() => _StockMinimumDialogState();
}

class _StockMinimumDialogState extends State<StockMinimumDialog> {
  late final _min = TextEditingController(
    text: widget.minThousandths == null
        ? ''
        : quantityToInputText(widget.minThousandths!),
  );
  late final _fill = TextEditingController(
    text: widget.fillToThousandths == null
        ? ''
        : quantityToInputText(widget.fillToThousandths!),
  );
  String? _error;
  String? _fillError;

  @override
  void dispose() {
    _min.dispose();
    _fill.dispose();
    super.dispose();
  }

  void _save() {
    final l10n = AppLocalizations.of(context);
    final filled = widget.withFill && _fill.text.trim().isNotEmpty;
    // (Without a minimum "fill up to" stands alone.)
    final none = _min.text.trim().isEmpty && filled;
    final min = _typed(_min.text);
    final fill = filled ? _typed(_fill.text) : null;
    setState(() {
      _error = min == null && !none ? l10n.stkQtyInvalid : null;
      _fillError = !filled
          ? null
          : fill == null || fill == 0
              ? l10n.stkQtyInvalid
              : min != null && fill < min
                  ? l10n.stkFillToLess
                  : null;
    });
    if (_error != null || _fillError != null) return;
    Navigator.of(context).pop(
      MinimumChoice(
        none ? null : min,
        // (Not on the page: it stays what it is.)
        fillToThousandths: widget.withFill ? fill : widget.fillToThousandths,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('stock-minimum-dialog'),
      scrollable: true,
      title: Text(l10n.stkMinimum),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.name, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(l10n.stkMinimumHint),
          const SizedBox(height: 12),
          StockQtyField(
            key: const ValueKey('stock-minimum-qty'),
            controller: _min,
            label: l10n.stkMinimum,
            unitName: widget.unitName,
            errorText: _error,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: widget.withFill ? null : _save,
          ),
          if (widget.withFill) ...[
            const SizedBox(height: 16),
            StockQtyField(
              key: const ValueKey('stock-fill-to-qty'),
              controller: _fill,
              label: l10n.stkFillTo,
              unitName: widget.unitName,
              errorText: _fillError,
              autofocus: false,
              onChanged: (_) {
                if (_fillError != null) setState(() => _fillError = null);
              },
              onSubmitted: _save,
            ),
            const SizedBox(height: 4),
            Text(
              l10n.stkFillToHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
      actions: [
        if (widget.minThousandths != null)
          TextButton(
            key: const ValueKey('stock-minimum-none'),
            onPressed: () =>
                Navigator.of(context).pop(
              MinimumChoice(
                null,
                fillToThousandths: widget.fillToThousandths,
              ),
            ),
            child: Text(l10n.stkMinimumRemove),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('stock-minimum-save'),
          onPressed: _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

/// "«Sugar»: already 24. Add or replace?" Pops true = add to it, false =
/// replace it, null = neither.
class AlreadyCountedDialog extends StatelessWidget {
  const AlreadyCountedDialog({
    super.key,
    required this.name,
    required this.qty,
  });

  final String name;
  final String qty;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('already-counted-dialog'),
      scrollable: true,
      title: Text(l10n.stkAlreadyTitle(name, qty)),
      content: Text(l10n.stkAlreadyText),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        OutlinedButton(
          key: const ValueKey('already-counted-replace'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.stkAlreadyReplace),
        ),
        FilledButton(
          key: const ValueKey('already-counted-add'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.stkAlreadyAdd),
        ),
      ],
    );
  }
}

/// What one unit costs the shop, typed while it is counted. Pops minor
/// units.
class StockCostDialog extends StatefulWidget {
  const StockCostDialog({
    super.key,
    required this.name,
    required this.currencyCode,
    required this.decimals,
    this.costMinor,
  });

  final String name;
  final String currencyCode;
  final int decimals;
  final int? costMinor;

  @override
  State<StockCostDialog> createState() => _StockCostDialogState();
}

class _StockCostDialogState extends State<StockCostDialog> {
  late final _cost = TextEditingController(
    text: widget.costMinor == null
        ? ''
        : minorToInputText(widget.costMinor!, decimals: widget.decimals),
  );
  String? _error;

  @override
  void dispose() {
    _cost.dispose();
    super.dispose();
  }

  void _save() {
    final cost = parseAmountMinor(_cost.text, decimals: widget.decimals);
    if (cost == null) {
      setState(() => _error = AppLocalizations.of(context).costInvalid);
      return;
    }
    Navigator.of(context).pop(cost);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('stock-cost-dialog'),
      scrollable: true,
      title: Text(widget.name),
      content: SelectAllOnFocus(
        controller: _cost,
        child: TextField(
          key: const ValueKey('stock-cost-field'),
          controller: _cost,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _save(),
          decoration: InputDecoration(
            labelText: l10n.stkCostOne(widget.currencyCode),
            errorText: _error,
            errorMaxLines: 3,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('stock-cost-save'),
          onPressed: _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
