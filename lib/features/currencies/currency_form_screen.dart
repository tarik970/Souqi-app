import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/hub_only_notice.dart';
import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/money/exchange.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/numeric_input.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/price_change.dart';
import '../../l10n/generated/app_localizations.dart';

/// Adds a currency (code + names + rate) or edits an existing one
/// (names, symbol, decimals; the rate is updated from the list screen).
class CurrencyFormScreen extends ConsumerStatefulWidget {
  const CurrencyFormScreen({super.key, this.currency});

  final Currency? currency;

  @override
  ConsumerState<CurrencyFormScreen> createState() =>
      _CurrencyFormScreenState();
}

class _CurrencyFormScreenState extends ConsumerState<CurrencyFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _code;
  late final TextEditingController _nameAr;
  late final TextEditingController _nameEn;
  late final TextEditingController _symbol;
  late final TextEditingController _rate;
  late int _decimals;

  /// The step a CALCULATED price is rounded to (a level's rule, a package
  /// priced as unit price × quantity), in minor units; 1 = none. Only shown
  /// — and only saved — while a wholesale feature that calculates prices is
  /// on ([_offersPriceRounding]).
  late int _roundStep;

  /// Editing a currency that already has amounts stored in it: its decimal
  /// places are frozen. True until the check has answered.
  bool _decimalsLocked = true;
  String? _codeError;
  bool _saving = false;

  Currency? get _initial => widget.currency;

  bool get _isNew => _initial == null;

  bool get _offersPriceRounding =>
      featureOn(Feature.priceLevels) || featureOn(Feature.packages);

  @override
  void initState() {
    super.initState();
    _code = TextEditingController(text: _initial?.code ?? '');
    _nameAr = TextEditingController(text: _initial?.nameAr ?? '');
    _nameEn = TextEditingController(text: _initial?.nameEn ?? '');
    _symbol = TextEditingController(text: _initial?.symbol ?? '');
    _rate = TextEditingController();
    _decimals = _initial?.decimalPlaces ?? 0;
    _roundStep = _initial?.priceRoundMinor ?? 1;
    final initial = _initial;
    if (initial == null) {
      _decimalsLocked = false;
    } else {
      ref.read(currencyRepositoryProvider).isInUse(initial.code).then(
        (used) {
          if (mounted) setState(() => _decimalsLocked = used);
        },
        // Could not be checked: stays locked, which is the safe side.
        onError: (Object _) {},
      );
    }
  }

  @override
  void dispose() {
    _code.dispose();
    _nameAr.dispose();
    _nameEn.dispose();
    _symbol.dispose();
    _rate.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _codeError = null);
    if (!_formKey.currentState!.validate()) return;

    final repo = ref.read(currencyRepositoryProvider);
    // The list is refreshed through the container: the save must show up
    // even if this screen was closed while it ran.
    final container = ProviderScope.containerOf(context, listen: false);
    final rounding = _offersPriceRounding;
    if (_isNew) {
      final code = _code.text.trim().toUpperCase();
      if (await repo.codeExists(code)) {
        if (!mounted) return;
        setState(() => _codeError = l10n.currencyCodeExists);
        return;
      }
      if (!mounted) return;
      setState(() => _saving = true);
      await repo.insert(Currency(
        code: code,
        nameAr: _nameAr.text.trim(),
        nameEn: _nameEn.text.trim(),
        symbol: _symbol.text.trim(),
        decimalPlaces: _decimals,
        rate: parseRateFraction(_rate.text),
        rateUpdatedAt: DateTime.now().toUtc(),
      ));
      if (rounding) await repo.setPriceRounding(code, _roundStep);
    } else {
      setState(() => _saving = true);
      await repo.update(Currency(
        code: _initial!.code,
        nameAr: _nameAr.text.trim(),
        nameEn: _nameEn.text.trim(),
        symbol: _symbol.text.trim(),
        decimalPlaces: _decimals,
        rate: _initial!.rate,
        rateUpdatedAt: _initial!.rateUpdatedAt,
        isActive: _initial!.isActive,
        sortOrder: _initial!.sortOrder,
      ));
      if (rounding) await repo.setPriceRounding(_initial!.code, _roundStep);
    }
    container.invalidate(currenciesProvider);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final baseCode = ref.watch(baseCurrencyCodeProvider).value ?? '';
    final locale = ref.watch(appLocaleProvider).languageCode;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? l10n.addCurrency : l10n.editCurrency),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          // On a client of a shop: read-only, under the banner, no Save.
          children: hubOnlyChildren([
            if (_isNew) ...[
              TextFormField(
                controller: _code,
                decoration: InputDecoration(
                  labelText: l10n.currencyCode,
                  errorText: _codeError,
                ),
                textCapitalization: TextCapitalization.characters,
                maxLength: 8,
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? l10n.fieldRequired : null,
              ),
              const SizedBox(height: 12),
            ],
            TextFormField(
              controller: _nameAr,
              decoration: InputDecoration(labelText: l10n.currencyNameAr),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? l10n.fieldRequired : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _nameEn,
              decoration: InputDecoration(labelText: l10n.currencyNameEn),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? l10n.fieldRequired : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _symbol,
              decoration: InputDecoration(labelText: l10n.currencySymbol),
              maxLength: 6,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _decimals,
              key: const ValueKey('currency-decimals'),
              decoration: InputDecoration(
                labelText: l10n.currencyDecimals,
                // Amounts are stored as whole minor units: changing the
                // decimals of a currency in use would re-read all of them.
                helperText:
                    !_isNew && _decimalsLocked ? l10n.currencyDecimalsLocked : null,
                helperMaxLines: 4,
              ),
              items: [
                for (var d = 0; d <= 4; d++)
                  DropdownMenuItem(value: d, child: Text('$d')),
              ],
              onChanged: _decimalsLocked
                  ? null
                  : (v) => setState(() => _decimals = v ?? 0),
            ),
            if (_offersPriceRounding) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                // The steps are shown in the currency's own units: 500 minor
                // units are 500 pounds for SYP and 5.00 for USD.
                key: const ValueKey('currency-price-rounding'),
                initialValue: _roundStep,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.priceLevelRoundingLabel,
                  helperText: l10n.priceLevelRoundingHint,
                  helperMaxLines: 4,
                ),
                items: [
                  for (final step in {
                    for (final r in PriceRounding.values) r.step,
                    _roundStep,
                  })
                    DropdownMenuItem(
                      value: step,
                      child: Text(
                        step <= 1
                            ? l10n.bulkRoundNone
                            : l10n.bulkRoundNearest(formatMinor(
                                step,
                                decimals: _decimals,
                                locale: locale,
                              )),
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _roundStep = v ?? 1),
              ),
            ],
            if (_isNew) ...[
              const SizedBox(height: 12),
              SelectAllOnFocus(
                controller: _rate,
                child: TextFormField(
                  controller: _rate,
                  decoration: InputDecoration(
                    labelText: l10n.exchangeRate,
                    hintText: l10n.rateHint(
                      _code.text.trim().isEmpty
                          ? '…'
                          : _code.text.trim().toUpperCase(),
                      baseCode,
                    ),
                  ),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  validator: (v) {
                    try {
                      parseRateFraction(v ?? '');
                      return null;
                    } on FormatException {
                      return l10n.invalidRate;
                    }
                  },
                ),
              ),
            ],
            if (!DeviceGate.isClient) ...[
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(l10n.save),
                ),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}
