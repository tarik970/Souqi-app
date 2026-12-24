import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/platform/native_bridge.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/vouchers/code_import.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/domain/models/activity.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/features/activity/activity_alerts_screen.dart';
import 'package:souqi/features/activity/activity_filter_screen.dart';
import 'package:souqi/features/archive/archive_screen.dart';
import 'package:souqi/features/archive/invoice_detail_screen.dart';
import 'package:souqi/features/currencies/currencies_screen.dart';
import 'package:souqi/features/currencies/currency_form_screen.dart';
import 'package:souqi/features/currencies/update_rate_dialog.dart';
import 'package:souqi/features/customers/account_form_screen.dart';
import 'package:souqi/features/customers/customer_detail_screen.dart';
import 'package:souqi/features/customers/customer_form_screen.dart';
import 'package:souqi/features/customers/customer_picker_screen.dart';
import 'package:souqi/features/customers/customers_screen.dart';
import 'package:souqi/features/customers/due_screen.dart';
import 'package:souqi/features/debts/account_tab.dart';
import 'package:souqi/features/debts/debt_actions.dart';
import 'package:souqi/features/debts/debt_settings.dart';
import 'package:souqi/features/debts/debtors_screen.dart';
import 'package:souqi/features/debts/entry_form_screen.dart';
import 'package:souqi/features/debts/opening_balances_screen.dart';
import 'package:souqi/features/debts/payment_form_screen.dart';
import 'package:souqi/features/debts/receipt_screen.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/invoice/invoice_actions.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/invoice/invoice_settings_screen.dart';
import 'package:souqi/core/printing/qr_bitmap.dart';
import 'package:souqi/domain/models/invoice_extras.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/features/invoice/contact_numbers_settings.dart';
import 'package:souqi/features/invoice/payment_qr_reader.dart';
import 'package:souqi/features/invoice/payment_qr_settings.dart';
import 'package:souqi/features/products/product_form_screen.dart';
import 'package:souqi/features/products/product_picker_screen.dart';
import 'package:souqi/features/products/products_screen.dart';
import 'package:souqi/features/sale/cash_received.dart';
import 'package:souqi/features/sale/discount_sheet.dart';
import 'package:souqi/features/sale/payment_sheet.dart';
import 'package:souqi/features/sale/quantity_sheet.dart';
import 'package:souqi/features/sale/quick_item_sheet.dart';
import 'package:souqi/features/sale/rates_sheet.dart';
import 'package:souqi/features/sale/sale_invoice_screen.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/security/audit_log_screen.dart';
import 'package:souqi/features/security/audit_providers.dart';
import 'package:souqi/features/security/pin_dialogs.dart';
import 'package:souqi/features/security/pin_recovery.dart';
import 'package:souqi/features/settings/device_settings.dart';
import 'package:souqi/features/settings/renewal_settings.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/features/units/units_screen.dart';
import 'package:souqi/features/vouchers/add_batch_screen.dart';
import 'package:souqi/features/vouchers/code_widgets.dart';
import 'package:souqi/features/vouchers/hand_over_dialog.dart';
import 'package:souqi/data/sync/device_repository.dart' show ShopDevice;
import 'package:souqi/features/year_archive/archive_sync_widgets.dart';
import 'package:souqi/features/vouchers/product_stock_screen.dart';
import 'package:souqi/features/debts/report/debt_report_settings_screen.dart';
import 'package:souqi/core/backup/backup_crypto.dart';
import 'package:souqi/core/backup/backup_file.dart';
import 'package:souqi/features/backup/backup_dialogs.dart';
import 'package:souqi/core/licensing/license_status.dart';
import 'package:souqi/features/backup/backup_screen.dart';
import 'package:souqi/features/license/license_gate.dart';
import 'package:souqi/features/license/license_screen.dart';
import 'package:souqi/features/products/bulk_cost_screen.dart';
import 'package:souqi/features/products/bulk_price_screen.dart';
import 'package:souqi/features/products/merge_duplicates_screen.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/features/returns/return_items_screen.dart';
import 'package:souqi/features/returns/return_screen.dart';
import 'package:souqi/features/returns/void_flow.dart';
import 'package:souqi/features/sale/new_barcode_item_dialog.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/features/customers/special_prices_screen.dart';
// ---- wholesale: catalog ----
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/features/pricing/price_levels_screen.dart';
import 'package:souqi/features/products/package_edit_screen.dart';
// ---- wholesale: A4 ----
import 'package:souqi/config/wholesale.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/features/invoice/legal_settings_screen.dart';
import 'package:souqi/features/region/region_settings_screen.dart';
import 'package:souqi/features/price_check/price_check_screen.dart';
import 'package:souqi/features/profit/profit_screen.dart';
import 'package:souqi/features/daily_summary/daily_summary_screen.dart';
import 'package:souqi/features/daily_summary/daily_summary_settings_section.dart';
import 'package:souqi/features/demo/demo_sheet.dart';
import 'package:souqi/features/expenses/expense_categories_screen.dart';
import 'package:souqi/features/expenses/expense_dialogs.dart';
import 'package:souqi/features/expenses/expense_form_screen.dart';
import 'package:souqi/features/expenses/expenses_screen.dart';
import 'package:souqi/features/expenses/recurring_expenses_screen.dart';
import 'package:souqi/core/backup/archive_file.dart';
import 'package:souqi/data/repositories/year_archive_repository.dart';
import 'package:souqi/features/year_archive/year_archive_dialogs.dart';
import 'package:souqi/features/year_archive/year_archive_screen.dart';
// ---- users (app 1.3.0) ----
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/users/authorize.dart';
import 'package:souqi/features/users/roles_screen.dart';
import 'package:souqi/features/users/user_form_screen.dart';
import 'package:souqi/features/users/users_screen.dart';
// ---- purchases (app 2.0.1) ----
import 'package:souqi/data/repositories/purchase_repository.dart';
import 'package:souqi/data/repositories/purchase_switch.dart';
import 'package:souqi/data/repositories/supplier_repository.dart';
import 'package:souqi/domain/models/purchase.dart';
import 'package:souqi/domain/models/supplier.dart';
import 'package:souqi/features/products/correct_cost.dart';
import 'package:souqi/features/products/product_groups.dart';
import 'package:souqi/features/products/product_groups_screen.dart';
import 'package:souqi/features/purchases/changed_costs_screen.dart';
import 'package:souqi/domain/models/purchase_order.dart';
import 'package:souqi/features/products/import_screen.dart';
import 'package:souqi/features/purchases/order_edit_screen.dart';
import 'package:souqi/features/purchases/order_screens.dart';
import 'package:souqi/features/purchases/purchase_detail_screen.dart';
import 'package:souqi/features/purchases/purchase_dialogs.dart';
import 'package:souqi/features/purchases/purchase_form_screen.dart';
import 'package:souqi/features/purchases/purchase_return_screen.dart';
import 'package:souqi/features/purchases/purchase_settings.dart';
import 'package:souqi/features/purchases/purchases_screen.dart';
import 'package:souqi/features/purchases/supplier_account_screen.dart';
import 'package:souqi/features/purchases/supplier_form_screen.dart';
import 'package:souqi/features/purchases/supplier_payment_screen.dart';
import 'package:souqi/features/purchases/suppliers_screen.dart';
import 'package:souqi/features/purchases/to_pay_screen.dart';
// ---- stock (app 2.0.0) ----
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/features/stock/stock_count_screen.dart';
import 'package:souqi/features/stock/stock_dialogs.dart';
import 'package:souqi/features/stock/stock_list_screen.dart';
import 'package:souqi/features/stock/expiry_screen.dart';
import 'package:souqi/features/stock/stock_product_screen.dart';
import 'package:souqi/features/stock/stock_report_screens.dart';
import 'package:souqi/features/stock/stock_settings.dart';
import 'package:souqi/features/stock/stock_value_screen.dart';
import 'package:souqi/data/repositories/location_repository.dart';
import 'package:souqi/data/repositories/stocktake_repository.dart';
import 'package:souqi/data/repositories/transfer_repository.dart';
import 'package:souqi/domain/models/transfer.dart';
import 'package:souqi/features/stock/location_screens.dart';
import 'package:souqi/features/stock/place_report_screen.dart';
import 'package:souqi/features/stock/stocktake_screens.dart';
import 'package:souqi/features/stock/transfer_screens.dart';
import 'package:souqi/features/vans/van_day_screen.dart';
import 'package:souqi/features/vans/van_screens.dart';
import 'package:souqi/domain/models/van.dart';
// ---- shifts (app 1.3.0) ----
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/features/shifts/close_shift_screen.dart';
import 'package:souqi/features/shifts/sale_shift_gate.dart';
import 'package:souqi/features/shifts/shift_detail_screen.dart';
import 'package:souqi/features/shifts/shift_list_screen.dart';
import 'package:souqi/features/shifts/shift_screen.dart';
import 'package:souqi/features/shifts/shift_settings.dart';
import 'package:souqi/features/shifts/shift_sheets.dart';
import 'package:souqi/features/startup/damaged_database_app.dart'
    show StartEmptyDialog;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:souqi/data/repositories/sync_repository.dart' show DeviceRole;
import 'package:souqi/data/sync/sync_runtime.dart' show SyncPhase, SyncStatus;
import 'package:souqi/features/backup/restart_notice.dart';
import 'package:souqi/features/sync/add_device_screen.dart';
import 'package:souqi/features/sync/devices_screen.dart';
import 'package:souqi/features/sync/hand_in_review.dart';
import 'package:souqi/features/sync/hub_change_widgets.dart';
import 'package:souqi/features/sync/join_shop_screen.dart';
import 'package:souqi/features/sync/left_shop_notice.dart';
import 'package:souqi/features/sync/sync_dialogs.dart';
import 'package:souqi/features/sync/sync_providers.dart'
    show syncStatusProvider;
import 'package:souqi/features/sync/sync_status_chip.dart';
// ---- the main device has not been seen (app 1.4.1) ----
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/hub_absence.dart';
import 'package:souqi/features/hub_absence/hub_absence_gate.dart';

import '../data/db_test_utils.dart';
import '../settle.dart';
import 'expense_test_kit.dart'
    show presetCategory, seedExpense, seedRecurring;
import 'sync_test_kit.dart'
    show admit, makeClient, makeHub, pairRequest, unsentWork;
import 'invoice_test_utils.dart';
import 'translated_text.dart';

/// How a dialog, sheet or page is dismissed without saving.
enum CloseBy {
  /// Its own Cancel / Close / back-arrow button.
  button,

  /// A tap on the dimmed area around it.
  outside,

  /// The Android back button.
  back,
}

typedef Step = Future<void> Function(WidgetTester tester);

/// One dialog, bottom sheet or pushed page, and how to get it on screen.
class Closable {
  const Closable(
    this.name, {
    required this.home,
    this.seed,
    required this.open,
    required this.shown,
    this.button,
    this.keyboard = false,
    this.isPage = false,
    this.after,
    this.overrides = const [],
  });

  /// What the scope overrides for this one, on top of the usual (the
  /// running sync a sheet shows the state of).
  final List<Override> overrides;

  final String name;

  /// The screen it is opened from.
  final Widget home;

  /// Rows the screen needs, inserted before it is pumped.
  final Future<void> Function(AppDatabase database)? seed;

  final Step open;

  /// Matches only while it is on screen.
  final Finder shown;

  /// Its Cancel / Close button; null when it has none.
  final Finder? button;

  /// It has a text field that takes focus: the soft keyboard is up while it
  /// is open and slides away while it closes.
  final bool keyboard;

  /// A full page: there is nothing "outside" it to tap.
  final bool isPage;

  /// Extra checks once it is closed.
  final Step? after;
}

/// A PHONE HELD SIDEWAYS (app 1.4.5): test/features/landscape/ looks at this
/// file's whole list a second way — each dialog, sheet and page opened
/// exactly as here and then turned on its side. It sets this and calls
/// [main]; the close matrix and the groups under it are then not registered.
DialogMatrixUse? dialogMatrixUse;

/// See [dialogMatrixUse].
class DialogMatrixUse {
  const DialogMatrixUse({required this.app, required this.run});

  /// The app drawn around a target's home screen (its theme, its fonts).
  final Widget Function(Widget home) app;

  /// Registers the tests. `open` seeds a target's rows, draws its home
  /// screen and opens the target, in English.
  final void Function(
    List<Closable> targets,
    Future<void> Function(WidgetTester tester, Closable target) open,
  ) run;
}

/// Every dialog, bottom sheet and form page in the app is opened and then
/// dismissed three ways — its own button, a tap outside, the Android back
/// button — and none of them may throw.
///
/// The whole matrix runs twice: in English and in Turkish (the texts the
/// steps tap are looked up in the app's own messages — translated_text.dart).
///
/// This guards a crash seen on a phone: Cancel in the "update rate" dialog
/// raised `'_dependents.isEmpty': is not true`. The dialog's text controller
/// was disposed by the code that opened it as soon as `showDialog` returned,
/// while the dialog was still on screen for its exit animation; the text
/// field then rebuilt on a disposed controller. The tests therefore keep
/// pumping frames through the whole exit animation, and take the keyboard
/// away in the middle of it, exactly as a phone does.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);
  tearDown(() {
    testLanguage = 'en';
    RegionFormats.reset();
  });

  late AppDatabase database;
  late FakeNativeBridge bridge;

  /// Where the card-code key lives in these tests (the Android Keystore in
  /// the app).
  late InMemoryKeyStore keyStore;

  Future<void> settle(WidgetTester tester, [int rounds = 12]) =>
      settleRounds(tester, rounds);

  /// Long enough for a dialog or sheet to finish sliding in or out; a page
  /// transition takes longer, so keep going while an animation is running.
  Future<void> animated(WidgetTester tester) async {
    await settle(tester, 28);
    for (var i = 0; i < 20 && tester.binding.transientCallbackCount > 0; i++) {
      await settle(tester, 4);
    }
  }

  Future<T> db<T extends Object>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    final result = await tester.runAsync(action);
    if (result == null) throw StateError('runAsync returned no result');
    return result;
  }

  Future<void> pumpHome(
    WidgetTester tester,
    Widget home, {
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(database),
          appLocaleProvider
              .overrideWith(() => AppLocaleNotifier(Locale(testLanguage))),
          nativeBridgeProvider.overrideWithValue(bridge),
          secretKeyStoreProvider.overrideWithValue(keyStore),
          ...overrides,
        ],
        // (Sideways: the app of the landscape matrix — see dialogMatrixUse.)
        child: dialogMatrixUse?.app(home) ??
            MaterialApp(
              locale: Locale(testLanguage),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: home,
            ),
      ),
    );
    await settle(tester);
  }

  /// Dismisses what is open and plays the exit animation to its end.
  Future<void> close(WidgetTester tester, Closable target, CloseBy by) async {
    switch (by) {
      case CloseBy.button:
        await tester.tap(target.button!);
      case CloseBy.outside:
        await tester.tapAt(const Offset(6, 6));
      case CloseBy.back:
        await tester.binding.handlePopRoute();
    }
    // First frame of the exit animation: the route is popped, the widgets
    // are still on screen.
    await tester.pump();
    expect(tester.takeException(), isNull);
    // The field lost focus, so the keyboard goes away mid-animation.
    tester.view.resetViewInsets();
    await animated(tester);
    expect(tester.takeException(), isNull);
    expect(target.shown, findsNothing);
  }

  // --- Seeds -------------------------------------------------------------

  Future<void> rateUsd(AppDatabase database) => database.db.update(
        'currencies',
        {'rate_num': 13000, 'rate_den': 1, 'rate_updated_at': 1},
        where: 'code = ?',
        whereArgs: ['USD'],
      );

  Future<void> rateUsdAndTry(AppDatabase database) async {
    await rateUsd(database);
    await database.db.insert('currencies', {
      'code': 'TRY',
      'name_ar': 'ليرة تركية',
      'name_en': 'Turkish Lira',
      'symbol': 'TL',
      'decimal_places': 2,
      'rate_num': 400,
      'rate_den': 1,
      'rate_updated_at': 1,
      'is_active': 1,
      'sort_order': 2,
    });
  }

  /// One archived sale, so the archive screen has a row to open.
  Future<void> archivedSale(AppDatabase database) async {
    final id = await insertInvoice(database.db, invoiceNo: 1);
    await insertInvoiceItem(database.db, invoiceId: id, name: 'Sugar');
  }

  /// Devices & sync: the main device of a shop with one other phone (its
  /// device 1).
  Future<void> shopOfTwo(AppDatabase database) async {
    await makeHub(database);
    await admit(database, pairRequest());
  }

  /// Devices & sync: a phone of a shop that holds three records the main
  /// device has not got.
  Future<void> clientWithUnsentWork(AppDatabase database) async {
    await makeClient(database);
    await unsentWork(database, 3);
  }

  /// A phone of a shop that last met the main device 40 days ago (the
  /// limit is 30): it has stopped selling.
  Future<void> clientLongAway(AppDatabase database) async {
    await makeClient(database);
    await SyncStore(database.db).write(
      SyncStore.lastSeenAt,
      DateTime.now()
          .toUtc()
          .subtract(const Duration(days: 40))
          .millisecondsSinceEpoch,
    );
  }

  Future<void> sugar(AppDatabase database) async {
    final id = await insertProduct(database.db, name: 'Sugar', code: '101');
    await database.db.update('products', {'is_favorite': 1},
        where: 'id = ?', whereArgs: [id]);
  }

  /// Customer 1, "Ahmad", with a phone and one overdue account ("0011",
  /// MTN) — the first customer inserted, so its id is 1.
  Future<void> ahmad(AppDatabase database) async {
    final customers = CustomerRepository(database.db);
    final id = await customers
        .insert(const Customer(name: 'Ahmad', phone: '0944 123 456'));
    await customers.insertAccount(CustomerAccount(
      customerId: id,
      accountNumber: '0011',
      provider: 'MTN',
      nextDueAt: DateTime(2020),
    ));
  }

  /// A PIN ("2580") is set.
  Future<void> withPin(AppDatabase database) =>
      PinRepository(SettingsRepository(database.db)).set('2580');

  /// Product 1: "Card 5000", sold from code stock, a favorite, with one
  /// batch of two codes.
  Future<void> cardWithCodes(AppDatabase database) async {
    final id = await insertProduct(
      database.db,
      name: 'Card 5000',
      kind: 'SERVICE',
      soldFromCodeStock: 1,
    );
    await database.db.update('products', {'is_favorite': 1},
        where: 'id = ?', whereArgs: [id]);
    await VoucherRepository(database.db, CodeCipher(keyStore)).addBatch(
      productId: id,
      parsed: parseCodeList(
        '1111222233334444\n5555666677778888',
        columns: CodeColumns.codeOnly,
      ),
    );
  }

  /// Ahmad (customer 1) owes 6,000: a debt of 10,000 three days ago
  /// (entry 1) and a payment of 4,000 yesterday (entry 2, receipt 1).
  Future<void> ahmadOwes(AppDatabase database) async {
    await ahmad(database);
    final debts = DebtRepository(database.db);
    await debts.addManualDebt(
      customerId: 1,
      amountBaseMinor: 10000,
      at: DateTime.now().subtract(const Duration(days: 3)),
    );
    await debts.recordPayment(
      customerId: 1,
      amountMinor: 4000,
      currencyCode: 'SYP',
      currencyDecimals: 0,
      baseCode: 'SYP',
      baseDecimals: 0,
      at: DateTime.now().subtract(const Duration(days: 1)),
    );
  }

  /// Ahmad owes 4,000 and may owe 5,000 at most.
  Future<void> ahmadOverLimit(AppDatabase database) async {
    await ahmad(database);
    await database.db.update(
      'customers',
      {'credit_limit_base_minor': 5000},
      where: 'id = 1',
    );
    await DebtRepository(database.db)
        .addManualDebt(customerId: 1, amountBaseMinor: 4000);
  }

  /// A bare screen with one button that opens [show] — for the dialogs that
  /// are reached from many places.
  /// "Cancel" in the language of the run.
  final dialogCancel = find.byWidgetPredicate(
    (widget) =>
        widget is Text &&
        widget.data == lookupAppLocalizations(Locale(testLanguage)).cancel,
  );

  Widget host(Future<void> Function(BuildContext context) show) => Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => show(context),
              child: const Text('open it'),
            ),
          ),
        ),
      );

  Future<void> openHost(WidgetTester tester) async {
    await tester.tap(tx('open it'));
    await animated(tester);
  }

  // --- Ways in -----------------------------------------------------------

  Future<void> openSaleMenu(WidgetTester tester, String item) async {
    await tester.tap(find.byType(PopupMenuButton<void>));
    await animated(tester);
    await tester.tap(tx(item));
    await animated(tester);
  }

  Future<void> addSugarToCart(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField), '101');
    await settle(tester);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
  }

  /// Opens the "⋮" menu of the list row titled [title] and picks [item].
  Future<void> openRowMenu(
    WidgetTester tester,
    String title,
    String item,
  ) async {
    await tester.tap(find.descendant(
      of: txWidget(ListTile, title),
      matching: find.byType(PopupMenuButton<void>),
    ));
    await animated(tester);
    await tester.tap(tx(item));
    await animated(tester);
  }

  const rateButton = '1 USD = 13,000 SYP';
  final alert = find.byType(AlertDialog);
  final cancel = tx('Cancel');
  final actions = Scaffold(
    body: Padding(
      padding: const EdgeInsets.all(16),
      child: InvoiceActions(invoice: sypInvoice()),
    ),
  );

  final targets = <Closable>[
    // ---- The debt ledger (phase 4d) ---------------------------------------
    Closable(
      'payment sheet, from "Credit / Partial" on the sale screen',
      home: const SaleScreen(),
      seed: sugar,
      open: (tester) async {
        await addSugarToCart(tester);
        await tester.tap(find.byKey(const ValueKey('sale-credit')));
        await animated(tester);
      },
      shown: find.byType(PaymentSheet),
      // Nothing was saved, and the cart is as it was.
      after: (tester) async {
        expect(find.byType(SaleScreen), findsOneWidget);
        expect(find.byType(SaleInvoiceScreen), findsNothing);
        final rows = await tester.runAsync(() => database.db.query('invoices'));
        expect(rows, isEmpty);
      },
    ),
    Closable(
      'payment sheet with the amount field focused (partial)',
      home: const SaleScreen(),
      seed: sugar,
      open: (tester) async {
        await addSugarToCart(tester);
        await tester.tap(find.byKey(const ValueKey('sale-credit')));
        await animated(tester);
        await tester.tap(find.byKey(const ValueKey('pay-mode-partial')));
        await settle(tester, 4);
      },
      shown: find.byType(PaymentSheet),
      keyboard: true,
      after: (tester) async =>
          expect(find.byType(SaleScreen), findsOneWidget),
    ),
    Closable(
      'customer picker, from the payment sheet',
      home: const SaleScreen(),
      seed: sugar,
      open: (tester) async {
        await addSugarToCart(tester);
        await tester.tap(find.byKey(const ValueKey('sale-credit')));
        await animated(tester);
        await tester.tap(find.byKey(const ValueKey('pay-mode-credit')));
        await settle(tester, 4);
        await tester.tap(find.byKey(const ValueKey('pay-choose-customer')));
        await animated(tester);
      },
      shown: find.byType(CustomerPickerScreen),
      button: find.byType(BackButton),
      keyboard: true,
      isPage: true,
      // Only the picker closed; the sheet under it is still choosing.
      after: (tester) async =>
          expect(find.byType(PaymentSheet), findsOneWidget),
    ),
    Closable(
      'credit-limit confirmation, on top of the payment sheet',
      home: host((context) => showModalBottomSheet<PaymentChoice>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            showDragHandle: true,
            builder: (_) => PaymentSheet(
              totals: computeCartTotals(
                const Cart().add(const CartLine(
                  name: 'Rice',
                  unitPriceMinor: 8000,
                  priceCurrencyCode: 'SYP',
                  qtyThousandths: 1000,
                )),
                CurrencyContext.of([syp, usd], baseCode: 'SYP'),
              ),
              customer: const SaleCustomer(customerId: 1, name: 'Ahmad'),
            ),
          )),
      seed: ahmadOverLimit,
      open: (tester) async {
        await openHost(tester);
        await tester.tap(find.byKey(const ValueKey('pay-mode-credit')));
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('pay-save')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('credit-limit-confirm')),
      button: cancel,
      // Only the confirmation closed: the sheet is still there, unsaved.
      after: (tester) async =>
          expect(find.byType(PaymentSheet), findsOneWidget),
    ),
    Closable(
      'cash-received dialog, from the totals panel',
      home: const SaleScreen(),
      seed: (database) async {
        await sugar(database);
        await SettingsRepository(database.db)
            .setBool(SettingsKeys.showCashReceived, true);
      },
      open: (tester) async {
        final button = find.byKey(const ValueKey('cash-received-button'));
        // The line is only there once the cart has something in it.
        if (button.evaluate().isEmpty) await addSugarToCart(tester);
        await tester.tap(button);
        await animated(tester);
      },
      shown: find.byType(CashReceivedDialog),
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'ledger entry sheet',
      home: const CustomerDetailScreen(
        customerId: 1,
        initialTab: CustomerTab.account,
      ),
      seed: ahmadOwes,
      open: (tester) async {
        await tester.tap(find.byType(LedgerTile).first);
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('entry-sheet')),
    ),
    Closable(
      'reverse-entry dialog',
      home: host((context) => showDialog<String>(
            context: context,
            builder: (_) =>
                const ReverseEntryDialog(description: 'Receipt 1 · 4,000'),
          )),
      open: openHost,
      shown: find.byType(ReverseEntryDialog),
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'reverse-entry dialog, from the ledger entry sheet',
      home: const CustomerDetailScreen(
        customerId: 1,
        initialTab: CustomerTab.account,
      ),
      seed: ahmadOwes,
      open: (tester) async {
        await tester.tap(find.byType(LedgerTile).first);
        await animated(tester);
        await tester.tap(find.byKey(const ValueKey('entry-reverse')));
        await animated(tester);
      },
      shown: find.byType(ReverseEntryDialog),
      button: cancel,
      keyboard: true,
      // Cancelled: the ledger still has exactly the two entries of the seed.
      after: (tester) async {
        final rows = await tester
            .runAsync(() => database.db.query('debt_transactions'));
        expect(rows, hasLength(2));
      },
    ),
    Closable(
      'record-payment form',
      home: const CustomerDetailScreen(
        customerId: 1,
        initialTab: CustomerTab.account,
      ),
      seed: ahmadOwes,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('account-pay')));
        await animated(tester);
      },
      shown: find.byType(RecordPaymentScreen),
      button: find.byType(BackButton),
      keyboard: true,
      isPage: true,
    ),
    Closable(
      'manual-debt form',
      home: const CustomerDetailScreen(
        customerId: 1,
        initialTab: CustomerTab.account,
      ),
      seed: ahmadOwes,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('account-add-debt')));
        await animated(tester);
      },
      shown: find.byType(LedgerEntryFormScreen),
      button: find.byType(BackButton),
      keyboard: true,
      isPage: true,
    ),
    for (final (name, item) in const [
      ('opening-balance form', 'account-opening'),
      ('adjustment form', 'account-adjust'),
    ])
      Closable(
        name,
        home: const CustomerDetailScreen(
          customerId: 1,
          initialTab: CustomerTab.account,
        ),
        seed: ahmadOwes,
        open: (tester) async {
          await tester.tap(find.byKey(const ValueKey('account-more')));
          await animated(tester);
          await tester.tap(find.byKey(ValueKey(item)));
          await animated(tester);
        },
        shown: find.byType(LedgerEntryFormScreen),
        button: find.byType(BackButton),
        keyboard: true,
        isPage: true,
      ),
    Closable(
      'account statement page',
      home: const CustomerDetailScreen(
        customerId: 1,
        initialTab: CustomerTab.account,
      ),
      seed: ahmadOwes,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('account-statement')));
        await animated(tester);
      },
      shown: find.byType(StatementScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'payment receipt page, from the ledger',
      home: const CustomerDetailScreen(
        customerId: 1,
        initialTab: CustomerTab.account,
      ),
      seed: ahmadOwes,
      open: (tester) async {
        // The newest entry of the seed is the payment.
        await tester.tap(find.byType(LedgerTile).first);
        await animated(tester);
        await tester.tap(find.byKey(const ValueKey('entry-open-receipt')));
        await animated(tester);
      },
      shown: find.byType(ReceiptScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'more-actions sheet of a receipt',
      home: const ReceiptScreen(entryId: 2),
      seed: ahmadOwes,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('paper-more')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('paper-more-savePdf')),
    ),
    Closable(
      'debtors list, from the home card',
      home: const HomeScreen(),
      seed: ahmadOwes,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('home-debts')));
        await animated(tester);
      },
      shown: find.byType(DebtorsScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'opening-balances page, from the debtors list',
      home: const DebtorsScreen(),
      open: (tester) async {
        await tester
            .tap(find.byKey(const ValueKey('debtors-opening-balances')));
        await animated(tester);
      },
      shown: find.byType(OpeningBalancesScreen),
      button: find.byType(BackButton),
      keyboard: true,
      isPage: true,
    ),
    Closable(
      'debt reminder text dialog',
      home: host((context) => showDialog<String>(
            context: context,
            builder: (_) => const DebtReminderDialog(
              initial: 'Hello {name}',
              defaultText: 'Hello {name}, {balance}',
            ),
          )),
      open: openHost,
      shown: find.byType(DebtReminderDialog),
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'deactivate a customer who owes money',
      home: const CustomerDetailScreen(customerId: 1),
      seed: ahmadOwes,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('customer-menu')));
        await animated(tester);
        await tester.tap(tx('Deactivate'));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('deactivate-with-balance')),
      button: cancel,
      // Cancelled: still active.
      after: (tester) async {
        final rows = await tester.runAsync(() => database.db.query('customers'));
        expect(rows!.first['is_active'], 1);
      },
    ),
    Closable(
      'PIN prompt in front of the debtors list',
      home: const HomeScreen(),
      seed: (database) async {
        await ahmadOwes(database);
        await withPin(database);
        await SettingsRepository(database.db)
            .setBool(SettingsKeys.debtRequirePin, true);
      },
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('home-debts')));
        await animated(tester);
      },
      shown: find.byType(PinEntryDialog),
      button: cancel,
      keyboard: true,
      // Closed without the PIN: the list did not open.
      after: (tester) async =>
          expect(find.byType(DebtorsScreen), findsNothing),
    ),
    // The one that crashed on the phone.
    Closable(
      'update-rate dialog, from the sale screen',
      home: const SaleScreen(),
      seed: rateUsd,
      open: (tester) async {
        await tester.tap(tx(rateButton));
        await animated(tester);
      },
      shown: find.byType(UpdateRateDialog),
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'update-rate dialog, from the currencies screen',
      home: const CurrenciesScreen(),
      open: (tester) =>
          openRowMenu(tester, 'US Dollar (USD)', 'Update rate'),
      shown: find.byType(UpdateRateDialog),
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'exchange-rates sheet',
      home: const SaleScreen(),
      seed: rateUsdAndTry,
      open: (tester) async {
        await tester.tap(tx(rateButton));
        await animated(tester);
      },
      shown: find.byType(RatesSheet),
    ),
    Closable(
      'update-rate dialog, on top of the exchange-rates sheet',
      home: const SaleScreen(),
      seed: rateUsdAndTry,
      open: (tester) async {
        await tester.tap(tx(rateButton));
        await animated(tester);
        await tester.tap(tx('1 TRY = 400 SYP'));
        await animated(tester);
      },
      shown: find.byType(UpdateRateDialog),
      button: cancel,
      keyboard: true,
      // Only the dialog closed; the sheet under it is untouched.
      after: (tester) async => expect(find.byType(RatesSheet), findsOneWidget),
    ),
    Closable(
      'unit name dialog (add)',
      home: const UnitsScreen(),
      open: (tester) async {
        await tester.tap(tx('Add unit'));
        await animated(tester);
      },
      shown: alert,
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'unit name dialog (edit)',
      home: const UnitsScreen(),
      seed: (database) => insertUnit(database.db),
      open: (tester) async {
        await tester.tap(txTooltip('Edit'));
        await animated(tester);
      },
      shown: alert,
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'delete-unit confirmation',
      home: const UnitsScreen(),
      seed: (database) => insertUnit(database.db),
      open: (tester) async {
        await tester.tap(txTooltip('Delete'));
        await animated(tester);
      },
      shown: alert,
      button: cancel,
      after: (tester) async => expect(txTooltip('Delete'), findsOneWidget),
    ),
    Closable(
      'quantity sheet',
      home: const SaleScreen(),
      seed: sugar,
      open: (tester) async {
        await tester.tap(tx('Sugar'));
        await animated(tester);
      },
      shown: find.byType(QuantitySheet),
      button: txWidget(OutlinedButton, 'Cancel'),
      after: (tester) async => expect(tx('Cart is empty'), findsOneWidget),
    ),
    Closable(
      'new-item sheet with "More" open',
      home: const SaleScreen(),
      open: (tester) async {
        await tester.enterText(find.byType(TextField), 'Bread');
        await settle(tester);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await animated(tester);
        await tester.tap(find.byKey(const ValueKey('new-item-more')));
        await settle(tester, 4);
      },
      shown: find.byType(QuantitySheet),
      button: txWidget(OutlinedButton, 'Cancel'),
    ),
    Closable(
      'quick item sheet',
      home: const SaleScreen(),
      open: (tester) => openSaleMenu(tester, 'Quick item'),
      shown: find.byType(QuickItemSheet),
      button: txWidget(OutlinedButton, 'Cancel'),
      keyboard: true,
      after: (tester) async => expect(tx('Cart is empty'), findsOneWidget),
    ),
    Closable(
      'discount sheet',
      home: const SaleScreen(),
      seed: sugar,
      open: (tester) async {
        await addSugarToCart(tester);
        await tester.tap(tx('Invoice discount'));
        await animated(tester);
      },
      shown: find.byType(DiscountSheet),
      // The sheet's way out without a discount.
      button: txWidget(OutlinedButton, 'No discount'),
      keyboard: true,
      after: (tester) async =>
          expect(tx('Invoice discount'), findsOneWidget),
    ),
    Closable(
      'secondary-total dialog',
      home: const SaleScreen(),
      seed: rateUsd,
      open: (tester) => openSaleMenu(tester, 'Secondary total'),
      shown: alert,
      button: tx('Done'),
    ),
    Closable(
      'clear-cart confirmation',
      home: const SaleScreen(),
      seed: sugar,
      open: (tester) async {
        await addSugarToCart(tester);
        await openSaleMenu(tester, 'Clear cart');
      },
      shown: alert,
      button: cancel,
      // Not confirmed: the line is still in the cart.
      after: (tester) async =>
          expect(txWidget(ListTile, 'Sugar'), findsOneWidget),
    ),
    Closable(
      'printer picker',
      home: const InvoiceSettingsScreen(),
      open: (tester) async {
        await tester.tap(tx('Choose printer'));
        await animated(tester);
      },
      shown: alert,
      button: cancel,
    ),
    Closable(
      'full-size invoice preview',
      home: const InvoiceSettingsScreen(),
      open: (tester) async {
        await tester.tap(find.byIcon(Icons.fullscreen));
        await animated(tester);
      },
      shown: find.byType(Dialog),
      button: find.descendant(
        of: find.byType(Dialog),
        matching: find.byIcon(Icons.close),
      ),
    ),
    Closable(
      'more-actions sheet of a saved invoice',
      home: actions,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('invoice-more')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('invoice-more-savePdf')),
    ),
    Closable(
      'WhatsApp number dialog',
      home: actions,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('invoice-more')));
        await animated(tester);
        await tester.tap(find.byKey(const ValueKey('invoice-more-whatsApp')));
        await animated(tester);
      },
      shown: alert,
      button: cancel,
      keyboard: true,
      // The action ended: its buttons are enabled again.
      after: (tester) async => expect(
        tester
            .widget<OutlinedButton>(find.byKey(const ValueKey('invoice-more')))
            .onPressed,
        isNotNull,
      ),
    ),
    Closable(
      'delete-product confirmation',
      home: const ProductsScreen(),
      seed: sugar,
      open: (tester) => openRowMenu(tester, 'Sugar', 'Delete'),
      shown: alert,
      button: cancel,
      after: (tester) async =>
          expect(txWidget(ListTile, 'Sugar'), findsOneWidget),
    ),
    Closable(
      'change-base-currency confirmation',
      home: const CurrenciesScreen(),
      open: (tester) =>
          openRowMenu(tester, 'US Dollar (USD)', 'Set as base currency'),
      shown: alert,
      button: cancel,
    ),
    Closable(
      'currency form',
      home: const CurrenciesScreen(),
      open: (tester) async {
        await tester.tap(tx('Add currency'));
        await animated(tester);
        await tester.tap(find.byType(TextFormField).first);
        await settle(tester, 4);
      },
      shown: find.byType(CurrencyFormScreen),
      button: find.byType(BackButton),
      keyboard: true,
      isPage: true,
    ),
    // --- Phase 4: the archive, its deletions and the retention picker ---
    Closable(
      'delete-range confirmation in the archive',
      home: const ArchiveScreen(),
      seed: archivedSale,
      open: (tester) async {
        await tester.tap(find.byType(PopupMenuButton<void>));
        await animated(tester);
        await tester.tap(tx('Delete these invoices'));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('archive-delete-range-dialog')),
      button: cancel,
      // Not confirmed: the invoice is still in the list.
      after: (tester) async => expect(
        find.byKey(const ValueKey('archive-invoice-1')),
        findsOneWidget,
      ),
    ),
    Closable(
      'archived invoice detail page',
      home: const ArchiveScreen(),
      seed: archivedSale,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('archive-invoice-1')));
        await animated(tester);
      },
      shown: find.byType(InvoiceDetailScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'delete-invoice confirmation',
      home: const ArchiveScreen(),
      seed: archivedSale,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('archive-invoice-1')));
        await animated(tester);
        await tester.tap(find.byKey(const ValueKey('archive-delete-invoice')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('delete-invoice-dialog')),
      button: cancel,
      // Not confirmed: the invoice is still open behind the dialog.
      after: (tester) async =>
          expect(find.byType(InvoiceDetailScreen), findsOneWidget),
    ),
    Closable(
      'retention custom-days dialog',
      home: const SettingsScreen(),
      open: (tester) async {
        // Below the fold since the settings page grew with 1.2.0.
        await tester.ensureVisible(
          find.byKey(const ValueKey('setting-auto-delete-dropdown')),
        );
        await animated(tester);
        await tester.tap(
          find.byKey(const ValueKey('setting-auto-delete-dropdown')),
        );
        await animated(tester);
        await tester.tap(tx('Custom…').last);
        await animated(tester);
      },
      shown: alert,
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'product form',
      home: const ProductsScreen(),
      seed: sugar,
      open: (tester) async {
        await tester.tap(tx('Add product'));
        await animated(tester);
        await tester.tap(find.byType(TextFormField).first);
        await settle(tester, 4);
      },
      shown: find.byType(ProductFormScreen),
      button: find.byType(BackButton),
      keyboard: true,
      isPage: true,
    ),
    // --- Phase 4b: customers, accounts and renewals ----------------------
    Closable(
      'customer form, from the customers screen',
      home: const CustomersScreen(),
      open: (tester) async {
        await tester.tap(tx('Add customer'));
        await animated(tester);
        await tester.tap(find.byType(TextFormField).first);
        await settle(tester, 4);
      },
      shown: find.byType(CustomerFormScreen),
      button: find.byType(BackButton),
      keyboard: true,
      isPage: true,
    ),
    Closable(
      'customer page',
      home: const CustomersScreen(),
      seed: ahmad,
      open: (tester) async {
        await tester.tap(tx('Ahmad'));
        await animated(tester);
      },
      shown: find.byType(CustomerDetailScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'account form, from the customer page',
      home: const CustomerDetailScreen(customerId: 1),
      seed: ahmad,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('customer-add-account')));
        await animated(tester);
        await tester.tap(find.byType(TextFormField).first);
        await settle(tester, 4);
      },
      shown: find.byType(AccountFormScreen),
      button: find.byType(BackButton),
      keyboard: true,
      isPage: true,
      // Nothing was saved: still the one account.
      after: (tester) async => expect(
        find.byKey(const ValueKey('customer-account-1')),
        findsOneWidget,
      ),
    ),
    Closable(
      'duplicate-number warning',
      home: const AccountFormScreen(customerId: 1),
      seed: ahmad,
      open: (tester) async {
        await tester.enterText(
            find.byKey(const ValueKey('account-number-field')), '00 11');
        await tester.enterText(
            find.byKey(const ValueKey('account-provider-field')), 'mtn');
        await settle(tester, 4);
        await tester.tap(find.byKey(const ValueKey('account-save')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('account-duplicate-dialog')),
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'date picker of the account form',
      home: const AccountFormScreen(customerId: 1),
      seed: ahmad,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('account-last-renewal')));
        await animated(tester);
      },
      shown: find.byType(DatePickerDialog),
      // Flutter's own dialog, with Flutter's own word for Cancel.
      button: txMaterial('Cancel'),
    ),
    Closable(
      'deactivate-customer confirmation',
      home: const CustomerDetailScreen(customerId: 1),
      seed: ahmad,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('customer-menu')));
        await animated(tester);
        await tester.tap(tx('Deactivate'));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('deactivate-customer-dialog')),
      button: cancel,
      // Not confirmed: the customer is still active.
      after: (tester) async => expect(
        find.byKey(const ValueKey('customer-inactive')),
        findsNothing,
      ),
    ),
    Closable(
      'WhatsApp app chooser, from the customer page',
      home: const CustomerDetailScreen(customerId: 1),
      seed: ahmad,
      open: (tester) async {
        bridge.installedWhatsApp = const [
          whatsAppPackage,
          whatsAppBusinessPackage,
        ];
        await tester.tap(find.byKey(const ValueKey('customer-whatsapp')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('whatsapp-package-dialog')),
      // Dismissed without choosing: no chat was opened.
      after: (tester) async => expect(bridge.chats, isEmpty),
    ),
    Closable(
      'customer picker, from the sale screen',
      home: const SaleScreen(),
      seed: ahmad,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('sale-customer-chip')));
        await animated(tester);
      },
      shown: find.byType(CustomerPickerScreen),
      button: find.byType(BackButton),
      keyboard: true,
      isPage: true,
      // Nothing picked: the chip is still empty.
      after: (tester) async => expect(
        find.descendant(
          of: find.byKey(const ValueKey('sale-customer-chip')),
          matching: tx('Customer'),
        ),
        findsOneWidget,
      ),
    ),
    Closable(
      'customer form, from the picker',
      home: const SaleScreen(),
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('sale-customer-chip')));
        await animated(tester);
        await tester.enterText(
            find.byKey(const ValueKey('quick-search-field')), 'Samer');
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('new-customer-name')));
        await animated(tester);
      },
      shown: find.byType(CustomerFormScreen),
      button: find.byType(BackButton),
      keyboard: true,
      isPage: true,
      // Back on the picker, not all the way out.
      after: (tester) async =>
          expect(find.byType(CustomerPickerScreen), findsOneWidget),
    ),
    Closable(
      '"start a new sale?" confirmation of Renew',
      home: const DueScreen(),
      seed: ahmad,
      open: (tester) async {
        // Something left in the cart, so Renew has to ask first.
        ProviderScope.containerOf(tester.element(find.byType(DueScreen)))
            .read(cartProvider.notifier)
            .add(const CartLine(
              name: 'Left in the cart',
              unitPriceMinor: 1000,
              priceCurrencyCode: 'SYP',
              qtyThousandths: 1000,
            ));
        await tester.tap(tx('Renew'));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('renew-replace-cart-dialog')),
      button: cancel,
      // Not confirmed: no sale was opened.
      after: (tester) async => expect(find.byType(SaleScreen), findsNothing),
    ),
    Closable(
      'due-for-renewal page',
      home: const HomeScreen(),
      seed: ahmad,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('home-nav-due')));
        await animated(tester);
      },
      shown: find.byType(DueScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'reminder message dialog',
      home: const SettingsScreen(),
      open: (tester) async {
        final tile = find.byKey(const ValueKey('setting-reminder-text'));
        await tester.scrollUntilVisible(
          tile,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await settle(tester, 4);
        await tester.tap(tile);
        await animated(tester);
      },
      shown: find.byType(ReminderTextDialog),
      button: cancel,
      keyboard: true,
    ),
    // --- Phase 4c: the PIN and prepaid card codes -------------------------
    Closable(
      'PIN entry dialog',
      home: host((context) => requirePin(context, reason: 'why')),
      seed: withPin,
      open: openHost,
      shown: find.byType(PinEntryDialog),
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'the PIN of the signed-in user, asked for again (app 1.4.6)',
      home: host(
        (context) => showDialog<bool>(
          context: context,
          builder: (_) => const OwnPinDialog(),
        ),
      ),
      seed: withPin,
      open: openHost,
      shown: find.byType(OwnPinDialog),
      button: find.byKey(const ValueKey('own-pin-cancel')),
      keyboard: true,
    ),
    Closable(
      '"The customer owes only …" (app 1.4.6)',
      home: host(
        (context) => showDialog<bool>(
          context: context,
          builder: (_) => OverpaymentDialog(
            owesBaseMinor: 50000,
            paidBaseMinor: 80000,
            money: (minor) => '$minor',
          ),
        ),
      ),
      open: openHost,
      shown: find.byType(OverpaymentDialog),
      button: find.byKey(const ValueKey('payment-over-cancel')),
    ),
    Closable(
      '"Forgot PIN?" dialog, on top of the PIN dialog',
      home: host((context) => requirePin(context)),
      seed: withPin,
      open: (tester) async {
        await openHost(tester);
        await tester.tap(find.byKey(const ValueKey('pin-forgot')));
        await animated(tester);
      },
      shown: find.byType(PinRecoveryDialog),
      button: find.descendant(
        of: find.byType(PinRecoveryDialog),
        matching: cancel,
      ),
      keyboard: true,
      // The PIN dialog it was opened from is still there, and closes too.
      after: (tester) async {
        expect(find.byType(PinEntryDialog), findsOneWidget);
        await tester.tap(cancel);
        await tester.pump();
        expect(tester.takeException(), isNull);
        await animated(tester);
        expect(find.byType(PinEntryDialog), findsNothing);
        expect(tester.takeException(), isNull);
      },
    ),
    Closable(
      'choose-a-PIN dialog, when an action needs one',
      home: host((context) => requirePin(context)),
      open: openHost,
      shown: find.byType(SetPinDialog),
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'choose-a-PIN dialog, from the settings',
      home: const SettingsScreen(),
      open: (tester) async {
        final tile = find.byKey(const ValueKey('setting-pin'));
        await tester.scrollUntilVisible(
          tile,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        // The tile is live once it knows whether a PIN is set.
        await settle(tester);
        await tester.tap(tile);
        await animated(tester);
      },
      shown: find.byType(SetPinDialog),
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'PIN options sheet',
      home: const SettingsScreen(),
      seed: withPin,
      open: (tester) async {
        final tile = find.byKey(const ValueKey('setting-pin'));
        await tester.scrollUntilVisible(
          tile,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await settle(tester);
        await tester.tap(tile);
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('pin-options-sheet')),
    ),
    Closable(
      'reason dialog (void / return to stock)',
      home: host(
        (context) => showDialog<String>(
          context: context,
          builder: (_) => const ReasonDialog(
            title: 'Void this code?',
            message: 'The card will count as neither sold nor in stock.',
            confirmLabel: 'Void',
          ),
        ),
      ),
      open: openHost,
      shown: find.byType(ReasonDialog),
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'revealed-code dialog',
      home: host(
        (context) => showDialog<void>(
          context: context,
          builder: (_) => const RevealedCodeDialog(
            productName: 'Card 5000',
            code: '1111222233334444',
            serial: 'SN1',
          ),
        ),
      ),
      open: openHost,
      shown: find.byType(RevealedCodeDialog),
      button: tx('Done'),
    ),
    Closable(
      'load-codes page',
      home: const ProductStockScreen(productId: 1),
      seed: cardWithCodes,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('batch-add')));
        await animated(tester);
        await tester.tap(find.byKey(const ValueKey('paste-field')));
        await settle(tester, 4);
      },
      shown: find.byType(AddBatchScreen),
      button: find.byType(BackButton),
      keyboard: true,
      isPage: true,
    ),
    Closable(
      'codes-of-a-batch page',
      home: const ProductStockScreen(productId: 1),
      seed: cardWithCodes,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('batch-1')));
        await animated(tester);
      },
      shown: find.byType(BatchCodesScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'export-codes dialog',
      home: const ProductStockScreen(productId: 1),
      seed: cardWithCodes,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('product-stock-menu')));
        await animated(tester);
        await tester.tap(find.byKey(const ValueKey('product-stock-export')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('export-dialog')),
      button: cancel,
    ),
    Closable(
      'delete-batch dialog',
      home: const ProductStockScreen(productId: 1),
      seed: cardWithCodes,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('batch-menu-1')));
        await animated(tester);
        await tester.tap(find.byKey(const ValueKey('batch-action-delete')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('batch-delete-dialog')),
      button: cancel,
    ),
    Closable(
      'quantity sheet of a card sold from code stock',
      home: const SaleScreen(),
      seed: cardWithCodes,
      open: (tester) async {
        await tester.tap(txWidget(FilledButton, 'Card 5000'));
        await animated(tester);
      },
      shown: find.byType(QuantitySheet),
      button: cancel,
    ),
    // ---- The daily debt report (phase 4e) ---------------------------------
    Closable(
      'battery-optimization offer of the daily debt report',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => const BatteryExemptionDialog(),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('debt-report-battery-dialog')),
      button: find.byKey(const ValueKey('debt-report-battery-later')),
    ),
    Closable(
      'daily debt report settings page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const DebtReportSettingsScreen(),
            ),
          )),
      open: openHost,
      shown: find.byType(DebtReportSettingsScreen),
      isPage: true,
    ),
    // ---- Phase 5: bulk prices, barcodes, backup & restore -----------------
    Closable(
      'change-prices page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const BulkPriceScreen()),
          )),
      open: openHost,
      shown: find.byType(BulkPriceScreen),
      isPage: true,
    ),
    // ---- 1.2.0, cost prices: the bulk cost change ----
    Closable(
      'change-costs page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const BulkCostScreen()),
          )),
      open: openHost,
      shown: find.byType(BulkCostScreen),
      isPage: true,
    ),
    Closable(
      'merge-duplicates page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const MergeDuplicatesScreen(),
            ),
          )),
      open: openHost,
      shown: find.byType(MergeDuplicatesScreen),
      isPage: true,
    ),
    Closable(
      'merge confirmation dialog',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => const MergeConfirmDialog(keptName: 'أرز'),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('merge-confirm-dialog')),
      button: cancel,
    ),
    Closable(
      'product chooser of the price change',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<Set<int>>(
              fullscreenDialog: true,
              builder: (_) => const ProductChooserScreen(),
            ),
          )),
      open: openHost,
      shown: find.byType(ProductChooserScreen),
      isPage: true,
    ),
    Closable(
      '"new product with this barcode" dialog',
      home: host((context) => showDialog<BarcodeItemChoice>(
            context: context,
            builder: (_) => const NewBarcodeItemDialog(barcode: '6221234567890'),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('new-barcode-dialog')),
      button: cancel,
      keyboard: true,
    ),
    Closable(
      '"replace the barcode?" dialog',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => const ReplaceBarcodeDialog(
              productName: 'Rice',
              oldBarcode: '4006381333931',
              newBarcode: '96385074',
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('replace-barcode-dialog')),
      button: cancel,
    ),
    Closable(
      'product picker ("link this barcode to an existing product")',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<Product>(
              builder: (_) => const ProductPickerScreen(title: 'Pick'),
            ),
          )),
      open: openHost,
      shown: find.byType(ProductPickerScreen),
      isPage: true,
    ),
    Closable(
      'backup & restore page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const BackupScreen()),
          )),
      open: openHost,
      shown: find.byType(BackupScreen),
      isPage: true,
    ),
    Closable(
      'backup password dialog',
      home: host((context) => showDialog<String>(
            context: context,
            builder: (_) => const BackupPasswordDialog(title: 'Password'),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('backup-password-dialog')),
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'backup unlock dialog of a restore',
      home: host((context) => showDialog<Object>(
            context: context,
            builder: (_) => BackupUnlockDialog(
              manifest: _sampleManifest,
              unlock: (_) async => throw const WrongBackupPasswordException(),
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('backup-unlock-dialog')),
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'restore confirmation dialog',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => RestoreConfirmDialog(manifest: _sampleManifest),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('restore-confirm-dialog')),
      button: cancel,
    ),
    // The damaged-database screen (app 1.4.5): the second confirmation of
    // "Start with an empty shop".
    Closable(
      'start-empty confirmation of the damaged-database screen',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => const StartEmptyDialog(),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('start-empty-dialog')),
      button: cancel,
    ),
    Closable(
      'where-to-save sheet of a backup',
      home: host((context) => showModalBottomSheet<BackupDestination>(
            context: context,
            builder: (_) => const BackupDestinationSheet(folderName: 'USB'),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('backup-destination-sheet')),
    ),
    // ---- Licensing (phase 5b) ---------------------------------------------
    Closable(
      'activation-needed dialog',
      home: host(
        (context) => showLicenseNeeded(context, LicensedAction.sell),
      ),
      open: openHost,
      shown: find.byKey(const ValueKey('license-needed')),
      button: cancel,
    ),
    Closable(
      'activation screen, from the settings',
      home: const SettingsScreen(),
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('setting-license')));
        await animated(tester);
      },
      shown: find.byType(LicenseScreen),
      isPage: true,
      after: (tester) async =>
          expect(find.byType(SettingsScreen), findsOneWidget),
    ),
    // ---- Voiding an invoice and returns (phase 7) -------------------------
    Closable(
      'void-invoice reason dialog',
      home: host((context) => showDialog<VoidChoice>(
            context: context,
            builder: (_) =>
                const VoidReasonDialog(invoiceNo: '152', soldCodes: 2),
          )),
      open: openHost,
      shown: find.byType(VoidReasonDialog),
      button: cancel,
    ),
    Closable(
      'void-invoice reason dialog, typing another reason',
      home: host((context) => showDialog<VoidChoice>(
            context: context,
            builder: (_) => const VoidReasonDialog(invoiceNo: '152'),
          )),
      open: (tester) async {
        await openHost(tester);
        await tester.tap(find.byKey(const ValueKey('void-reason-other')));
        await settle(tester, 8);
      },
      shown: find.byType(VoidReasonDialog),
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'void-invoice reason dialog, from the invoice screen',
      home: const InvoiceDetailScreen(invoiceId: 1),
      seed: archivedSale,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('invoice-void')));
        await animated(tester);
      },
      shown: find.byType(VoidReasonDialog),
      button: cancel,
      // Backed out of: the invoice is as it was.
      after: (tester) async {
        expect(find.byType(InvoiceDetailScreen), findsOneWidget);
        final rows = await tester.runAsync(() => database.db.query('invoices'));
        expect(rows!.single['voided_at'], isNull);
      },
    ),
    Closable(
      'void-invoice confirmation',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => VoidConfirmDialog(
              plan: VoidPlan(
                invoice: sypInvoice(),
                maxAgeDays: 30,
                debtBaseMinor: 5000,
                soldCodes: 2,
              ),
              choice: const VoidChoice(reason: 'Duplicate'),
            ),
          )),
      open: openHost,
      shown: find.byType(VoidConfirmDialog),
      button: cancel,
    ),
    Closable(
      'return-items page, from the invoice screen',
      home: const InvoiceDetailScreen(invoiceId: 1),
      seed: archivedSale,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('invoice-return')));
        await animated(tester);
      },
      shown: find.byType(ReturnItemsScreen),
      button: find.byType(BackButton),
      isPage: true,
      after: (tester) async =>
          expect(find.byType(InvoiceDetailScreen), findsOneWidget),
    ),
    for (final focused in [false, true])
      Closable(
        focused
            ? 'return confirmation dialog with the reason field focused'
            : 'return confirmation dialog',
        home: const ReturnItemsScreen(invoiceId: 1),
        seed: archivedSale,
        open: (tester) async {
          await tester.tap(find.byKey(const ValueKey('keypad-1')));
          await settle(tester, 4);
          await tester.tap(find.byKey(const ValueKey('return-continue')));
          await animated(tester);
          if (focused) {
            await tester.tap(find.byKey(const ValueKey('return-reason')));
            await settle(tester, 4);
          }
        },
        shown: find.byType(ReturnConfirmDialog),
        button: cancel,
        keyboard: focused,
        // Backed out of: nothing was returned, and the screen is still
        // there with what was typed.
        after: (tester) async {
          expect(find.byType(ReturnItemsScreen), findsOneWidget);
          final rows = await tester
              .runAsync(() => database.db.query('invoice_returns'));
          expect(rows, isEmpty);
        },
      ),
    Closable(
      'return document, from the returns of an invoice',
      home: const InvoiceDetailScreen(invoiceId: 1),
      seed: (database) async {
        await archivedSale(database);
        await InvoiceCorrectionRepository(database.db).saveReturn(
          const ReturnDraft(
            invoiceId: 1,
            lines: [
              ReturnLineRequest(invoiceItemId: 1, qtyThousandths: 500),
            ],
          ),
        );
      },
      open: (tester) async {
        final tile = find.byKey(const ValueKey('return-tile-1'));
        await tester.ensureVisible(tile);
        await settle(tester, 2);
        await tester.tap(tile);
        await animated(tester);
      },
      shown: find.byType(ReturnScreen),
      button: find.byType(BackButton),
      isPage: true,
      after: (tester) async =>
          expect(find.byType(InvoiceDetailScreen), findsOneWidget),
    ),
    // Invoice settings → payment QR and contact numbers.
    Closable(
      'payment QR: where the picture comes from',
      home: host((context) => showModalBottomSheet<QrImageSource>(
            context: context,
            builder: (_) => const QrSourceSheet(),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('payment-qr-source-sheet')),
    ),
    Closable(
      'payment QR: confirm the code that was read',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => const PaymentQrConfirmDialog(
              text: 'upi://pay?pa=shop@bank&pn=Souqi',
              settings: InvoiceSettings(),
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('payment-qr-confirm')),
      button: find.byKey(const ValueKey('payment-qr-confirm-cancel')),
    ),
    Closable(
      'payment QR: no code could be read',
      home: host((context) => showDialog<UnreadQrChoice>(
            context: context,
            builder: (_) => PaymentQrUnreadDialog(
              picture: QrPicture.fromBitmap(
                QrBitmap(side: 4, bits: Uint8List.fromList(
                  [1, 0, 1, 0, 0, 1, 0, 1, 1, 0, 1, 0, 0, 1, 0, 1],
                )),
              ),
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('payment-qr-unread')),
      button: find.byKey(const ValueKey('payment-qr-unread-cancel')),
    ),
    Closable(
      'payment QR: the line above the code',
      home: host((context) => showDialog<String>(
            context: context,
            builder: (_) => const PaymentQrTextDialog(
              title: 'Line above the code',
              initial: 'Scan to pay',
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('payment-qr-text-dialog')),
      button: find.byKey(const ValueKey('payment-qr-text-cancel')),
      keyboard: true,
    ),
    Closable(
      'contact number dialog',
      home: host((context) => showDialog<InvoiceContact>(
            context: context,
            builder: (_) => const ContactEditDialog(
              initial: InvoiceContact(name: 'أبو أحمد', phone: '0944 123 456'),
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('contact-dialog')),
      button: find.byKey(const ValueKey('contact-cancel')),
      keyboard: true,
    ),
    Closable(
      'contact number dialog, from the invoice settings',
      home: const InvoiceSettingsScreen(),
      seed: (database) => SettingsRepository(database.db)
          .setString(SettingsKeys.contactsEnabled, '1'),
      open: (tester) async {
        final add = find.byKey(const ValueKey('contact-add'));
        await tester.scrollUntilVisible(
          add,
          200,
          scrollable: find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await settle(tester, 4);
        await tester.tap(add);
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('contact-dialog')),
      button: find.byKey(const ValueKey('contact-cancel')),
      keyboard: true,
    ),
    // ---- wholesale: customers & settings ----
    Closable(
      'special prices page, from the customer page',
      home: const CustomerDetailScreen(customerId: 1),
      seed: _wholesaleCustomer,
      open: (tester) async {
        await tester
            .tap(find.byKey(const ValueKey('customer-special-prices')));
        await animated(tester);
      },
      shown: find.byType(SpecialPricesScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'product picker, from the special prices page',
      home: const SpecialPricesScreen(customerId: 1),
      seed: _wholesaleCustomer,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('special-price-add')));
        await animated(tester);
      },
      shown: find.byType(ProductPickerScreen),
      button: find.byType(BackButton),
      keyboard: true,
      isPage: true,
    ),
    Closable(
      'special price dialog, from the special prices page',
      home: const SpecialPricesScreen(customerId: 1),
      seed: _wholesaleCustomer,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('special-price-1-0')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('special-price-dialog')),
      button: find.descendant(
        of: find.byKey(const ValueKey('special-price-dialog')),
        matching: tx('Cancel'),
      ),
      keyboard: true,
    ),
    Closable(
      'remove special price question',
      home: const SpecialPricesScreen(customerId: 1),
      seed: _wholesaleCustomer,
      open: (tester) async {
        await tester
            .tap(find.byKey(const ValueKey('special-price-remove-1-0')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('special-price-remove-dialog')),
      button: find.descendant(
        of: find.byKey(const ValueKey('special-price-remove-dialog')),
        matching: tx('Cancel'),
      ),
    ),
    // ---- wholesale: catalog ----
    Closable(
      'price levels page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const PriceLevelsScreen()),
          )),
      open: openHost,
      shown: find.byType(PriceLevelsScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'price level dialog',
      home: host((context) => showDialog<PriceLevel>(
            context: context,
            builder: (_) => const PriceLevelEditDialog(
              level: PriceLevel(
                id: 2,
                nameAr: 'جملة',
                nameEn: 'Wholesale',
                ruleBasisPoints: -1000,
              ),
              retailName: 'Retail',
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('price-level-dialog')),
      button: find.byKey(const ValueKey('price-level-cancel')),
      keyboard: true,
    ),
    Closable(
      'price level dialog, from the price levels page',
      home: const PriceLevelsScreen(),
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('price-level-3')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('price-level-dialog')),
      button: find.byKey(const ValueKey('price-level-cancel')),
      keyboard: true,
    ),
    Closable(
      'package page, from the product form',
      home: const ProductFormScreen(product: _catalogSugar),
      seed: _catalogProduct,
      open: (tester) async {
        final row = find.byKey(const ValueKey('package-row-0'));
        await tester.ensureVisible(row);
        await settle(tester, 4);
        await tester.tap(row);
        await animated(tester);
      },
      shown: find.byType(PackageEditScreen),
      button: find.byType(CloseButton),
      isPage: true,
    ),
    Closable(
      'package menu of the product form',
      home: const ProductFormScreen(product: _catalogSugar),
      seed: _catalogProduct,
      open: (tester) async {
        final menu = find.byKey(const ValueKey('package-menu-0'));
        await tester.ensureVisible(menu);
        await settle(tester, 4);
        await tester.tap(menu);
        await animated(tester);
      },
      shown: tx('Remove package'),
    ),
    Closable(
      'new unit dialog of a package',
      home: host((context) => showDialog<String>(
            context: context,
            builder: (_) => const PackageUnitNameDialog(),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('package-unit-dialog')),
      button: find.byKey(const ValueKey('package-unit-cancel')),
      keyboard: true,
    ),
    Closable(
      'new unit dialog, from the package page',
      home: const ProductFormScreen(product: _catalogSugar),
      seed: _catalogProduct,
      open: (tester) async {
        // The second time round the package page is already open.
        if (find.byType(PackageEditScreen).evaluate().isEmpty) {
          final add = find.byKey(const ValueKey('package-add'));
          await tester.ensureVisible(add);
          await settle(tester, 4);
          await tester.tap(add);
          await animated(tester);
        }
        await tester.tap(find.byKey(const ValueKey('package-unit-new')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('package-unit-dialog')),
      button: find.byKey(const ValueKey('package-unit-cancel')),
      keyboard: true,
    ),
    Closable(
      '"remove the packages?" when a product with packages becomes a service',
      home: const ProductFormScreen(product: _catalogSugar),
      seed: _catalogProduct,
      open: (tester) async {
        final service = tx('Card / service');
        await tester.ensureVisible(service);
        await settle(tester, 4);
        await tester.tap(service);
        await settle(tester, 4);
        final save = txWidget(FilledButton, 'Save');
        await tester.ensureVisible(save);
        await settle(tester, 4);
        await tester.tap(save);
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('packages-remove-dialog')),
      button: find.descendant(
        of: find.byKey(const ValueKey('packages-remove-dialog')),
        matching: tx('Cancel'),
      ),
    ),
    // ---- wholesale: A4 ----
    Closable(
      'more-actions sheet of an A4 invoice',
      home: actions,
      seed: _a4Documents,
      open: (tester) async {
        expect(find.byKey(const ValueKey('a4-output-notice')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('invoice-more')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('invoice-more-savePdf')),
    ),
    Closable(
      'more-actions sheet of an A4 receipt',
      home: const ReceiptScreen(entryId: 2),
      seed: (database) async {
        await _a4Documents(database);
        await ahmadOwes(database);
      },
      open: (tester) async {
        expect(find.byKey(const ValueKey('a4-output-notice')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('paper-more')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('paper-more-savePdf')),
    ),
    // ---- wholesale: sale ----
    Closable(
      'quantity sheet of a product with packages',
      home: const SaleScreen(),
      seed: _wholesaleSale,
      open: (tester) async {
        await tester.tap(tx('Sugar'));
        await animated(tester);
        // The carton: the sheet prices the line again, then is dismissed.
        await tester.tap(find.byKey(const ValueKey('package-chip-1')));
        await settle(tester, 4);
        expect(find.byKey(const ValueKey('package-equals')), findsOneWidget);
      },
      shown: find.byType(QuantitySheet),
      button: txWidget(OutlinedButton, 'Cancel'),
      after: (tester) async => expect(tx('Cart is empty'), findsOneWidget),
    ),
    Closable(
      'price level menu of the sale',
      home: const SaleScreen(),
      seed: _wholesaleSale,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('sale-level-chip')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('sale-level-2')),
      after: (tester) async => expect(
        find.descendant(
          of: find.byKey(const ValueKey('sale-level-chip')),
          matching: tx('Retail'),
        ),
        findsOneWidget,
        reason: 'dismissed: the sale stays at its level',
      ),
    ),
    Closable(
      'new-item sheet at a price level ("also set as Retail")',
      home: const SaleScreen(),
      seed: _wholesaleSale,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('sale-level-chip')));
        await animated(tester);
        await tester.tap(find.byKey(const ValueKey('sale-level-2')));
        await animated(tester);
        await tester.enterText(find.byType(TextField), 'Bread');
        await settle(tester);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await animated(tester);
        await tester.tap(find.byKey(const ValueKey('new-item-also-retail')));
        await settle(tester, 4);
      },
      shown: find.byType(QuantitySheet),
      button: txWidget(OutlinedButton, 'Cancel'),
    ),
    // ---- Regions, legal & tax (1.1.1) -------------------------------------
    Closable(
      'region page, from the settings',
      home: const SettingsScreen(),
      open: (tester) async {
        final tile = find.byKey(const ValueKey('setting-region'));
        await tester.scrollUntilVisible(
          tile,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await settle(tester, 4);
        await tester.tap(tile);
        await animated(tester);
      },
      shown: find.byType(RegionSettingsScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      '"use the defaults of Turkey?" question',
      home: const RegionSettingsScreen(),
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('country-TR')));
        await animated(tester);
      },
      shown: find.byType(RegionPresetDialog),
      button: cancel,
      // Nothing was filled in: the shop still has no country.
      after: (tester) async {
        final rows = await tester.runAsync(() => database.db.query(
              'settings',
              where: 'key = ?',
              whereArgs: [SettingsKeys.country],
            ));
        expect(rows!.every((row) => row['value'] == ''), isTrue);
      },
    ),
    Closable(
      'legal & tax page, from the invoice settings',
      home: const InvoiceSettingsScreen(),
      open: (tester) async {
        final tile = find.byKey(const ValueKey('setting-legal'));
        await tester.scrollUntilVisible(
          tile,
          200,
          // The settings form: the preview above it scrolls too.
          scrollable: find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await settle(tester, 4);
        await tester.tap(tile);
        await animated(tester);
      },
      shown: find.byType(LegalSettingsScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'document title dialog (legal & tax)',
      home: const LegalSettingsScreen(),
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('legal-title-thermal')));
        await animated(tester);
      },
      shown: find.byType(LegalTextDialog),
      button: find.byKey(const ValueKey('legal-text-cancel')),
      keyboard: true,
    ),
    Closable(
      'legal footer text dialog',
      home: const LegalSettingsScreen(),
      open: (tester) async {
        final tile = find.byKey(const ValueKey('legal-footer-text'));
        await tester.scrollUntilVisible(
          tile,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await settle(tester, 4);
        await tester.tap(tile);
        await animated(tester);
      },
      shown: find.byType(LegalTextDialog),
      button: find.byKey(const ValueKey('legal-text-cancel')),
      keyboard: true,
    ),
    Closable(
      '"Souqi does not issue an official Fatura" warning',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const FaturaWarningDialog(),
          )),
      open: openHost,
      shown: find.byType(FaturaWarningDialog),
      button: find.byKey(const ValueKey('fatura-warning-ok')),
    ),
    Closable(
      'new tax rate dialog',
      home: const LegalSettingsScreen(),
      seed: (database) => SettingsRepository(database.db)
          .setBool(SettingsKeys.taxEnabled, true),
      open: (tester) async {
        final add = find.byKey(const ValueKey('tax-rate-add'));
        await tester.scrollUntilVisible(
          add,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await settle(tester, 4);
        await tester.tap(add);
        await animated(tester);
      },
      shown: find.byType(TaxRateDialog),
      button: find.byKey(const ValueKey('tax-rate-cancel')),
      keyboard: true,
    ),
    // Price check (app 1.2.0). The full-screen "price checker mode" page is
    // NOT here on purpose: the back button must not close it — see
    // price_check_test.dart.
    Closable(
      'price check page',
      home: host((context) => openPriceCheck(context)),
      open: openHost,
      shown: find.byType(PriceCheckScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      '"price checker mode" dialog',
      home: const PriceCheckScreen(),
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('price-check-counter')));
        await animated(tester);
      },
      shown: find.byType(PriceCheckerStartDialog),
      button: tx('Cancel'),
    ),
    // ---- 1.2.0, daily summary: found by type and key ----
    Closable(
      'daily summary page',
      home: host((context) => openDailySummary(context)),
      open: openHost,
      shown: find.byType(DailySummaryScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'daily summary share menu',
      home: const DailySummaryScreen(),
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('daily-summary-share')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('daily-summary-share-text')),
    ),
    Closable(
      'time picker of the daily summary setting',
      home: const Scaffold(
        body: SingleChildScrollView(child: DailySummarySettingsSection()),
      ),
      seed: (database) => SettingsRepository(database.db)
          .setBool(SettingsKeys.dailySummaryEnabled, true),
      open: (tester) async {
        await tester
            .tap(find.byKey(const ValueKey('setting-daily-summary-time')));
        await animated(tester);
      },
      shown: find.byType(TimePickerDialog),
      // Its Cancel: the first of the picker's two text buttons.
      button: find
          .descendant(
            of: find.byType(TimePickerDialog),
            matching: find.byType(TextButton),
          )
          .first,
    ),
    // ---- 1.2.0, expenses: found by key, the texts are in no table yet ----
    Closable(
      'expenses page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ExpensesScreen()),
          )),
      open: openHost,
      shown: find.byType(ExpensesScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'expense form page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ExpenseFormScreen()),
          )),
      open: openHost,
      shown: find.byType(ExpenseFormScreen),
      button: find.byType(BackButton),
      keyboard: true,
      isPage: true,
    ),
    Closable(
      'expense delete question',
      home: const ExpensesScreen(),
      seed: (database) => seedExpense(database, at: DateTime.now()),
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('expense-menu-1')));
        await animated(tester);
        await tester.tap(find.byKey(const ValueKey('expense-menu-delete')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('expense-delete-dialog')),
      button: find.byKey(const ValueKey('expense-confirm-cancel')),
    ),
    Closable(
      'expense categories page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const ExpenseCategoriesScreen(),
            ),
          )),
      open: openHost,
      shown: find.byType(ExpenseCategoriesScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'expense category name dialog',
      home: const ExpenseCategoriesScreen(),
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('expense-category-add')));
        await animated(tester);
      },
      shown: find.byType(ExpenseCategoryNameDialog),
      button: find.byKey(const ValueKey('expense-category-name-cancel')),
      keyboard: true,
    ),
    Closable(
      'expense category delete question',
      home: const ExpenseCategoriesScreen(),
      open: (tester) async {
        final id = await tester
            .runAsync(() => presetCategory(database, 'TRANSPORT'));
        await tester.tap(find.byKey(ValueKey('expense-category-menu-$id')));
        await animated(tester);
        await tester.tap(find.byKey(const ValueKey('expense-category-delete')));
        await animated(tester);
      },
      shown: find.byType(ExpenseConfirmDialog),
      button: find.byKey(const ValueKey('expense-confirm-cancel')),
    ),
    Closable(
      'expense category in-use question',
      home: const ExpenseCategoriesScreen(),
      seed: (database) => seedExpense(database, at: DateTime.now()),
      open: (tester) async {
        final id =
            await tester.runAsync(() => presetCategory(database, 'RENT'));
        await tester.tap(find.byKey(ValueKey('expense-category-menu-$id')));
        await animated(tester);
        await tester.tap(find.byKey(const ValueKey('expense-category-delete')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('expense-category-in-use')),
      button: find.byKey(const ValueKey('expense-confirm-cancel')),
    ),
    Closable(
      'expense monthly list page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const RecurringExpensesScreen(),
            ),
          )),
      open: openHost,
      shown: find.byType(RecurringExpensesScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'expense monthly form page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const RecurringExpenseFormScreen(),
            ),
          )),
      open: openHost,
      shown: find.byType(RecurringExpenseFormScreen),
      button: find.byType(BackButton),
      keyboard: true,
      isPage: true,
    ),
    Closable(
      'expense monthly delete question',
      home: const RecurringExpensesScreen(),
      seed: (database) => seedRecurring(database),
      open: (tester) async {
        await tester
            .tap(find.byKey(const ValueKey('expense-recurring-menu-1')));
        await animated(tester);
        await tester
            .tap(find.byKey(const ValueKey('expense-recurring-delete')));
        await animated(tester);
      },
      shown: find.byType(ExpenseConfirmDialog),
      button: find.byKey(const ValueKey('expense-confirm-cancel')),
    ),
    // The profit reports add no dialog and no sheet: one page, opened from
    // the profit card of the statistics.
    Closable(
      'profit report page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ProfitScreen()),
          )),
      seed: (database) async {
        FeatureGate.switchOn([Feature.profit]);
        addTearDown(FeatureGate.reset);
        final invoice = await insertInvoice(database.db, invoiceNo: 1);
        await insertInvoiceItem(database.db, invoiceId: invoice);
      },
      open: openHost,
      shown: find.byType(ProfitScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    // ---- Demo mode (app 1.2.0) --------------------------------------------
    Closable(
      'demo mode sheet',
      home: host(showDemoSheet),
      open: openHost,
      shown: find.byType(DemoSheet),
      button: find.byKey(const ValueKey('demo-cancel')),
    ),
    // ---- Archiving old years (app 1.2.0) -----------------------------------
    // (The "removing…" dialog of an archive cannot be dismissed at all: it
    // is in year_archive_flow_test.dart.)
    Closable(
      'archive a year page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const YearArchiveScreen()),
          )),
      open: openHost,
      shown: find.byType(YearArchiveScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'archive a year question',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => const ArchiveYearConfirmDialog(
              label: '2025',
              facts: ArchiveRangeFacts(
                invoices: 1204,
                returns: 31,
                totalBaseMinor: 98400000,
              ),
              baseCode: 'SYP',
              baseDecimals: 0,
            ),
          )),
      open: openHost,
      shown: find.byType(ArchiveYearConfirmDialog),
      button: cancel,
    ),
    Closable(
      'archive password dialog',
      home: host((context) => showDialog<String>(
            context: context,
            builder: (_) => const ArchivePasswordDialog(),
          )),
      open: openHost,
      shown: find.byType(ArchivePasswordDialog),
      button: cancel,
      keyboard: true,
    ),
    Closable(
      'archive destination sheet',
      home: host((context) => showModalBottomSheet<ArchiveDestination>(
            context: context,
            showDragHandle: true,
            isScrollControlled: true,
            builder: (_) =>
                const ArchiveDestinationSheet(folderName: 'Backup card'),
          )),
      open: openHost,
      shown: find.byType(ArchiveDestinationSheet),
    ),
    Closable(
      'archive done dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => ArchiveYearDoneDialog(
              label: '2025',
              invoices: 1204,
              fileName: 'souqi-archive-2025.souqi-archive',
              savedTo: 'Download/Souqi/Archives',
              onShare: () {},
            ),
          )),
      open: openHost,
      shown: find.byType(ArchiveYearDoneDialog),
      button: find.byKey(const ValueKey('archive-year-done-ok')),
    ),
    Closable(
      'archive unlock dialog',
      home: host((context) => showDialog<Object>(
            context: context,
            builder: (_) => ArchiveUnlockDialog(
              manifest: _sampleArchiveManifest,
              unlock: (_) => throw const WrongBackupPasswordException(),
            ),
          )),
      open: openHost,
      shown: find.byType(ArchiveUnlockDialog),
      button: cancel,
      keyboard: true,
    ),
    // ---- Users (app 1.3.0) --------------------------------------------------
    // (The sign-in screen cannot be dismissed at all: user_login_test.dart.)
    Closable(
      'users page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const UsersScreen()),
          )),
      open: openHost,
      shown: find.byType(UsersScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'user form page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const UserFormScreen()),
          )),
      open: openHost,
      shown: find.byType(UserFormScreen),
      button: find.byType(BackButton),
      keyboard: true,
      isPage: true,
    ),
    Closable(
      'user new PIN dialog',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => const UserPinDialog(
              user: AppUser(id: 2, name: 'Sami', roleId: 3, hasOwnPin: true),
            ),
          )),
      open: openHost,
      shown: find.byType(UserPinDialog),
      button: find.byKey(const ValueKey('user-pin-cancel')),
      keyboard: true,
    ),
    Closable(
      'user remove question',
      home: const UserFormScreen(
        user: AppUser(id: 2, name: 'Sami', roleId: 3, hasOwnPin: true),
      ),
      seed: (database) async {
        await PinRepository(SettingsRepository(database.db)).set('1234');
        final users = UserRepository(database.db);
        await users.createPrimaryOwner(name: 'Tarek');
        final cashier = (await users.roles())
            .firstWhere((role) => role.presetKey == RolePreset.cashier);
        await users.createUser(name: 'Sami', roleId: cashier.id!, pin: '5678');
      },
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('user-form-remove')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('user-remove-dialog')),
      button: find.byKey(const ValueKey('user-remove-cancel')),
    ),
    Closable(
      'roles page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const RolesScreen()),
          )),
      open: openHost,
      shown: find.byType(RolesScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'role form page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const RoleEditScreen()),
          )),
      open: openHost,
      shown: find.byType(RoleEditScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'role delete question',
      home: const RoleEditScreen(role: Role(id: 4, name: 'Night shift')),
      seed: (database) => UserRepository(database.db)
          .saveRole(const Role(name: 'Night shift')),
      open: (tester) async {
        final delete = find.byKey(const ValueKey('role-delete'));
        await tester.scrollUntilVisible(
          delete,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(delete);
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('role-delete-dialog')),
      button: find.byKey(const ValueKey('role-delete-cancel')),
    ),
    Closable(
      'ask a manager dialog',
      home: host((context) => showDialog<Approval>(
            context: context,
            builder: (_) =>
                const ManagerOverrideDialog(permission: Permission.returns),
          )),
      open: openHost,
      shown: find.byType(ManagerOverrideDialog),
      button: find.byKey(const ValueKey('manager-override-cancel')),
    ),
    // ---- Shifts & the cash drawer (app 1.3.0) ------------------------------
    Closable(
      'open shift sheet',
      home: host((context) => showModalBottomSheet<Shift>(
            context: context,
            isScrollControlled: true,
            builder: (_) => OpenShiftSheet(currencies: [syp, usd]),
          )),
      open: openHost,
      shown: find.byType(OpenShiftSheet),
      keyboard: true,
    ),
    Closable(
      'cash in sheet',
      home: host((context) => showModalBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            builder: (_) => CashMovementSheet(
              shiftId: 1,
              kind: CashMovementKind.cashIn,
              currencies: [syp, usd],
            ),
          )),
      open: openHost,
      shown: find.byType(CashMovementSheet),
      keyboard: true,
    ),
    Closable(
      'shift adjustment sheet',
      home: host((context) => showModalBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            builder: (_) => CashMovementSheet(
              shiftId: 1,
              kind: CashMovementKind.adjustment,
              currencies: [syp],
            ),
          )),
      open: openHost,
      shown: find.byType(CashMovementSheet),
      keyboard: true,
    ),
    Closable(
      'close shift question',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => const CloseShiftConfirmDialog(),
          )),
      open: openHost,
      shown: find.byType(CloseShiftConfirmDialog),
      button: find.byKey(const ValueKey('close-shift-confirm-cancel')),
    ),
    for (final rule in NoShiftRule.values)
      Closable(
        'no shift at Save (${rule.name})',
        home: host((context) => showDialog<NoShiftChoice>(
              context: context,
              builder: (_) => NoShiftDialog(rule: rule),
            )),
        open: openHost,
        shown: find.byType(NoShiftDialog),
        button: find.byKey(const ValueKey('no-shift-cancel')),
      ),
    Closable(
      'add a note or coin dialog',
      home: host((context) => showDialog<int>(
            context: context,
            builder: (_) =>
                AddDenominationDialog(currency: syp, existing: const [5000]),
          )),
      open: openHost,
      shown: find.byType(AddDenominationDialog),
      button: find.byKey(const ValueKey('add-denomination-cancel')),
      keyboard: true,
    ),
    Closable(
      'shift page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ShiftScreen()),
          )),
      seed: _openShift,
      open: openHost,
      shown: find.byType(ShiftScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'close shift page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const CloseShiftScreen(shiftId: 1),
            ),
          )),
      seed: _openShift,
      open: openHost,
      shown: find.byType(CloseShiftScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'shift detail page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const ShiftDetailScreen(shiftId: 1),
            ),
          )),
      seed: (database) async {
        await _openShift(database);
        await ShiftRepository(database.db).close(
          1,
          counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 900)],
        );
      },
      open: openHost,
      shown: find.byType(ShiftDetailScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'shifts list page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ShiftListScreen()),
          )),
      seed: _openShift,
      open: openHost,
      shown: find.byType(ShiftListScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'notes and coins page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const ShiftDenominationsScreen(),
            ),
          )),
      seed: _openShift,
      open: openHost,
      shown: find.byType(ShiftDenominationsScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    // ---- Stock (app 2.0.0) ---------------------------------------------------
    Closable(
      'stock list page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const StockListScreen()),
          )),
      seed: _stockShop,
      open: openHost,
      shown: find.byType(StockListScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'stock of a product page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const StockProductScreen(product: _catalogSugar)),
          )),
      seed: _stockShop,
      open: openHost,
      shown: find.byType(StockProductScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'count stock page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const StockCountScreen()),
          )),
      seed: _stockShop,
      open: openHost,
      shown: find.byType(StockCountScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'stock value page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const StockValueScreen()),
          )),
      seed: _stockShop,
      open: openHost,
      shown: find.byType(StockValueScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'stock: count dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const StockCountDialog(
              name: 'Sugar',
              unitName: 'piece',
              nowThousandths: 12000,
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('stock-count-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'stock: count after a unit change dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const StockCountDialog(
              name: 'Sugar',
              unitName: 'box',
              message: 'The stock was 240 piece. The unit is «box» now.',
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('stock-count-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'stock: write-off dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const WriteOffDialog(name: 'Sugar', unitName: 'piece'),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('stock-write-off-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'stock: cancel write-off dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const CancelWriteOffDialog(qty: '3 piece'),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('stock-cancel-write-off-dialog')),
      button: dialogCancel,
    ),
    Closable(
      'stock: minimum dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const StockMinimumDialog(
              name: 'Sugar',
              unitName: 'piece',
              minThousandths: 5000,
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('stock-minimum-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'stock: add or replace dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const AlreadyCountedDialog(name: 'Sugar', qty: '12 piece'),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('already-counted-dialog')),
      button: find.byKey(const ValueKey('already-counted-add')),
    ),
    Closable(
      'stock: cost dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const StockCostDialog(
              name: 'Sugar',
              currencyCode: 'SYP',
              decimals: 0,
              costMinor: 750,
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('stock-cost-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'stock: switch off dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const StockSwitchOffDialog(),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('stock-off-dialog')),
      button: dialogCancel,
    ),
    Closable(
      'stock: rest is zero dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const StockRestZeroDialog(count: '1,528'),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('stock-rest-zero-dialog')),
      button: dialogCancel,
    ),
    Closable(
      'stock: managers dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const StockRolesDialog(),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('stock-roles-dialog')),
      button: find.byKey(const ValueKey('stock-roles-no')),
    ),
    // ---- Purchases, suppliers, groups (app 2.0.1) ----------------------------
    Closable(
      'purchases page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const PurchasesScreen()),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(PurchasesScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'receive goods page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const PurchaseFormScreen(supplierId: 2)),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(PurchaseFormScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'a purchase page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const PurchaseDetailScreen(purchaseId: 1)),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(PurchaseDetailScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'send goods back page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const PurchaseReturnScreen(purchaseId: 1)),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(PurchaseReturnScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'changed costs page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ChangedCostsScreen(purchaseId: 1)),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(ChangedCostsScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'suppliers page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const SuppliersScreen()),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(SuppliersScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'supplier form page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const SupplierFormScreen()),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(SupplierFormScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'supplier account page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const SupplierAccountScreen(supplierId: 2)),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(SupplierAccountScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    // Two suppliers that are one (app 2.0.5).
    Closable(
      'whom a supplier is merged into page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const SuppliersScreen(pick: true, mergeOf: 2)),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(SuppliersScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    for (final (key, title) in const [
      ('supplier-merge-dialog', 'Merge «Ahmed» into «Ahmad»?'),
      ('supplier-undo-merge-dialog', 'Undo the merge?'),
    ])
      Closable(
        'suppliers: $key — the question',
        home: host((context) => showDialog<bool>(
              context: context,
              builder: (_) => SyncConfirmDialog(
                key: ValueKey(key),
                icon: Icons.call_merge,
                title: title,
                message: 'What moves is said here.',
                confirm: 'Merge',
              ),
            )),
        open: openHost,
        shown: find.byKey(ValueKey(key)),
        button: find.byKey(const ValueKey('sync-confirm-cancel')),
      ),
    Closable(
      'pay a supplier page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const SupplierPaymentScreen(supplierId: 2)),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(SupplierPaymentScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'to pay page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ToPayScreen()),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(ToPayScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'product groups page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ProductGroupsScreen()),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(ProductGroupsScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'what to order page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const WhatToOrderScreen()),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(WhatToOrderScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'order page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const OrderEditScreen()),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(OrderEditScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'orders page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const OrdersScreen()),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(OrdersScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'expires soon page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ExpiryScreen()),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(ExpiryScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'stock reports page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const StockReportsScreen()),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(StockReportsScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'import page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ProductImportScreen()),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byType(ProductImportScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'order: how many dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const OrderQtyDialog(
              line: OrderLine(
                productId: 1,
                name: 'Sugar',
                baseUnitName: 'piece',
                qtyThousandths: 3000,
              ),
              packages: [],
              units: {},
              isNew: false,
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('order-qty-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'order: leave without saving dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const OrderDiscardDialog(),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('order-discard-dialog')),
      button: find.byKey(const ValueKey('order-stay')),
    ),
    Closable(
      'import: sure dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const ImportSureDialog(count: 3, forgets: true),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('import-sure-dialog')),
      button: dialogCancel,
    ),
    Closable(
      'import: undo dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const ImportUndoDialog(),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('import-undo-dialog')),
      button: dialogCancel,
    ),
    Closable(
      'purchase: reason dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const PurchaseReasonDialog(
              title: 'Void purchase 12?',
              message: 'Its goods are taken off the stock again.',
              action: 'Void',
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('purchase-reason-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'activity log: the filters page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const ActivityFilterScreen(
                filter: ActivityFilter.none,
                reader: ActivityReader.everything,
              ),
            ),
          )),
      open: openHost,
      shown: find.byType(ActivityFilterScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'activity log page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const AuditLogScreen()),
          )),
      open: openHost,
      shown: find.byType(AuditLogScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'the limits of the alerts page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const ActivityAlertSettingsScreen(),
            ),
          )),
      open: openHost,
      shown: find.byType(ActivityAlertSettingsScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'purchase: a part of it has not arrived',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const PurchaseWaitingDialog(device: 'Counter 2'),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('purchase-waiting-dialog')),
      button: find.byKey(const ValueKey('purchase-wait')),
    ),
    Closable(
      'supplier: balance at the start dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const SupplierBalanceDialog(
              supplier: Supplier(id: 2, name: 'Ahmad'),
              opening: true,
            ),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byKey(const ValueKey('supplier-balance-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'supplier: correct the balance dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const SupplierBalanceDialog(
              supplier: Supplier(id: 2, name: 'Ahmad'),
              opening: false,
            ),
          )),
      seed: _buyingShop,
      open: openHost,
      shown: find.byKey(const ValueKey('supplier-balance-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'changed costs: another price dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const PriceDialog(
              name: 'Sugar',
              label: 'Selling price',
              currencyLabel: 'SYP',
              decimals: 0,
              priceMinor: 1000,
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('price-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'purchases: switch on dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const PurchaseSwitchDialog(on: true),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('purchase-switch-dialog')),
      button: dialogCancel,
    ),
    Closable(
      'purchases: switch off dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const PurchaseSwitchDialog(on: false),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('purchase-switch-dialog')),
      button: dialogCancel,
    ),
    Closable(
      'supplier: the same one dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const SameSupplierDialog(
              supplier: Supplier(id: 2, name: 'Ahmad', phone: '0933 111 222'),
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('same-supplier-dialog')),
      button: find.byKey(const ValueKey('same-supplier-no')),
    ),
    Closable(
      'product group: name dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const ProductGroupNameDialog(),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('product-group-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'correct the cost dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const CorrectCostDialog(
              name: 'Sugar',
              currencyCode: 'SYP',
              decimals: 0,
              costMinor: 750,
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('correct-cost-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'correct the cost dialog, by the package',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const CorrectCostDialog(
              name: 'Sugar',
              currencyCode: 'SYP',
              decimals: 0,
              costMinor: 83,
              averageE6: 83333333,
              units: [
                (name: 'Piece', factorThousandths: null),
                (name: 'Carton', factorThousandths: 12000),
              ],
              start: 1,
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('correct-cost-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    // ---- This device (app 1.3.0) -------------------------------------------
    Closable(
      'this device page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const DeviceScreen()),
          )),
      open: openHost,
      shown: find.byType(DeviceScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'device name dialog',
      home: const DeviceScreen(),
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('device-name')));
        await animated(tester);
      },
      shown: find.byType(DeviceNameDialog),
      button: find.byKey(const ValueKey('device-name-cancel')),
      keyboard: true,
    ),
    Closable(
      'device number prefix dialog',
      home: const DeviceScreen(),
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('device-prefix')));
        await animated(tester);
      },
      shown: find.byType(DevicePrefixDialog),
      button: find.byKey(const ValueKey('device-prefix-cancel')),
      keyboard: true,
    ),
    // ---- Devices & sync (app 1.4.0) ----------------------------------------
    Closable(
      'devices & sync page (a phone on its own)',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const DevicesScreen()),
          )),
      open: openHost,
      shown: find.byType(DevicesScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'devices & sync page (the main device)',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const DevicesScreen()),
          )),
      seed: shopOfTwo,
      open: openHost,
      shown: find.byType(DevicesScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'devices & sync page (a phone of a shop)',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const DevicesScreen()),
          )),
      seed: makeClient,
      open: openHost,
      shown: find.byType(DevicesScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'make this phone the main device: the question',
      home: const DevicesScreen(),
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('sync-make-hub')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('sync-make-hub-dialog')),
      button: find.byKey(const ValueKey('sync-confirm-cancel')),
    ),
    Closable(
      'remove a device: the question',
      home: const DevicesScreen(),
      seed: shopOfTwo,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('sync-remove-1')));
        await animated(tester);
      },
      // No sync runs here, so the device cannot be asked what it still
      // holds: the question with the number and the tick (app 1.4b).
      shown: find.byKey(const ValueKey('sync-remove-unsent-dialog')),
      button: find.byKey(const ValueKey('sync-unsent-cancel')),
    ),
    Closable(
      'remove a device: the ordinary question',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => const SyncConfirmDialog(
              key: ValueKey('sync-remove-dialog'),
              title: 'Remove «Counter 2» from the shop?',
              message: 'It stops syncing.',
              confirm: 'Remove',
              danger: true,
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('sync-remove-dialog')),
      button: find.byKey(const ValueKey('sync-confirm-cancel')),
    ),
    // The card codes across devices (app 1.4.2): the three questions of
    // the card stock screen and the review list (the screens that ask them
    // are in review_and_leases_test.dart).
    for (final (name, key, danger) in const [
      ('take a device\'s cards back', 'lease-takeback-dialog', false),
    ])
      Closable(
        'card codes: $name — the question',
        home: host((context) => showDialog<bool>(
              context: context,
              builder: (_) => SyncConfirmDialog(
                key: ValueKey(key),
                title: 'Release the frozen cards?',
                message: 'They become cards of this device again.',
                confirm: 'Release to this device',
                danger: danger,
              ),
            )),
        open: openHost,
        shown: find.byKey(ValueKey(key)),
        button: find.byKey(const ValueKey('sync-confirm-cancel')),
      ),
    // The cards frozen with a removed device (app 1.4.3): "Keep frozen"
    // first and chosen, the risk said before the PIN — or, for a device
    // that handed in everything, that it can no longer sell them.
    for (final retired in const [false, true])
      Closable(
        'card codes: the frozen cards of a removed device'
        '${retired ? ' that handed in' : ''} — the question',
        home: host((context) => showDialog<bool>(
              context: context,
              builder: (_) => FrozenCodesDialog(
                key: const ValueKey('lease-frozen-dialog'),
                deviceName: 'Counter 2',
                count: 10,
                retired: retired,
              ),
            )),
        open: openHost,
        shown: find.byKey(const ValueKey('lease-frozen-dialog')),
        button: find.byKey(const ValueKey('lease-frozen-cancel')),
      ),
    // Customers across devices (app 1.4.3): the question before a merge of
    // two customers is taken back (the page that asks it is in
    // customer_merge_test.dart).
    Closable(
      'customer merge: undo — the question',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => const SyncConfirmDialog(
              key: ValueKey('cust-undo-merge-dialog'),
              icon: Icons.call_split,
              title: 'Undo the merge?',
              message: '«Abu Ali» becomes a customer of its own again.',
              confirm: 'Undo merge',
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('cust-undo-merge-dialog')),
      button: find.byKey(const ValueKey('sync-confirm-cancel')),
    ),
    // A sale the replaced main device deleted that the shop kept (app
    // 1.4.4): "Delete it" from the review list asks first.
    Closable(
      'review list: delete a kept sale — the question',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => const SyncConfirmDialog(
              key: ValueKey('hubr-delete-kept-dialog'),
              title: 'Delete the invoice?',
              message: 'It is deleted on every device.',
              confirm: 'Delete',
              danger: true,
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('hubr-delete-kept-dialog')),
      button: find.byKey(const ValueKey('sync-confirm-cancel')),
    ),
    Closable(
      'leave the shop: not everything is on the main device',
      home: const DevicesScreen(),
      seed: clientWithUnsentWork,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('sync-leave')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('sync-leave-blocked-dialog')),
      button: find.byKey(const ValueKey('sync-leave-cancel')),
    ),
    Closable(
      'stop sharing: refused while a device is in the shop',
      home: const DevicesScreen(),
      seed: shopOfTwo,
      open: (tester) async {
        final stop = find.byKey(const ValueKey('sync-stop-sharing'));
        await tester.ensureVisible(stop);
        await settle(tester, 4);
        await tester.tap(stop);
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('sync-stop-blocked-dialog')),
      button: find.byKey(const ValueKey('sync-message-ok')),
    ),
    Closable(
      'stop sharing: the question',
      home: const DevicesScreen(),
      seed: makeHub,
      open: (tester) async {
        final stop = find.byKey(const ValueKey('sync-stop-sharing'));
        await tester.ensureVisible(stop);
        await settle(tester, 4);
        await tester.tap(stop);
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('sync-stop-dialog')),
      button: find.byKey(const ValueKey('sync-confirm-cancel')),
    ),
    Closable(
      'leave the shop: the question',
      home: const DevicesScreen(),
      seed: makeClient,
      open: (tester) async {
        await tester.tap(find.byKey(const ValueKey('sync-leave')));
        await animated(tester);
      },
      shown: find.byKey(const ValueKey('sync-leave-dialog')),
      button: find.byKey(const ValueKey('sync-confirm-cancel')),
    ),
    Closable(
      'the license is for one device',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const SyncMessageDialog(
              title: 'License for one device',
              message: 'This shop\'s license is for one device.',
            ),
          )),
      open: openHost,
      shown: find.byType(SyncMessageDialog),
      button: find.byKey(const ValueKey('sync-message-ok')),
    ),
    Closable(
      'add a device page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const AddDeviceScreen()),
          )),
      seed: makeHub,
      open: openHost,
      shown: find.byType(AddDeviceScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'add a device: the owner\'s answer',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => ApproveDeviceDialog(request: pairRequest()),
          )),
      open: openHost,
      shown: find.byType(ApproveDeviceDialog),
      button: find.byKey(const ValueKey('sync-approve-deny')),
    ),
    Closable(
      'join a shop page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const JoinShopScreen()),
          )),
      open: openHost,
      shown: find.byType(JoinShopScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'join a shop: the warning',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => const JoinConfirmDialog(),
          )),
      open: openHost,
      shown: find.byType(JoinConfirmDialog),
      button: find.byKey(const ValueKey('sync-join-confirm-cancel')),
    ),
    Closable(
      'join a shop: the backup is saved',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => const JoinBackupSavedDialog(
              name: 'souqi-backup-2026-12-06-1430.souqi',
            ),
          )),
      open: openHost,
      shown: find.byType(JoinBackupSavedDialog),
      button: find.byKey(const ValueKey('sync-join-backup-cancel')),
    ),
    // App 1.4.5: what a phone says right after it left its shop.
    Closable(
      'a phone that left its shop: the notice',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => const LeftShopNoticeDialog(pinSet: true),
          )),
      open: openHost,
      shown: find.byType(LeftShopNoticeDialog),
      button: find.byKey(const ValueKey('left-shop-later')),
    ),
    for (final notice in const [
      AppRestartNotice.joinedShop,
      AppRestartNotice.joinFailed,
    ])
      Closable(
        'after a join: ${notice.name}',
        home: host((context) => showDialog<void>(
              context: context,
              builder: (_) => RestartNoticeDialog(notice: notice),
            )),
        open: openHost,
        shown: find.byType(RestartNoticeDialog),
        button: find.byKey(const ValueKey('restart-notice-ok')),
      ),
    Closable(
      'the sync status sheet',
      home: host((context) => showModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            isScrollControlled: true,
            builder: (_) => const SyncStatusSheet(),
          )),
      overrides: [
        syncStatusProvider.overrideWith(
          (ref) => Stream.value(
            const SyncStatus(
              role: DeviceRole.client,
              phase: SyncPhase.upToDate,
              hubName: 'Main',
            ),
          ),
        ),
      ],
      open: openHost,
      shown: find.byKey(const ValueKey('sync-sheet')),
    ),
    // ---- The main device has not been seen (app 1.4.1) ---------------------
    Closable(
      'main device not seen: selling stopped',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => HubAbsentDialog(
              absence: HubAbsence(
                now: DateTime.utc(2026, 12, 6, 9),
                limitDays: 30,
                lastSeen: DateTime.utc(2026, 11, 1, 9),
              ),
            ),
          )),
      open: openHost,
      shown: find.byType(HubAbsentDialog),
      button: find.byKey(const ValueKey('hub-absent-close')),
    ),
    Closable(
      'main device not seen: allow more days, the question',
      home: host(extendHubAbsence),
      seed: clientLongAway,
      open: openHost,
      shown: find.byKey(const ValueKey('hub-absent-confirm')),
      button: find.byKey(const ValueKey('hub-absent-confirm-cancel')),
    ),
    // Cards handed to one device by hand (app 1.4.3): which card, how many
    // (the card stock screen that asks it is in hand_over_test.dart).
    Closable(
      'card codes: hand a device cards',
      home: host((context) => showDialog<HandOverChoice>(
            context: context,
            builder: (_) => const HandOverDialog(deviceName: 'Counter 2'),
          )),
      seed: (database) async {
        await shopOfTwo(database);
        await cardWithCodes(database);
      },
      open: (tester) async {
        await openHost(tester);
        // What the main device has: one small query.
        await settle(tester, 8);
      },
      shown: find.byType(HandOverDialog),
      button: find.byKey(const ValueKey('hand-cancel')),
      keyboard: true,
    ),
    // Archive and restore in a shop of several devices (app 1.4.3).
    Closable(
      'year archive: devices that may still hold sales of the year',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => ArchiveDevicesBehindDialog(
              year: '2025',
              devices: [
                ShopDevice(
                  deviceNo: 3,
                  installId: 'c3',
                  name: 'Counter 3',
                  prefix: 'C',
                  isHub: false,
                  pairedAt: DateTime(2025, 6),
                  lastSeenAt: DateTime(2025, 12, 28, 14),
                ),
              ],
            ),
          )),
      open: openHost,
      shown: find.byType(ArchiveDevicesBehindDialog),
      button: find.byKey(const ValueKey('archive-behind-cancel')),
    ),
    Closable(
      'restore on the main device: the warning',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => HubRestoreWarningDialog(
              backupAt: DateTime(2026, 12, 7, 22),
              witnesses: [
                (name: 'Counter 2', at: DateTime(2026, 12, 8, 14, 2)),
                (name: 'Counter 3', at: null),
              ],
            ),
          )),
      open: openHost,
      shown: find.byType(HubRestoreWarningDialog),
      button: find.byKey(const ValueKey('hub-restore-cancel')),
    ),
    // The main device changes (app 1.4.3): the typed word owns its
    // controller.
    Closable(
      'make this phone the main device',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => HubmPromoteDialog(
              hubName: 'Main',
              copyAt: DateTime.utc(2026, 12, 7, 18, 30),
              locale: 'en',
            ),
          )),
      open: (tester) async {
        await openHost(tester);
        await tester.enterText(
          find.byKey(const ValueKey('hubm-promote-word')),
          'MA',
        );
        await settle(tester, 4);
      },
      shown: find.byType(HubmPromoteDialog),
      button: find.byKey(const ValueKey('hubm-promote-cancel')),
      keyboard: true,
    ),
    // ---- Several locations (app 2.0.2) -------------------------------------
    Closable(
      'places: switch dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const MultiLocationSwitchDialog(on: true),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('places-switch-dialog')),
      button: dialogCancel,
    ),
    Closable(
      'places: new place dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const LocationDialog(),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('place-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'places: rename dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const LocationNameDialog(name: 'Van 1'),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('place-name-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'transfers: quantity dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const TransferQtyDialog(name: 'Sugar', unitName: 'piece', have: '12 piece'),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('transfer-qty-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'transfers: cancel dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const TransferCancelDialog(),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('transfer-cancel-dialog')),
      button: dialogCancel,
    ),
    // ---- Vans and distributors' phones (app 2.0.7) ---------------------------
    Closable(
      'vans: what became of a product',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const VanCountDialog(
              count: VanCount(
                productId: 1,
                name: 'Sugar',
                unitName: 'piece',
                expectedThousandths: 5000,
                backThousandths: 5000,
              ),
            ),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('van-count-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'vans: "End the day?"',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) =>
                const VanDayConfirmDialog(back: 2, damaged: 1, missing: 1),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('van-day-dialog')),
      button: dialogCancel,
    ),
    Closable(
      'vans: the list',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const VansScreen()),
          )),
      seed: _placesShop,
      open: openHost,
      shown: find.byType(VansScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'vans: one van',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const VanScreen(vanId: 3)),
          )),
      seed: _placesShop,
      open: openHost,
      shown: find.byType(VanScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'vans: load a van',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const TransferFormScreen.van(vanId: 3),
            ),
          )),
      seed: _placesShop,
      open: openHost,
      shown: find.byType(TransferFormScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'vans: the end of the day',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const VanDayScreen(vanId: 3),
            ),
          )),
      seed: _placesShop,
      open: openHost,
      shown: find.byType(VanDayScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'a distributor\'s phone: the question',
      home: host((context) => setFieldPhone(context, 2, 'Van phone', field: true)),
      seed: makeHub,
      open: openHost,
      shown: find.byKey(const ValueKey('field-dialog')),
      button: dialogCancel,
    ),
    Closable(
      'add a device: as a distributor\'s phone',
      home: host((context) => showDialog<bool>(
            context: context,
            builder: (_) => ApproveDeviceDialog(
              request: pairRequest(),
              onField: (_) {},
            ),
          )),
      open: openHost,
      shown: find.byType(ApproveDeviceDialog),
      button: find.byKey(const ValueKey('sync-approve-deny')),
    ),
    Closable(
      'stocktakes: cancel dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const StocktakeCancelDialog(),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('stocktake-cancel-dialog')),
      button: dialogCancel,
    ),
    Closable(
      'stocktakes: replace a line dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const StocktakeReplaceDialog(name: 'Sugar', was: '12 piece'),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('stocktake-replace-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'stocktakes: count again dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const StocktakeReplaceDialog(name: 'Sugar', was: '12 piece', all: true),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('stocktake-replace-dialog')),
      button: dialogCancel,
      keyboard: true,
    ),
    Closable(
      'stocktakes: apply dialog',
      home: host((context) => showDialog<void>(
            context: context,
            builder: (_) => const StocktakeApplyDialog(count: 3, products: '3', quiet: 1),
          )),
      open: openHost,
      shown: find.byKey(const ValueKey('stocktake-apply-dialog')),
      button: dialogCancel,
    ),
    Closable(
      'places page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const LocationsScreen()),
          )),
      seed: _placesShop,
      open: openHost,
      shown: find.byType(LocationsScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'a place page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const LocationEditScreen(locationId: 3)),
          )),
      seed: _placesShop,
      open: openHost,
      shown: find.byType(LocationEditScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'transfers page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const TransfersScreen()),
          )),
      seed: _placesShop,
      open: openHost,
      shown: find.byType(TransfersScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'send goods page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const TransferFormScreen()),
          )),
      seed: _placesShop,
      open: openHost,
      shown: find.byType(TransferFormScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'a transfer page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const TransferDetailScreen(transferId: 1)),
          )),
      seed: _placesShop,
      open: openHost,
      shown: find.byType(TransferDetailScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'stocktakes page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const StocktakesScreen()),
          )),
      seed: _placesShop,
      open: openHost,
      shown: find.byType(StocktakesScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'new stocktake page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const StocktakeOpenScreen()),
          )),
      seed: _placesShop,
      open: openHost,
      shown: find.byType(StocktakeOpenScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'a stocktake page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const StocktakeScreen(stocktakeId: 1)),
          )),
      seed: _placesShop,
      open: openHost,
      shown: find.byType(StocktakeScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'stocktake review page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const StocktakeReviewScreen(stocktakeId: 1)),
          )),
      seed: _placesShop,
      open: openHost,
      shown: find.byType(StocktakeReviewScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
    Closable(
      'stock per place page',
      home: host((context) => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const PlaceReportScreen()),
          )),
      seed: _placesShop,
      open: openHost,
      shown: find.byType(PlaceReportScreen),
      button: find.byType(BackButton),
      isPage: true,
    ),
  ];

  setUp(() async {
    database = await openTestDb();
    bridge = FakeNativeBridge();
    keyStore = InMemoryKeyStore();
  });

  tearDown(() async => database.close());

  void matrix(String language) {
    for (final target in targets) {
      group(target.name, () {
        for (final by in CloseBy.values) {
          if (by == CloseBy.button && target.button == null) continue;
          if (by == CloseBy.outside && target.isPage) continue;

          testWidgets('closes by ${by.name}', (tester) async {
            testLanguage = language;
            final seed = target.seed;
            if (seed != null) {
              await tester.runAsync(() => seed(database));
            }
            await pumpHome(tester, target.home, overrides: target.overrides);

            await target.open(tester);
            expect(tester.takeException(), isNull);
            expect(target.shown, findsOneWidget);
            if (target.keyboard) {
              tester.view.viewInsets = const FakeViewPadding(bottom: 560);
              await settle(tester, 4);
            }

            await close(tester, target, by);
            await target.after?.call(tester);

            // And it opens and closes a second time: nothing was left behind
            // disposed or half torn down.
            if (!target.isPage && target.after == null) {
              await target.open(tester);
              expect(target.shown, findsOneWidget);
              await close(tester, target, by);
            }
          });
        }
      });
    }
  }

  // A PHONE HELD SIDEWAYS (app 1.4.5): the same list, opened the same way
  // and then turned on its side — see [dialogMatrixUse]. Nothing below is
  // registered then.
  final use = dialogMatrixUse;
  if (use != null) {
    use.run(targets, (tester, target) async {
      testLanguage = 'en';
      final seed = target.seed;
      if (seed != null) {
        await tester.runAsync(() => seed(database));
      }
      await pumpHome(tester, target.home, overrides: target.overrides);
      await target.open(tester);
      expect(tester.takeException(), isNull);
      expect(target.shown, findsOneWidget);
    });
    return;
  }

  matrix('en');
  group('in Turkish', () => matrix('tr'));

  group('the recovery-code dialog', () {
    // Not in the matrix above on purpose: it is the one dialog that must NOT
    // close by a tap outside or by the back button — it holds the only copy
    // of the way back in — and has no Cancel.
    testWidgets('stays open until "I saved it", then closes cleanly',
        (tester) async {
      await pumpHome(
        tester,
        host((context) => showRecoveryCode(
              Navigator.of(context),
              '7K3M9QXA2B4D',
            )),
      );
      final dialog = find.byType(RecoveryCodeDialog);
      final proceed = find.byKey(const ValueKey('recovery-continue'));

      for (var round = 0; round < 2; round++) {
        await openHost(tester);
        expect(dialog, findsOneWidget);
        expect(tx('7K3M'), findsOneWidget);

        await tester.tapAt(const Offset(6, 6));
        await animated(tester);
        expect(dialog, findsOneWidget, reason: 'tap outside');
        await tester.binding.handlePopRoute();
        await animated(tester);
        expect(dialog, findsOneWidget, reason: 'back button');
        expect(tester.takeException(), isNull);
        expect(tester.widget<FilledButton>(proceed).onPressed, isNull);

        await tester.tap(find.byKey(const ValueKey('recovery-saved')));
        await settle(tester);
        await tester.tap(proceed);
        // First frame of the exit animation, then the rest of it.
        await tester.pump();
        expect(tester.takeException(), isNull);
        await animated(tester);
        expect(dialog, findsNothing);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('the dialogs still do their job', () {
    final dialogSave = find.descendant(
      of: find.byType(UpdateRateDialog),
      matching: tx('Save'),
    );

    testWidgets('a rate typed into the dialog is saved', (tester) async {
      await tester.runAsync(() => rateUsd(database));
      await pumpHome(tester, const SaleScreen());
      await tester.tap(tx(rateButton));
      await animated(tester);

      // Not a number: the dialog stays open and says so.
      await tester.enterText(find.byType(TextField).last, 'abc');
      await tester.tap(dialogSave);
      await settle(tester);
      expect(tx('Invalid exchange rate'), findsOneWidget);
      expect(find.byType(UpdateRateDialog), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, '14500');
      await tester.tap(dialogSave);
      await tester.pump();
      tester.view.resetViewInsets();
      await animated(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(UpdateRateDialog), findsNothing);
      final usd = await db(
        tester,
        () async => (await database.db
                .query('currencies', where: 'code = ?', whereArgs: ['USD']))
            .single,
      );
      expect(usd['rate_num'], 14500);
      expect(usd['rate_den'], 1);
      // The sale screen shows the new rate straight away.
      expect(tx('1 USD = 14,500 SYP'), findsOneWidget);
    });

    testWidgets('Enter on the keyboard saves the rate too', (tester) async {
      await pumpHome(tester, const CurrenciesScreen());
      await openRowMenu(tester, 'US Dollar (USD)', 'Update rate');
      await tester.enterText(find.byType(TextField), '13000.5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await animated(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(UpdateRateDialog), findsNothing);
      expect(txContaining('1 USD = 13,000.5 SYP'), findsOneWidget);
    });

    testWidgets('a rate saved from the list inside the sheet updates the list',
        (tester) async {
      await tester.runAsync(() => rateUsdAndTry(database));
      await pumpHome(tester, const SaleScreen());
      await tester.tap(tx(rateButton));
      await animated(tester);
      await tester.tap(tx('1 TRY = 400 SYP'));
      await animated(tester);
      await tester.enterText(find.byType(TextField).last, '425');
      await tester.tap(dialogSave);
      await animated(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(RatesSheet), findsOneWidget);
      expect(tx('1 TRY = 425 SYP'), findsOneWidget);
    });

    testWidgets('a unit can be added and renamed', (tester) async {
      await pumpHome(tester, const UnitsScreen());
      await tester.tap(tx('Add unit'));
      await animated(tester);
      await tester.enterText(find.byType(TextField), '  Dozen ');
      await tester.tap(tx('Save'));
      await animated(tester);
      expect(tester.takeException(), isNull);
      expect(tx('Dozen'), findsOneWidget);

      await tester.tap(txTooltip('Edit'));
      await animated(tester);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Dozen',
      );
      await tester.enterText(find.byType(TextField), 'Carton');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await animated(tester);
      expect(tester.takeException(), isNull);
      expect(tx('Carton'), findsOneWidget);
      expect(tx('Dozen'), findsNothing);
    });

    testWidgets('an empty unit name adds nothing', (tester) async {
      await pumpHome(tester, const UnitsScreen());
      final before = find.byType(ListTile).evaluate().length;
      await tester.tap(tx('Add unit'));
      await animated(tester);
      await tester.tap(tx('Save'));
      await animated(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(ListTile).evaluate().length, before);
    });
  });
}

/// An archive file as its password dialog shows it.
final _sampleArchiveManifest = ArchiveManifest(
  appVersion: '1.2.0+6',
  schemaVersion: 12,
  createdAt: DateTime.utc(2026, 11, 25, 21, 30),
  rangeFrom: DateTime(2025),
  rangeTo: DateTime(2026),
  label: '2025',
  counts: const ArchiveFileCounts(
    invoices: 1204,
    items: 5210,
    returns: 31,
    returnItems: 40,
  ),
  totalBaseMinor: 98400000,
  returnsBaseMinor: 410000,
  baseCurrencyCode: 'SYP',
  baseDecimals: 0,
  shopName: 'Al-Baraka',
  payload: const ArchivePayloadInfo(
    plainSize: 4096,
    plainSha256: '',
    sealedSize: 4124,
    sealedSha256: '',
    chunks: 1,
  ),
  kdf: const BackupKdf(iterations: 1000, salt: [1, 2, 3, 4, 5, 6, 7, 8]),
);

/// A backup as the restore dialogs show it.
final _sampleManifest = BackupManifest(
  seal: null,
  appVersion: '1.0.0+1',
  schemaVersion: 6,
  createdAt: DateTime.utc(2026, 11, 25, 21, 30),
  counts: const BackupCounts(
    invoices: 1204,
    customers: 85,
    products: 310,
    codes: 2000,
    debtEntries: 940,
  ),
  files: const [],
  kdf: const BackupKdf(iterations: 1000, salt: [1, 2, 3, 4, 5, 6, 7, 8]),
);

// ---- wholesale: customers & settings ----

/// Price levels on (until the test ends), customer 1 "Ahmad" and product 1
/// "Sugar" with a special price for him.
Future<void> _wholesaleCustomer(AppDatabase database) async {
  FeatureGate.switchOn([Feature.priceLevels]);
  addTearDown(FeatureGate.reset);
  final customerId = await CustomerRepository(database.db)
      .insert(const Customer(name: 'Ahmad', phone: '0944 123 456'));
  final productId = await insertProduct(database.db, name: 'Sugar');
  await PricingRepository(database.db).setCustomerPrice(
    customerId: customerId,
    productId: productId,
    priceMinor: 900,
  );
}

// ---- wholesale: sale ----

/// Price levels and packages on (until the test ends), and a favorite
/// "Sugar" sold by the piece (preset unit 4) with package 1: a box (preset
/// unit 5) of 12.
Future<void> _wholesaleSale(AppDatabase database) async {
  FeatureGate.switchOn([Feature.priceLevels, Feature.packages]);
  addTearDown(FeatureGate.reset);
  final productId = await insertProduct(database.db, name: 'Sugar', unitId: 4);
  await database.db.update('products', {'is_favorite': 1},
      where: 'id = ?', whereArgs: [productId]);
  await PricingRepository(database.db).savePackages(productId, [
    ProductPackage(productId: productId, unitId: 5, factorThousandths: 12000),
  ]);
}

// ---- wholesale: catalog ----

/// Product 1 as the product form is given it: "Sugar", sold by the piece
/// (preset unit 4).
const _catalogSugar = Product(
  id: 1,
  name: 'Sugar',
  kind: ProductKind.goods,
  unitId: 4,
  priceMinor: 1000,
  currencyCode: 'SYP',
);

/// Price levels and packages on (until the test ends), and product 1
/// "Sugar" with one package: a box (preset unit 5) of 12.
Future<void> _catalogProduct(AppDatabase database) async {
  FeatureGate.switchOn([Feature.priceLevels, Feature.packages]);
  addTearDown(FeatureGate.reset);
  final productId = await insertProduct(database.db, name: 'Sugar', unitId: 4);
  await PricingRepository(database.db).savePackages(productId, [
    ProductPackage(productId: productId, unitId: 5, factorThousandths: 12000),
  ]);
}

// ---- wholesale: A4 ----

/// A4 on (until the test ends) and every document set to go out as A4.
Future<void> _a4Documents(AppDatabase database) async {
  FeatureGate.switchOn([Feature.a4]);
  addTearDown(FeatureGate.reset);
  await SettingsRepository(database.db).setMany({
    for (final kind in DocumentKind.values)
      kind.settingsKey: DocumentFormat.a4.db,
  });
}

// ---- stock ----

/// Stock and the profit reports on (until the test ends), and product 1
/// "Sugar" sold by the piece (preset unit 4): 12 counted, 3 written off.
Future<void> _stockShop(AppDatabase database) async {
  FeatureGate.switchOn([Feature.inventory, Feature.profit]);
  addTearDown(FeatureGate.reset);
  final id = await insertProduct(database.db, name: 'Sugar', unitId: 4);
  final stock = StockRepository(database.db);
  await stock.switchOn();
  final place = (await stock.here())!.id;
  await stock.count(
    productId: id,
    locationId: place,
    countedThousandths: 12000,
  );
  await stock.writeOff(
    productId: id,
    locationId: place,
    qtyThousandths: 3000,
    reason: WriteOffReason.damaged,
  );
}

/// [_stockShop] with purchases on: supplier 2 "Ahmad" (1 is the built-in one),
/// purchase 1 of ten Sugar, not paid.
Future<void> _buyingShop(AppDatabase database) async {
  await _stockShop(database);
  FeatureGate.switchOn(
    [Feature.inventory, Feature.profit, Feature.purchases],
  );
  await PurchaseSwitch(database.db).on();
  final ahmad =
      await SupplierRepository(database.db).save(const Supplier(name: 'Ahmad'));
  final sugar = (await database.db.query('products', orderBy: 'id DESC'))
      .first['id']! as int;
  await PurchaseRepository(database.db).receive(PurchaseDraft(
    supplierId: ahmad,
    currencyCode: 'SYP',
    lines: [
      PurchaseLine(
        productId: sugar,
        name: 'Sugar',
        qtyThousandths: 10000,
        priceMinor: 750,
      ),
    ],
  ));
}

/// [_stockShop] with several places (app 2.0.2): place 3 "Van 1" that
/// receives, transfer 1 of 2 Sugar on its way to it, stocktake 1 open with
/// one line.
Future<void> _placesShop(AppDatabase database) async {
  await _stockShop(database);
  FeatureGate.switchOn(
    [Feature.inventory, Feature.profit, Feature.multiLocation],
  );
  final places = LocationRepository(database.db);
  await places.switchOn();
  final shop = (await StockRepository(database.db).here())!.id;
  final van = await places.add(name: 'Van 1', kind: StockLocation.van);
  final sugar = (await database.db.query('products', orderBy: 'id DESC'))
      .first['id']! as int;
  await TransferRepository(database.db).send(
    fromId: shop,
    toId: van,
    lines: [
      TransferDraftLine(
        productId: sugar,
        productName: 'Sugar',
        qtyThousandths: 2000,
        baseQtyThousandths: 2000,
      ),
    ],
  );
  final takes = StocktakeRepository(database.db);
  final take = await takes.open(name: 'Shelf A', locationId: shop);
  await takes.count(take, productId: sugar, countedThousandths: 8000);
}

// ---- shifts ----

/// Shifts on (until the test ends) and shift 1 open with 1,000 pounds.
Future<void> _openShift(AppDatabase database) async {
  FeatureGate.switchOn([Feature.shifts]);
  addTearDown(FeatureGate.reset);
  await ShiftRepository(database.db).open(openingMinor: {'SYP': 1000});
}
