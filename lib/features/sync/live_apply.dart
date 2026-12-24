import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../config/wholesale.dart';
import '../../core/format/region_format.dart';
import '../../core/providers.dart';
import '../../data/repositories/settings_repository.dart';
import '../../data/repositories/sync_repository.dart';
import '../customers/customers_providers.dart';
import '../debts/debt_providers.dart';
import '../expenses/expense_providers.dart';
import '../hub_absence/device_rules_settings.dart';
import '../hub_absence/hub_absence_gate.dart';
import '../invoice/invoice_providers.dart';
import '../products/bulk_price_screen.dart' show refreshPrices;
import '../products/cost_providers.dart';
import '../products/product_groups.dart';
import '../purchases/purchase_providers.dart';
import '../region/region_presets.dart';
import '../sale/sale_providers.dart';
import '../security/admin_lock.dart';
import '../security/pin_dialogs.dart';
import '../security/pin_session.dart';
import '../settings/settings_screen.dart' show shopTypeProvider;
import '../settings/storage_providers.dart' show retentionDaysProvider;
import '../settings/wholesale_settings.dart';
import '../shifts/shift_providers.dart';
import '../stats/stats_providers.dart';
import '../stats/stats_user_card.dart';
import '../stock/stock_providers.dart';
import '../users/user_session.dart';
import '../users/users_providers.dart';

/// WHAT THE MAIN DEVICE CHANGES APPLIES ON A RUNNING COUNTER (app 1.4.5).
///
/// Until 1.4.4 a counter read the shop's settings, its feature switches
/// (shifts, profit, the wholesale three), its number and date formats and
/// its users ONCE, when the app started: the owner switched shifts on at
/// the main device and the counter knew nothing of it until somebody
/// closed and opened the app there — and a user or a role made on the main
/// device took hold the same way, at the next start.
///
/// Now, when rows of `settings`, `users` or `roles` arrive from the main
/// device (`SyncRefresher`), this runs:
///
/// 1. the feature switches and the formats are READ AGAIN and put in force
///    (`loadFeatureSwitches`, `RegionFormats.apply`);
/// 2. every provider that holds a value read from the settings is marked
///    stale ([refreshSettingsProviders] — a test keeps the list complete);
/// 3. the session is read again (`UserSessionNotifier.reload`): users,
///    roles, permissions, scopes, "other devices can add products";
/// 4. if a switch or a format changed, every widget on screen builds again
///    ([rebuildEverything]) — `featureOn` is asked in every build and
///    nothing listens to it.
///
/// NOTHING IS STARTED OVER: the cart, the screen that is open, whoever is
/// signed in and the sync itself stay exactly as they are — unlike the
/// main device, which starts its own state over when its owner flips a
/// switch in its settings (`appRestartProvider`); a counter in the middle of
/// a sale must not lose it because of something done elsewhere. The sale's
/// Save waits for none of this.
Future<void> applyShopChangesLive(
  ProviderContainer container, {
  required bool settings,
  required bool people,
}) async {
  var rebuild = false;
  if (settings) {
    final repository = SettingsRepository(container.read(databaseProvider).db);
    final switchesBefore = FeatureGate.switches;
    await loadFeatureSwitches(repository);
    final format = RegionFormat.fromMap(await repository.getAll());
    final formatChanged =
        !mapEquals(format.toMap(), RegionFormats.current.toMap());
    if (formatChanged) RegionFormats.apply(format);
    final switchesChanged = FeatureGate.switches != switchesBefore;
    refreshSettingsProviders(container);
    if (switchesChanged) refreshFeatureProviders(container);
    if (formatChanged) {
      container.invalidate(regionFormatProvider);
      // Every screen that formats watches the locale: tell them all.
      container.read(appLocaleProvider.notifier).formatsChanged();
    }
    rebuild = switchesChanged || formatChanged;
  }
  if (people) {
    container
      ..invalidate(usersListProvider)
      ..invalidate(rolesListProvider);
  }
  // Users, roles, permissions — and the settings the session carries.
  await container.read(userSessionProvider.notifier).reload();
  if (rebuild) rebuildEverything();
}

/// THIS PHONE BECAME A DISTRIBUTOR'S PHONE, OR AN ORDINARY COUNTER AGAIN
/// (app 2.0.7): what it does not hold any more leaves every open screen at
/// once — also a page of figures that is open right now, which closes behind
/// its gate — and the sale in progress stays as it is.
Future<void> applyDeviceKindLive(ProviderContainer container) async {
  final db = container.read(databaseProvider).db;
  final identity = await SyncRepository(db).identity();
  if (identity == null || !DeviceGate.isClient) return;
  final field = identity.role == DeviceRole.client && identity.field;
  if (field == DeviceGate.isField) return;
  DeviceGate.applyKind(field: field);
  refreshFeatureProviders(container);
  await container.read(userSessionProvider.notifier).reload();
  rebuildEverything();
}

/// Marks stale every provider whose value was READ FROM THE SHOP'S
/// SETTINGS. (The device's own settings — printer, language, its jobs —
/// never come from the main device.)
///
/// `test/sync/live_apply_test.dart` reads the sources: a provider that
/// watches the settings and is neither here nor on its list of the
/// device's own fails it.
void refreshSettingsProviders(ProviderContainer container) {
  refreshWholesaleState(container);
  refreshPinState(container);
  container
    ..invalidate(saleSettingsProvider)
    ..invalidate(invoiceSettingsProvider)
    ..invalidate(shiftSettingsProvider)
    ..invalidate(shopTypeProvider)
    ..invalidate(countryProvider)
    ..invalidate(retentionDaysProvider)
    ..invalidate(warnBelowCostProvider)
    ..invalidate(dueSoonDaysProvider)
    ..invalidate(reminderTemplateProvider)
    ..invalidate(debtDefaultDueDaysProvider)
    ..invalidate(debtRequirePinProvider)
    ..invalidate(debtReminderTemplateProvider)
    ..invalidate(creditOfflineRuleProvider)
    ..invalidate(countersCatalogProvider)
    ..invalidate(countersStockProvider)
    ..invalidate(purchaseTaxInCostProvider)
    ..invalidate(hubAbsenceDaysProvider)
    ..invalidate(hubAbsenceProvider)
    ..invalidate(adminRequirePinProvider)
    ..invalidate(pinAutoLockMinutesProvider);
}

/// Marks stale what was computed with the feature switches as they were:
/// the open shift, the expenses that are due, the profit figures, the
/// price levels.
void refreshFeatureProviders(ProviderContainer container) {
  refreshShiftData(container);
  refreshExpenseData(container);
  refreshPrices(container);
  refreshCosts(container);
  refreshStockData(container);
  refreshPurchaseData(container);
  refreshProductGroups(container);
  container
    ..invalidate(currentShiftProvider)
    ..invalidate(shiftCurrenciesProvider)
    ..invalidate(dueRecurringProvider)
    ..invalidate(activePriceLevelsProvider)
    ..invalidate(invoiceRenderContextProvider)
    ..invalidate(statsReportProvider)
    ..invalidate(userReportProvider);
}

/// Every widget on screen builds again — with its State, its scroll
/// position and whatever is typed in it untouched. For what no provider
/// tells: `featureOn` and the formatters are plain functions asked in every
/// build.
void rebuildEverything() {
  final root = WidgetsBinding.instance.rootElement;
  if (root == null) return;
  void visit(Element element) {
    element.markNeedsBuild();
    element.visitChildren(visit);
  }

  visit(root);
}
