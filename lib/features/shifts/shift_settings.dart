import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../config/features.dart';
import '../../config/wholesale.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/shift.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_widgets.dart';
import '../settings/wholesale_settings.dart';
import 'shift_providers.dart';

/// Settings → "Shifts & cash drawer" (app 1.3.0): the shop's own switch of
/// the shifts feature and, while it is on, how a shift is closed (blind or
/// not), what happens to a sale with no shift open, and the notes and coins
/// offered when the drawer is counted.
///
/// Nothing at all, header included, for a license without the feature. A
/// shop that has it and never switches it on sees this one switch and
/// nothing else of shifts, anywhere.
///
/// The switch is stored, put in force, and the app's state starts over
/// (`appRestartProvider`): `featureOn` is asked in every build and nothing
/// listens to it. It cannot be switched OFF while a shift is open on this
/// phone — sales would go on landing in a drawer nobody sees. Switching it
/// off hides everything; nothing is deleted.
class ShiftSettingsSection extends ConsumerStatefulWidget {
  const ShiftSettingsSection({super.key});

  @override
  ConsumerState<ShiftSettingsSection> createState() =>
      _ShiftSettingsSectionState();
}

class _ShiftSettingsSectionState extends ConsumerState<ShiftSettingsSection> {
  bool _busy = false;

  Future<void> _setFeature(bool on) async {
    if (_busy) return;
    // Taken before the first await: the app starts over, and this page may
    // be gone by then.
    final container = ProviderScope.containerOf(context, listen: false);
    final restart = container.read(appRestartProvider);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      if (!on) {
        final open = await container.read(shiftRepositoryProvider).openShifts();
        if (open.isNotEmpty) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(l10n.shiftSettingsCloseFirst)),
            );
          return;
        }
      }
      await setFeatureSwitch(
        container.read(settingsRepositoryProvider),
        Feature.shifts,
        on,
      );
      container.invalidate(wholesaleSwitchesProvider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    // Every screen is built again with what is switched on now.
    await restart(container.read(databaseProvider), null);
  }

  @override
  Widget build(BuildContext context) {
    if (!FeatureGate.isAvailable(Feature.shifts)) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final stored =
        ref.watch(wholesaleSwitchesProvider).value?[Feature.shifts] ?? false;
    final on = featureOn(Feature.shifts);
    final settings = on ? ref.watch(shiftSettingsProvider).value : null;

    return Column(
      key: const ValueKey('setting-shifts-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            l10n.licenseFeatureShifts,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
        ),
        // (The shop's own choices: greyed on a client of a shop — a client
        // opens and closes its own shifts by them.)
        HubOnly(
          child: SwitchListTile(
            key: const ValueKey('setting-shifts'),
            secondary: const Icon(Icons.point_of_sale_outlined),
            title: Text(l10n.shiftSettingsUse),
            subtitle: Text(l10n.shiftSettingsUseHint),
            value: stored,
            onChanged: _busy ? null : _setFeature,
          ),
        ),
        if (settings != null) ...[
          HubOnly(
            child: SwitchListTile(
              key: const ValueKey('setting-shift-blind'),
              secondary: const Icon(Icons.visibility_off_outlined),
              title: Text(l10n.shiftSettingsBlind),
              subtitle: Text(l10n.shiftSettingsBlindHint),
              value: settings.blindClose,
              onChanged: (value) => ref
                  .read(shiftSettingsProvider.notifier)
                  .setBlindClose(value),
            ),
          ),
          HubOnly(
            child: ListTile(
            leading: const Icon(Icons.rule),
            title: Text(l10n.shiftSettingsNoShift),
            // UNDER the title and as wide as the tile (see the shop type):
            // the choice gets the whole row at a large system font.
            subtitle: DropdownButton<NoShiftRule>(
              key: const ValueKey('setting-shift-no-shift'),
              value: settings.noShiftRule,
              isExpanded: true,
              underline: const SizedBox.shrink(),
              items: [
                for (final (rule, label) in [
                  (NoShiftRule.prompt, l10n.shiftNoShiftPrompt),
                  (NoShiftRule.forbid, l10n.shiftNoShiftForbid),
                ])
                  DropdownMenuItem(
                    value: rule,
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (rule) {
                if (rule == null) return;
                ref.read(shiftSettingsProvider.notifier).setNoShiftRule(rule);
              },
            ),
          ),
          ),
          ListTile(
            key: const ValueKey('setting-shift-denominations'),
            leading: const Icon(Icons.payments_outlined),
            title: Text(l10n.shiftSettingsDenominations),
            subtitle: Text(l10n.shiftSettingsDenominationsHint),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ShiftDenominationsScreen(),
              ),
            ),
          ),
        ],
        const Divider(),
      ],
    );
  }
}

/// The notes and coins of each currency the drawer can hold: taken away
/// with a tap on a chip's ×, added with "Add a note or coin", and "Back to
/// the defaults" for all of them. A currency left with none is counted as
/// one amount.
class ShiftDenominationsScreen extends ConsumerWidget {
  const ShiftDenominationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final language = ref.watch(appLocaleProvider).languageCode;
    final settings = ref.watch(shiftSettingsProvider).value;
    final currencies = ref.watch(shiftCurrenciesProvider).value;
    final notifier = ref.read(shiftSettingsProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.shiftSettingsDenominations),
        actions: [
          IconButton(
            key: const ValueKey('denominations-reset'),
            tooltip: l10n.shiftDenominationsReset,
            icon: const Icon(Icons.restart_alt),
            // (The shop's list: read on a client of a shop.)
            onPressed: DeviceGate.isClient ? null : notifier.resetDenominations,
          ),
        ],
      ),
      body: settings == null || currencies == null
          ? const SizedBox.shrink()
          : ListView(
              key: const ValueKey('denominations-list'),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              children: hubOnlyChildren([
                for (final currency in currencies)
                  Card(
                    key: ValueKey('denominations-${currency.code}'),
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${currency.nameFor(language)} · ${currency.code}',
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 8),
                          if (settings.facesOf(currency.code).isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                l10n.shiftDenominationsEmpty,
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              for (final face
                                  in settings.facesOf(currency.code))
                                InputChip(
                                  key: ValueKey(
                                    'denomination-${currency.code}-$face',
                                  ),
                                  label: Text(
                                    formatMinor(
                                      face,
                                      decimals: currency.decimalPlaces,
                                      locale: language,
                                    ),
                                  ),
                                  onDeleted: () => notifier.setFaces(
                                    currency.code,
                                    [
                                      for (final other
                                          in settings.facesOf(currency.code))
                                        if (other != face) other,
                                    ],
                                  ),
                                ),
                              ActionChip(
                                key: ValueKey(
                                  'denomination-add-${currency.code}',
                                ),
                                avatar: const Icon(Icons.add, size: 18),
                                label: Text(l10n.add),
                                onPressed: () async {
                                  final face = await showDialog<int>(
                                    context: context,
                                    builder: (_) => AddDenominationDialog(
                                      currency: currency,
                                      existing:
                                          settings.facesOf(currency.code),
                                    ),
                                  );
                                  if (face == null) return;
                                  await notifier.setFaces(currency.code, [
                                    ...settings.facesOf(currency.code),
                                    face,
                                  ]);
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ]),
            ),
    );
  }
}

/// The value of a new note or coin of [currency]. Pops it in minor units.
class AddDenominationDialog extends StatefulWidget {
  const AddDenominationDialog({
    super.key,
    required this.currency,
    required this.existing,
  });

  final Currency currency;

  /// The faces the currency already has (minor units).
  final List<int> existing;

  @override
  State<AddDenominationDialog> createState() => _AddDenominationDialogState();
}

class _AddDenominationDialogState extends State<AddDenominationDialog> {
  // Owned by this dialog for its whole life.
  final _value = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  void _add() {
    final l10n = AppLocalizations.of(context);
    final face = AmountField.parseAmount(
      _value.text,
      decimals: widget.currency.decimalPlaces,
    );
    if (face == null) {
      setState(() => _error = l10n.shiftDenominationInvalid);
      return;
    }
    if (widget.existing.contains(face)) {
      setState(() => _error = l10n.shiftDenominationExists);
      return;
    }
    Navigator.of(context).pop(face);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final currency = widget.currency;
    return AlertDialog(
      key: const ValueKey('add-denomination-dialog'),
      scrollable: true,
      title: Text(l10n.shiftDenominationsAdd),
      content: AmountField(
        key: const ValueKey('add-denomination-value'),
        controller: _value,
        label: l10n.shiftDenominationsValue(currency.code),
        currencyLabel:
            currency.symbol.isEmpty ? currency.code : currency.symbol,
        errorText: _error,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _add(),
      ),
      actions: [
        TextButton(
          key: const ValueKey('add-denomination-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('add-denomination-ok'),
          onPressed: _add,
          child: Text(l10n.add),
        ),
      ],
    );
  }
}
