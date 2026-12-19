import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/domain/models/debt.dart' show DebtEntryType;
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/archive/archive_screen.dart';
import 'package:souqi/features/archive/invoice_detail_screen.dart';
import 'package:souqi/features/customers/customer_detail_screen.dart';
import 'package:souqi/features/debts/receipt_screen.dart';
import 'package:souqi/features/expenses/expense_categories_screen.dart';
import 'package:souqi/features/expenses/expenses_screen.dart';
import 'package:souqi/features/expenses/recurring_expenses_screen.dart';
import 'package:souqi/features/returns/return_screen.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/correction_test_kit.dart';
import '../data/who_where_kit.dart';
import 'permissions/permissions_test_kit.dart'
    show overrideDialog, cancelOverride;
import 'sync_test_kit.dart';
import 'turkish_test_kit.dart' show loadAppFonts;

/// LISTS THAT SAY WHO AND WHERE, ON THE SCREENS (app 1.4.5) — the invoices,
/// the voided ones, the returns, a customer's ledger and the expenses, in
/// the shop of `who_where_kit.dart` (three devices, three users, one day
/// worked out by hand):
///
/// - THE MAIN DEVICE, the Owner signed in: every row says its device and
///   who recorded it, the bar offers the devices (a removed one too) and the
///   users (a removed one too), and what is chosen narrows the list AND the
///   figures over it — never a customer's balance;
/// - A COUNTER: the users, no devices to choose;
/// - A USER WHO SEES ONLY THEIR OWN ROWS, or only this device's: the line
///   that says so, nothing to choose that would widen it, and a document
///   that is not theirs is refused in plain words however it is opened;
/// - ONE DEVICE, NO USERS: nothing of all this is on the screen;
/// - and all of it fits the smallest phone (360×640, font 1.3, the real
///   fonts) in the three languages.
///
/// (The queries themselves are `test/data/list_filter_test.dart`.)
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  final en = lookupAppLocalizations(const Locale('en'));

  /// "Now" on the screens: the evening of the day.
  final evening = DateTime(2026, 11, 25, 22);

  late WhoWhereShop world;
  late FakeSyncState state;

  /// False once a test has closed [world] itself (the tests of a shop
  /// without users: the test database is ONE in-memory database, a second
  /// one opened beside it would be the same one).
  var worldOpen = false;

  setUp(() async {
    world = await WhoWhereShop.seed();
    worldOpen = true;
    state = FakeSyncState(const SyncStatus());
  });

  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    RegionFormats.reset();
    await state.close();
    if (worldOpen) await world.close();
  });

  /// This database becomes the main device of the shop: [second] is device
  /// 1 (its numbers read "B-…"), [third] device 2 ("C-…") — added, then
  /// removed.
  Future<void> asHub(
    WidgetTester tester, {
    String second = 'Counter 2',
    String third = 'Counter 3',
  }) =>
      onDb(tester, () async {
        final database = world.shop.database;
        await makeHub(database);
        await admit(database, pairRequest(installId: 'install-b', name: second));
        await admit(database, pairRequest(installId: 'install-c', name: third));
        await DeviceRepository(world.db).revoke(2);
        DeviceGate.apply(await SyncRepository(world.db).identity());
        state.set(const SyncStatus(role: DeviceRole.hub));
        return true;
      });

  /// This database becomes device 1 of the shop, holding the shop's list of
  /// devices as a counter does (and — for the test — everybody's rows).
  Future<void> asCounter(WidgetTester tester) => onDb(tester, () async {
        final database = world.shop.database;
        await makeHub(database);
        await admit(
          database,
          pairRequest(installId: 'install-b', name: 'Counter 2'),
        );
        await admit(
          database,
          pairRequest(installId: 'install-c', name: 'Counter 3'),
        );
        await makeClient(database, deviceNo: 1);
        DeviceGate.apply(await SyncRepository(world.db).identity());
        state.set(const SyncStatus(role: DeviceRole.client));
        return true;
      });

  /// Pumps [home] with [user] signed in.
  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget home, {
    required AppUser user,
    String locale = 'en',
    Size size = const Size(600, 1300),
    double textScale = 1.0,
    bool realTheme = false,
  }) async {
    final session = await onDb(
      tester,
      () => UserSession.load(world.db, keepUserId: user.id),
    );
    expect(session.multiUser, isTrue);
    expect(session.currentId, user.id);
    return pumpSync(
      tester,
      world.shop.database,
      home,
      locale: locale,
      size: size,
      textScale: textScale,
      realTheme: realTheme,
      clock: () => evening,
      overrides: [
        state.override,
        userSessionProvider.overrideWith(() => UserSessionNotifier(session)),
      ],
    );
  }

  bool there(String name) => syncShown(name);

  /// The text of the widget keyed [name] — itself a [Text], or every text
  /// under it.
  String textOf(WidgetTester tester, String name) {
    final found = syncKey(name);
    expect(found, findsOneWidget, reason: name);
    final widget = tester.widget(found);
    if (widget is Text) return widget.data!;
    return tester
        .widgetList<Text>(
          find.descendant(of: found, matching: find.byType(Text)),
        )
        .map((text) => text.data ?? '')
        .join(' | ');
  }

  /// Whether [text] has the amount [amount] in it — the whole number: not
  /// "4,000" inside "24,000".
  bool reads(String text, String amount) =>
      RegExp('(^|[^0-9,.])${RegExp.escape(amount)}(\$|[^0-9,.])')
          .hasMatch(text);

  /// Waits until the widget keyed [name] is there and [ok] with its text.
  Future<void> untilText(
    WidgetTester tester,
    String name,
    bool Function(String text) ok,
  ) async {
    for (var i = 0; i < 1500; i++) {
      if (there(name) && ok(textOf(tester, name))) break;
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(there(name), isTrue, reason: '$name is not on screen');
    expect(
      ok(textOf(tester, name)),
      isTrue,
      reason: '$name reads "${textOf(tester, name)}"',
    );
    await settle(tester, 3);
  }

  Future<void> shows(WidgetTester tester, String name, String amount) =>
      untilText(tester, name, (text) => reads(text, amount));

  /// Chooses [item] in the menu of the bar keyed [menu].
  Future<void> choose(WidgetTester tester, String menu, String item) async {
    await tester.tap(syncKey(menu));
    await animated(tester);
    await tester.tap(syncKey(item));
    await animated(tester);
  }

  String invoiceRow(Object invoiceNo) => 'archive-invoice-$invoiceNo';
  String invoiceWho(Object invoiceNo) => 'archive-who-$invoiceNo';

  /// The invoices on screen, by their numbers.
  Set<int> invoicesShown(WidgetTester tester) => {
        for (final invoice in [
          world.a,
          world.b,
          world.c,
          world.d,
          world.e,
          world.f,
          world.g,
        ])
          if (there(invoiceRow(invoice.invoiceNo))) invoice.invoiceNo,
      };

  Set<int> numbers(List<dynamic> invoices) =>
      {for (final invoice in invoices) invoice.invoiceNo as int};

  Future<void> openArchive(WidgetTester tester, AppUser user) async {
    await pump(tester, const ArchiveScreen(), user: user);
    await until(
      tester,
      () => there('archive-list') || find.text(en.archiveNoMatches).evaluate().isNotEmpty,
      what: 'the invoices',
    );
  }

  Future<void> openExpenses(WidgetTester tester, AppUser user) async {
    await pump(tester, const ExpensesScreen(), user: user);
    await until(tester, () => there('expenses-list'), what: 'the expenses');
  }

  Future<void> openAccount(WidgetTester tester, AppUser user) async {
    await pump(
      tester,
      CustomerDetailScreen(
        customerId: world.shop.ahmad,
        initialTab: CustomerTab.account,
      ),
      user: user,
    );
    await until(tester, () => there('account-balance'), what: 'the account');
    await shows(tester, 'account-balance', '9,500');
  }

  /// The ledger entry of invoice [invoiceId]'s debt.
  Future<int> debtOf(WidgetTester tester, int invoiceId) => onDb(
        tester,
        () async => (await world.db.query(
          'debt_transactions',
          columns: ['id'],
          where: 'invoice_id = ? AND type = ?',
          whereArgs: [invoiceId, DebtEntryType.debt.db],
        ))
            .single['id']! as int,
      );

  group('the main device, the Owner signed in', () {
    syncTest('the invoices: each row says its device and who recorded it; '
        'the device and the user narrow the list and its figures',
        (tester) async {
      await asHub(tester);
      await openArchive(tester, world.tarek);

      expect(invoicesShown(tester), hasLength(7));
      expect(textOf(tester, invoiceWho(world.a.invoiceNo)), 'Main device · Tarek');
      expect(textOf(tester, invoiceWho(world.b.invoiceNo)), 'Main device · Sami');
      expect(textOf(tester, invoiceWho(world.c.invoiceNo)), 'B · Sami');
      expect(textOf(tester, invoiceWho(world.e.invoiceNo)), 'B · Mona');
      expect(textOf(tester, invoiceWho(world.f.invoiceNo)), 'B · Mona');
      // A removed device is still told by its letter.
      expect(textOf(tester, invoiceWho(world.g.invoiceNo)), 'C · Tarek');
      // Who voided it, beside who sold it.
      expect(
        textOf(tester, invoiceWho(world.d.invoiceNo)),
        'B · Mona · Voided by Tarek',
      );
      await untilText(
        tester,
        'archive-match-summary',
        (text) => text.contains('7 invoices') && reads(text, '59,000'),
      );

      // The bar: both choices, nothing chosen, no line about a scope.
      expect(there('list-filter-bar-invoices'), isTrue);
      expect(textOf(tester, 'list-filter-device'), en.reportDeviceAll);
      expect(textOf(tester, 'list-filter-user'), en.auditUserFilterAll);
      expect(there('list-scope-note'), isFalse);

      // The devices on offer: the main one, the counter, the removed one.
      await tester.tap(syncKey('list-filter-device'));
      await animated(tester);
      expect(textOf(tester, 'list-filter-device-all'), en.reportDeviceAll);
      expect(textOf(tester, 'list-filter-device-0'), 'Main device');
      expect(textOf(tester, 'list-filter-device-1'), 'B · Counter 2');
      expect(textOf(tester, 'list-filter-device-2'), 'C · Counter 3 (removed)');
      await tester.tap(syncKey('list-filter-device-1'));
      await animated(tester);

      await until(
        tester,
        () => invoicesShown(tester).length == 4,
        what: 'the invoices of device 1',
      );
      expect(
        invoicesShown(tester),
        numbers([world.c, world.d, world.e, world.f]),
      );
      expect(textOf(tester, 'list-filter-device'), 'B · Counter 2');
      await untilText(
        tester,
        'archive-match-summary',
        (text) => text.contains('4 invoices') && reads(text, '32,000'),
      );

      // While a device is chosen a period is not deleted: it would delete
      // the other devices' invoices too.
      await tester.tap(find.byType(PopupMenuButton<void>));
      await animated(tester);
      expect(
        tester.widget<PopupMenuItem<void>>(syncKey('archive-delete-range')).enabled,
        isFalse,
      );
      expect(
        textOf(tester, 'archive-delete-range-why'),
        en.lstDeleteNeedsNoFilter,
      );
      await tester.tapAt(const Offset(5, 5));
      await animated(tester);

      // And the user, with the device.
      await tester.tap(syncKey('list-filter-user'));
      await animated(tester);
      expect(textOf(tester, 'list-filter-user-${world.tarek.id}'), 'Tarek');
      expect(textOf(tester, 'list-filter-user-${world.mona.id}'), 'Mona');
      expect(textOf(tester, 'list-filter-user-${world.sami.id}'), 'Sami');
      await tester.tap(syncKey('list-filter-user-${world.sami.id}'));
      await animated(tester);
      await until(
        tester,
        () => invoicesShown(tester).length == 1,
        what: "Sami's invoices of device 1",
      );
      expect(invoicesShown(tester), numbers([world.c]));
      await untilText(
        tester,
        'archive-match-summary',
        (text) => text.contains('1 invoice') && reads(text, '8,000'),
      );

      // All devices again: Sami's invoices of the shop.
      await choose(tester, 'list-filter-device', 'list-filter-device-all');
      await until(
        tester,
        () => invoicesShown(tester).length == 2,
        what: "Sami's invoices",
      );
      expect(invoicesShown(tester), numbers([world.b, world.c]));
      await untilText(
        tester,
        'archive-match-summary',
        (text) => text.contains('2 invoices') && reads(text, '11,000'),
      );

      // With the list's own filters: the voided ones, of Mona.
      await choose(
        tester,
        'list-filter-user',
        'list-filter-user-${world.mona.id}',
      );
      await tester.tap(syncKey('archive-status-voided'));
      await animated(tester);
      await until(
        tester,
        () => invoicesShown(tester).length == 1,
        what: "Mona's voided invoices",
      );
      expect(invoicesShown(tester), numbers([world.d]));

      // "Clear filters" clears these two as well.
      await tester.tap(find.byType(PopupMenuButton<void>));
      await animated(tester);
      await tester.tap(find.text(en.archiveClearFilters));
      await animated(tester);
      await until(
        tester,
        () => invoicesShown(tester).length == 7,
        what: 'every invoice again',
      );
      expect(textOf(tester, 'list-filter-device'), en.reportDeviceAll);
      expect(textOf(tester, 'list-filter-user'), en.auditUserFilterAll);
      await tester.tap(find.byType(PopupMenuButton<void>));
      await animated(tester);
      expect(
        tester.widget<PopupMenuItem<void>>(syncKey('archive-delete-range')).enabled,
        isTrue,
      );
      expect(there('archive-delete-range-why'), isFalse);
    });

    syncTest('the returns: who took the goods back and where, narrowed by '
        'the same bar', (tester) async {
      await asHub(tester);
      await openArchive(tester, world.tarek);
      await tester.tap(syncKey('archive-status-returns'));
      await animated(tester);
      await until(
        tester,
        () => there('archive-returns-list'),
        what: 'the returns',
      );

      final r1 = 'return-who-${world.r1.returnNo}';
      final r2 = 'return-who-${world.r2.returnNo}';
      // The return says who recorded IT — Sami — not who sold the invoice.
      expect(textOf(tester, r1), 'B · Sami');
      expect(textOf(tester, r2), 'Main device · Tarek');
      await untilText(
        tester,
        'archive-returns-summary',
        (text) => text.contains('2 returns') && reads(text, '16,000'),
      );
      expect(there('list-filter-bar-returns'), isTrue);

      await choose(
        tester,
        'list-filter-user',
        'list-filter-user-${world.sami.id}',
      );
      await until(tester, () => !there(r2), what: "only Sami's returns");
      expect(there(r1), isTrue);
      await untilText(
        tester,
        'archive-returns-summary',
        (text) => text.contains('1 return') && reads(text, '8,000'),
      );

      // Nobody returned anything on the removed device.
      await choose(tester, 'list-filter-user', 'list-filter-user-all');
      await choose(tester, 'list-filter-device', 'list-filter-device-2');
      await until(
        tester,
        () => there('archive-no-returns'),
        what: 'no returns of device 2',
      );
    });

    syncTest('a removed user is still named on her rows and still offered',
        (tester) async {
      await asHub(tester);
      await onDb(tester, () async {
        await world.removeMona();
        return true;
      });
      await openArchive(tester, world.tarek);

      expect(textOf(tester, invoiceWho(world.e.invoiceNo)), 'B · Mona');
      await tester.tap(syncKey('list-filter-user'));
      await animated(tester);
      expect(
        textOf(tester, 'list-filter-user-${world.mona.id}'),
        'Mona (removed)',
      );
      await tester.tap(syncKey('list-filter-user-${world.mona.id}'));
      await animated(tester);
      await until(
        tester,
        () => invoicesShown(tester).length == 3,
        what: "Mona's invoices",
      );
      expect(invoicesShown(tester), numbers([world.d, world.e, world.f]));
      expect(textOf(tester, 'list-filter-user'), 'Mona (removed)');

      // The returns: she recorded none, so their list would not offer her
      // — but she IS chosen: still named on the pill, still in the menu to
      // take off.
      await tester.tap(syncKey('archive-status-returns'));
      await animated(tester);
      await until(
        tester,
        () => there('archive-no-returns'),
        what: 'no returns of Mona',
      );
      await untilText(
        tester,
        'list-filter-user',
        (text) => text == 'Mona (removed)',
      );
      await tester.tap(syncKey('list-filter-user'));
      await animated(tester);
      expect(
        textOf(tester, 'list-filter-user-${world.mona.id}'),
        'Mona (removed)',
      );
      await tester.tap(syncKey('list-filter-user-all'));
      await animated(tester);
      await until(
        tester,
        () => there('archive-returns-list'),
        what: 'every return again',
      );
      // Not chosen any more: not offered here any more.
      await tester.tap(syncKey('list-filter-user'));
      await animated(tester);
      expect(there('list-filter-user-${world.mona.id}'), isFalse);
      expect(there('list-filter-user-${world.sami.id}'), isTrue);
    });

    syncTest('one invoice: recorded by, on which device, voided by',
        (tester) async {
      await asHub(tester);
      await pump(
        tester,
        InvoiceDetailScreen(invoiceId: world.d.id!),
        user: world.tarek,
      );
      await until(tester, () => there('invoice-who'), what: 'the invoice');
      expect(there('scope-refused'), isFalse);
      expect(textOf(tester, 'invoice-who'), 'B · Mona');
      expect(textOf(tester, 'invoice-voided-by'), 'Voided by Tarek');
    });

    syncTest('the expenses: the device and the user on each row; the bar '
        'narrows the list and its totals', (tester) async {
      await asHub(tester);
      await openExpenses(tester, world.tarek);

      expect(textOf(tester, 'expense-who-${world.x1}'), 'Main device · Tarek');
      expect(textOf(tester, 'expense-who-${world.x2}'), 'B · Sami');
      expect(textOf(tester, 'expense-who-${world.x3}'), 'B · Mona');
      await shows(tester, 'expenses-total', '2,200');
      expect(there('list-filter-bar-expenses'), isTrue);
      expect(there('list-scope-note'), isFalse);

      await choose(tester, 'list-filter-device', 'list-filter-device-1');
      await until(
        tester,
        () => !there('expense-row-${world.x1}'),
        what: 'the expenses of device 1',
      );
      expect(there('expense-row-${world.x2}'), isTrue);
      expect(there('expense-row-${world.x3}'), isTrue);
      await shows(tester, 'expenses-total', '1,200');

      await choose(
        tester,
        'list-filter-user',
        'list-filter-user-${world.sami.id}',
      );
      await until(
        tester,
        () => !there('expense-row-${world.x3}'),
        what: "Sami's expenses of device 1",
      );
      expect(there('expense-row-${world.x2}'), isTrue);
      await shows(tester, 'expenses-total', '500');

      // The main device, Sami: nothing.
      await choose(tester, 'list-filter-device', 'list-filter-device-0');
      await until(tester, () => there('expenses-empty'), what: 'no expenses');

      // Everybody on the main device: the one paid from the drawer.
      await choose(tester, 'list-filter-user', 'list-filter-user-all');
      await until(
        tester,
        () => there('expense-row-${world.x1}'),
        what: 'the expenses of the main device',
      );
      await shows(tester, 'expenses-total', '1,000');
      await shows(tester, 'expenses-drawer-total', '1,000');
    });

    syncTest("a customer's account: the entries say who and where; the "
        'bar narrows the LIST, the balance stays whole', (tester) async {
      await asHub(tester);
      final debtB = await debtOf(tester, world.b.id!);
      final debtG = await debtOf(tester, world.g.id!);
      final payment = world.payment.id;
      final manual = world.manual.id;
      await openAccount(tester, world.tarek);
      await until(
        tester,
        () => there('ledger-entry-$payment'),
        what: 'the ledger',
      );

      expect(textOf(tester, 'ledger-who-$debtB'), 'Main device · Sami');
      expect(textOf(tester, 'ledger-who-$payment'), 'B · Mona');
      expect(textOf(tester, 'ledger-who-$debtG'), 'C · Tarek');
      expect(textOf(tester, 'ledger-who-$manual'), 'Main device · Tarek');
      expect(there('list-filter-bar-payments'), isTrue);
      expect(there('ledger-balance-note'), isFalse);

      await choose(
        tester,
        'list-filter-user',
        'list-filter-user-${world.mona.id}',
      );
      await until(
        tester,
        () => !there('ledger-entry-$debtB'),
        what: "Mona's entries",
      );
      expect(there('ledger-entry-$payment'), isTrue);
      expect(there('ledger-entry-$debtG'), isFalse);
      expect(there('ledger-entry-$manual'), isFalse);
      // The balance is the customer's, not the list's …
      expect(reads(textOf(tester, 'account-balance'), '9,500'), isTrue);
      expect(textOf(tester, 'ledger-balance-note'), en.lstLedgerBalanceNote);
      // … and so is the balance beside the entry: 3,000 owed, 2,000 paid.
      expect(reads(textOf(tester, 'ledger-entry-$payment'), '1,000'), isTrue);

      await choose(tester, 'list-filter-user', 'list-filter-user-all');
      await choose(tester, 'list-filter-device', 'list-filter-device-2');
      await until(
        tester,
        () => !there('ledger-entry-$payment'),
        what: 'the entries of device 2',
      );
      expect(there('ledger-entry-$debtG'), isTrue);
      expect(reads(textOf(tester, 'account-balance'), '9,500'), isTrue);

      // One entry, opened: who and where in full.
      await tester.tap(syncKey('ledger-entry-$debtG'));
      await animated(tester);
      expect(textOf(tester, 'entry-user'), contains('Tarek'));
      expect(
        textOf(tester, 'entry-device'),
        contains('C · Counter 3 (removed)'),
      );
    });

    syncTest("a customer's page: each invoice says who and where",
        (tester) async {
      await asHub(tester);
      await pump(
        tester,
        CustomerDetailScreen(customerId: world.shop.ahmad),
        user: world.tarek,
      );
      await until(
        tester,
        () => there('customer-invoice-${world.g.invoiceNo}'),
        what: "Ahmad's invoices",
      );
      expect(there('customer-history-scope-note'), isFalse);
      expect(
        textOf(tester, 'customer-invoice-${world.b.invoiceNo}'),
        contains('Main device · Sami'),
      );
      expect(
        textOf(tester, 'customer-invoice-${world.g.invoiceNo}'),
        contains('C · Tarek'),
      );
    });

    syncTest('the categories and the monthly list open at once for the Owner',
        (tester) async {
      await asHub(tester);
      await openExpenses(tester, world.tarek);
      await tester.tap(syncKey('expenses-menu'));
      await animated(tester);
      await tester.tap(syncKey('expenses-menu-categories'));
      await animated(tester);
      expect(overrideDialog, findsNothing);
      expect(find.byType(ExpenseCategoriesScreen), findsOneWidget);
    });
  });

  group('a counter', () {
    syncTest('the users to choose from, no devices; the rows still say '
        'where', (tester) async {
      await asCounter(tester);
      await openArchive(tester, world.tarek);

      expect(invoicesShown(tester), hasLength(7));
      expect(there('list-filter-user'), isTrue);
      expect(there('list-filter-device'), isFalse);
      expect(there('list-scope-note'), isFalse);
      expect(textOf(tester, invoiceWho(world.c.invoiceNo)), 'B · Sami');
      expect(textOf(tester, invoiceWho(world.a.invoiceNo)), 'Main device · Tarek');

      await choose(
        tester,
        'list-filter-user',
        'list-filter-user-${world.sami.id}',
      );
      await until(
        tester,
        () => invoicesShown(tester).length == 2,
        what: "Sami's invoices",
      );
      expect(invoicesShown(tester), numbers([world.b, world.c]));
    });

    syncTest('"only this device" lists the counter\'s own rows, says so, '
        'and refuses another device\'s invoice in plain words',
        (tester) async {
      await onDb(tester, () async {
        await world.setRole(
          RolePreset.manager,
          scopes: {
            for (final area in ScopeArea.values) area: DataScope.device,
          },
          // (With it — app 1.4.6 — a single invoice of another device opens:
          // payments_list_test.dart.)
          without: {Permission.correctOthers},
        );
        return true;
      });
      await asCounter(tester);
      await openArchive(tester, world.mona);

      expect(
        invoicesShown(tester),
        numbers([world.c, world.d, world.e, world.f]),
      );
      expect(textOf(tester, 'list-scope-note'), en.prmScopeNoteDevice);
      expect(there('list-filter-device'), isFalse);
      // The users of this device can still be told apart.
      expect(there('list-filter-user'), isTrue);
      await unpumpNow(tester);

      // An invoice of the main device, come at sideways.
      await pump(
        tester,
        InvoiceDetailScreen(invoiceId: world.a.id!),
        user: world.mona,
      );
      await until(tester, () => there('scope-refused'), what: 'the refusal');
      expect(textOf(tester, 'scope-refused'), en.lstRefusedInvoiceDevice);
      expect(there('invoice-who'), isFalse);
      expect(there('archive-delete-invoice'), isFalse);
      await unpumpNow(tester);

      // One of this device's, sold by somebody else: hers to open.
      await pump(
        tester,
        InvoiceDetailScreen(invoiceId: world.c.id!),
        user: world.mona,
      );
      await until(tester, () => there('invoice-who'), what: 'the invoice');
      expect(there('scope-refused'), isFalse);
      expect(textOf(tester, 'invoice-who'), 'B · Sami');
    });
  });

  group('a user who sees only what they recorded (Sami, a Cashier)', () {
    /// The Cashier as the app makes it — every list "own" — with the pages
    /// of this test opened to it.
    Future<void> letSamiIn(WidgetTester tester) => onDb(tester, () async {
          await world.setRole(
            RolePreset.cashier,
            add: {
              Permission.expenses,
              Permission.viewDebts,
              Permission.debtPayments,
            },
          );
          return true;
        });

    syncTest('the invoices and the returns: only theirs, the line that says '
        'so, nothing to choose', (tester) async {
      await asHub(tester);
      await openArchive(tester, world.sami);

      expect(invoicesShown(tester), numbers([world.b, world.c]));
      expect(textOf(tester, 'list-scope-note'), en.prmScopeNoteOwn);
      expect(there('list-filter-device'), isFalse);
      expect(there('list-filter-user'), isFalse);
      expect(there('list-filter-bar-invoices'), isFalse);
      await untilText(
        tester,
        'archive-match-summary',
        (text) => text.contains('2 invoices') && reads(text, '11,000'),
      );

      // A period is not deleted by somebody who is shown a part of it.
      await tester.tap(find.byType(PopupMenuButton<void>));
      await animated(tester);
      expect(
        tester.widget<PopupMenuItem<void>>(syncKey('archive-delete-range')).enabled,
        isFalse,
      );
      expect(textOf(tester, 'archive-delete-range-why'), en.prmScopeNoteOwn);
      await tester.tapAt(const Offset(5, 5));
      await animated(tester);

      await tester.tap(syncKey('archive-status-returns'));
      await animated(tester);
      await until(
        tester,
        () => there('archive-returns-list'),
        what: 'the returns',
      );
      expect(there('return-who-${world.r1.returnNo}'), isTrue);
      expect(there('return-who-${world.r2.returnNo}'), isFalse);
      expect(textOf(tester, 'list-scope-note'), en.prmScopeNoteOwn);
      await untilText(
        tester,
        'archive-returns-summary',
        (text) => text.contains('1 return') && reads(text, '8,000'),
      );
    });

    syncTest("somebody else's invoice, return or payment is refused in "
        'plain words; their own opens', (tester) async {
      await letSamiIn(tester);
      await asHub(tester);

      await pump(
        tester,
        InvoiceDetailScreen(invoiceId: world.a.id!),
        user: world.sami,
      );
      await until(tester, () => there('scope-refused'), what: 'the refusal');
      expect(textOf(tester, 'scope-refused'), en.lstRefusedInvoiceOwn);
      // Nothing of the invoice, and nothing to do with it.
      expect(there('invoice-who'), isFalse);
      expect(there('invoice-void'), isFalse);
      expect(there('invoice-return'), isFalse);
      expect(there('archive-delete-invoice'), isFalse);
      await unpumpNow(tester);

      await pump(
        tester,
        InvoiceDetailScreen(invoiceId: world.c.id!),
        user: world.sami,
      );
      await until(tester, () => there('invoice-who'), what: 'his invoice');
      expect(there('scope-refused'), isFalse);
      await unpumpNow(tester);

      await pump(
        tester,
        ReturnScreen(returnId: world.r2.id),
        user: world.sami,
      );
      await until(tester, () => there('scope-refused'), what: 'the refusal');
      expect(textOf(tester, 'scope-refused'), en.lstRefusedReturnOwn);
      expect(there('return-who'), isFalse);
      await unpumpNow(tester);

      await pump(
        tester,
        ReturnScreen(returnId: world.r1.id),
        user: world.sami,
      );
      await until(tester, () => there('return-who'), what: 'his return');
      expect(there('scope-refused'), isFalse);
      expect(textOf(tester, 'return-who'), 'B · Sami');
      await unpumpNow(tester);

      await pump(
        tester,
        ReceiptScreen(entryId: world.payment.id),
        user: world.sami,
      );
      await until(tester, () => there('scope-refused'), what: 'the refusal');
      expect(textOf(tester, 'scope-refused'), en.lstRefusedReceiptOwn);
    });

    syncTest('the Owner is refused nothing', (tester) async {
      await asHub(tester);
      for (final page in [
        ReturnScreen(returnId: world.r1.id),
        ReceiptScreen(entryId: world.payment.id),
      ]) {
        await pump(tester, page, user: world.tarek);
        await settle(tester, 30);
        expect(there('scope-refused'), isFalse, reason: '$page');
        await unpumpNow(tester);
      }
    });

    syncTest('the expenses: only theirs, in the list and in the totals',
        (tester) async {
      await letSamiIn(tester);
      await asHub(tester);
      await openExpenses(tester, world.sami);

      expect(there('expense-row-${world.x2}'), isTrue);
      expect(there('expense-row-${world.x1}'), isFalse);
      expect(there('expense-row-${world.x3}'), isFalse);
      await shows(tester, 'expenses-total', '500');
      expect(textOf(tester, 'list-scope-note'), en.prmScopeNoteOwn);
      expect(there('list-filter-device'), isFalse);
      expect(there('list-filter-user'), isFalse);
    });

    syncTest('the categories and the monthly list ask for a manager',
        (tester) async {
      await letSamiIn(tester);
      await asHub(tester);
      await openExpenses(tester, world.sami);

      for (final entry in ['expenses-menu-categories', 'expenses-menu-recurring']) {
        await tester.tap(syncKey('expenses-menu'));
        await animated(tester);
        await tester.tap(syncKey(entry));
        await animated(tester);
        expect(overrideDialog, findsOneWidget, reason: entry);
        expect(find.byType(ExpenseCategoriesScreen), findsNothing);
        expect(find.byType(RecurringExpensesScreen), findsNothing);
        await cancelOverride(tester);
        expect(find.byType(ExpenseCategoriesScreen), findsNothing);
        expect(find.byType(RecurringExpensesScreen), findsNothing);
      }
    });

    syncTest("a customer's account: the list is theirs, the balance is the "
        "customer's", (tester) async {
      await letSamiIn(tester);
      await asHub(tester);
      final debtB = await debtOf(tester, world.b.id!);
      final debtG = await debtOf(tester, world.g.id!);
      await openAccount(tester, world.sami);
      await until(
        tester,
        () => there('ledger-entry-$debtB'),
        what: 'the ledger',
      );

      expect(there('ledger-entry-${world.payment.id}'), isFalse);
      expect(there('ledger-entry-$debtG'), isFalse);
      expect(there('ledger-entry-${world.manual.id}'), isFalse);
      expect(reads(textOf(tester, 'account-balance'), '9,500'), isTrue);
      expect(textOf(tester, 'list-scope-note'), en.prmScopeNoteOwn);
      expect(textOf(tester, 'ledger-balance-note'), en.lstLedgerBalanceNote);
      expect(there('list-filter-user'), isFalse);
      expect(there('list-filter-device'), isFalse);
    });

    syncTest("a customer's page: their own sales to the customer, and the "
        'line that says so', (tester) async {
      await asHub(tester);
      await pump(
        tester,
        CustomerDetailScreen(customerId: world.shop.ahmad),
        user: world.sami,
      );
      await until(
        tester,
        () => there('customer-invoice-${world.b.invoiceNo}'),
        what: "Sami's invoices of Ahmad",
      );
      expect(there('customer-invoice-${world.g.invoiceNo}'), isFalse);
      expect(
        textOf(tester, 'customer-history-scope-note'),
        en.prmScopeNoteOwn,
      );
    });
  });

  group('"only this device" on the main device, and on a device on its own',
      () {
    Future<void> monaSeesHerDevice(WidgetTester tester) =>
        onDb(tester, () async {
          await world.setRole(
            RolePreset.manager,
            scopes: {
              for (final area in ScopeArea.values) area: DataScope.device,
            },
          );
          return true;
        });

    syncTest('the main device: its own rows, the line, the users to choose',
        (tester) async {
      await monaSeesHerDevice(tester);
      await asHub(tester);
      await openArchive(tester, world.mona);

      expect(invoicesShown(tester), numbers([world.a, world.b]));
      expect(textOf(tester, 'list-scope-note'), en.prmScopeNoteDevice);
      expect(there('list-filter-device'), isFalse);
      expect(there('list-filter-user'), isTrue);
      await untilText(
        tester,
        'archive-match-summary',
        (text) => text.contains('2 invoices') && reads(text, '19,000'),
      );
    });

    syncTest('a device on its own has nobody else\'s rows to leave out: '
        'everything, and no line', (tester) async {
      await monaSeesHerDevice(tester);
      await openArchive(tester, world.mona);

      expect(invoicesShown(tester), hasLength(7));
      expect(there('list-scope-note'), isFalse);
      expect(there('list-filter-device'), isFalse);
      // A shop with users on one device: the user, and no device.
      expect(there('list-filter-user'), isTrue);
      expect(textOf(tester, invoiceWho(world.c.invoiceNo)), 'Sami');
    });
  });

  group('one device, no users: nothing of this is on the screen', () {
    late TestShop alone;

    setUp(() async {
      // Another shop altogether: the one with users is put away first.
      await world.close();
      worldOpen = false;
      alone = await TestShop.open();
    });
    tearDown(() => alone.close());

    Future<void> pumpAlone(WidgetTester tester, Widget home) async {
      final session =
          await onDb(tester, () => UserSession.load(alone.db));
      expect(session.multiUser, isFalse);
      await pumpSync(
        tester,
        alone.database,
        home,
        clock: () => evening,
        overrides: [
          state.override,
          userSessionProvider.overrideWith(() => UserSessionNotifier(session)),
        ],
      );
    }

    void nothingExtra(String where) {
      for (final key in [
        'list-filter-device',
        'list-filter-user',
        'list-scope-note',
        'ledger-balance-note',
        'customer-history-scope-note',
        'scope-refused',
        for (final area in ScopeArea.values) 'list-filter-bar-${area.name}',
      ]) {
        expect(there(key), isFalse, reason: '$key on $where');
      }
      expect(
        find.byWidgetPredicate((widget) {
          final key = widget.key;
          if (key is! ValueKey<String>) return false;
          final name = key.value;
          return name.startsWith('archive-who-') ||
              name.startsWith('return-who') ||
              name.startsWith('expense-who-') ||
              name.startsWith('ledger-who-') ||
              name == 'invoice-who' ||
              name == 'invoice-voided-by' ||
              name == 'entry-user' ||
              name == 'entry-device';
        }),
        findsNothing,
        reason: where,
      );
    }

    syncTest('the invoices, the returns, one invoice', (tester) async {
      final ids = await onDb(tester, () async {
        final sold = await alone.sell(
          [alone.sugar(qty: 2000)],
          at: WhoWhereShop.at(10),
        );
        final voided =
            await alone.sell([alone.tea()], at: WhoWhereShop.at(11));
        await alone.corrections.voidInvoice(
          voided.id!,
          reason: 'wrong item',
          now: WhoWhereShop.at(11, 30),
        );
        return (sold.id!, sold.invoiceNo, voided.id!);
      });
      final (soldId, soldNo, voidedId) = ids;

      await pumpAlone(tester, const ArchiveScreen());
      await until(tester, () => there('archive-list'), what: 'the invoices');
      expect(there(invoiceRow(soldNo)), isTrue);
      nothingExtra('the invoices');
      // A period can be deleted as always.
      await tester.tap(find.byType(PopupMenuButton<void>));
      await animated(tester);
      expect(
        tester.widget<PopupMenuItem<void>>(syncKey('archive-delete-range')).enabled,
        isTrue,
      );
      await tester.tapAt(const Offset(5, 5));
      await animated(tester);
      await tester.tap(syncKey('archive-status-returns'));
      await animated(tester);
      nothingExtra('the returns');
      await unpumpNow(tester);

      for (final id in [soldId, voidedId]) {
        await pumpAlone(tester, InvoiceDetailScreen(invoiceId: id));
        // (Its delete button is there once the invoice is.)
        await until(
          tester,
          () => there('archive-delete-invoice'),
          what: 'the invoice',
        );
        await settle(tester, 6);
        nothingExtra('one invoice');
        await unpumpNow(tester);
      }
    });

    syncTest('the expenses, the categories, a customer\'s account',
        (tester) async {
      final debtId = await onDb(tester, () async {
        await alone.sell(
          [alone.tea()],
          customer: true,
          paid: 0,
          at: WhoWhereShop.at(11),
        );
        return (await alone.db.query('debt_transactions', columns: ['id']))
            .single['id']! as int;
      });

      await pumpAlone(tester, const ExpensesScreen());
      await until(tester, () => there('expenses-list'), what: 'the expenses');
      nothingExtra('the expenses');
      // Nobody is asked anything.
      await tester.tap(syncKey('expenses-menu'));
      await animated(tester);
      await tester.tap(syncKey('expenses-menu-categories'));
      await animated(tester);
      expect(overrideDialog, findsNothing);
      expect(find.byType(ExpenseCategoriesScreen), findsOneWidget);
      await unpumpNow(tester);

      await pumpAlone(
        tester,
        CustomerDetailScreen(
          customerId: alone.ahmad,
          initialTab: CustomerTab.account,
        ),
      );
      await until(
        tester,
        () => there('ledger-entry-$debtId'),
        what: 'the ledger',
      );
      nothingExtra("a customer's account");
      await tester.tap(syncKey('ledger-entry-$debtId'));
      await animated(tester);
      nothingExtra('one entry');
    });
  });

  group('on the smallest phone (360×640, font 1.3, the real fonts)', () {
    const phone = Size(360, 640);
    const longSecond = 'الكاشير الثاني عند الباب الخلفي';
    const longThird = 'Counter by the back door, upstairs';

    Finder vertical() => find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        );

    Future<void> scrollThrough(WidgetTester tester, String what) async {
      if (vertical().evaluate().isEmpty) return;
      final list = vertical().first;
      for (var i = 0; i < 60; i++) {
        final position = tester.state<ScrollableState>(list).position;
        if (position.pixels >= position.maxScrollExtent) break;
        await tester.drag(list, const Offset(0, -160));
        await settle(tester, 4);
        expect(
          tester.takeException(),
          isNull,
          reason: '$what after $i drags',
        );
      }
    }

    /// The bar is on the screen from edge to edge, both pills inside it.
    void barFits(WidgetTester tester, ScopeArea area, String what) {
      final bar = tester.getRect(syncKey('list-filter-bar-${area.name}'));
      expect(bar.left, greaterThanOrEqualTo(0), reason: what);
      expect(bar.right, lessThanOrEqualTo(phone.width), reason: what);
      for (final pill in ['list-filter-device', 'list-filter-user']) {
        final rect = tester.getRect(syncKey(pill));
        expect(rect.left, greaterThanOrEqualTo(-0.5), reason: '$pill, $what');
        expect(
          rect.right,
          lessThanOrEqualTo(phone.width + 0.5),
          reason: '$pill, $what',
        );
        expect(rect.height, greaterThanOrEqualTo(48), reason: '$pill, $what');
      }
    }

    /// A long name for everybody: the rows and the pills have to cut it.
    Future<void> longNames(WidgetTester tester) => onDb(tester, () async {
          await world.db.update(
            'users',
            {'name': 'عبد الرحمن عبد اللطيف الحسيني'},
            where: 'id = ?',
            whereArgs: [world.mona.id],
          );
          await world.db.update(
            'users',
            {'name': 'Muhammed Abdurrahman Kahramanoğlu'},
            where: 'id = ?',
            whereArgs: [world.sami.id],
          );
          return true;
        });

    for (final locale in ['ar', 'en', 'tr']) {
      syncTest('the invoices and the returns, the bar and the rows ($locale)',
          (tester) async {
        await longNames(tester);
        await asHub(tester, second: longSecond, third: longThird);
        await pump(
          tester,
          const ArchiveScreen(),
          user: world.tarek,
          locale: locale,
          size: phone,
          textScale: 1.3,
          realTheme: true,
        );
        await until(tester, () => there('archive-list'), what: 'the invoices');
        await settle(tester, 6);
        expect(tester.takeException(), isNull, reason: 'the invoices, $locale');
        barFits(tester, ScopeArea.invoices, 'the invoices, $locale');

        // The longest choices, chosen: the pills still fit.
        await choose(tester, 'list-filter-device', 'list-filter-device-2');
        expect(tester.takeException(), isNull, reason: 'device menu, $locale');
        await choose(tester, 'list-filter-device', 'list-filter-device-1');
        await choose(
          tester,
          'list-filter-user',
          'list-filter-user-${world.mona.id}',
        );
        expect(tester.takeException(), isNull, reason: 'user menu, $locale');
        await settle(tester, 20);
        barFits(tester, ScopeArea.invoices, 'the invoices narrowed, $locale');
        // The voided invoice's row is the longest line there is.
        expect(there(invoiceWho(world.d.invoiceNo)), isTrue);
        await scrollThrough(tester, 'the invoices ($locale)');
        expect(tester.takeException(), isNull, reason: 'narrowed, $locale');

        await choose(tester, 'list-filter-user', 'list-filter-user-all');
        await tester.tap(syncKey('archive-status-returns'));
        await animated(tester);
        await until(
          tester,
          () => there('archive-returns-list'),
          what: 'the returns',
        );
        expect(tester.takeException(), isNull, reason: 'the returns, $locale');
        barFits(tester, ScopeArea.returns, 'the returns, $locale');
        await scrollThrough(tester, 'the returns ($locale)');
      });

      syncTest('the expenses ($locale)', (tester) async {
        await longNames(tester);
        await asHub(tester, second: longSecond, third: longThird);
        await pump(
          tester,
          const ExpensesScreen(),
          user: world.tarek,
          locale: locale,
          size: phone,
          textScale: 1.3,
          realTheme: true,
        );
        await until(tester, () => there('expenses-list'), what: 'the expenses');
        await settle(tester, 6);
        expect(tester.takeException(), isNull, reason: 'the expenses, $locale');
        barFits(tester, ScopeArea.expenses, 'the expenses, $locale');
        await choose(tester, 'list-filter-device', 'list-filter-device-1');
        await choose(
          tester,
          'list-filter-user',
          'list-filter-user-${world.mona.id}',
        );
        await settle(tester, 20);
        expect(tester.takeException(), isNull, reason: 'narrowed, $locale');
        barFits(tester, ScopeArea.expenses, 'the expenses narrowed, $locale');
        await scrollThrough(tester, 'the expenses ($locale)');
      });

      syncTest("a customer's account ($locale)", (tester) async {
        await longNames(tester);
        await asHub(tester, second: longSecond, third: longThird);
        await pump(
          tester,
          CustomerDetailScreen(
            customerId: world.shop.ahmad,
            initialTab: CustomerTab.account,
          ),
          user: world.tarek,
          locale: locale,
          size: phone,
          textScale: 1.3,
          realTheme: true,
        );
        await until(
          tester,
          () => there('account-balance'),
          what: 'the account',
        );
        await settle(tester, 6);
        expect(tester.takeException(), isNull, reason: 'the account, $locale');
        await scrollThrough(tester, 'the account ($locale)');
        barFits(tester, ScopeArea.payments, 'the account, $locale');
        await choose(
          tester,
          'list-filter-user',
          'list-filter-user-${world.mona.id}',
        );
        await settle(tester, 20);
        expect(tester.takeException(), isNull, reason: 'narrowed, $locale');
        expect(there('ledger-balance-note'), isTrue);
        barFits(tester, ScopeArea.payments, 'the account narrowed, $locale');
      });

      syncTest('the lines of a user who sees only their own, and a refusal '
          '($locale)', (tester) async {
        await onDb(tester, () async {
          await world.setRole(
            RolePreset.cashier,
            add: {Permission.expenses, Permission.viewDebts},
          );
          return true;
        });
        await asHub(tester, second: longSecond, third: longThird);
        for (final (page, loaded) in <(Widget, String)>[
          (const ArchiveScreen(), 'archive-list'),
          (const ExpensesScreen(), 'expenses-list'),
          (
            CustomerDetailScreen(
              customerId: world.shop.ahmad,
              initialTab: CustomerTab.account,
            ),
            'account-balance',
          ),
          (InvoiceDetailScreen(invoiceId: world.a.id!), 'scope-refused'),
        ]) {
          await pump(
            tester,
            page,
            user: world.sami,
            locale: locale,
            size: phone,
            textScale: 1.3,
            realTheme: true,
          );
          await until(tester, () => there(loaded), what: '$loaded, $locale');
          await settle(tester, 6);
          expect(tester.takeException(), isNull, reason: '$loaded, $locale');
          await scrollThrough(tester, '$loaded ($locale)');
          if (loaded != 'scope-refused') {
            final note = tester.getRect(
              find.byKey(
                const ValueKey('list-scope-note'),
                skipOffstage: false,
              ),
            );
            expect(note.left, greaterThanOrEqualTo(0), reason: loaded);
            expect(note.right, lessThanOrEqualTo(phone.width), reason: loaded);
          }
          await unpumpNow(tester);
        }
      });
    }
  });
}

/// Takes the app off the screen in the middle of a test (the session's idle
/// timer goes with it), so the next page starts from nothing.
Future<void> unpumpNow(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}
