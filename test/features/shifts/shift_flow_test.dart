import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/features/shifts/close_shift_screen.dart';
import 'package:souqi/features/shifts/shift_detail_screen.dart';
import 'package:souqi/features/shifts/shift_providers.dart';
import 'package:souqi/features/shifts/shift_screen.dart';
import 'package:souqi/features/shifts/shift_sheets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import '../invoice_test_utils.dart';
import 'shifts_test_kit.dart';

/// THE SHIFT, driven for real (app 1.3.0): opening with the cash in the
/// drawer, cash in and cash out, closing by amount and note by note, blind
/// close, a correction of a closed shift — in a shop without users and in
/// one with them (who is asked, who may, whose name stays on the entry).
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  setUp(() => FeatureGate.switchOn([Feature.shifts]));
  tearDown(FeatureGate.reset);

  Future<void> tapOn(WidgetTester tester, String keyName) async {
    await tester.ensureVisible(key(keyName));
    await settle(tester, 2);
    await tester.tap(key(keyName));
    await animated(tester);
  }

  /// The closing page: confirm the count.
  Future<void> saveAndConfirm(WidgetTester tester) async {
    await tapOn(tester, 'close-shift-save');
    expect(key('close-shift-confirm'), findsOneWidget);
    await tester.tap(key('close-shift-confirm-ok'));
    await animated(tester);
    await until(
      tester,
      () => find.byType(ShiftDetailScreen).evaluate().isNotEmpty,
      what: 'the closed shift',
    );
    await until(
      tester,
      () => key('shift-detail').evaluate().isNotEmpty,
      what: 'its figures',
    );
  }

  group('a shop without users', () {
    late AppDatabase database;
    setUp(() async => database = await openTestDb());
    tearDown(() => database.close());

    Future<List<Map<String, Object?>>> rows(
      WidgetTester tester,
      String table,
    ) =>
        onDb(tester, () => database.db.query(table, orderBy: 'id'));

    shiftTest('a day: open with the float, cash in, cash out, a sale, close '
        'short — nothing is asked', (tester) async {
      final container =
          await pumpShifts(tester, database, const ShiftScreen());
      await settle(tester, 12);
      expect(key('shift-none'), findsOneWidget);

      await tapOn(tester, 'shift-open');
      expect(key('open-shift-sheet'), findsOneWidget);
      // The dollar has no rate yet: the drawer holds pounds only.
      expect(key('open-shift-amount-USD'), findsNothing);
      await tester.enterText(key('open-shift-amount-SYP'), '5000');
      await tester.tap(key('open-shift-save'));
      await animated(tester);
      await until(
        tester,
        () => key('shift-open-body').evaluate().isNotEmpty,
        what: 'the open shift',
      );
      expect(textOf(tester, 'shift-open-title'), 'Shift 1');
      expect(textOf(tester, 'shift-expected-SYP'), contains('5,000'));

      // Cash in: a reason is required.
      await tapOn(tester, 'shift-cash-in');
      expect(key('pin-entry-dialog'), findsNothing);
      expect(key('cash-move-sheet'), findsOneWidget);
      await tester.tap(key('cash-move-save'));
      await settle(tester, 4);
      expect(find.text('Write the reason'), findsOneWidget);
      expect(await rows(tester, 'cash_movements'), isEmpty);
      await tester.enterText(key('cash-move-amount'), '2000');
      await tester.tap(key('cash-move-save'));
      await settle(tester, 4);
      expect(find.text('Write the reason'), findsOneWidget);
      await tester.enterText(key('cash-move-reason'), 'change');
      await tester.tap(key('cash-move-save'));
      await animated(tester);
      await until(
        tester,
        () => textOf(tester, 'shift-expected-SYP').contains('7,000'),
        what: 'the cash in',
      );
      expect(find.text('change'), findsOneWidget);

      await tapOn(tester, 'shift-cash-out');
      await tester.enterText(key('cash-move-amount'), '500');
      await tester.enterText(key('cash-move-reason'), 'the owner');
      await tester.tap(key('cash-move-save'));
      await animated(tester);
      await until(
        tester,
        () => textOf(tester, 'shift-expected-SYP').contains('6,500'),
        what: 'the cash out',
      );
      final moves = await rows(tester, 'cash_movements');
      expect(moves.map((m) => m['kind']), ['IN', 'OUT']);
      expect(moves.map((m) => m['amount_minor']), [2000, 500]);
      expect(moves.every((m) => m['approved_by_user_id'] == null), isTrue);

      // A sale lands in the shift by itself.
      await onDb(tester, () => seedSale(database, invoiceNo: 1));
      container.invalidate(currentShiftProvider);
      await until(
        tester,
        () => textOf(tester, 'shift-expected-SYP').contains('7,500'),
        what: 'the sale',
      );

      // Closing: the count is required, the difference is live.
      await tapOn(tester, 'shift-close');
      expect(find.byType(CloseShiftScreen), findsOneWidget);
      await settle(tester, 12);
      expect(textOf(tester, 'close-shift-expected-SYP'), contains('7,500'));
      expect(key('close-shift-difference-SYP'), findsNothing);
      await tapOn(tester, 'close-shift-save');
      expect(key('close-shift-confirm'), findsNothing);
      expect(
        find.text('Enter what was counted (0 for none)'),
        findsOneWidget,
      );
      await tester.enterText(key('close-shift-amount-SYP'), '7400');
      await settle(tester, 4);
      expect(textOf(tester, 'close-shift-difference-SYP'), startsWith('Short'));
      expect(textOf(tester, 'close-shift-difference-SYP'), contains('100'));
      await tester.enterText(key('close-shift-note'), 'a torn note');

      // "Cancel" in the question closes nothing.
      await tapOn(tester, 'close-shift-save');
      await tester.tap(key('close-shift-confirm-cancel'));
      await animated(tester);
      expect((await rows(tester, 'shifts')).single['closed_at'], isNull);

      await saveAndConfirm(tester);
      expect(textOf(tester, 'shift-counted-SYP'), contains('7,400'));
      expect(textOf(tester, 'shift-difference-SYP'), startsWith('Short'));
      expect(allTextOf(tester, 'shift-detail-total'), contains('Short'));
      expect(find.text('a torn note'), findsOneWidget);
      expect(key('shift-detail-adjust'), findsOneWidget);
      expect(key('shift-detail-close'), findsNothing);

      final shift = (await onDb(tester, () => allShifts(database))).single;
      expect(shift.isOpen, isFalse);
      expect(shift.cash.single.countedMinor, 7400);
      expect(shift.differenceBaseMinor, -100);
      expect(shift.blindClose, isFalse);
      expect(shift.note, 'a torn note');
      expect(shift.userId, isNull);
      // Nothing is open any more.
      expect(await onDb(tester, () async {
        return await ShiftRepository(database.db).currentId() ?? 0;
      }), 0);
    });

    shiftTest('counting note by note: the total adds up, an untouched grid is '
        'not a count', (tester) async {
      final opened = await onDb(
        tester,
        () => ShiftRepository(database.db).open(openingMinor: {'SYP': 5000}),
      );
      await pumpShifts(
        tester,
        database,
        CloseShiftScreen(shiftId: opened.id),
      );
      await settle(tester, 12);
      await tapOn(tester, 'close-shift-mode-SYP');
      expect(key('close-shift-amount-SYP'), findsNothing);
      for (final face in defaultDenominations['SYP']!) {
        expect(key('close-shift-SYP-$face'), findsOneWidget);
      }
      expect(textOf(tester, 'close-shift-total-SYP'), 'Total —');
      await tapOn(tester, 'close-shift-save');
      expect(key('close-shift-confirm'), findsNothing);
      expect(
        find.text('Enter what was counted (0 for none)'),
        findsOneWidget,
      );

      await tester.enterText(key('close-shift-SYP-5000'), '1');
      await tester.enterText(key('close-shift-SYP-1000'), '2');
      await tester.enterText(key('close-shift-SYP-500'), '0');
      await settle(tester, 4);
      expect(textOf(tester, 'close-shift-total-SYP'), contains('7,000'));
      expect(textOf(tester, 'close-shift-difference-SYP'), startsWith('Over'));
      expect(textOf(tester, 'close-shift-difference-SYP'), contains('2,000'));

      // Back to one amount and to the notes again: what was typed is kept.
      await tapOn(tester, 'close-shift-mode-SYP');
      expect(key('close-shift-amount-SYP'), findsOneWidget);
      await tapOn(tester, 'close-shift-mode-SYP');
      expect(textOf(tester, 'close-shift-total-SYP'), contains('7,000'));

      await saveAndConfirm(tester);
      final shift = (await onDb(tester, () => allShifts(database))).single;
      expect(shift.cash.single.countedMinor, 7000);
      expect(shift.cash.single.denominations, {5000: 1, 1000: 2});
      expect(shift.differenceBaseMinor, 2000);
      // The count by notes is on the closed shift's page.
      expect(find.textContaining('× 2'), findsWidgets);
    });

    shiftTest('BLIND CLOSE: the expected cash is nowhere until the count is '
        'confirmed, then all of it is', (tester) async {
      await tester.runAsync(() async {
        await SettingsRepository(database.db)
            .setString(SettingsKeys.shiftBlindClose, '1');
        await ShiftRepository(database.db).open(openingMinor: {'SYP': 5000});
        await seedSale(database, invoiceNo: 1);
      });
      await pumpShifts(tester, database, const ShiftScreen());
      await until(
        tester,
        () => key('shift-open-body').evaluate().isNotEmpty,
        what: 'the open shift',
      );
      expect(key('shift-blind-note'), findsOneWidget);
      expect(key('shift-expected-SYP'), findsNothing);
      // The float is no secret; what the sales made of it is.
      expect(allTextOf(tester, 'shift-cash-SYP'), contains('5,000'));
      expect(find.textContaining('6,000'), findsNothing);
      expect(find.textContaining('1,000'), findsNothing);

      await tapOn(tester, 'shift-close');
      await settle(tester, 12);
      expect(key('close-shift-blind-note'), findsOneWidget);
      expect(key('close-shift-expected-SYP'), findsNothing);
      expect(find.textContaining('6,000'), findsNothing);
      await tester.enterText(key('close-shift-amount-SYP'), '5900');
      await settle(tester, 4);
      expect(key('close-shift-difference-SYP'), findsNothing);
      expect(find.textContaining('Short'), findsNothing);

      await saveAndConfirm(tester);
      expect(textOf(tester, 'shift-expected-SYP'), contains('6,000'));
      expect(textOf(tester, 'shift-difference-SYP'), startsWith('Short'));
      // On the page, and on the report under it.
      expect(find.text('Blind close'), findsWidgets);
      final shift = (await onDb(tester, () => allShifts(database))).single;
      expect(shift.blindClose, isTrue);
      expect(shift.differenceBaseMinor, -100);
    });

    shiftTest('with a shop PIN: cash in asks for it, opening a shift does not',
        (tester) async {
      await tester.runAsync(
        () => PinRepository(SettingsRepository(database.db)).set('1234'),
      );
      await pumpShifts(tester, database, const ShiftScreen());
      await settle(tester, 12);
      await tapOn(tester, 'shift-open');
      expect(key('pin-entry-dialog'), findsNothing);
      expect(key('open-shift-sheet'), findsOneWidget);
      // An empty field is a drawer with nothing in it.
      await tester.tap(key('open-shift-save'));
      await animated(tester);
      await until(
        tester,
        () => key('shift-open-body').evaluate().isNotEmpty,
        what: 'the open shift',
      );

      await tapOn(tester, 'shift-cash-out');
      expect(key('pin-entry-dialog'), findsOneWidget);
      expect(key('cash-move-sheet'), findsNothing);
      await tester.enterText(key('pin-entry-field'), '1234');
      await tester.tap(key('pin-entry-ok'));
      await until(
        tester,
        () => key('cash-move-sheet').evaluate().isNotEmpty,
        what: 'the sheet after the PIN',
      );
      await animated(tester);
      await tester.enterText(key('cash-move-amount'), '300');
      await tester.enterText(key('cash-move-reason'), 'bread');
      await tester.tap(key('cash-move-save'));
      await animated(tester);
      await until(
        tester,
        () => find.text('bread').evaluate().isNotEmpty,
        what: 'the cash out',
      );
      expect((await rows(tester, 'cash_movements')).single['kind'], 'OUT');
    });

    shiftTest('two currencies: a float in each, cash out in dollars, each '
        'counted on its own', (tester) async {
      await tester.runAsync(() => rateDollar(database));
      await pumpShifts(tester, database, const ShiftScreen());
      await settle(tester, 12);
      await tapOn(tester, 'shift-open');
      await tester.enterText(key('open-shift-amount-SYP'), '5000');
      await tester.enterText(key('open-shift-amount-USD'), '20');
      await tester.tap(key('open-shift-save'));
      await animated(tester);
      await until(
        tester,
        () => key('shift-cash-USD').evaluate().isNotEmpty,
        what: 'the dollar line',
      );
      expect(textOf(tester, 'shift-expected-USD'), contains('20.00'));

      await tapOn(tester, 'shift-cash-out');
      await tester.tap(key('cash-move-currency-USD'));
      await settle(tester, 4);
      await tester.enterText(key('cash-move-amount'), '5.50');
      await tester.enterText(key('cash-move-reason'), 'to the bank');
      await tester.tap(key('cash-move-save'));
      await animated(tester);
      await until(
        tester,
        () => textOf(tester, 'shift-expected-USD').contains('14.50'),
        what: 'the dollars taken out',
      );
      final move = (await rows(tester, 'cash_movements')).single;
      expect(move['currency_code'], 'USD');
      expect(move['amount_minor'], 550);

      await tapOn(tester, 'shift-close');
      await settle(tester, 12);
      await tester.enterText(key('close-shift-amount-SYP'), '5000');
      await tapOn(tester, 'close-shift-save');
      // The dollars were not counted.
      expect(key('close-shift-confirm'), findsNothing);
      expect(
        find.text('Enter what was counted (0 for none)'),
        findsOneWidget,
      );
      await tester.ensureVisible(key('close-shift-amount-USD'));
      await tester.enterText(key('close-shift-amount-USD'), '14.60');
      await settle(tester, 4);
      expect(textOf(tester, 'close-shift-difference-SYP'), 'Exact');
      expect(textOf(tester, 'close-shift-difference-USD'), startsWith('Over'));

      await saveAndConfirm(tester);
      final shift = (await onDb(tester, () => allShifts(database))).single;
      expect(shift.cash.map((c) => c.differenceMinor), [0, 10]);
      // Ten cents at 13,000.
      expect(shift.differenceBaseMinor, 1300);
      expect(allTextOf(tester, 'shift-detail-total'), contains('1,300'));
    });

    shiftTest('a shift opened behind the sheet: "already open", nothing '
        'written twice', (tester) async {
      await pumpShifts(
        tester,
        database,
        host(
          (context) => showModalBottomSheet<Shift>(
            context: context,
            isScrollControlled: true,
            builder: (_) => OpenShiftSheet(currencies: [syp]),
          ),
        ),
      );
      await tester.tap(key('open-it'));
      await animated(tester);
      await tester.runAsync(() => ShiftRepository(database.db).open());
      await tester.enterText(key('open-shift-amount-SYP'), '100');
      await tester.tap(key('open-shift-save'));
      await animated(tester);
      await until(
        tester,
        () => key('open-shift-error').evaluate().isNotEmpty,
        what: 'the message',
      );
      expect(textOf(tester, 'open-shift-error'), 'A shift is already open.');
      expect(key('open-shift-sheet'), findsOneWidget);
      expect(await rows(tester, 'shifts'), hasLength(1));
    });

    shiftTest('an amount that is not one stops the opening', (tester) async {
      await pumpShifts(tester, database, const ShiftScreen());
      await settle(tester, 12);
      await tapOn(tester, 'shift-open');
      await tester.enterText(key('open-shift-amount-SYP'), '12x');
      await tester.tap(key('open-shift-save'));
      await animated(tester);
      expect(key('open-shift-sheet'), findsOneWidget);
      expect(await rows(tester, 'shifts'), isEmpty);
    });
  });

  group('a shop with users', () {
    late PermShop shop;
    setUp(() async => shop = await PermShop.open());
    tearDown(() => shop.close());

    Future<List<Map<String, Object?>>> rows(
      WidgetTester tester,
      String table,
    ) =>
        onDb(tester, () => shop.database.db.query(table, orderBy: 'id'));

    /// A shift of [userId], opened behind the screens.
    Future<Shift> shiftOf(
      WidgetTester tester,
      int? userId, {
      int floatMinor = 5000,
    }) =>
        onDb(tester, () async {
          await SyncRepository(shop.database.db).setCurrentUser(userId);
          return ShiftRepository(shop.database.db)
              .open(openingMinor: {'SYP': floatMinor});
        });

    shiftTest('a cashier opens and closes their own shift without a word; '
        'cash in needs a manager, whose name stays on it', (tester) async {
      await pumpShifts(
        tester,
        shop.database,
        const ShiftScreen(),
        userId: shop.cashier.id,
      );
      await settle(tester, 12);
      await tapOn(tester, 'shift-open');
      expect(overrideDialog, findsNothing);
      await tester.enterText(key('open-shift-amount-SYP'), '5000');
      await tester.tap(key('open-shift-save'));
      await animated(tester);
      await until(
        tester,
        () => key('shift-open-body').evaluate().isNotEmpty,
        what: 'the open shift',
      );
      expect(textOf(tester, 'shift-open-title'), 'Shift 1 · Sami');
      final opened = (await rows(tester, 'shifts')).single;
      expect(opened['user_id'], shop.cashier.id);

      // Cash in: not a cashier's to do alone.
      await tapOn(tester, 'shift-cash-in');
      expect(overrideDialog, findsOneWidget);
      expect(key('cash-move-sheet'), findsNothing);
      await cancelOverride(tester);
      expect(key('cash-move-sheet'), findsNothing);

      await tapOn(tester, 'shift-cash-in');
      await approve(tester, managerPin, approverName: 'Mona');
      await until(
        tester,
        () => key('cash-move-sheet').evaluate().isNotEmpty,
        what: 'the sheet after the manager',
      );
      await animated(tester);
      await tester.enterText(key('cash-move-amount'), '2000');
      await tester.enterText(key('cash-move-reason'), 'change');
      await tester.tap(key('cash-move-save'));
      await animated(tester);
      await until(
        tester,
        () => find.text('change').evaluate().isNotEmpty,
        what: 'the cash in',
      );
      final move = (await rows(tester, 'cash_movements')).single;
      expect(move['approved_by_user_id'], shop.manager.id);
      expect(move['created_by_user_id'], shop.cashier.id);
      expect(find.textContaining('Allowed by Mona'), findsOneWidget);
      final audit = await onDb(
        tester,
        () => shop.database.db
            .query('audit_log', where: "action = 'CASH_IN'"),
      );
      final details = jsonDecode(audit.single['details']! as String) as Map;
      expect(details['approved_by'], 'Mona');
      expect(details['user'], 'Sami');

      // Closing their own shift: theirs to do.
      await tapOn(tester, 'shift-close');
      expect(overrideDialog, findsNothing);
      expect(find.byType(CloseShiftScreen), findsOneWidget);
      await settle(tester, 12);
      await tester.enterText(key('close-shift-amount-SYP'), '7000');
      await saveAndConfirm(tester);
      final closed = (await rows(tester, 'shifts')).single;
      expect(closed['closed_by_user_id'], shop.cashier.id);
      expect(closed['difference_base_minor'], 0);
    });

    shiftTest('a manager moves cash without being asked', (tester) async {
      await shiftOf(tester, shop.manager.id);
      await pumpShifts(
        tester,
        shop.database,
        const ShiftScreen(),
        userId: shop.manager.id,
      );
      await until(
        tester,
        () => key('shift-open-body').evaluate().isNotEmpty,
        what: 'the open shift',
      );
      await tapOn(tester, 'shift-cash-out');
      expect(overrideDialog, findsNothing);
      expect(key('cash-move-sheet'), findsOneWidget);
      await tester.enterText(key('cash-move-amount'), '700');
      await tester.enterText(key('cash-move-reason'), 'supplier');
      await tester.tap(key('cash-move-save'));
      await animated(tester);
      await until(
        tester,
        () => find.text('supplier').evaluate().isNotEmpty,
        what: 'the cash out',
      );
      final move = (await rows(tester, 'cash_movements')).single;
      expect(move['approved_by_user_id'], isNull);
      expect(move['created_by_user_id'], shop.manager.id);
    });

    shiftTest('a role without "shifts": opening one asks a manager',
        (tester) async {
      await tester.runAsync(
        () => shop.setRole(RolePreset.cashier, remove: {Permission.shifts}),
      );
      await pumpShifts(
        tester,
        shop.database,
        const ShiftScreen(),
        userId: shop.cashier.id,
      );
      await settle(tester, 12);
      await tapOn(tester, 'shift-open');
      expect(overrideDialog, findsOneWidget);
      await cancelOverride(tester);
      expect(key('open-shift-sheet'), findsNothing);
      expect(await rows(tester, 'shifts'), isEmpty);
    });

    shiftTest('somebody else\'s shift: a cashier does not see it; one who '
        'may see it cannot close it, a manager can — and it stays the '
        'cashier\'s', (tester) async {
      final managers = await shiftOf(tester, shop.manager.id);
      final cashiers = await shiftOf(tester, shop.cashier.id);

      // WHAT ONE SEES is the role's scope for shifts (app 1.4.5; until then
      // the permission to manage shifts decided it in the list, and a shift
      // opened by its number was shown to anybody). A cashier's scope is
      // their own shifts: the manager's is not shown at all.
      await pumpShifts(
        tester,
        shop.database,
        ShiftDetailScreen(shiftId: managers.id),
        userId: shop.cashier.id,
      );
      await until(
        tester,
        () => key('shift-detail-none').evaluate().isNotEmpty,
        what: 'the shift that is not the cashier\'s to see',
      );
      expect(key('shift-detail'), findsNothing);
      expect(key('shift-detail-close'), findsNothing);

      // WHAT ONE MAY DO is still the permission: the Owner lets cashiers
      // see every shift — closing somebody else's stays a manager's.
      await tester.runAsync(() async {
        final users = UserRepository(shop.database.db);
        final role = (await users.roles())
            .firstWhere((r) => r.presetKey == RolePreset.cashier);
        await users.saveRole(
          role.copyWith(
            scopes: {...role.scopes, ScopeArea.shifts: DataScope.all},
          ),
        );
      });
      await pumpShifts(
        tester,
        shop.database,
        ShiftDetailScreen(shiftId: managers.id),
        userId: shop.cashier.id,
      );
      await until(
        tester,
        () => key('shift-detail-close').evaluate().isNotEmpty,
        what: 'the manager\'s shift',
      );
      await tapOn(tester, 'shift-detail-close');
      expect(overrideDialog, findsOneWidget);
      await cancelOverride(tester);
      expect(find.byType(CloseShiftScreen), findsNothing);

      await pumpShifts(
        tester,
        shop.database,
        ShiftDetailScreen(shiftId: cashiers.id),
        userId: shop.manager.id,
      );
      await until(
        tester,
        () => key('shift-detail-close').evaluate().isNotEmpty,
        what: 'the cashier\'s shift',
      );
      expect(textOf(tester, 'shift-detail-title'), 'Shift 2 · Sami');
      await tapOn(tester, 'shift-detail-close');
      expect(overrideDialog, findsNothing);
      await settle(tester, 12);
      await tester.enterText(key('close-shift-amount-SYP'), '4800');
      await saveAndConfirm(tester);
      final closed = (await rows(tester, 'shifts'))
          .firstWhere((row) => row['id'] == cashiers.id);
      expect(closed['user_id'], shop.cashier.id);
      expect(closed['closed_by_user_id'], shop.manager.id);
      expect(closed['closed_by_name'], 'Mona');
      expect(find.text('Closed by: Mona'), findsOneWidget);
      // The manager's own shift is still open.
      expect(
        (await rows(tester, 'shifts'))
            .firstWhere((row) => row['id'] == managers.id)['closed_at'],
        isNull,
      );
    });

    shiftTest('an ADJUSTMENT: a manager\'s to make — beside the closed shift, '
        'with a reason, in the audit log; a cashier is stopped',
        (tester) async {
      final shift = await shiftOf(tester, shop.cashier.id);
      await tester.runAsync(
        () => ShiftRepository(shop.database.db).close(
          shift.id,
          counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 4800)],
        ),
      );

      // The cashier.
      await pumpShifts(
        tester,
        shop.database,
        ShiftDetailScreen(shiftId: shift.id),
        userId: shop.cashier.id,
      );
      await until(
        tester,
        () => key('shift-detail-adjust').evaluate().isNotEmpty,
        what: 'the closed shift',
      );
      await tapOn(tester, 'shift-detail-adjust');
      expect(overrideDialog, findsOneWidget);
      await cancelOverride(tester);
      expect(key('cash-move-sheet'), findsNothing);

      // The manager.
      await pumpShifts(
        tester,
        shop.database,
        ShiftDetailScreen(shiftId: shift.id),
        userId: shop.manager.id,
      );
      await until(
        tester,
        () => key('shift-detail-adjust').evaluate().isNotEmpty,
        what: 'the closed shift',
      );
      expect(key('shift-detail-adjusted'), findsNothing);
      await tapOn(tester, 'shift-detail-adjust');
      expect(overrideDialog, findsNothing);
      expect(key('cash-move-sheet'), findsOneWidget);
      // "There was more" is chosen; this one says there was less.
      await tester.tap(key('cash-move-less'));
      await settle(tester, 4);
      await tester.enterText(key('cash-move-amount'), '50');
      await tester.tap(key('cash-move-save'));
      await settle(tester, 4);
      expect(find.text('Write the reason'), findsOneWidget);
      await tester.enterText(key('cash-move-reason'), 'a coin counted twice');
      await tester.tap(key('cash-move-save'));
      await animated(tester);
      await until(
        tester,
        () => key('shift-detail-adjusted').evaluate().isNotEmpty,
        what: 'the adjusted difference',
      );
      expect(key('shift-detail-adjustments'), findsOneWidget);
      expect(find.text('a coin counted twice'), findsWidgets);
      // 200 short at closing, 250 after the correction.
      expect(allTextOf(tester, 'shift-detail-total'), contains('200'));
      expect(textOf(tester, 'shift-detail-adjusted'), contains('250'));
      expect(textOf(tester, 'shift-detail-adjusted'), startsWith('Short'));

      final stored =
          (await onDb(tester, () => allShifts(shop.database))).single;
      expect(stored.differenceBaseMinor, -200);
      expect(stored.adjustedDifferenceBaseMinor, -250);
      expect(stored.cash.single.countedMinor, 4800);
      expect(stored.adjustments.single.amountMinor, -50);
      final audit = await onDb(
        tester,
        () => shop.database.db
            .query('audit_log', where: "action = 'SHIFT_ADJUSTMENT'"),
      );
      expect(audit.single['created_by_user_id'], shop.manager.id);
      final details = jsonDecode(audit.single['details']! as String) as Map;
      expect(details['cash_amount'], -50);
      expect(details['reason'], 'a coin counted twice');
    });

    shiftTest('BLIND CLOSE hides the expected cash from a cashier, not from '
        'someone who manages shifts', (tester) async {
      await tester.runAsync(
        () => SettingsRepository(shop.database.db)
            .setString(SettingsKeys.shiftBlindClose, '1'),
      );
      await shiftOf(tester, shop.cashier.id);
      await shiftOf(tester, shop.manager.id);

      await pumpShifts(
        tester,
        shop.database,
        const ShiftScreen(),
        userId: shop.cashier.id,
      );
      await until(
        tester,
        () => key('shift-open-body').evaluate().isNotEmpty,
        what: 'the cashier\'s shift',
      );
      expect(key('shift-blind-note'), findsOneWidget);
      expect(key('shift-expected-SYP'), findsNothing);

      await pumpShifts(
        tester,
        shop.database,
        const ShiftScreen(),
        userId: shop.manager.id,
      );
      await until(
        tester,
        () => key('shift-open-body').evaluate().isNotEmpty,
        what: 'the manager\'s shift',
      );
      expect(key('shift-blind-note'), findsNothing);
      expect(textOf(tester, 'shift-expected-SYP'), contains('5,000'));
    });
  });
}
