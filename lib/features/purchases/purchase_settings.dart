import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../config/wholesale.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../domain/models/permission.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/audit_providers.dart';
import '../settings/wholesale_settings.dart';
import '../stock/stock_settings.dart' show offerToManagers;
import 'purchase_providers.dart';

/// Settings → "Stock" → "Purchases and suppliers" (app 2.0.1,
/// docs/inventory-design.md §4.4, §7.5, §8): the shop's own switch and,
/// while it is on, whether the tax on a purchase is part of the cost.
///
/// SWITCHED ON it asks nothing about what is there: the cost a product has
/// is where its average starts. It says what must not go on from that day:
/// deliveries entered as EXPENSES would be counted twice.
class PurchaseSettingsTiles extends ConsumerStatefulWidget {
  const PurchaseSettingsTiles({super.key});

  @override
  ConsumerState<PurchaseSettingsTiles> createState() =>
      _PurchaseSettingsTilesState();
}

class _PurchaseSettingsTilesState extends ConsumerState<PurchaseSettingsTiles> {
  bool _busy = false;

  Future<void> _setFeature(bool on) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    // Taken before the first await: the app starts over, and this page may
    // be gone by then.
    final container = ProviderScope.containerOf(context, listen: false);
    final restart = container.read(appRestartProvider);
    setState(() => _busy = true);
    try {
      final sure = await showDialog<bool>(
        context: context,
        builder: (_) => PurchaseSwitchDialog(on: on),
      );
      if (sure != true || !mounted) return;
      if (on) {
        await offerToManagers(
          context,
          container,
          wanted: purchasePermissions,
          askedKey: SettingsKeys.purchasesRolesAsked,
          title: l10n.purAskRolesTitle,
          text: l10n.purAskRolesText,
        );
      }
      final purchases = container.read(purchaseSwitchProvider);
      on ? await purchases.on() : await purchases.off();
      await loadFeatureSwitches(container.read(settingsRepositoryProvider));
      container.invalidate(wholesaleSwitchesProvider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    // Every screen is built again with what is switched on now.
    await restart(container.read(databaseProvider), null);
  }

  Future<void> _setTaxInCost(bool on) async {
    final container = ProviderScope.containerOf(context, listen: false);
    await container.read(purchaseSwitchProvider).setTaxInCost(on);
    container
      ..invalidate(purchaseTaxInCostProvider)
      ..invalidate(auditLogProvider);
  }

  @override
  Widget build(BuildContext context) {
    if (!FeatureGate.isAvailable(Feature.purchases)) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final stored =
        ref.watch(wholesaleSwitchesProvider).value?[Feature.purchases] ?? false;
    return Column(
      key: const ValueKey('setting-purchases-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        HubOnly(
          child: SwitchListTile(
            key: const ValueKey('setting-purchases'),
            secondary: const Icon(Icons.local_shipping_outlined),
            title: Text(l10n.purSettingsUse),
            subtitle: Text(l10n.purSettingsUseHint),
            value: stored,
            onChanged: _busy ? null : _setFeature,
          ),
        ),
        if (featureOn(Feature.purchases))
          HubOnly(
            child: SwitchListTile(
              key: const ValueKey('setting-purchases-tax'),
              secondary: const Icon(Icons.percent),
              title: Text(l10n.purTaxInCost),
              subtitle: Text(l10n.purTaxInCostHint),
              value: ref.watch(purchaseTaxInCostProvider).value ?? true,
              onChanged: _setTaxInCost,
            ),
          ),
      ],
    );
  }
}

/// What switching purchases on, or off, does. Pops true.
class PurchaseSwitchDialog extends StatelessWidget {
  const PurchaseSwitchDialog({super.key, required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey('purchase-switch-dialog'),
      scrollable: true,
      title: Text(on ? l10n.purOnTitle : l10n.purOffTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(on ? l10n.purOnText : l10n.purOffText),
          if (on) ...[
            const SizedBox(height: 12),
            Text(
              l10n.purOnExpenses,
              key: const ValueKey('purchase-switch-expenses'),
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('purchase-switch-yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(on ? l10n.purSwitchOn : l10n.purSwitchOff),
        ),
      ],
    );
  }
}
