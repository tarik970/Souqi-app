import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/features/sale/quantity_sheet.dart';
import 'package:souqi/features/sale/sale_invoice_screen.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/shifts/shift_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import 'shifts_test_kit.dart';

/// SELLING AND THE SHIFT (app 1.3.0), on the real sale screen.
///
/// THE OWNER'S RULE: a cash sale is ONE tap on Save. With shifts off, and
/// with a shift open, nothing new is on that path — no banner, no question.
/// Only with shifts on and none open does the shop's rule speak: PROMPT
/// asks once, FORBID refuses.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late AppDatabase database;

  setUp(() async {
    database = await openTestDb();
    final now = DateTime.now().millisecondsSinceEpoch;
    await database.db.insert('products', {
      'name': 'Tea',
      'name_norm': 'tea',
      'kind': 'GOODS',
      'price_minor': 1000,
      'currency_code': 'SYP',
      'is_favorite': 1,
      'is_active': 1,
      'created_at': now,
      'updated_at': now,
    });
  });
  tearDown(() async {
    FeatureGate.reset();
    await database.close();
  });

  final save = key('sale-save');
  final banner = key('sale-shift-banner');
  final question = key('no-shift-dialog');

  /// The sale screen behind a button, so that a second sale is made in the
  /// same run of the app (the saved invoice takes the sale screen's place).
  Future<void> pumpShop(WidgetTester tester) async {
    await pumpShifts(
      tester,
      database,
      host(
        (context) => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const SaleScreen()),
        ),
      ),
      size: const Size(600, 1200),
    );
  }

  Future<void> openSale(WidgetTester tester) async {
    await tester.tap(key('open-it'));
    await animated(tester);
    await settle(tester, 12);
    expect(find.byType(SaleScreen), findsOneWidget);
  }

  Future<void> backToShop(WidgetTester tester) async {
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await animated(tester);
    expect(key('open-it'), findsOneWidget);
  }

  /// One tea into the cart, through the sheet, untouched.
  Future<void> addTea(WidgetTester tester) async {
    await tester.tap(find.text('Tea'));
    await animated(tester);
    expect(find.byType(QuantitySheet), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await animated(tester);
  }

  Future<void> tapSave(WidgetTester tester) async {
    await tester.tap(save);
    await settle(tester, 30);
  }

  Future<List<Map<String, Object?>>> invoices(WidgetTester tester) =>
      onDb(tester, () => database.db.query('invoices', orderBy: 'id'));

  Future<void> rule(WidgetTester tester, NoShiftRule rule) => onDb(
        tester,
        () async {
          await SettingsRepository(database.db)
              .setString(SettingsKeys.shiftNoShiftRule, rule.db);
          return true;
        },
      );

  shiftTest('shifts OFF: no banner, no question — one tap saves, as before',
      (tester) async {
    await pumpShop(tester);
    await openSale(tester);
    expect(banner, findsNothing);
    await addTea(tester);
    await tapSave(tester);
    expect(question, findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SaleInvoiceScreen), findsOneWidget);
    final invoice = (await invoices(tester)).single;
    expect(invoice['shift_id'], isNull);
    // Even the forbidding rule means nothing while shifts are off.
    await rule(tester, NoShiftRule.forbid);
    await backToShop(tester);
    await openSale(tester);
    await addTea(tester);
    await tapSave(tester);
    expect(question, findsNothing);
    expect(await invoices(tester), hasLength(2));
  });

  shiftTest('a shift is OPEN: no banner, ONE tap on Save, and the sale is in '
      'the shift — under either rule', (tester) async {
    FeatureGate.switchOn([Feature.shifts]);
    final shift =
        await onDb(tester, () => ShiftRepository(database.db).open());
    for (final noShift in NoShiftRule.values) {
      await rule(tester, noShift);
      await pumpShop(tester);
      await openSale(tester);
      expect(banner, findsNothing, reason: noShift.name);
      await addTea(tester);
      await tapSave(tester);
      expect(question, findsNothing, reason: noShift.name);
      expect(find.byType(AlertDialog), findsNothing, reason: noShift.name);
      expect(find.byType(BottomSheet), findsNothing, reason: noShift.name);
      expect(find.byType(SaleInvoiceScreen), findsOneWidget,
          reason: noShift.name);
    }
    final saved = await invoices(tester);
    expect(saved, hasLength(2));
    expect(saved.every((row) => row['shift_id'] == shift.id), isTrue);
  });

  shiftTest('PROMPT: the banner says so; the first Save asks ONCE — "Sell '
      'without a shift" is remembered', (tester) async {
    FeatureGate.switchOn([Feature.shifts]);
    await pumpShop(tester);
    await openSale(tester);
    expect(banner, findsOneWidget);
    expect(find.text('No shift is open'), findsOneWidget);
    await addTea(tester);

    // Closing the question saves nothing and remembers nothing.
    await tapSave(tester);
    expect(question, findsOneWidget);
    expect(key('no-shift-without'), findsOneWidget);
    expect(
      textOf(tester, 'no-shift-message'),
      'Open a shift now, or save this sale without one.',
    );
    await tester.tap(key('no-shift-cancel'));
    await animated(tester);
    expect(find.byType(SaleScreen), findsOneWidget);
    expect(await invoices(tester), isEmpty);

    await tapSave(tester);
    expect(question, findsOneWidget);
    await tester.tap(key('no-shift-without'));
    await settle(tester, 40);
    expect(find.byType(SaleInvoiceScreen), findsOneWidget);
    expect((await invoices(tester)).single['shift_id'], isNull);

    // The next sale: the banner is still there, the question is not.
    await backToShop(tester);
    await openSale(tester);
    expect(banner, findsOneWidget);
    await addTea(tester);
    await tapSave(tester);
    expect(question, findsNothing);
    expect(find.byType(SaleInvoiceScreen), findsOneWidget);
    expect(await invoices(tester), hasLength(2));
    expect(await onDb(tester, () => allShifts(database)), isEmpty);
  });

  shiftTest('PROMPT → "Open shift": the float is asked, and the sale that was '
      'being saved IS saved, in the new shift', (tester) async {
    FeatureGate.switchOn([Feature.shifts]);
    await pumpShop(tester);
    await openSale(tester);
    await addTea(tester);
    await tapSave(tester);
    await tester.tap(key('no-shift-open'));
    await animated(tester);
    expect(key('open-shift-sheet'), findsOneWidget);
    await tester.enterText(key('open-shift-amount-SYP'), '5000');
    await tester.tap(key('open-shift-save'));
    await settle(tester, 60);
    await until(
      tester,
      () => find.byType(SaleInvoiceScreen).evaluate().isNotEmpty,
      what: 'the saved sale',
    );
    final shift = (await onDb(tester, () => allShifts(database))).single;
    expect(shift.cash.single.flow.openingMinor, 5000);
    expect((await invoices(tester)).single['shift_id'], shift.id);

    // From here on: a shift is open, one tap.
    await backToShop(tester);
    await openSale(tester);
    expect(banner, findsNothing);
    await addTea(tester);
    await tapSave(tester);
    expect(question, findsNothing);
    expect(await invoices(tester), hasLength(2));
  });

  shiftTest('PROMPT → "Open shift" but the sheet is closed: nothing is saved',
      (tester) async {
    FeatureGate.switchOn([Feature.shifts]);
    await pumpShop(tester);
    await openSale(tester);
    await addTea(tester);
    await tapSave(tester);
    await tester.tap(key('no-shift-open'));
    await animated(tester);
    expect(key('open-shift-sheet'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await animated(tester);
    expect(find.byType(SaleScreen), findsOneWidget);
    expect(await invoices(tester), isEmpty);
    // And the question comes again.
    await tapSave(tester);
    expect(question, findsOneWidget);
  });

  shiftTest('FORBID: Save is refused every time, with the way on — "Open '
      'shift"', (tester) async {
    FeatureGate.switchOn([Feature.shifts]);
    await rule(tester, NoShiftRule.forbid);
    await pumpShop(tester);
    await openSale(tester);
    expect(banner, findsOneWidget);
    await addTea(tester);

    for (var i = 0; i < 2; i++) {
      await tapSave(tester);
      expect(question, findsOneWidget);
      expect(key('no-shift-without'), findsNothing);
      expect(
        textOf(tester, 'no-shift-message'),
        'A sale cannot be saved without an open shift.',
      );
      await tester.tap(key('no-shift-cancel'));
      await animated(tester);
      expect(await invoices(tester), isEmpty);
    }

    await tapSave(tester);
    await tester.tap(key('no-shift-open'));
    await animated(tester);
    await tester.tap(key('open-shift-save'));
    await settle(tester, 60);
    await until(
      tester,
      () => find.byType(SaleInvoiceScreen).evaluate().isNotEmpty,
      what: 'the saved sale',
    );
    final shift = (await onDb(tester, () => allShifts(database))).single;
    expect((await invoices(tester)).single['shift_id'], shift.id);
  });

  shiftTest('the banner\'s "Open shift": the shift opens, the banner goes, '
      'Save is one tap', (tester) async {
    FeatureGate.switchOn([Feature.shifts]);
    await rule(tester, NoShiftRule.forbid);
    await pumpShop(tester);
    await openSale(tester);
    await tester.tap(key('sale-shift-open'));
    await animated(tester);
    expect(key('open-shift-sheet'), findsOneWidget);
    await tester.enterText(key('open-shift-amount-SYP'), '1000');
    await tester.tap(key('open-shift-save'));
    await animated(tester);
    await until(
      tester,
      () => banner.evaluate().isEmpty,
      what: 'the banner to go',
    );
    // Opening a shift saves no sale.
    expect(find.byType(SaleScreen), findsOneWidget);
    expect(await invoices(tester), isEmpty);
    await addTea(tester);
    await tapSave(tester);
    expect(question, findsNothing);
    expect(find.byType(SaleInvoiceScreen), findsOneWidget);
  });

  shiftTest('"sell without a shift" is forgotten when a shift is opened or '
      'closed', (tester) async {
    FeatureGate.switchOn([Feature.shifts]);
    final container = await pumpShifts(tester, database, const SizedBox());
    expect(container.read(noShiftAcceptedProvider), isFalse);
    container.read(noShiftAcceptedProvider.notifier).accept();
    expect(container.read(noShiftAcceptedProvider), isTrue);
    refreshShiftData(container);
    expect(container.read(noShiftAcceptedProvider), isFalse);
  });
}
