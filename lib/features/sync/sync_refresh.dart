import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../expenses/expense_providers.dart';
import '../products/bulk_price_screen.dart' show refreshPrices;
import '../products/cost_providers.dart';
import '../products/products_providers.dart';
import '../returns/returns_providers.dart';
import '../settings/storage_providers.dart' show continueArchiveOf;
import '../settings/wholesale_settings.dart' show refreshWholesaleState;
import '../year_archive/archive_sync_widgets.dart' show cardsAwaitedProvider;
import '../shifts/shift_providers.dart';
import '../users/users_providers.dart';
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
/// What is NOT reloaded here: the switches read once when the app starts
/// (the wholesale features, the region's formats, the language). A change
/// of those on the Hub is in force on this device from its next start.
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
    // Documents, customers, the ledger, cards — and whatever counts them.
    // Any table that is not one of the small groups counts — also a table
    // a later version adds: here the most is reloaded.
    if (tables.any(_isBooks)) {
      refreshAfterCorrection(container);
      // What the merge decided about them may be new on the review list.
      refreshReview(container);
    }
    if (tables.contains('expenses')) refreshExpenseData(container);
    if (any(_shifts)) refreshShiftData(container);
    if (any(_people)) {
      container
        ..invalidate(usersListProvider)
        ..invalidate(rolesListProvider);
    }
    if (tables.contains('settings')) refreshWholesaleState(container);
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
    'invoices',
    'invoice_returns',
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
      table != 'devices';
}
