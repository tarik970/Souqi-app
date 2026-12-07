import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/hub_only_notice.dart';
import '../../config/features.dart';
import '../../config/wholesale.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../l10n/generated/app_localizations.dart';
import '../products/cost_providers.dart';
import 'wholesale_settings.dart';

/// Settings → "Profit & expenses" (app 1.2.0): the shop's own switch of the
/// profit feature — cost prices, profit reports, expenses — and, while it
/// is on, "Warn when selling below cost".
///
/// Nothing at all, header included, for a license without the feature. A
/// shop that has it and never switches it on sees this one switch and
/// nothing else of version 1.2.0's profit features, anywhere.
///
/// The switch is stored, put in force, and the app's state starts over
/// (`appRestartProvider`): `featureOn` is asked in every build and nothing
/// listens to it. Switching it off hides everything; nothing is deleted —
/// costs, cost snapshots and expenses are found again as they were.
class ProfitSettingsSection extends ConsumerStatefulWidget {
  const ProfitSettingsSection({super.key});

  @override
  ConsumerState<ProfitSettingsSection> createState() =>
      _ProfitSettingsSectionState();
}

class _ProfitSettingsSectionState extends ConsumerState<ProfitSettingsSection> {
  bool _busy = false;

  Future<void> _setFeature(bool on) async {
    if (_busy) return;
    // Taken before the first await: the app starts over, and this page may
    // be gone by then.
    final container = ProviderScope.containerOf(context, listen: false);
    final restart = container.read(appRestartProvider);
    setState(() => _busy = true);
    try {
      await setFeatureSwitch(
        container.read(settingsRepositoryProvider),
        Feature.profit,
        on,
      );
      container.invalidate(wholesaleSwitchesProvider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    // Every screen is built again with what is switched on now.
    await restart(container.read(databaseProvider), null);
  }

  Future<void> _setWarning(bool on) async {
    final container = ProviderScope.containerOf(context, listen: false);
    await container
        .read(settingsRepositoryProvider)
        .setBool(SettingsKeys.warnBelowCost, on);
    container.invalidate(warnBelowCostProvider);
  }

  @override
  Widget build(BuildContext context) {
    if (!FeatureGate.isAvailable(Feature.profit)) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final stored =
        ref.watch(wholesaleSwitchesProvider).value?[Feature.profit] ?? false;
    final on = featureOn(Feature.profit);

    return Column(
      key: const ValueKey('setting-profit-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            l10n.licenseFeatureProfit,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
        ),
        // (The shop's own switches: greyed on a client of a shop.)
        HubOnly(
          child: SwitchListTile(
            key: const ValueKey('setting-profit'),
            secondary: const Icon(Icons.trending_up),
            title: Text(l10n.licenseFeatureProfit),
            subtitle: Text(l10n.costSettingsSwitchHint),
            value: stored,
            onChanged: _busy ? null : _setFeature,
          ),
        ),
        if (on)
          HubOnly(
            child: SwitchListTile(
              key: const ValueKey('setting-warn-below-cost'),
              secondary: const Icon(Icons.warning_amber_outlined),
              title: Text(l10n.costSettingsWarn),
              subtitle: Text(l10n.costSettingsWarnHint),
              value: ref.watch(warnBelowCostProvider).value ?? false,
              onChanged: _setWarning,
            ),
          ),
        const Divider(),
      ],
    );
  }
}
