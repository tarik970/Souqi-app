import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../activity/activity_alerts_screen.dart' show activityAlertsProvider;
import '../activity/alert_notifier.dart' show alertNotifierProvider;
import '../expenses/expense_providers.dart';
import '../products/bulk_price_screen.dart' show refreshPrices;
import '../products/cost_providers.dart';
import '../products/product_groups.dart';
import '../products/products_providers.dart';
import '../purchases/purchase_providers.dart';
import '../returns/returns_providers.dart';
import '../settings/storage_providers.dart' show continueArchiveOf;
import '../settings/wholesale_settings.dart' show refreshWholesaleState;
import '../year_archive/archive_sync_widgets.dart' show cardsAwaitedProvider;
import '../shifts/shift_providers.dart';
import '../security/audit_providers.dart' show auditLogProvider;
import '../users/user_session.dart';
import '../users/users_providers.dart';
import 'live_apply.dart';
import 'sync_providers.dart';

/// AFTER ROWS OF THE HUB WERE WRITTEN INTO THIS DEVICE'S DATABASE: every
/// list on screen that shows such rows reads them again — the cashier sees
/// the new price without leaving the screen.
///
/// Batches arrive in bursts (a long pull is many of them), so the reload
/// waits for a short quiet moment and then runs once for all of them. It
/// only marks what is shown as stale: a screen nobody looks at reads
/// nothing.
///
/// SETTINGS, SWITCHES, USERS AND ROLES APPLY LIVE (app 1.4.5): what the
/// app reads once when it starts — the feature switches (shifts, profit,
/// the wholesale three), the region's formats, who the users are and what
/// their roles allow — is read again here when the main device changed it
/// (`applyShopChangesLive`). Nothing is started over: the cart and the
/// open screen stay. (The language is each device's own.)
class SyncRefresher {
  SyncRefresher(this._container, {this.quiet = const Duration(milliseconds: 400)});

  final ProviderContainer _container;
  final Duration quiet;

  final Set<String> _tables = {};
  Timer? _timer;
  bool _disposed = false;

  void tablesChanged(Set<String> tables) {
    if (_disposed || tables.isEmpty) return;
    _tables.addAll(tables);
    // WHO MAY BE SIGNED IN HERE IS NOT KEPT WAITING (app 1.4.6): a user the
    // main device stopped, or whose PIN it changed, is signed out at once —
    // batches arriving one after the other put the timer off every time.
    if (tables.any(_people.contains) || tables.contains('settings')) {
      unawaited(
        _container.read(userSessionProvider.notifier).reload().catchError(
          (Object _) {
            // The scope is going away: nobody is signed in to it.
          },
        ),
      );
    }
    _timer?.cancel();
    _timer = Timer(quiet, _run);
  }

  void _run() {
    if (_disposed) return;
    final tables = Set.of(_tables);
    _tables.clear();
    try {
      _refresh(_container, tables);
    } on Object {
      // The scope is going away (a start-over): nothing to reload.
    }
    // ARCHIVE IN A SHOP (1.4.3): the main device's archive may have waited
    // for an invoice that was being corrected; a counter may follow a
    // finished one — through the housekeeping lock, mostly a few reads.
    if (tables.any(_archive.contains)) {
      unawaited(continueArchiveOf(_container));
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }

  /// At once, without the quiet wait: after a change made on this very
  /// device that touches [tables] (the owner's answer on the review list).
  static void now(ProviderContainer container, Set<String> tables) =>
      _refresh(container, tables);

  /// Marks stale what shows rows of [tables].
  static void _refresh(ProviderContainer container, Set<String> tables) {
    bool any(Set<String> of) => tables.any(of.contains);

    // Products, packages, prices, units, currencies, levels: what the sale
    // screen and the product lists are made of.
    if (any(_catalog)) {
      refreshPrices(container);
      refreshCosts(container);
      container
        ..invalidate(unitsProvider)
        ..invalidate(unitMapProvider)
        ..invalidate(currenciesProvider)
        ..invalidate(currencyMapProvider)
        ..invalidate(baseCurrencyCodeProvider)
        ..invalidate(priceLevelsProvider)
        ..invalidate(activePriceLevelsProvider);
    }
    // The groups of the products (app 2.0.1).
    if (tables.contains('product_groups')) {
      refreshProductGroups(container);
      container.invalidate(productsListProvider);
    }
    // Purchases, suppliers, stock: what is owed, and what things cost now
    // (the average is worked out of them on every device).
    if (any(_purchases)) {
      refreshPurchaseData(container);
      refreshCosts(container);
    }
    // Documents, customers, the ledger, cards — and whatever counts them.
    // Any table that is not one of the small groups counts — also a table
    // a later version adds: here the most is reloaded.
    if (tables.any(_isBooks)) {
      refreshAfterCorrection(container);
      // What the merge decided about them may be new on the review list.
      refreshReview(container);
    }
    if (tables.contains('expenses')) refreshExpenseData(container);
    if (any(_shifts)) {
      refreshShiftData(container);
    } else if (tables.contains('cash_movements')) {
      // Cash in or out of another device's drawer, or a correction of a
      // closed shift, arriving alone: the shift on screen, the list and the
      // Z report read again (app 1.4.5).
      refreshShiftFigures(container);
    }
    final people = any(_people);
    final settings = tables.contains('settings');
    if (people) {
      container
        ..invalidate(usersListProvider)
        ..invalidate(rolesListProvider);
    }
    if (settings) refreshWholesaleState(container);
    if (people || settings) {
      unawaited(
        applyShopChangesLive(container, settings: settings, people: people)
            .catchError((Object _) {
          // The scope is going away (a start-over): nothing to apply.
        }),
      );
    }
    // THE ACTIVITY LOG of another device arrived (app 2.0.4): what it says
    // the owner should know, and the log itself where it is open. (Not "the
    // books" below: every price that is changed has a line there now.)
    if (tables.contains('audit_log')) {
      container.invalidate(auditLogProvider);
      refreshReview(container);
    }
    if (tables.contains('audit_log') || settings) {
      container.invalidate(activityAlertsProvider);
    }
    if (tables.contains('audit_log')) {
      container.read(alertNotifierProvider).poke();
    }
    if (tables.contains('devices')) {
      container
        ..invalidate(shopDevicesProvider)
        ..invalidate(deviceIdentityProvider);
    }
    // A RESTORED MAIN DEVICE (1.4.3): the card wait may be over.
    container.invalidate(cardsAwaitedProvider);
  }

  static const Set<String> _archive = {
    'archive_runs',
    'archived_days',
    'archived_stock',
    'archived_costs',
    'invoices',
    'invoice_returns',
  };

  static const Set<String> _purchases = {
    'suppliers',
    'supplier_transactions',
    'purchases',
    'purchase_items',
    'purchase_returns',
    'purchase_return_items',
    'purchase_orders',
    'purchase_order_items',
    'stock_movements',
    'archived_stock',
    'archived_costs',
  };

  static const Set<String> _catalog = {
    'products',
    'product_packages',
    'product_level_prices',
    'package_level_prices',
    'price_levels',
    'units',
    'currencies',
    'customer_prices',
    'price_changes',
    'cost_changes',
    'settings',
  };

  static const Set<String> _shifts = {'shifts', 'shift_cash', 'shift_counts'};

  static const Set<String> _people = {'users', 'roles', 'role_permissions'};

  /// Everything else is the books.
  static bool _isBooks(String table) =>
      !_shifts.contains(table) &&
      !_people.contains(table) &&
      table != 'expenses' &&
      table != 'audit_log' &&
      table != 'devices';
}
