import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/hub_only_notice.dart';
import '../../config/features.dart';
import '../../config/wholesale.dart';
import '../../core/providers.dart';
import '../../data/repositories/unit_repository.dart';
import '../../l10n/generated/app_localizations.dart';
import '../invoice/invoice_providers.dart';
import '../pricing/price_levels_screen.dart';

/// The two package units a wholesale shop starts with (Arabic, English).
const List<(String, String)> wholesalePackageUnits = [
  ('كرتونة', 'carton'),
  ('شدّة', 'pack'),
];

/// Makes sure the two usual package units exist. A unit the shop already
/// has under either name is left as it is; nothing is ever added twice.
Future<void> ensureWholesaleUnits(UnitRepository units) async {
  for (final (nameAr, nameEn) in wholesalePackageUnits) {
    await units.ensureUnit(nameAr, nameEn);
  }
}

/// What choosing the shop type "Wholesale" does, in setup and in settings:
/// the three features switched on, A4 for invoices and statements
/// ([applyWholesaleDefaults]) and the two package units. The caller stores
/// the shop type itself and, in settings, starts the app over.
Future<void> becomeWholesale(ProviderContainer container) async {
  await applyWholesaleDefaults(container.read(settingsRepositoryProvider));
  await ensureWholesaleUnits(container.read(unitRepositoryProvider));
  refreshWholesaleState(container);
}

/// Everything that was read with the old switches.
void refreshWholesaleState(ProviderContainer container) {
  container
    ..invalidate(wholesaleSwitchesProvider)
    ..invalidate(unitsProvider)
    ..invalidate(priceLevelsProvider)
    ..invalidate(activePriceLevelsProvider)
    ..invalidate(invoiceSettingsProvider);
}

/// The shop's own switch of each opt-in feature, as STORED — not whether the
/// feature is on ([featureOn] also asks the license).
final wholesaleSwitchesProvider =
    FutureProvider<Map<Feature, bool>>((ref) async {
  final settings = ref.watch(settingsRepositoryProvider);
  return {
    for (final MapEntry(key: feature, value: key) in featureSwitchKeys.entries)
      feature: await settings.getBool(key),
  };
});

/// Settings → "Wholesale": one switch for each opt-in feature the license
/// has (price levels, packages, A4 documents). Nothing at all — no header
/// either — for a license with none of them.
///
/// Under the switches, while price levels are on: the way to the price
/// level settings (names, which levels are in use, their rules).
///
/// A switch is stored, put in force, and the app's state starts over
/// (`appRestartProvider`): `featureOn` is asked in every build and nothing
/// listens to it. Switching a feature off hides it; nothing is deleted, and
/// switching it on again finds every level, package and price as it was.
class WholesaleSettingsSection extends ConsumerStatefulWidget {
  const WholesaleSettingsSection({super.key});

  @override
  ConsumerState<WholesaleSettingsSection> createState() =>
      _WholesaleSettingsSectionState();
}

class _WholesaleSettingsSectionState
    extends ConsumerState<WholesaleSettingsSection> {
  bool _busy = false;

  Future<void> _set(Feature feature, bool on) async {
    if (_busy) return;
    // Taken before the first await: the app starts over, and this page may
    // be gone by then.
    final container = ProviderScope.containerOf(context, listen: false);
    final restart = container.read(appRestartProvider);
    setState(() => _busy = true);
    try {
      await setFeatureSwitch(
        container.read(settingsRepositoryProvider),
        feature,
        on,
      );
      if (on && feature == Feature.packages) {
        await ensureWholesaleUnits(container.read(unitRepositoryProvider));
      }
      refreshWholesaleState(container);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    // Every screen is built again with what is switched on now.
    await restart(container.read(databaseProvider), null);
  }

  @override
  Widget build(BuildContext context) {
    final offered = [
      for (final feature in Feature.wholesale)
        if (FeatureGate.isAvailable(feature)) feature,
    ];
    if (offered.isEmpty) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final stored = ref.watch(wholesaleSwitchesProvider).value ?? const {};

    (String, String, IconData) words(Feature feature) => switch (feature) {
          Feature.packages => (
              l10n.wholesaleSwitchPackages,
              l10n.wholesaleSwitchPackagesHint,
              Icons.inventory_outlined,
            ),
          Feature.a4 => (
              l10n.wholesaleSwitchA4,
              l10n.wholesaleSwitchA4Hint,
              Icons.description_outlined,
            ),
          _ => (
              l10n.wholesaleSwitchPriceLevels,
              l10n.wholesaleSwitchPriceLevelsHint,
              Icons.sell_outlined,
            ),
        };

    return Column(
      key: const ValueKey('setting-wholesale-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            l10n.wholesaleSection,
            style: theme.textTheme.titleSmall
                ?.copyWith(color: theme.colorScheme.primary),
          ),
        ),
        // (The shop's own switches: greyed on a client of a shop; the way
        // to the price levels below stays open — they are read there.)
        for (final feature in offered)
          HubOnly(
            child: SwitchListTile(
              key: ValueKey('setting-wholesale-${feature.wire}'),
              secondary: Icon(words(feature).$3),
              title: Text(words(feature).$1),
              subtitle: Text(words(feature).$2),
              value: stored[feature] ?? false,
              onChanged: _busy ? null : (on) => _set(feature, on),
            ),
          ),
        if (featureOn(Feature.priceLevels))
          ListTile(
            key: const ValueKey('setting-price-levels'),
            leading: const Icon(Icons.layers_outlined),
            title: Text(l10n.wholesaleLevelsSettings),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const PriceLevelsScreen(),
              ),
            ),
          ),
        const Divider(),
      ],
    );
  }
}
