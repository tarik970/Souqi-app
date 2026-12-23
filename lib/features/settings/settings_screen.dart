import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/hub_only_notice.dart';
import '../../config/features.dart';
import '../../config/wholesale.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../l10n/generated/app_localizations.dart';
import '../activity/activity_alerts_screen.dart' show ActivityAlertsTile;
import '../backup/backup_screen.dart';
import '../currencies/currencies_screen.dart';
import '../daily_summary/daily_summary_settings_section.dart';
import '../debts/debt_settings.dart';
import '../debts/report/debt_report_settings_screen.dart';
import '../invoice/invoice_settings_screen.dart';
import '../license/license_providers.dart';
import '../license/license_screen.dart';
import '../price_check/price_check_screen.dart';
import '../returns/void_settings.dart';
import '../sale/sale_providers.dart';
import '../security/admin_lock.dart';
import '../security/app_open_lock.dart';
import '../security/pin_session.dart';
import '../security/security_settings.dart';
import '../setup/setup_screen.dart';
import '../hub_absence/device_rules_settings.dart';
import '../sync/devices_screen.dart';
import '../units/units_screen.dart';
import '../users/users_screen.dart';
import 'about_screen.dart';
import 'device_settings.dart';
import 'profit_settings.dart';
import '../shifts/shift_settings.dart';
import '../stock/stock_settings.dart';
import 'renewal_settings.dart';
import 'retention_tile.dart';
import '../year_archive/year_archive_screen.dart';
import 'wholesale_settings.dart';
import '../../core/widgets/language_segments.dart';
import '../region/region_settings_screen.dart';

final shopTypeProvider = FutureProvider<String>(
  (ref) => ref.watch(settingsRepositoryProvider).getString(
        SettingsKeys.shopType,
      ),
);

/// Settings → "Activation": what the license of this phone is, and the way
/// to the activation screen (the request code, entering a code).
class LicenseSettingsTile extends ConsumerWidget {
  const LicenseSettingsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final status = ref.watch(licenseProvider);
    final shop = status.shopName;
    final state = status.isLicensed
        ? l10n.licenseStatusLicensed
        : status.isTrial
            ? l10n.licenseStatusTrial
            : l10n.licenseStatusUnlicensed;
    return ListTile(
      key: const ValueKey('setting-license'),
      leading: Icon(
        status.isLicensed ? Icons.verified_outlined : Icons.vpn_key_outlined,
      ),
      title: Text(l10n.licenseTitle),
      subtitle: Text(shop == null ? state : '$state · $shop'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const LicenseScreen()),
      ),
    );
  }
}

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider);
    final shopType = ref.watch(shopTypeProvider).value ?? shopTypeGrocery;
    final sale = ref.watch(saleSettingsProvider).value ?? const SaleSettings();
    // DEMO MODE: no activation, no backup, no retention sweep and no daily
    // report — their tiles are not there at all.
    final demo = ref.watch(demoModeProvider);
    // A shop with users (1.3.0): "PIN to open…" are permission checks.
    final multiUser = ref.watch(multiUserProvider);

    // Behind the PIN when "PIN to open settings, archive and statistics" is
    // on (see AdminLockGate); with it off the gate is not there at all.
    return AdminLockGate(
      title: l10n.navSettings,
      permission: Permission.settings,
      child: Scaffold(
      appBar: AppBar(title: Text(l10n.navSettings)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          // SEVERAL DEVICES (app 1.4.1): on a client of a shop the SHOP'S
          // settings are changed on the main device only. They are shown
          // greyed and do not react (`HubOnly`) — never a switch that moves
          // and is then refused; this line at the top says so. What is this
          // device's own (language, printer, backup, its reports, price
          // check, "cash received") stays open.
          HubOnlyBanner(
            key: const ValueKey('settings-hub-only'),
            detail: l10n.hubOnlySettingsDetail,
          ),
          // "No backup in the last 7 days": first thing on the page.
          if (!demo) ...const [
            BackupReminderBanner(),
            LicenseSettingsTile(),
          ] else
            ListTile(
              key: const ValueKey('demo-settings-note'),
              leading: const Icon(Icons.science_outlined),
              title: Text(l10n.demoBanner),
              subtitle: Text(l10n.demoSettingsNote),
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.language),
            title: Text(l10n.setupLanguage),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LanguageSegments(
              selected: locale.languageCode,
              onChanged: (code) =>
                  ref.read(appLocaleProvider.notifier).set(Locale(code)),
            ),
          ),
          const SizedBox(height: 8),
          // Country, number and date format, first day of the week.
          const RegionSettingsTile(),
          HubOnly(
            child: ListTile(
            leading: const Icon(Icons.store),
            title: Text(l10n.setupShopType),
            // UNDER the title and as wide as the tile, not a trailing
            // widget: "Cards & subscriptions" at a large system font is
            // wider than what a ListTile leaves beside its title, and it
            // overflowed on a phone. Expanded, the choice gets the whole
            // row and is cut with an ellipsis if even that is not enough.
            subtitle: DropdownButton<String>(
              key: const ValueKey('setting-shop-type-dropdown'),
              value: shopType,
              isExpanded: true,
              underline: const SizedBox.shrink(),
              items: [
                for (final (value, label) in [
                  (shopTypeGrocery, l10n.shopTypeGrocery),
                  (shopTypeCards, l10n.shopTypeCards),
                  (shopTypeBoth, l10n.shopTypeBoth),
                  (shopTypeWholesale, l10n.shopTypeWholesale),
                ])
                  DropdownMenuItem(
                    value: value,
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) async {
                if (value == null) return;
                final container =
                    ProviderScope.containerOf(context, listen: false);
                // Before the first await: choosing "Wholesale" starts the
                // app over, and this page is gone by then.
                final restart = container.read(appRestartProvider);
                await container
                    .read(settingsRepositoryProvider)
                    .setString(SettingsKeys.shopType, value);
                // Any other type changes nothing but the type: no feature
                // is switched off and nothing is deleted.
                if (value == shopTypeWholesale && shopType != value) {
                  // The three wholesale features on, A4 for invoices and
                  // statements, the carton and pack units — and every
                  // screen built again with them.
                  await becomeWholesale(container);
                  container.invalidate(shopTypeProvider);
                  await restart(container.read(databaseProvider), null);
                  return;
                }
                container.invalidate(shopTypeProvider);
              },
            ),
          ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              l10n.sectionSelling,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
          ),
          HubOnly(
            child: SwitchListTile(
            key: const ValueKey('setting-save-new-items'),
            secondary: const Icon(Icons.playlist_add),
            title: Text(l10n.settingSaveNewItems),
            subtitle: Text(l10n.settingSaveNewItemsHint),
            value: sale.saveNewItems,
            onChanged: (on) => ref
                .read(saleSettingsProvider.notifier)
                .change((s) => s.copyWith(saveNewItems: on)),
          ),
          ),
          HubOnly(
            child: SwitchListTile(
            key: const ValueKey('setting-update-prices'),
            secondary: const Icon(Icons.price_change_outlined),
            title: Text(l10n.settingUpdatePrices),
            subtitle: Text(l10n.settingUpdatePricesHint),
            value: sale.updatePrices,
            onChanged: (on) => ref
                .read(saleSettingsProvider.notifier)
                .change((s) => s.copyWith(updatePrices: on)),
          ),
          ),
          HubOnly(
            child: SwitchListTile(
            key: const ValueKey('setting-auto-favorites'),
            secondary: const Icon(Icons.auto_awesome_outlined),
            title: Text(l10n.settingAutoFavorites),
            subtitle: Text(l10n.settingAutoFavoritesHint),
            value: sale.autoFavorites,
            onChanged: (on) => ref
                .read(saleSettingsProvider.notifier)
                .change((s) => s.copyWith(autoFavorites: on)),
          ),
          ),
          // (This device's own: stays open on a client.)
          SwitchListTile(
            key: const ValueKey('setting-cash-received'),
            secondary: const Icon(Icons.payments_outlined),
            title: Text(l10n.settingCashReceived),
            subtitle: Text(l10n.settingCashReceivedHint),
            value: sale.cashReceivedField,
            onChanged: (on) => ref
                .read(saleSettingsProvider.notifier)
                .change((s) => s.copyWith(cashReceivedField: on)),
          ),
          // Price check (app 1.2.0): off until the shop turns it on.
          const PriceCheckSettingTile(),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.receipt_long),
            title: Text(l10n.invoiceSettingsTitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const InvoiceSettingsScreen()),
            ),
          ),
          if (featureOn(Feature.multiCurrency))
            ListTile(
              leading: const Icon(Icons.currency_exchange),
              title: Text(l10n.settingsCurrencies),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const CurrenciesScreen()),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.straighten),
            title: Text(l10n.unitsTitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const UnitsScreen()),
            ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              l10n.sectionArchive,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
          ),
          if (!demo) const HubOnly(child: RetentionTile()),
          const HubOnly(child: VoidAgeLimitTile()),
          // Archive old years / open an archive file (hides itself without
          // the backup feature, and in demo mode).
          const YearArchiveSettingsTile(),
          const Divider(),
          if (featureOn(Feature.customers) && featureOn(Feature.accounts)) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                l10n.sectionCustomers,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
              ),
            ),
            const HubOnly(child: DueSoonDaysTile()),
            const HubOnly(child: ReminderTextTile()),
            const Divider(),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              l10n.sectionSecurity,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
          ),
          // (The shop's PIN — like its users and roles — comes from the
          // main device.)
          const HubOnly(child: RecoveryMissingBanner()),
          const HubOnly(child: PinSettingsTile()),
          // Users (1.3.0): hides itself without its license feature.
          const UsersSettingsTile(),
          // In a shop with users this lock is a permission check, not a
          // switch.
          if (!multiUser) const HubOnly(child: AdminRequirePinTile()),
          const AuditLogTile(),
          // What the log tells the owner by itself (app 2.0.4).
          const ActivityAlertsTile(),
          const HubOnly(child: PinAutoLockTile()),
          // (App 1.4.5 — this device's own choice, on a counter too.)
          const AskPinOnOpenTile(),
          const Divider(),
          if (!demo && featureOn(Feature.backup)) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                l10n.backupSection,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
              ),
            ),
            const BackupSettingsTile(),
            const Divider(),
          ],
          if (featureOn(Feature.debt)) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                l10n.debtSettingsSection,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
              ),
            ),
            const HubOnly(child: DebtDueDaysTile()),
            if (!multiUser) const HubOnly(child: DebtRequirePinTile()),
            const HubOnly(child: DebtReminderTile()),
            if (!demo) const DebtReportTile(),
            const OpeningBalancesTile(),
            const Divider(),
          ],
          // The daily summary notification (1.2.0): nothing at all without
          // its license feature, and in demo mode.
          const DailySummarySettingsSection(),
          // Price levels, packages, A4: only what the license has (nothing
          // at all, header included, for a license with none of them).
          // Last before "About", so that every setting a shop already knows
          // is where it always was.
          const WholesaleSettingsSection(),
          // Profit & expenses (1.2.0): the shop's own switch, offered only
          // when the license has the feature.
          const ProfitSettingsSection(),
          // Shifts & the cash drawer (1.3.0): the same — the shop's own
          // switch, and nothing at all without the feature.
          const ShiftSettingsSection(),
          const StockSettingsSection(),
          // The shop's rules for its other devices (1.4.1): how long one
          // sells without meeting the main device, and what it does with a
          // credit sale while it is out of touch. Nothing at all on a
          // device that never paired.
          const DeviceRulesSettingsSection(),
          // This device (1.3.0): its name and the prefix of its numbers —
          // only for a license with users or shifts, and not in the demo.
          const DeviceSettingsTile(),
          // Devices & sync (1.4.0): the one thing a shop that never paired
          // a second phone sees of it. Not in the demo.
          const DevicesSettingsTile(),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(l10n.aboutTitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const AboutScreen()),
            ),
          ),
        ],
      ),
      ),
    );
  }
}
