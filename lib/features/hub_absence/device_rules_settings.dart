import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../l10n/generated/app_localizations.dart';
import '../users/user_session.dart';
import 'hub_absence_gate.dart';

/// The shop's limit of days a device may sell without meeting the main
/// device (7–60, default 30).
final hubAbsenceDaysProvider = FutureProvider<int>(
  (ref) => ref.watch(hubAbsenceRepositoryProvider).limitDays(),
);

/// The shop's rule for credit sales on a device that is out of touch:
/// `SettingsKeys.creditOfflineWarn` (default) or `creditOfflineStrict`.
final creditOfflineRuleProvider = FutureProvider<String>((ref) async {
  final stored = await ref
      .watch(settingsRepositoryProvider)
      .getString(SettingsKeys.creditOfflineRule);
  return stored == SettingsKeys.creditOfflineStrict
      ? SettingsKeys.creditOfflineStrict
      : SettingsKeys.creditOfflineWarn;
});

/// The shop's switch "Other devices can add products and change prices"
/// (app 1.4.5; on unless switched off).
final countersCatalogProvider = FutureProvider<bool>(
  (ref) => ref
      .watch(settingsRepositoryProvider)
      .getBool(SettingsKeys.countersCatalog),
);

/// Settings → "The shop's other devices" (app 1.4.1): the two rules a shop
/// with several devices has for the ones that are out of touch — and
/// (1.4.5) whether the other devices change the catalogue
/// ([CountersCatalogTile]) —
///
/// - how many days a device goes on selling without meeting the main
///   device ([HubAbsenceDaysTile]);
/// - what a device that has not synced for over an hour does with a sale
///   on credit ([CreditOfflineRuleTile]; only with the debt ledger).
///
/// Both are the SHOP's choices: one value for all its devices, changed on
/// the main device, shown greyed on the others (`HubOnly`). Nothing at all,
/// header included, on a device that never paired — there is nobody the
/// rules could be about.
class DeviceRulesSettingsSection extends StatelessWidget {
  const DeviceRulesSettingsSection({super.key});

  @override
  Widget build(BuildContext context) {
    if (!DeviceGate.isPaired) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('setting-device-rules-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            l10n.hubAbsenceSettingsSection,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
        ),
        const HubOnly(child: HubAbsenceDaysTile()),
        if (featureOn(Feature.debt))
          const HubOnly(child: CreditOfflineRuleTile()),
        const HubOnly(child: CountersCatalogTile()),
        const Divider(),
      ],
    );
  }
}

/// "OTHER DEVICES CAN ADD PRODUCTS AND CHANGE PRICES" (app 1.4.5) — for a
/// shop WITHOUT users, where no role can say it. On (the default): a counter
/// adds products, edits them and changes their prices like the main
/// device, and a new item typed at a sale becomes a product. Off: products
/// and prices are changed on the main device only (`UserSession.allows`);
/// the counters go on selling everything.
///
/// In a shop WITH users each role's permissions decide ("Add products",
/// "Edit products", "Change product prices"): the switch is shown greyed
/// and says so.
class CountersCatalogTile extends ConsumerWidget {
  const CountersCatalogTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final users = ref.watch(multiUserProvider);
    final on = ref.watch(countersCatalogProvider).value ?? true;
    return SwitchListTile(
      key: const ValueKey('setting-counters-catalog'),
      secondary: const Icon(Icons.inventory_2_outlined),
      title: Text(l10n.prmCountersCatalogTitle),
      subtitle: Text(
        users ? l10n.prmCountersCatalogUsers : l10n.prmCountersCatalogSubtitle,
      ),
      value: on,
      onChanged: users
          ? null
          : (value) async {
              // The screen can be closed while the write runs.
              final container =
                  ProviderScope.containerOf(context, listen: false);
              await container
                  .read(settingsRepositoryProvider)
                  .setBool(SettingsKeys.countersCatalog, value);
              container.invalidate(countersCatalogProvider);
              await container.read(userSessionProvider.notifier).reload();
            },
    );
  }
}

/// "Stop selling without the main device": after how many days (7–60).
class HubAbsenceDaysTile extends ConsumerWidget {
  const HubAbsenceDaysTile({super.key});

  static const List<int> presets = [7, 10, 14, 21, 30, 45, 60];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final days = ref.watch(hubAbsenceDaysProvider).value ?? 30;
    final options = {...presets, days}.toList()..sort();

    return ListTile(
      key: const ValueKey('setting-hub-absence-days'),
      leading: const Icon(Icons.phonelink_off_outlined),
      title: Text(l10n.hubAbsenceSettingTitle),
      // The picker sits UNDER the explanation, like the other day pickers.
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.hubAbsenceSettingHint),
          DropdownButton<int>(
            key: const ValueKey('setting-hub-absence-days-dropdown'),
            value: days,
            isExpanded: true,
            underline: const SizedBox.shrink(),
            items: [
              for (final value in options)
                DropdownMenuItem(
                  value: value,
                  child: Text(
                    l10n.daysCount(value),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) async {
              if (value == null) return;
              // The screen can be closed while the write runs.
              final container =
                  ProviderScope.containerOf(context, listen: false);
              await container.read(settingsRepositoryProvider).setInt(
                    SettingsKeys.syncHubAbsenceDays,
                    value
                        .clamp(
                          SettingsKeys.syncHubAbsenceDaysMin,
                          SettingsKeys.syncHubAbsenceDaysMax,
                        )
                        .toInt(),
                  );
              container
                ..invalidate(hubAbsenceDaysProvider)
                ..invalidate(hubAbsenceProvider);
            },
          ),
        ],
      ),
    );
  }
}

/// "Credit sales on a device that is offline": warn only (default), or
/// require a manager's approval.
class CreditOfflineRuleTile extends ConsumerWidget {
  const CreditOfflineRuleTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final rule = ref.watch(creditOfflineRuleProvider).value ??
        SettingsKeys.creditOfflineWarn;

    return ListTile(
      key: const ValueKey('setting-credit-offline-rule'),
      leading: const Icon(Icons.cloud_off_outlined),
      title: Text(l10n.creditOfflineRuleTitle),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.creditOfflineRuleHint),
          DropdownButton<String>(
            key: const ValueKey('setting-credit-offline-rule-dropdown'),
            value: rule,
            isExpanded: true,
            underline: const SizedBox.shrink(),
            items: [
              DropdownMenuItem(
                value: SettingsKeys.creditOfflineWarn,
                child: Text(
                  l10n.creditOfflineRuleWarn,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              DropdownMenuItem(
                value: SettingsKeys.creditOfflineStrict,
                child: Text(
                  l10n.creditOfflineRuleStrict,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
            onChanged: (value) async {
              if (value == null) return;
              final container =
                  ProviderScope.containerOf(context, listen: false);
              await container
                  .read(settingsRepositoryProvider)
                  .setString(SettingsKeys.creditOfflineRule, value);
              container.invalidate(creditOfflineRuleProvider);
            },
          ),
        ],
      ),
    );
  }
}
