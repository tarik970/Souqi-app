import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/normalize.dart';
import '../../core/widgets/numeric_input.dart';
import '../../core/widgets/save_guard.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/supplier.dart';
import '../../l10n/generated/app_localizations.dart';
import '../sale/sale_providers.dart';
import '../users/authorize.dart';
import 'purchase_providers.dart';

/// Opens the form for a new supplier ([name] typed already) or for
/// [supplier] — behind `manageSuppliers`. Returns the id of what was saved.
Future<int?> openSupplierForm(
  BuildContext context, {
  Supplier? supplier,
  String name = '',
}) async {
  final navigator = Navigator.of(context);
  if (!await authorize(context, Permission.manageSuppliers)) return null;
  if (!navigator.mounted) return null;
  return navigator.push(
    MaterialPageRoute<int>(
      builder: (_) => SupplierFormScreen(supplier: supplier, name: name),
    ),
  );
}

/// ADD OR EDIT A SUPPLIER (app 2.0.1, docs/inventory-design.md §8.1). Pops
/// its id. A supplier is never deleted, only switched off.
class SupplierFormScreen extends ConsumerStatefulWidget {
  const SupplierFormScreen({super.key, this.supplier, this.name = ''});

  final Supplier? supplier;
  final String name;

  @override
  ConsumerState<SupplierFormScreen> createState() => _SupplierFormScreenState();
}

class _SupplierFormScreenState extends ConsumerState<SupplierFormScreen> {
  late final _name =
      TextEditingController(text: widget.supplier?.name ?? widget.name);
  late final _phone = TextEditingController(text: widget.supplier?.phone);
  late final _address = TextEditingController(text: widget.supplier?.address);
  late final _notes = TextEditingController(text: widget.supplier?.notes);
  late final _days = TextEditingController(
    text: widget.supplier?.deliveryDays?.toString() ?? '',
  );
  late String? _currency = widget.supplier?.currencyCode;
  late bool _active = widget.supplier?.isActive ?? true;
  String? _nameError;
  String? _daysError;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _notes.dispose();
    _days.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    final name = _name.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final typedDays = normalizeDigits(_days.text.trim());
    final days = typedDays.isEmpty ? null : int.tryParse(typedDays);
    setState(() {
      _nameError = name.isEmpty ? l10n.expenseCategoryNameRequired : null;
      _daysError = typedDays.isNotEmpty &&
              (days == null || days < 0 || days > 365)
          ? l10n.invalidNumber
          : null;
    });
    if (_nameError != null || _daysError != null) return;

    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final repository = container.read(supplierRepositoryProvider);
    setState(() => _saving = true);
    // Somebody with this name or this phone already: most likely the same.
    final twin = await repository.twinOf(
      name,
      phone: _phone.text,
      exceptId: widget.supplier?.id,
    );
    if (!mounted) return;
    if (twin != null) {
      final same = await showDialog<bool>(
        context: context,
        builder: (_) => SameSupplierDialog(supplier: twin),
      );
      if (!mounted) return;
      if (same == null) {
        setState(() => _saving = false);
        return;
      }
      if (same) {
        navigator.pop(twin.id);
        return;
      }
    }
    final id = await runSave<int>(
      context,
      what: 'supplier',
      () => repository.save(
        Supplier(
          id: widget.supplier?.id ?? 0,
          name: name,
          phone: _phone.text,
          address: _address.text,
          notes: _notes.text,
          currencyCode: _currency,
          deliveryDays: days,
          isActive: _active,
        ),
      ),
    );
    if (id == null) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    refreshPurchaseData(container);
    if (navigator.mounted) navigator.pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final currencies = [
      for (final currency in ref.watch(sellableCurrenciesProvider))
        currency.code,
    ];
    InputDecoration field(String label, {String? error}) => InputDecoration(
          labelText: label,
          errorText: error,
          errorMaxLines: 3,
          border: const OutlineInputBorder(),
        );
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.supplier == null ? l10n.purNewSupplier : l10n.purEditSupplier,
        ),
      ),
      body: ListView(
        key: const ValueKey('supplier-form'),
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          TextField(
            key: const ValueKey('supplier-name'),
            controller: _name,
            autofocus: widget.supplier == null && widget.name.isEmpty,
            maxLength: 120,
            textInputAction: TextInputAction.next,
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
            decoration: field(l10n.customerName, error: _nameError)
                .copyWith(counterText: ''),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('supplier-phone'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            textInputAction: TextInputAction.next,
            decoration: field(l10n.invoicePhoneLabel),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('supplier-address'),
            controller: _address,
            textInputAction: TextInputAction.next,
            decoration: field(l10n.customerAddressLabel),
          ),
          const SizedBox(height: 12),
          if (currencies.length > 1) ...[
            Text(l10n.purUsualCurrency, style: theme.textTheme.bodySmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final code in currencies)
                  ChoiceChip(
                    key: ValueKey('supplier-currency-$code'),
                    label: Text(code),
                    selected: _currency == code,
                    onSelected: (on) =>
                        setState(() => _currency = on ? code : null),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          SelectAllOnFocus(
            controller: _days,
            child: TextField(
              key: const ValueKey('supplier-days'),
              controller: _days,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              onChanged: (_) {
                if (_daysError != null) setState(() => _daysError = null);
              },
              decoration: field(l10n.purDeliveryDays, error: _daysError),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('supplier-notes'),
            controller: _notes,
            minLines: 1,
            maxLines: 4,
            decoration: field(l10n.noteOptional),
          ),
          if (widget.supplier != null)
            SwitchListTile(
              key: const ValueKey('supplier-active'),
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.purSupplierActive),
              subtitle: Text(l10n.purSupplierActiveHint),
              value: _active,
              onChanged: (on) => setState(() => _active = on),
            ),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('supplier-save'),
            onPressed: _saving ? null : _save,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(l10n.save),
            ),
          ),
        ],
      ),
    );
  }
}

/// "There is already a supplier «Ahmad»": pops true = it is the same one,
/// false = another one, null = back to the form.
class SameSupplierDialog extends StatelessWidget {
  const SameSupplierDialog({super.key, required this.supplier});

  final Supplier supplier;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('same-supplier-dialog'),
      scrollable: true,
      title: Text(l10n.purSameSupplierTitle(supplier.name)),
      content: Text(l10n.purSameSupplierText),
      actions: [
        OutlinedButton(
          key: const ValueKey('same-supplier-no'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.purSameSupplierNo),
        ),
        FilledButton(
          key: const ValueKey('same-supplier-yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.purSameSupplierYes),
        ),
      ],
    );
  }
}
