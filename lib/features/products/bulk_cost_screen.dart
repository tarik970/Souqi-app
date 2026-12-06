import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/format/region_format.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/utils/bidi.dart';
import '../../domain/models/cost_change.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/unit.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/admin_lock.dart';
import '../security/pin_dialogs.dart';
import 'bulk_price_screen.dart' show ProductChooserScreen;
import 'cost_providers.dart';
import 'products_providers.dart';

enum _Direction { raise, lower }

/// Opens "Change costs" from the products menu. Costs are the owner's
/// figures: with "PIN to open settings, archive and statistics" on, that
/// PIN comes first (unless its session is still unlocked).
///
/// Takes the navigator, not a context: the menu item that calls this is
/// gone by the time the PIN has been entered.
Future<void> openBulkCost(NavigatorState navigator) async {
  if (!await requireAdminAccess(
    navigator.context,
    permission: Permission.bulkPriceCost,
  )) {
    return;
  }
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => const BulkCostScreen()),
  );
}

/// Products → "Change costs" (app 1.2.0, the profit feature): one percentage
/// for the costs of all products, of the ones costed in one currency, or of
/// a chosen few — the supplier's new price list; a rounding step; a PREVIEW
/// of every old and new cost; then one transaction — and one step of undo.
///
/// The twin of the bulk price change (`BulkPriceScreen`), with two
/// differences that are the nature of a cost: a product WITHOUT a cost has
/// nothing to scale and is left "cost unknown" (the preview says how many),
/// and a sale already made keeps the cost it was saved with.
class BulkCostScreen extends ConsumerStatefulWidget {
  const BulkCostScreen({super.key});

  @override
  ConsumerState<BulkCostScreen> createState() => _BulkCostScreenState();
}

class _BulkCostScreenState extends ConsumerState<BulkCostScreen> {
  final _percent = TextEditingController();
  PriceChangeScope _scope = PriceChangeScope.all;
  String? _currency;
  Set<int> _selected = {};
  _Direction _direction = _Direction.raise;
  PriceRounding _rounding = PriceRounding.none;
  CostChangePlan? _plan;
  bool _busy = false;
  String? _percentError;

  ScaffoldMessengerState? _messenger;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  @override
  void dispose() {
    // The "saved — UNDO" snack bar belongs to this screen: its action needs
    // the screen (the PIN prompt, the refresh).
    _messenger?.hideCurrentSnackBar();
    _percent.dispose();
    super.dispose();
  }

  ProviderContainer get _container =>
      ProviderScope.containerOf(context, listen: false);

  void _changed(VoidCallback change) => setState(() {
        change();
        _plan = null; // the preview no longer says what would happen
      });

  void _say(String text, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }

  int? _basisPoints() {
    final bp = parsePercentBasisPoints(_percent.text);
    if (bp == null || bp < 0) return null;
    return _direction == _Direction.lower ? -bp : bp;
  }

  Future<void> _preview() async {
    final l10n = AppLocalizations.of(context);
    final bp = _basisPoints();
    if (bp == null || (bp < 0 && bp < minPercentBasisPoints)) {
      setState(() => _percentError = l10n.bulkPercentInvalid);
      return;
    }
    if (_scope == PriceChangeScope.selected && _selected.isEmpty) {
      _say(l10n.bulkChooseFirst);
      return;
    }
    setState(() {
      _percentError = null;
      _busy = true;
    });
    final repository = _container.read(costChangeRepositoryProvider);
    try {
      final plan = await repository.preview(
        basisPoints: bp,
        rounding: _rounding,
        scope: _scope,
        currencyCode: _currency,
        productIds: _selected,
      );
      if (mounted) setState(() => _plan = plan);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _apply() async {
    // The lock is taken BEFORE the first await: a second tap while the PIN
    // check is still reading would apply the percentage twice.
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final plan = _plan;
    if (plan == null || plan.changing.isEmpty) return;
    final container = _container;
    final repository = container.read(costChangeRepositoryProvider);
    final locale = ref.read(appLocaleProvider).languageCode;
    setState(() => _busy = true);
    try {
      if (!await requirePinIfSet(context, reason: l10n.costPinReasonBulk, permission: Permission.bulkPriceCost)) {
        return;
      }
      if (!mounted) return;
      final changed = await repository.apply(plan);
      refreshCosts(container);
      if (!mounted) return;
      setState(() => _plan = null);
      _say(
        l10n.costBulkApplied(formatMinor(changed, decimals: 0, locale: locale)),
        action: SnackBarAction(label: l10n.bulkUndo, onPressed: _undo),
      );
    } on Object {
      _say(l10n.costBulkFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undo() async {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    final container = _container;
    final repository = container.read(costChangeRepositoryProvider);
    final locale = ref.read(appLocaleProvider).languageCode;
    if (!await requirePinIfSet(context, reason: l10n.costPinReasonBulk, permission: Permission.bulkPriceCost)) {
      return;
    }
    final result = await repository.undoLast();
    refreshCosts(container);
    if (result == null) return;
    String n(int v) => formatMinor(v, decimals: 0, locale: locale);
    _say(result.skipped == 0
        ? l10n.costBulkUndone(n(result.restored))
        : l10n.costBulkUndoneSkipped(n(result.restored), n(result.skipped)));
  }

  Future<void> _choose() async {
    final picked = await Navigator.of(context).push(
      MaterialPageRoute<Set<int>>(
        fullscreenDialog: true,
        builder: (_) => ProductChooserScreen(initial: _selected),
      ),
    );
    if (picked == null || !mounted) return;
    _changed(() => _selected = picked);
  }

  String _amount(int minor, String code, Map<String, Currency> currencies,
      String locale) {
    final currency = currencies[code];
    if (currency == null) return '$minor $code';
    return formatMinor(
      minor,
      decimals: currency.decimalPlaces,
      locale: locale,
      symbol: currency.symbol.isEmpty ? currency.code : currency.symbol,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final currencies =
        ref.watch(currencyMapProvider).value ?? const <String, Currency>{};
    final last = ref.watch(lastCostChangeProvider).value;
    final units = featureOn(Feature.packages)
        ? ref.watch(unitMapProvider).value ?? const <int, Unit>{}
        : const <int, Unit>{};
    final plan = _plan;
    final changing = plan?.changing ?? const <PriceChangeLine>[];
    final currencyChoices = [
      for (final c in currencies.values)
        if (c.isActive || c.code == _currency) c.code,
    ];
    _currency ??= ref.watch(baseCurrencyCodeProvider).value;
    String n(int v) => formatMinor(v, decimals: 0, locale: locale);

    String roundingLabel(PriceRounding r) => switch (r) {
          PriceRounding.none => l10n.bulkRoundNone,
          _ => l10n.bulkRoundNearest(n(r.step)),
        };

    return Scaffold(
      appBar: AppBar(title: Text(l10n.costBulkTitle)),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          key: const ValueKey('bulk-cost'),
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                l10n.costBulkHint,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
            if (last != null)
              Card(
                key: const ValueKey('bulk-cost-last'),
                margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: ListTile(
                  leading: const Icon(Icons.history),
                  title: Text(l10n.costBulkLast(
                    ltrIsolate(formatBasisPoints(last.basisPoints)),
                    n(last.costCount),
                  )),
                  subtitle: Text(
                    shortDateFormat(locale)
                        .add_jm()
                        .format(last.createdAt.toLocal()),
                  ),
                  trailing: TextButton(
                    key: const ValueKey('bulk-cost-undo'),
                    onPressed: _undo,
                    child: Text(l10n.bulkUndo),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(l10n.bulkWhich, style: theme.textTheme.titleSmall),
            ),
            RadioGroup<PriceChangeScope>(
              groupValue: _scope,
              onChanged: (v) {
                if (v != null) _changed(() => _scope = v);
              },
              child: Column(
                children: [
                  RadioListTile<PriceChangeScope>(
                    key: const ValueKey('bulk-cost-scope-all'),
                    value: PriceChangeScope.all,
                    title: Text(l10n.bulkScopeAll),
                  ),
                  // "Costed in one currency" is a choice only where there
                  // can be more than one.
                  if (featureOn(Feature.multiCurrency))
                    RadioListTile<PriceChangeScope>(
                      key: const ValueKey('bulk-cost-scope-currency'),
                      value: PriceChangeScope.currency,
                      title: Text(l10n.costBulkScopeCurrency),
                      subtitle: _scope == PriceChangeScope.currency &&
                              currencyChoices.isNotEmpty
                          ? DropdownButton<String>(
                              key: const ValueKey('bulk-cost-currency'),
                              value: currencyChoices.contains(_currency)
                                  ? _currency
                                  : currencyChoices.first,
                              items: [
                                for (final code in currencyChoices)
                                  DropdownMenuItem(
                                    value: code,
                                    child: Text(code),
                                  ),
                              ],
                              onChanged: (v) => _changed(() => _currency = v),
                            )
                          : null,
                    ),
                  RadioListTile<PriceChangeScope>(
                    key: const ValueKey('bulk-cost-scope-selected'),
                    value: PriceChangeScope.selected,
                    title: Text(l10n.bulkScopeSelected),
                    subtitle: _scope == PriceChangeScope.selected
                        ? Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton.icon(
                              key: const ValueKey('bulk-cost-choose'),
                              onPressed: _choose,
                              icon: const Icon(Icons.checklist),
                              label: Text(l10n.bulkChosen(n(_selected.length))),
                            ),
                          )
                        : null,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: SegmentedButton<_Direction>(
                segments: [
                  ButtonSegment(
                    value: _Direction.raise,
                    icon: const Icon(Icons.trending_up),
                    label: Text(l10n.bulkRaise),
                  ),
                  ButtonSegment(
                    value: _Direction.lower,
                    icon: const Icon(Icons.trending_down),
                    label: Text(l10n.bulkLower),
                  ),
                ],
                selected: {_direction},
                onSelectionChanged: (s) => _changed(() => _direction = s.first),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                key: const ValueKey('bulk-cost-percent'),
                controller: _percent,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => _changed(() => _percentError = null),
                decoration: InputDecoration(
                  labelText: l10n.bulkPercentLabel,
                  suffixText: '%',
                  errorText: _percentError,
                  errorMaxLines: 3,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                l10n.costBulkRounding,
                style: theme.textTheme.titleSmall,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final r in PriceRounding.values)
                    ChoiceChip(
                      key: ValueKey('bulk-cost-round-${r.step}'),
                      label: Text(roundingLabel(r)),
                      selected: _rounding == r,
                      onSelected: (_) => _changed(() => _rounding = r),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text(
                l10n.bulkRoundingHint,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: OutlinedButton.icon(
                key: const ValueKey('bulk-cost-preview'),
                onPressed: _busy ? null : _preview,
                icon: const Icon(Icons.preview_outlined),
                label: Text(l10n.bulkPreview),
              ),
            ),
            if (plan != null) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text(
                  plan.lines.isEmpty
                      ? l10n.costBulkNone
                      : l10n.costBulkPreviewCount(
                          n(changing.length),
                          n(plan.lines.length),
                        ),
                  key: const ValueKey('bulk-cost-preview-count'),
                  style: theme.textTheme.titleSmall,
                ),
              ),
              // The products the change leaves "cost unknown".
              if (plan.withoutCost > 0 && plan.lines.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: Text(
                    l10n.costBulkWithoutCost(n(plan.withoutCost)),
                    key: const ValueKey('bulk-cost-without'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              for (final line in changing)
                ListTile(
                  key: ValueKey(line.packageId == 0
                      ? 'bulk-cost-line-${line.productId}'
                      : 'bulk-cost-line-${line.productId}-${line.packageId}'),
                  dense: true,
                  title: Text(line.packageId == 0
                      ? line.name
                      : '${line.name} · '
                          '${units[line.unitId]?.nameFor(locale) ?? ''}'),
                  subtitle: Row(
                    children: [
                      Flexible(
                        child: Text(
                          _amount(line.oldPriceMinor, line.currencyCode,
                              currencies, locale),
                          style: const TextStyle(
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6),
                        child: Icon(Icons.arrow_forward, size: 14),
                      ),
                      Flexible(
                        child: Text(
                          _amount(line.newPriceMinor, line.currencyCode,
                              currencies, locale),
                          key: ValueKey(line.packageId == 0
                              ? 'bulk-cost-new-${line.productId}'
                              : 'bulk-cost-new-${line.productId}-'
                                  '${line.packageId}'),
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (plan.lines.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: FilledButton.icon(
                    key: const ValueKey('bulk-cost-apply'),
                    onPressed: _busy || changing.isEmpty ? null : _apply,
                    icon: const Icon(Icons.check),
                    label: Text(
                      l10n.costBulkApply(changing.length, n(changing.length)),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
