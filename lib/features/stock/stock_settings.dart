import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../config/wholesale.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/stock.dart';
import '../../l10n/generated/app_localizations.dart';
import '../purchases/purchase_settings.dart';
import '../security/audit_providers.dart';
import '../settings/wholesale_settings.dart';
import '../users/user_session.dart';
import '../users/users_providers.dart';
import 'location_screens.dart';
import 'stock_providers.dart';
import 'stock_text.dart';

/// Settings → "Stock" (app 2.0.0, docs/inventory-design.md §4, §9.2): the
/// shop's own switch and, while it is on, what happens when more is sold
/// than there is, whether the other devices may count, and "Everything not
/// counted is 0".
///
/// Nothing at all, header included, for a licence without the feature. The
/// shop's choices are the main device's: greyed on a counter.
///
/// SWITCHED ON it makes the place "the shop" and nothing else: no product
/// has a number until somebody counts it. SWITCHED OFF it hides everything
/// and deletes nothing — but the sales in between are not subtracted, so
/// everything is "not counted yet" the next time. That is why switching
/// off asks first.
class StockSettingsSection extends ConsumerStatefulWidget {
  const StockSettingsSection({super.key});

  @override
  ConsumerState<StockSettingsSection> createState() =>
      _StockSettingsSectionState();
}

class _StockSettingsSectionState extends ConsumerState<StockSettingsSection> {
  bool _busy = false;

  Future<void> _setFeature(bool on) async {
    if (_busy) return;
    // Taken before the first await: the app starts over, and this page may
    // be gone by then.
    final container = ProviderScope.containerOf(context, listen: false);
    final restart = container.read(appRestartProvider);
    setState(() => _busy = true);
    try {
      if (on) {
        await offerToManagers(
          context,
          container,
          // (Those of purchases and of several places are offered when
          // those are switched on.)
          wanted: stockPermissions
              .difference(purchasePermissions)
              .difference(locationPermissions),
          askedKey: SettingsKeys.inventoryRolesAsked,
        );
      } else {
        final sure = await showDialog<bool>(
          context: context,
          builder: (_) => const StockSwitchOffDialog(),
        );
        if (sure != true) return;
      }
      final stock = container.read(stockRepositoryProvider);
      on ? await stock.switchOn() : await stock.switchOff();
      await loadFeatureSwitches(container.read(settingsRepositoryProvider));
      container.invalidate(wholesaleSwitchesProvider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    // Every screen is built again with what is switched on now.
    await restart(container.read(databaseProvider), null);
  }


  Future<void> _setBelowZero(StockLocation place, BelowZero mode) async {
    final container = ProviderScope.containerOf(context, listen: false);
    await container.read(stockRepositoryProvider).setBelowZero(place.id, mode);
    refreshStockData(container);
    container.invalidate(auditLogProvider);
  }

  Future<void> _setCounters(bool on) async {
    final container = ProviderScope.containerOf(context, listen: false);
    await container.read(stockRepositoryProvider).setCountersStock(on);
    container
      ..invalidate(countersStockProvider)
      ..invalidate(auditLogProvider);
    await container.read(userSessionProvider.notifier).reload();
  }

  Future<void> _restIsZero(StockLocation place) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final locale = container.read(appLocaleProvider).languageCode;
    String number(int value) => formatMinor(value, decimals: 0, locale: locale);
    final stock = container.read(stockRepositoryProvider);
    final progress = await stock.progress(locationId: place.id);
    if (!mounted) return;
    final left = progress.products - progress.counted;
    if (left <= 0) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.stkRestZeroNone)));
      return;
    }
    final sure = await showDialog<bool>(
      context: context,
      builder: (_) => StockRestZeroDialog(count: number(left)),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final done = await stock.restIsZero(locationId: place.id);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.stkRestZeroDone(number(done)))),
        );
    } finally {
      refreshStockData(container);
      container.invalidate(auditLogProvider);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!FeatureGate.isAvailable(Feature.inventory)) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final stored =
        ref.watch(wholesaleSwitchesProvider).value?[Feature.inventory] ?? false;
    final on = featureOn(Feature.inventory);
    final place = on ? ref.watch(stockPlaceProvider).value : null;

    return Column(
      key: const ValueKey('setting-stock-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            l10n.stkTitle,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
        ),
        HubOnly(
          child: SwitchListTile(
            key: const ValueKey('setting-stock'),
            secondary: const Icon(Icons.warehouse_outlined),
            title: Text(l10n.stkSettingsUse),
            subtitle: Text(l10n.stkSettingsUseHint),
            value: stored,
            onChanged: _busy ? null : _setFeature,
          ),
        ),
        if (place != null) ...[
          HubOnly(
            child: ListTile(
              leading: const Icon(Icons.exposure_neg_1),
              title: Text(l10n.stkSettingsBelowZero),
              // UNDER the title and as wide as the tile, as the shifts'
              // rule is.
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButton<BelowZero>(
                    key: const ValueKey('setting-stock-below-zero'),
                    value: place.belowZero,
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final mode in BelowZero.values)
                        DropdownMenuItem(
                          value: mode,
                          child: Text(
                            belowZeroText(l10n, mode),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (mode) {
                      if (mode != null) _setBelowZero(place, mode);
                    },
                  ),
                  if (place.belowZero == BelowZero.forbid)
                    Text(
                      l10n.stkForbidOffline,
                      key: const ValueKey('setting-stock-forbid-note'),
                    ),
                ],
              ),
            ),
          ),
          // One phone has no other devices to say anything about.
          if (DeviceGate.isPaired)
            HubOnly(
              child: SwitchListTile(
                key: const ValueKey('setting-stock-counters'),
                secondary: const Icon(Icons.devices_other_outlined),
                title: Text(l10n.stkSettingsCounters),
                subtitle: Text(l10n.stkSettingsCountersHint),
                value: ref.watch(countersStockProvider).value ?? true,
                onChanged:
                    ref.watch(multiUserProvider) ? null : _setCounters,
              ),
            ),
          HubOnly(
            child: ListTile(
              key: const ValueKey('setting-stock-rest-zero'),
              leading: const Icon(Icons.exposure_zero),
              title: Text(l10n.stkRestZero),
              subtitle: Text(l10n.stkRestZeroHint),
              enabled: !_busy,
              onTap: () => _restIsZero(place),
            ),
          ),
          // (Purchases need stock.)
          const PurchaseSettingsTiles(),
          // (So do several places, app 2.0.2.)
          const MultiLocationTiles(),
        ],
        const Divider(),
      ],
    );
  }
}

/// "Give managers the stock permissions?" — [wanted] of them, once
/// ([askedKey]), in a shop with users whose Manager role does not have them
/// all: a role somebody has gets nothing new by itself (§15). Asked again,
/// with [title] and [text], when purchases are switched on.
Future<void> offerToManagers(
  BuildContext context,
  ProviderContainer container, {
  required Set<Permission> wanted,
  required String askedKey,
  String? title,
  String? text,
}) async {
  final settings = container.read(settingsRepositoryProvider);
  if (!container.read(multiUserProvider) || await settings.getBool(askedKey)) {
    return;
  }
  final users = container.read(userRepositoryProvider);
  final managers = [
    for (final role in await users.roles())
      if (role.presetKey == RolePreset.manager && !wanted.every(role.allows))
        role,
  ];
  if (managers.isEmpty || !context.mounted) return;
  final answer = await showDialog<StockRolesAnswer>(
    context: context,
    builder: (_) => StockRolesDialog(title: title, text: text),
  );
  // Closed without an answer: asked again the next time.
  if (answer == null) return;
  if (answer != StockRolesAnswer.no) {
    for (final role in managers) {
      await users.saveRole(
        role.copyWith(
          permissions: {
            ...role.permissions,
            ...wanted,
            if (answer == StockRolesAnswer.withCosts) Permission.viewCostProfit,
          },
        ),
      );
    }
    container.invalidate(rolesListProvider);
    await container.read(userSessionProvider.notifier).reload();
  }
  await settings.setBool(askedKey, true);
}

/// "Switch stock off?" — what it does to the numbers. Pops true.
class StockSwitchOffDialog extends StatelessWidget {
  const StockSwitchOffDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('stock-off-dialog'),
      scrollable: true,
      title: Text(l10n.stkSwitchOffTitle),
      content: Text(l10n.stkSwitchOffText),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('stock-off-yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.stkSwitchOff),
        ),
      ],
    );
  }
}

/// "Everything not counted is 0" — how many products that is. Pops true.
class StockRestZeroDialog extends StatelessWidget {
  const StockRestZeroDialog({super.key, required this.count});

  /// As it is read.
  final String count;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('stock-rest-zero-dialog'),
      scrollable: true,
      title: Text(l10n.stkRestZero),
      content: Text(l10n.stkRestZeroText(count)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('stock-rest-zero-yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.stkSetZero),
        ),
      ],
    );
  }
}

enum StockRolesAnswer { no, yes, withCosts }

/// "Give managers the stock permissions?" Pops a [StockRolesAnswer].
class StockRolesDialog extends StatefulWidget {
  const StockRolesDialog({super.key, this.title, this.text});

  /// Null = the question about stock.
  final String? title;
  final String? text;

  @override
  State<StockRolesDialog> createState() => _StockRolesDialogState();
}

class _StockRolesDialogState extends State<StockRolesDialog> {
  bool _costs = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('stock-roles-dialog'),
      scrollable: true,
      title: Text(widget.title ?? l10n.stkAskRolesTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.text ?? l10n.stkAskRolesText),
          const SizedBox(height: 8),
          CheckboxListTile(
            key: const ValueKey('stock-roles-costs'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(l10n.stkAskRolesCosts),
            value: _costs,
            onChanged: (value) => setState(() => _costs = value ?? false),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('stock-roles-no'),
          onPressed: () => Navigator.of(context).pop(StockRolesAnswer.no),
          child: Text(l10n.stkAskRolesNo),
        ),
        FilledButton(
          key: const ValueKey('stock-roles-yes'),
          onPressed: () => Navigator.of(context).pop(
            _costs ? StockRolesAnswer.withCosts : StockRolesAnswer.yes,
          ),
          child: Text(l10n.stkAskRolesYes),
        ),
      ],
    );
  }
}
