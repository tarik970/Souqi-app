import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/licensing/license_status.dart';
import 'package:souqi/core/sync/sync_keys.dart';
import 'package:souqi/core/widgets/sideways.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/domain/models/activity.dart';
import 'package:souqi/domain/models/expense.dart' show ExpenseDraft;
import 'package:souqi/domain/models/hub_absence.dart';
import 'package:souqi/domain/models/permission.dart' show DataScope, ScopeArea;
import 'package:souqi/domain/models/shift.dart' show ShiftCount;
import 'package:souqi/domain/models/voucher.dart' show AuditAction, AuditEntry;
import 'package:souqi/features/activity/activity_alerts_screen.dart';
import 'package:souqi/features/activity/activity_details_screen.dart';
import 'package:souqi/features/activity/activity_filter_screen.dart';
import 'package:souqi/features/archive/archive_screen.dart';
import 'package:souqi/features/backup/backup_providers.dart';
import 'package:souqi/features/customers/customer_detail_screen.dart';
import 'package:souqi/features/debts/payments_screen.dart';
import 'package:souqi/features/expenses/expenses_screen.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/hub_absence/hub_absence_gate.dart';
import 'package:souqi/features/invoice/printer_diagnostics_screen.dart';
import 'package:souqi/features/license/license_gate.dart';
import 'package:souqi/features/price_check/price_check_screen.dart';
import 'package:souqi/features/sale/sale_invoice_screen.dart';
import 'package:souqi/features/security/admin_lock.dart';
import 'package:souqi/features/security/audit_log_screen.dart';
import 'package:souqi/features/security/audit_providers.dart';
import 'package:souqi/features/shifts/shift_detail_screen.dart';
import 'package:souqi/features/shifts/shift_list_screen.dart';
import 'package:souqi/features/shifts/shift_z_report_screen.dart';
import 'package:souqi/features/startup/startup_failure_app.dart';
import 'package:souqi/features/sync/connection_check_screen.dart';
import 'package:souqi/features/sync/review_list_screen.dart';
import 'package:souqi/features/sync/sync_providers.dart';
import 'package:souqi/features/users/roles_screen.dart';
import 'package:souqi/features/users/user_lock.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:souqi/features/vouchers/card_stock_screen.dart';
import 'package:souqi/features/vouchers/code_lookup_screen.dart';
import 'package:souqi/features/vouchers/expired_codes_screen.dart';
import 'package:souqi/features/vouchers/product_stock_screen.dart';

import '../../core/sync/fake_sync_platform.dart';
import '../../data/db_test_utils.dart';
import '../../data/device_reports_kit.dart' show DeviceStage;
import '../activity/activity_seed.dart';
import '../hub_only_test_kit.dart' show As, become;
import '../invoice_test_utils.dart' show sypInvoice;
import '../sync_test_kit.dart' show admit, makeClient, makeHub, pairRequest;
import '../users/users_test_kit.dart' show seedOwner, seedUser;
import 'landscape_kit.dart';
import 'landscape_seed.dart';

/// A PHONE HELD SIDEWAYS (app 1.4.5): the screens that are not reached from
/// a tile of the home screen in one tap — the paper after a sale, the card
/// codes, the logs, the screens of several devices, and the ones that stand
/// in front of the app (who is selling, a locked page, no license, the main
/// device not seen, the app could not start). What is looked at is in
/// landscape_kit.dart.
void main() {
  setUpAll(setUpSideways);

  /// The phone behind the screens of several devices: nothing on the
  /// network.
  List<Override> noNetwork(AppDatabase _) => [
        syncPlatformProvider.overrideWithValue(FakeSyncPlatform()),
        syncKeyStoreProvider.overrideWithValue(MemorySyncKeyStore()),
        appVersionProvider.overrideWithValue(() async => '1.4.5+13'),
      ];

  /// Who is signed in, read the way the app reads it on start.
  late UserSession session;
  List<Override> signedOut(AppDatabase _) => [
        userSessionProvider.overrideWith(() => UserSessionNotifier(session)),
      ];

  /// THE LISTS THAT SAY WHO AND WHERE (agent `lists`): the main device of a
  /// shop with users and a counter, the Owner signed in — so the invoices,
  /// the expenses and a customer's account carry their bar ("All devices",
  /// "All users") and each row its line ("Main device · name"). The names
  /// are as long as real ones get.
  Future<void> whoAndWhere(AppDatabase database) async {
    final owner = await seedOwner(database, name: 'عبد الرحمن عبد اللطيف');
    await seedUser(database, 'Muhammed Abdurrahman Kahramanoğlu');
    // Signed in before the rows are written: each one carries who recorded
    // it, as in the app.
    await SyncRepository(database.db).setCurrentUser(owner.id);
    await busyShop(database);
    final expenses = ExpenseRepository(database.db);
    final categories = await expenses.categories();
    for (var i = 0; i < 6; i++) {
      await expenses.add(
        ExpenseDraft(
          categoryId: categories[i % categories.length].id!,
          amountMinor: 125000000 + i,
          currencyCode: 'SYP',
          spentAt: DateTime.now().subtract(Duration(minutes: i)),
          note: i.isEven
              ? 'paid to the landlord, the receipt is in the drawer'
              : null,
          fromDrawer: i == 0,
        ),
      );
    }
    await makeHub(database);
    await admit(
      database,
      pairRequest(name: 'Counter by the back door, upstairs'),
    );
    become(As.hub);
    session = await UserSession.load(database.db, keepUserId: owner.id);
  }

  List<Override> signedInOnTheMainDevice(AppDatabase database) =>
      [...noNetwork(database), ...signedOut(database)];

  /// THE SHIFTS OF SEVERAL DEVICES (agent `shifts`): the same shop, with a
  /// shift that was closed short, the Owner's open shift on the main device
  /// and a seller's open shift on the counter — so the shifts list carries
  /// its bar, the home card its line "Other open shifts" and the Z report
  /// something to add up, in two currencies.
  Future<void> shiftsOfTheShop(AppDatabase database) async {
    final owner = await seedOwner(database, name: 'عبد الرحمن عبد اللطيف');
    final seller =
        await seedUser(database, 'Muhammed Abdurrahman Kahramanoğlu');
    final local = SyncRepository(database.db);
    final shifts = ShiftRepository(database.db);
    await local.setCurrentUser(owner.id);
    await busyShop(database);
    final first = await shifts.open(openingMinor: {'SYP': 100000});
    await shifts.close(
      first.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 90000)],
    );
    await DeviceStage(database.db).as(1, () async {
      await local.setCurrentUser(seller.id);
      await shifts.open(openingMinor: {'SYP': 50000});
    });
    await local.setCurrentUser(owner.id);
    await shifts.open(openingMinor: {'SYP': 250000, 'USD': 2000});
    await makeHub(database);
    await admit(
      database,
      pairRequest(name: 'Counter by the back door, upstairs'),
    );
    become(As.hub);
    session = await UserSession.load(database.db, keepUserId: owner.id);
  }

  const withShifts = [...Feature.wholesale, Feature.profit, Feature.shifts];

  sidewaysScreens([
    SidewaysScreen(
      'the invoice after a sale',
      seed: busyShop,
      build: () => SaleInvoiceScreen(
        invoice: sypInvoice(lines: 6, customerPhone: '0944 123 456'),
      ),
    ),
    SidewaysScreen(
      'printer check',
      seed: busyShop,
      build: () => const PrinterDiagnosticsScreen(),
    ),
    SidewaysScreen(
      'activity log',
      seed: (database) async {
        await busyShop(database);
        await busyActivityLog(database);
      },
      build: () => const AuditLogScreen(),
    ),
    SidewaysScreen(
      'activity log: the filters',
      seed: busyShop,
      build: () => const ActivityFilterScreen(
        filter: ActivityFilter(kind: ActivityKind.voids, minAmount: 5000),
        reader: ActivityReader.everything,
      ),
    ),
    SidewaysScreen(
      'activity log: one line in full',
      seed: busyShop,
      build: () => ActivityDetailsScreen(
        entry: AuditEntry(
          id: 1,
          createdAt: DateTime.utc(2026, 11, 25, 12),
          action: AuditAction.priceChange.db,
          productName: 'Zeytinyağlı doğal sabun, hediyelik kutuda',
          details: const {
            'from': 123456789,
            'to': 987654321,
            'currency': 'SYP',
          },
        ),
      ),
    ),
    SidewaysScreen(
      'the alerts',
      seed: (database) async {
        await busyShop(database);
        await busyActivityLog(database);
      },
      build: () => const ActivityAlertsScreen(),
    ),
    SidewaysScreen(
      'the limits of the alerts',
      seed: busyShop,
      build: () => const ActivityAlertSettingsScreen(),
    ),
    SidewaysScreen(
      'card stock',
      seed: busyShop,
      build: () => const CardStockScreen(),
    ),
    SidewaysScreen(
      'the stock of one card',
      seed: busyShop,
      // Product 13 of [busyShop]: "Card 5000".
      build: () => const ProductStockScreen(productId: 13),
    ),
    SidewaysScreen(
      'find a card code',
      seed: busyShop,
      build: () => const CodeLookupScreen(),
    ),
    SidewaysScreen(
      'expired card codes',
      seed: busyShop,
      build: () => const ExpiredCodesScreen(),
    ),
    SidewaysScreen(
      'price checker for the counter',
      seed: busyShop,
      build: () => const PriceCheckerScreen(),
    ),
    SidewaysScreen(
      'to review, on the main device',
      seed: (database) async {
        await busyShop(database);
        await makeHub(database);
        await admit(database, pairRequest());
        become(As.hub);
      },
      overrides: noNetwork,
      build: () => const ReviewListScreen(),
    ),
    SidewaysScreen(
      'invoices, who and where: the main device of a shop with users',
      seed: whoAndWhere,
      overrides: signedInOnTheMainDevice,
      build: () => const ArchiveScreen(),
      ready: (tester) async {
        expect(
          find.byKey(const ValueKey('list-filter-device')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('list-filter-user')), findsOneWidget);
      },
    ),
    SidewaysScreen(
      'expenses, who and where: the main device of a shop with users',
      seed: whoAndWhere,
      overrides: signedInOnTheMainDevice,
      build: () => const ExpensesScreen(),
      ready: (tester) async {
        expect(
          find.byKey(const ValueKey('list-filter-bar-expenses')),
          findsOneWidget,
        );
      },
    ),
    SidewaysScreen(
      "a customer's account, who and where: the main device of a shop with "
      'users',
      seed: whoAndWhere,
      overrides: signedInOnTheMainDevice,
      // Customer 1 of [busyShop]: the long name, and a debt.
      build: () => const CustomerDetailScreen(
        customerId: 1,
        initialTab: CustomerTab.account,
      ),
      ready: (tester) async {
        expect(
          find.byKey(const ValueKey('account-balance'), skipOffstage: false),
          findsOneWidget,
        );
      },
    ),
    SidewaysScreen(
      'shifts, who and where: the main device of a shop with users',
      seed: shiftsOfTheShop,
      features: withShifts,
      overrides: signedInOnTheMainDevice,
      build: () => const ShiftListScreen(),
    ),
    SidewaysScreen(
      'the Z report of the shifts',
      seed: shiftsOfTheShop,
      features: withShifts,
      overrides: signedInOnTheMainDevice,
      build: () => const ShiftZReportScreen(),
    ),
    SidewaysScreen(
      'the Z report of one closed shift',
      seed: shiftsOfTheShop,
      features: withShifts,
      overrides: signedInOnTheMainDevice,
      // The first shift of [shiftsOfTheShop]: the one that was closed.
      build: () => const ShiftReportScreen(shiftId: 1),
    ),
    SidewaysScreen(
      'payments of the shop: the main device of a shop with users',
      seed: whoAndWhere,
      overrides: signedInOnTheMainDevice,
      build: () => const PaymentsScreen(),
    ),
    SidewaysScreen(
      'home, the main device with shifts open on other devices',
      seed: shiftsOfTheShop,
      features: withShifts,
      overrides: signedInOnTheMainDevice,
      build: () => const HomeScreen(),
    ),
    SidewaysScreen(
      'connection check, a phone on its own',
      seed: busyShop,
      overrides: noNetwork,
      build: () => const ConnectionCheckScreen(),
    ),
    SidewaysScreen(
      'connection check, a phone of a shop',
      seed: (database) async {
        await busyShop(database);
        await makeClient(database);
        become(As.client);
      },
      overrides: noNetwork,
      build: () => const ConnectionCheckScreen(),
    ),
    SidewaysScreen(
      'who is selling',
      seed: (database) async {
        await seedOwner(database);
        for (final name in ['Ahmad', 'Sara', 'Mahmoud', 'Lina', 'Omar']) {
          await seedUser(database, name);
        }
        session = await UserSession.load(database.db);
      },
      overrides: signedOut,
      build: () => const UserLoginScreen(),
    ),
    SidewaysScreen(
      'who is selling: the PIN of the user who was chosen',
      seed: (database) async {
        await seedOwner(database);
        for (final name in ['Ahmad', 'Sara', 'Mahmoud', 'Lina', 'Omar']) {
          await seedUser(database, name);
        }
        session = await UserSession.load(database.db);
      },
      overrides: signedOut,
      build: () => const UserLoginScreen(),
      ready: (tester) async {
        await tester.tap(find.text('Mahmoud'));
        await sidewaysSettle(tester, 6);
        expect(find.byKey(const ValueKey('user-login-pin')), findsOneWidget);
      },
    ),
    SidewaysScreen(
      // "Ask for a PIN when the app opens" in a shop without users: no
      // tiles, the shop's PIN straight away.
      'the app lock of a shop without users',
      seed: (database) async {
        final settings = SettingsRepository(database.db);
        await PinRepository(settings).set('2580');
        await settings.setBool(SettingsKeys.askPinOnOpen, true);
        session = await UserSession.load(database.db, lockAtOpen: true);
      },
      overrides: signedOut,
      build: () => const UserLoginScreen(),
      ready: (tester) async {
        expect(find.byKey(const ValueKey('app-lock-icon')), findsOneWidget);
      },
    ),
    SidewaysScreen(
      'role editor: the permissions in groups and "what they see"',
      seed: (database) async => seedOwner(database),
      features: const [...Feature.wholesale, Feature.profit, Feature.shifts],
      build: () => const RoleEditScreen(),
    ),
    SidewaysScreen(
      'a page locked behind the PIN',
      seed: (database) async {
        final settings = SettingsRepository(database.db);
        await PinRepository(settings).set('2580');
        await settings.setBool(SettingsKeys.adminRequirePin, true);
      },
      build: () => const AdminLockGate(
        title: 'Settings',
        permission: Permission.settings,
        child: Scaffold(body: Text('the page')),
      ),
    ),
    SidewaysScreen(
      'a screen the license does not allow',
      build: () => const LicenseLockedScaffold(
        title: 'Sale',
        action: LicensedAction.sell,
      ),
    ),
    SidewaysScreen(
      'the main device was not seen: selling stopped',
      features: const [Feature.shifts],
      build: () => HubAbsentScaffold(
        title: 'Sale',
        absence: HubAbsence(
          now: DateTime.utc(2026, 12, 13),
          limitDays: 30,
          lastSeen: DateTime.utc(2026, 11, 1),
        ),
      ),
    ),
    SidewaysScreen(
      'the app could not start',
      build: () => StartupFailureApp(
        error: StateError('database disk image is malformed'),
        onRetry: () async {},
        shareLog: () async => true,
      ),
    ),
  ]);

  // THE PIN, TYPED WITH THE KEYBOARD UP. A number keyboard takes up to 250
  // of a sideways phone's 360 dp: the PIN field and "Continue" have to be on
  // the screen TOGETHER in what is left — no scrolling between typing the
  // PIN and seeing whether it was right.
  group('the sign-in screen under a tall keyboard', () {
    late AppDatabase database;
    setUp(() async => database = await openTestDb());
    tearDown(() async => database.close());

    const tallKeyboard = 250.0;
    final pin = find.byKey(const ValueKey('user-login-pin'));
    final ok = find.byKey(const ValueKey('user-login-ok'));

    Future<void> expectBothOnScreen(
      WidgetTester tester,
      SidewaysPhone phone,
      String where,
    ) async {
      expect(pin, findsOneWidget, reason: where);
      await tester.tap(pin);
      await sidewaysSettle(tester, 2);
      sidewaysKeyboardUp(tester, phone, up: true, height: tallKeyboard);
      await sidewaysSettle(tester, 8);
      await tester.pump(const Duration(milliseconds: 400));
      final problems = SidewaysProblems();
      collectExceptions(tester, problems, where);
      problems.expectNone();
      final usable = usableRect(tester);
      for (final (finder, what) in [(pin, 'the PIN field'), (ok, 'Continue')]) {
        final rect = tester.getRect(finder);
        expect(
          rect.top >= usable.top - 0.5 &&
              rect.bottom <= usable.bottom + 0.5 &&
              rect.left >= usable.left - 0.5 &&
              rect.right <= usable.right + 0.5,
          isTrue,
          reason: '$where: $what is at $rect, the screen above the keyboard '
              'is $usable',
        );
        final hit = tester.hitTestOnBinding(rect.center);
        expect(
          hit.path.any((entry) => entry.target == tester.renderObject(finder)),
          isTrue,
          reason: '$where: $what is covered',
        );
      }
      sidewaysKeyboardUp(tester, phone, up: false);
      await sidewaysSettle(tester, 4);
    }

    // The fault itself, kept as a test: drawn as before 1.4.5 (the field
    // over the button under the screen's title), the two are not on the
    // screen together — the check below has something to find.
    testWidgets('before 1.4.5 the PIN field and "Continue" did not fit '
        'together', (tester) async {
      resetSidewaysAtEnd(tester);
      debugSidewaysLayoutsOff = true;
      addTearDown(() => debugSidewaysLayoutsOff = false);
      await tester.runAsync(() async {
        final settings = SettingsRepository(database.db);
        await PinRepository(settings).set('2580');
        await settings.setBool(SettingsKeys.askPinOnOpen, true);
        session = await UserSession.load(database.db, lockAtOpen: true);
      });
      turnSideways(tester, smallSideways);
      await pumpSideways(
        tester,
        const UserLoginScreen(),
        database: database,
        language: 'en',
        overrides: signedOut(database),
      );
      await tester.tap(pin);
      await sidewaysSettle(tester, 2);
      sidewaysKeyboardUp(tester, smallSideways, up: true, height: tallKeyboard);
      await sidewaysSettle(tester, 8);
      await tester.pump(const Duration(milliseconds: 400));
      while (tester.takeException() != null) {}
      final usable = usableRect(tester);
      bool whole(Finder finder) {
        final rect = tester.getRect(finder);
        return rect.top >= usable.top - 0.5 && rect.bottom <= usable.bottom + 0.5;
      }

      expect(
        whole(pin) && whole(ok),
        isFalse,
        reason: 'the old layout: ${tester.getRect(pin)} and '
            '${tester.getRect(ok)} in $usable',
      );
    });

    for (final phone in sidewaysPhones) {
      for (final scale in sidewaysFontScales) {
        testWidgets('the PIN of a chosen user ($phone, font $scale)',
            (tester) async {
          resetSidewaysAtEnd(tester);
          await tester.runAsync(() async {
            await seedOwner(database);
            for (final name in ['Ahmad', 'Sara', 'Mahmoud']) {
              await seedUser(database, name);
            }
            session = await UserSession.load(database.db);
          });
          for (final language in sidewaysLanguages) {
            turnSideways(tester, phone);
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            await pumpSideways(
              tester,
              const UserLoginScreen(),
              database: database,
              language: language,
              overrides: signedOut(database),
            );
            await tester.tap(find.text('Mahmoud'));
            await sidewaysSettle(tester, 6);
            await expectBothOnScreen(tester, phone, '$language $phone x$scale');
          }
        });

        testWidgets('the app lock of a shop without users ($phone, font '
            '$scale)', (tester) async {
          resetSidewaysAtEnd(tester);
          await tester.runAsync(() async {
            final settings = SettingsRepository(database.db);
            await PinRepository(settings).set('2580');
            await settings.setBool(SettingsKeys.askPinOnOpen, true);
            session = await UserSession.load(database.db, lockAtOpen: true);
          });
          for (final language in sidewaysLanguages) {
            turnSideways(tester, phone);
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            await pumpSideways(
              tester,
              const UserLoginScreen(),
              database: database,
              language: language,
              overrides: signedOut(database),
            );
            expect(find.byKey(const ValueKey('app-lock-icon')), findsWidgets);
            await expectBothOnScreen(tester, phone, '$language $phone x$scale');
          }
        });
      }
    }
  });

  // A menu closes when the window changes, so the matrix above — which
  // turns the phone under each screen — never sees one open. The menus of
  // "what they see" (five of them, one per kind of record) are opened here
  // on a phone that is already sideways.
  group('the role editor', () {
    late AppDatabase database;
    setUp(() async => database = await openTestDb());
    tearDown(() async => database.close());

    testWidgets('each menu of "what they see" opens and fits, in every '
        'language', (tester) async {
      resetSidewaysAtEnd(tester);
      final problems = SidewaysProblems();
      for (final language in sidewaysLanguages) {
        for (final phone in sidewaysPhones) {
          turnSideways(tester, phone);
          // The least room: the small phone at the large font.
          tester.platformDispatcher.textScaleFactorTestValue =
              phone == smallSideways ? 1.3 : 1.0;
          await pumpSideways(
            tester,
            const RoleEditScreen(),
            database: database,
            language: language,
          );
          for (final area in ScopeArea.values) {
            // The places of the stock (app 2.0.2): only in a shop that has
            // several, and this one has not.
            if (area == ScopeArea.stock) continue;
            final where = '$language $phone, the menu of ${area.wire}';
            final menu = find.byKey(ValueKey('scope-${area.wire}'));
            await tester.scrollUntilVisible(
              menu,
              120,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.ensureVisible(menu);
            await sidewaysSettle(tester, 2);
            await tester.tap(menu);
            await sidewaysSettle(tester, 26);
            collectExceptions(tester, problems, where);
            // Open: its entries are there twice — in the button and in
            // the menu over it.
            expect(
              find.byKey(ValueKey('scope-${area.wire}-${DataScope.own.wire}')),
              findsWidgets,
              reason: where,
            );
            expect(
              find.byType(RoleEditScreen).hitTestable(),
              findsNothing,
              reason: '$where: the menu is over the page',
            );
            await collectUnreachable(tester, problems, where);
            await tester.binding.handlePopRoute();
            await sidewaysSettle(tester, 26);
            collectExceptions(tester, problems, '$where, closed');
          }
        }
      }
      problems.expectNone();
    });
  });
}
