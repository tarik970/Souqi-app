import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/features/daily_summary/daily_summary_screen.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/sale/quantity_sheet.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/shifts/close_shift_screen.dart';
import 'package:souqi/features/shifts/sale_shift_gate.dart';
import 'package:souqi/features/shifts/shift_detail_screen.dart';
import 'package:souqi/features/shifts/shift_list_screen.dart';
import 'package:souqi/features/shifts/shift_screen.dart';
import 'package:souqi/features/shifts/shift_settings.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import '../turkish_test_kit.dart';
import 'shifts_test_kit.dart';

/// THE SHIFT SCREENS ON THE SMALLEST PHONE (app 1.3.0): 360×640 at font
/// scale 1.3 with the REAL fonts and the app's theme, in Arabic, English and
/// Turkish — amounts in the hundreds of millions, two currencies, names and
/// reasons as long as real ones get, the keyboard up on every sheet and on
/// the counting page. Nothing may overflow, and what must be tapped stays
/// above the keyboard.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  const phone = Size(360, 640);
  const keyboardInset = 280.0;
  const longReason = {
    'ar': 'فكة من البنك لأن الدرج لم يبق فيه أوراق صغيرة منذ الصباح الباكر',
    'en': 'Change from the bank: the drawer had no small notes since morning',
    'tr': 'Bankadan bozukluk: çekmecede sabahtan beri küçük banknot kalmadı',
  };
  const longName = {
    'ar': 'عبد الرحمن عبد اللطيف الحلبي',
    'en': 'Abdulrahman Abdullatif Al-Halabi',
    'tr': 'Şükrü Abdürrahman Özgürlüoğlu',
  };

  late AppDatabase database;

  setUp(() async {
    database = await openTestDb();
    FeatureGate.switchOn([Feature.shifts]);
  });
  tearDown(() async {
    FeatureGate.reset();
    RegionFormats.reset();
    await database.close();
  });

  Future<void> pumpPhone(
    WidgetTester tester,
    Widget screen, {
    required String locale,
    int? userId,
  }) async {
    await pumpShifts(
      tester,
      database,
      screen,
      locale: locale,
      size: phone,
      textScale: 1.3,
      realTheme: true,
      userId: userId,
    );
    await settle(tester, 12);
    expect(tester.takeException(), isNull, reason: 'first frame, $locale');
  }

  Future<void> keyboard(WidgetTester tester, {required bool up}) async {
    tester.view.viewInsets = up
        ? FakeViewPadding(bottom: keyboardInset * tester.view.devicePixelRatio)
        : FakeViewPadding.zero;
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'keyboard up: $up');
  }

  Finder vertical() => find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );

  /// Drags the page to its end: a lazy list only lays out what it reaches.
  Future<void> scrollThrough(WidgetTester tester) async {
    if (vertical().evaluate().isEmpty) return;
    final target = vertical().first;
    for (var i = 0; i < 80; i++) {
      final position = tester.state<ScrollableState>(target).position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(target, const Offset(0, -160));
      await settle(tester, 4);
      expect(tester.takeException(), isNull, reason: 'after $i drags');
    }
  }

  /// [keyName] can be brought above the keyboard and is whole on screen.
  Future<void> reachable(WidgetTester tester, String keyName) async {
    if (key(keyName).evaluate().isEmpty && vertical().evaluate().isNotEmpty) {
      // A lazy list has not built it (it is far from what is on screen):
      // from the top, down to it.
      await tester.drag(vertical().first, const Offset(0, 20000));
      await settle(tester, 4);
      await tester.scrollUntilVisible(
        key(keyName),
        120,
        scrollable: vertical().first,
        maxScrolls: 300,
      );
    }
    // What was just typed is laid out first (a reason grown to three lines
    // moves the button under it), then the scroll, then a look again: the
    // first jump may itself have built or grown something.
    await settle(tester, 2);
    await tester.ensureVisible(key(keyName));
    await settle(tester, 4);
    await tester.ensureVisible(key(keyName));
    await settle(tester, 2);
    expect(tester.takeException(), isNull, reason: keyName);
    final rect = tester.getRect(key(keyName));
    final inset = tester.view.viewInsets.bottom / tester.view.devicePixelRatio;
    expect(rect.left, greaterThanOrEqualTo(0), reason: keyName);
    expect(rect.right, lessThanOrEqualTo(phone.width), reason: keyName);
    expect(
      rect.bottom,
      lessThanOrEqualTo(phone.height - inset + 0.5),
      reason: '$keyName is under the keyboard',
    );
  }

  /// Lets a snack bar ("Shift opened") run out: it covers the bottom of the
  /// page, where the next button may be.
  Future<void> snackGone(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await animated(tester);
  }

  Future<void> tapOn(WidgetTester tester, String keyName) async {
    await reachable(tester, keyName);
    await tester.tap(key(keyName));
    await animated(tester);
    expect(tester.takeException(), isNull, reason: 'after $keyName');
  }

  /// A heavy shift: two currencies with floats in the hundreds of millions,
  /// sales in both, cash in and out with long reasons — closed (counted by
  /// notes, short) and corrected twice with [closed].
  Future<Shift> heavyShift(
    WidgetTester tester,
    String locale, {
    bool closed = false,
  }) =>
      onDb(tester, () async {
        await rateDollar(database);
        final repository = ShiftRepository(database.db);
        final shift = await repository.open(
          openingMinor: {'SYP': 987654321, 'USD': 12345678},
        );
        await seedSale(database, invoiceNo: 1, totalMinor: 123456789);
        await seedSale(
          database,
          invoiceNo: 2,
          totalMinor: 9876543,
          currency: 'USD',
          rateNum: 13000,
          totalBaseMinor: 1283950590,
        );
        for (final (kind, amount, currency) in [
          (CashMovementKind.cashIn, 250000000, 'SYP'),
          (CashMovementKind.cashOut, 125000000, 'SYP'),
          (CashMovementKind.cashOut, 5000000, 'USD'),
        ]) {
          final move =
              kind == CashMovementKind.cashIn ? repository.cashIn : repository.cashOut;
          await move(
            shiftId: shift.id,
            amountMinor: amount,
            currencyCode: currency,
            reason: longReason[locale]!,
          );
        }
        if (!closed) return (await repository.byId(shift.id))!;
        await repository.close(
          shift.id,
          counts: [
            ShiftCount.byDenomination('SYP', {
              5000: 247000,
              2000: 499,
              1000: 77,
              500: 3,
              200: 4,
              100: 9,
              50: 1,
            }),
            const ShiftCount(currencyCode: 'USD', countedMinor: 17222000),
          ],
          note: longReason[locale],
          blind: true,
        );
        for (final amount in [-123456, 98765]) {
          await repository.adjust(
            shiftId: shift.id,
            amountMinor: amount,
            currencyCode: 'SYP',
            reason: longReason[locale]!,
          );
        }
        return (await repository.byId(shift.id))!;
      });

  for (final locale in ['en', 'ar', 'tr']) {
    testWidgets('the shift page fits: no shift, a heavy open shift, blind '
        '($locale)', (tester) async {
      await pumpPhone(tester, const ShiftScreen(), locale: locale);
      expect(key('shift-none'), findsOneWidget);
      await reachable(tester, 'shift-open');

      await heavyShift(tester, locale);
      await pumpPhone(tester, const ShiftScreen(), locale: locale);
      expect(key('shift-open-body'), findsOneWidget);
      await scrollThrough(tester);
      for (final button in ['shift-cash-in', 'shift-cash-out', 'shift-close']) {
        await reachable(tester, button);
      }

      await onDb(tester, () async {
        await SettingsRepository(database.db)
            .setString(SettingsKeys.shiftBlindClose, '1');
        return true;
      });
      await pumpPhone(tester, const ShiftScreen(), locale: locale);
      expect(key('shift-blind-note'), findsOneWidget);
      await scrollThrough(tester);
    });

    testWidgets('the Z report of one closed shift fits (app 1.4.6, $locale)',
        (tester) async {
      final shift = await heavyShift(tester, locale, closed: true);
      await pumpPhone(
        tester,
        ShiftReportScreen(shiftId: shift.id),
        locale: locale,
      );
      expect(key('shift-report'), findsOneWidget);
      await scrollThrough(tester);
    });

    testWidgets('the sheets fit with the keyboard up: opening cash in two '
        'currencies, cash out, an adjustment ($locale)', (tester) async {
      await tester.runAsync(() => rateDollar(database));
      await pumpPhone(tester, const ShiftScreen(), locale: locale);
      await tapOn(tester, 'shift-open');
      expect(key('open-shift-sheet'), findsOneWidget);
      await keyboard(tester, up: true);
      await tester.enterText(key('open-shift-amount-SYP'), '987654321x');
      await tester.enterText(key('open-shift-amount-USD'), '123456.78x');
      await reachable(tester, 'open-shift-save');
      await tester.tap(key('open-shift-save'));
      await settle(tester, 6);
      // Both errors are on the sheet now.
      expect(tester.takeException(), isNull);
      await reachable(tester, 'open-shift-save');
      await tester.enterText(key('open-shift-amount-SYP'), '987654321');
      await tester.enterText(key('open-shift-amount-USD'), '123456.78');
      await tester.tap(key('open-shift-save'));
      await animated(tester);
      await keyboard(tester, up: false);
      await until(
        tester,
        () => key('shift-open-body').evaluate().isNotEmpty,
        what: 'the open shift',
      );
      await snackGone(tester);

      await tapOn(tester, 'shift-cash-out');
      expect(key('cash-move-sheet'), findsOneWidget);
      await keyboard(tester, up: true);
      await reachable(tester, 'cash-move-save');
      await tester.tap(key('cash-move-save'));
      await settle(tester, 6);
      // Both errors.
      expect(tester.takeException(), isNull);
      await tester.enterText(key('cash-move-amount'), '123456789');
      await tester.enterText(key('cash-move-reason'), longReason[locale]!);
      await settle(tester, 6);
      expect(tester.takeException(), isNull);
      await reachable(tester, 'cash-move-currency-USD');
      await reachable(tester, 'cash-move-save');
      await tester.tap(key('cash-move-save'));
      await animated(tester);
      await keyboard(tester, up: false);
      expect(tester.takeException(), isNull);

      // The adjustment sheet, on the closed shift.
      final shift = await onDb(tester, () async {
        final repository = ShiftRepository(database.db);
        final id = (await repository.currentId())!;
        return repository.close(
          id,
          counts: const [
            ShiftCount(currencyCode: 'SYP', countedMinor: 864197532),
            ShiftCount(currencyCode: 'USD', countedMinor: 12345678),
          ],
        );
      });
      await pumpPhone(
        tester,
        ShiftDetailScreen(shiftId: shift.id),
        locale: locale,
      );
      await tapOn(tester, 'shift-detail-adjust');
      expect(key('cash-move-sheet'), findsOneWidget);
      await keyboard(tester, up: true);
      await reachable(tester, 'cash-move-more');
      await reachable(tester, 'cash-move-less');
      await tester.tap(key('cash-move-save'));
      await settle(tester, 6);
      expect(tester.takeException(), isNull);
      await tester.enterText(key('cash-move-reason'), longReason[locale]!);
      await reachable(tester, 'cash-move-save');
      await keyboard(tester, up: false);
    });

    testWidgets('the counting page fits: amounts, note by note, its errors, '
        'the keyboard, the question ($locale)', (tester) async {
      final shift = await heavyShift(tester, locale);
      await pumpPhone(
        tester,
        CloseShiftScreen(shiftId: shift.id),
        locale: locale,
      );
      expect(key('close-shift-body'), findsOneWidget);
      await scrollThrough(tester);
      await tapOn(tester, 'close-shift-save');
      // Nothing counted: an error under each currency.
      expect(key('close-shift-confirm'), findsNothing);
      await tester.drag(vertical().first, const Offset(0, 4000));
      await settle(tester, 4);
      await scrollThrough(tester);

      await keyboard(tester, up: true);
      await reachable(tester, 'close-shift-amount-SYP');
      await tester.enterText(key('close-shift-amount-SYP'), '1236111110');
      await reachable(tester, 'close-shift-amount-USD');
      await tester.enterText(key('close-shift-amount-USD'), '172222.21');
      await settle(tester, 4);
      expect(tester.takeException(), isNull);
      await reachable(tester, 'close-shift-difference-USD');

      // Note by note.
      await tapOn(tester, 'close-shift-mode-SYP');
      await tapOn(tester, 'close-shift-mode-USD');
      for (final face in defaultDenominations['SYP']!) {
        await reachable(tester, 'close-shift-SYP-$face');
        await tester.enterText(key('close-shift-SYP-$face'), '123456');
      }
      for (final face in defaultDenominations['USD']!) {
        await reachable(tester, 'close-shift-USD-$face');
        await tester.enterText(key('close-shift-USD-$face'), '98765');
      }
      await settle(tester, 4);
      expect(tester.takeException(), isNull);
      await reachable(tester, 'close-shift-total-USD');
      await reachable(tester, 'close-shift-note');
      await tester.enterText(key('close-shift-note'), longReason[locale]!);
      await reachable(tester, 'close-shift-save');
      await keyboard(tester, up: false);
      await scrollThrough(tester);

      await tapOn(tester, 'close-shift-save');
      expect(key('close-shift-confirm'), findsOneWidget);
      for (final button in [
        'close-shift-confirm-cancel',
        'close-shift-confirm-ok',
      ]) {
        final rect = tester.getRect(key(button));
        expect(rect.left, greaterThanOrEqualTo(0), reason: button);
        expect(rect.right, lessThanOrEqualTo(phone.width), reason: button);
      }
    });

    testWidgets('the counting page under blind close fits ($locale)',
        (tester) async {
      final shift = await heavyShift(tester, locale);
      await tester.runAsync(
        () => SettingsRepository(database.db)
            .setString(SettingsKeys.shiftBlindClose, '1'),
      );
      await pumpPhone(
        tester,
        CloseShiftScreen(shiftId: shift.id),
        locale: locale,
      );
      expect(key('close-shift-blind-note'), findsOneWidget);
      await keyboard(tester, up: true);
      await scrollThrough(tester);
      await keyboard(tester, up: false);
    });

    testWidgets('a closed shift with everything on it fits — its figures, '
        'its movements, its report buttons on the strip and on A4 ($locale)',
        (tester) async {
      FeatureGate.switchOn([Feature.a4]);
      final shift = await heavyShift(tester, locale, closed: true);
      await pumpPhone(
        tester,
        ShiftDetailScreen(shiftId: shift.id),
        locale: locale,
      );
      await until(
        tester,
        () => key('shift-detail').evaluate().isNotEmpty,
        what: 'the shift',
      );
      await scrollThrough(tester);
      await reachable(tester, 'shift-detail-adjustments');
      for (final button in ['shift-a4-print', 'shift-a4-share']) {
        await reachable(tester, button);
      }
      await reachable(tester, 'shift-detail-adjust');
    });

    testWidgets('the list of shifts fits, with its filters and long names '
        '($locale)', (tester) async {
      late AppUser manager;
      await tester.runAsync(() async {
        await PinRepository(SettingsRepository(database.db)).set('1234');
        final users = UserRepository(database.db);
        await users.createPrimaryOwner(name: longName[locale]!);
        final roles = await users.roles();
        manager = await users.createUser(
          name: '${longName[locale]} 2',
          roleId:
              roles.firstWhere((r) => r.presetKey == RolePreset.manager).id!,
          pin: '2222',
        );
        await SyncRepository(database.db).setCurrentUser(manager.id);
        var now = DateTime(2026, 12, 1, 8);
        final repository = shiftsAt(database, () => now);
        for (final counted in [987654321, 1, 500000000, 987654321]) {
          final shift = await repository.open(openingMinor: {'SYP': 987654321});
          now = now.add(const Duration(hours: 9));
          await repository.close(
            shift.id,
            counts: [ShiftCount(currencyCode: 'SYP', countedMinor: counted)],
          );
          now = now.add(const Duration(hours: 15));
        }
        await repository.open(openingMinor: {'SYP': 987654321});
      });
      await pumpPhone(
        tester,
        const ShiftListScreen(),
        locale: locale,
        userId: manager.id,
      );
      await until(
        tester,
        () => key('shift-list').evaluate().isNotEmpty,
        what: 'the list',
      );
      expect(key('shift-filter-user'), findsOneWidget);
      await scrollThrough(tester);
      // The chips of each row can be dragged to their end.
      for (final row in ['shift-filter-period', 'shift-filter-status']) {
        await tester.drag(key(row), const Offset(-600, 0));
        await settle(tester, 4);
        expect(tester.takeException(), isNull, reason: row);
      }
      await tester.tap(key('shift-filter-user'));
      await animated(tester);
      expect(tester.takeException(), isNull, reason: 'the user menu');
    });

    testWidgets('the settings of shifts fit: the section, the notes and '
        'coins, a new one ($locale)', (tester) async {
      await tester.runAsync(() async {
        await rateDollar(database);
        await SettingsRepository(database.db)
            .setBool(SettingsKeys.shiftsEnabled, true);
      });
      await pumpPhone(
        tester,
        Scaffold(body: ListView(children: const [ShiftSettingsSection()])),
        locale: locale,
      );
      await until(
        tester,
        () => key('setting-shift-blind').evaluate().isNotEmpty,
        what: 'the settings',
      );
      for (final tile in [
        'setting-shifts',
        'setting-shift-blind',
        'setting-shift-no-shift',
        'setting-shift-denominations',
      ]) {
        await reachable(tester, tile);
      }
      await tester.tap(key('setting-shift-no-shift'));
      await animated(tester);
      expect(tester.takeException(), isNull, reason: 'the rule menu');

      await pumpPhone(
        tester,
        const ShiftDenominationsScreen(),
        locale: locale,
      );
      await until(
        tester,
        () => key('denominations-USD').evaluate().isNotEmpty,
        what: 'the lists',
      );
      await scrollThrough(tester);
      await tapOn(tester, 'denomination-add-USD');
      expect(key('add-denomination-dialog'), findsOneWidget);
      await keyboard(tester, up: true);
      await tester.tap(key('add-denomination-ok'));
      await settle(tester, 6);
      expect(tester.takeException(), isNull, reason: 'the error');
      await reachable(tester, 'add-denomination-ok');
      await keyboard(tester, up: false);
    });

    testWidgets('selling with no shift open fits: the banner on the sale '
        'screen and both questions ($locale)', (tester) async {
      await tester.runAsync(() async {
        final now = DateTime.now().millisecondsSinceEpoch;
        await database.db.insert('products', {
          'name': 'Tea',
          'name_norm': 'tea',
          'kind': 'GOODS',
          'price_minor': 987654321,
          'currency_code': 'SYP',
          'is_favorite': 1,
          'is_active': 1,
          'created_at': now,
          'updated_at': now,
        });
      });
      await pumpPhone(tester, const SaleScreen(), locale: locale);
      expect(key('sale-shift-banner'), findsOneWidget);
      final banner = tester.getRect(key('sale-shift-banner'));
      expect(banner.left, greaterThanOrEqualTo(0));
      expect(banner.right, lessThanOrEqualTo(phone.width));
      final open = tester.getRect(key('sale-shift-open'));
      expect(open.right, lessThanOrEqualTo(phone.width));
      expect(open.left, greaterThanOrEqualTo(0));

      // Something in the cart: the totals and Save share the page with it.
      await tester.tap(find.text('Tea'));
      await animated(tester);
      expect(find.byType(QuantitySheet), findsOneWidget);
      await tester.tap(find.byType(FilledButton).last);
      await animated(tester);
      expect(tester.takeException(), isNull, reason: 'a cart under the banner');
      final save = tester.getRect(key('sale-save'));
      expect(save.bottom, lessThanOrEqualTo(phone.height));

      // The keyboard: the banner gives its room to the search.
      await tester.tap(key('sale-search-field'));
      await keyboard(tester, up: true);
      expect(key('sale-shift-banner'), findsNothing);
      await keyboard(tester, up: false);

      for (final rule in NoShiftRule.values) {
        await pumpPhone(
          tester,
          host(
            (context) => showDialog<NoShiftChoice>(
              context: context,
              builder: (_) => NoShiftDialog(rule: rule),
            ),
          ),
          locale: locale,
        );
        await tester.tap(key('open-it'));
        await animated(tester);
        expect(tester.takeException(), isNull, reason: rule.name);
        for (final button in [
          'no-shift-cancel',
          if (rule == NoShiftRule.prompt) 'no-shift-without',
          'no-shift-open',
        ]) {
          final rect = tester.getRect(key(button));
          expect(rect.left, greaterThanOrEqualTo(0), reason: button);
          expect(rect.right, lessThanOrEqualTo(phone.width), reason: button);
          expect(rect.bottom, lessThanOrEqualTo(phone.height), reason: button);
        }
      }
    });

    testWidgets('the home card and the day\'s shifts on the daily summary fit '
        '($locale)', (tester) async {
      await heavyShift(tester, locale, closed: true);
      await tester.runAsync(
        () => ShiftRepository(database.db)
            .open(openingMinor: {'SYP': 987654321}),
      );
      await pumpPhone(tester, const HomeScreen(), locale: locale);
      expect(key('home-shift'), findsOneWidget);
      final card = tester.getRect(key('home-shift'));
      expect(card.left, greaterThanOrEqualTo(0));
      expect(card.right, lessThanOrEqualTo(phone.width));
      await scrollThrough(tester);

      // The shifts above were opened and closed "now" by the machine's
      // clock: the summary of the machine's today has them.
      final today = DateTime.now();
      await pumpShifts(
        tester,
        database,
        const DailySummaryScreen(),
        locale: locale,
        size: phone,
        textScale: 1.3,
        realTheme: true,
        now: today,
      );
      await until(
        tester,
        () => key('daily-summary-body').evaluate().isNotEmpty,
        what: 'the summary',
      );
      // The block is far down a lazy list on a phone this small: down to it.
      await tester.scrollUntilVisible(
        key('daily-summary-shifts'),
        120,
        scrollable: vertical().first,
        maxScrolls: 300,
      );
      await settle(tester, 4);
      expect(tester.takeException(), isNull);
      final block = tester.getRect(key('daily-summary-shifts'));
      expect(block.left, greaterThanOrEqualTo(0));
      expect(block.right, lessThanOrEqualTo(phone.width));
      await scrollThrough(tester);
      expect(tester.takeException(), isNull);
    });
  }
}
