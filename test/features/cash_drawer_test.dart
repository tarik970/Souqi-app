import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/platform/native_bridge.dart';
import 'package:souqi/core/printing/escpos.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/invoice/invoice_settings_screen.dart';
import 'package:souqi/features/sale/sale_invoice_screen.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import '../settle.dart';
import 'invoice_test_utils.dart';

/// THE CASH DRAWER (app 2.0.5): opened by the receipt printer, with a sale or
/// by hand, and every opening in the activity log.
void main() {
  setUpAll(sqfliteFfiInit);

  const address = 'AA:BB:CC:DD:EE:FF';
  late AppDatabase database;
  late FakeNativeBridge bridge;

  setUp(() async {
    database = await openTestDb();
    bridge = FakeNativeBridge();
  });
  tearDown(() async => database.close());

  Finder key(String value) => find.byKey(ValueKey(value));

  Future<void> store(WidgetTester tester, Map<String, String> values) =>
      tester.runAsync(() async {
        for (final MapEntry(:key, :value) in values.entries) {
          await database.db.insert(
            'settings',
            {'key': key, 'value': value, 'updated_at': 0},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      });

  Future<void> printer(
    WidgetTester tester, {
    String language = 'ESCPOS',
    String drawer = 'CASH',
  }) =>
      store(tester, {
        'printer_mac': address,
        'printer_name': 'Printer',
        'printer_languages': jsonEncode({address: language}),
        'cash_drawer': drawer,
      });

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1200, 5200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          databaseProvider.overrideWithValue(database),
          nativeBridgeProvider.overrideWithValue(bridge),
          printerRetryWindowProvider.overrideWithValue(Duration.zero),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      ),
    );
    await settleRounds(tester, 14);
  }

  Future<List<Map<String, Object?>>> openings(WidgetTester tester) async =>
      (await tester.runAsync(
        () => database.db.query(
          'audit_log',
          where: 'action = ?',
          whereArgs: [AuditAction.drawerOpen.db],
        ),
      ))!;

  /// The jobs that were the drawer's command.
  int kicks() => bridge.printed
      .where((job) => job.bytes.toString() == EscPos.openDrawer.toString())
      .length;

  Future<void> sellSomething(WidgetTester tester) async {
    await tester.runAsync(
      () => database.db.insert('products', {
        'name': 'Sugar',
        'name_norm': 'sugar',
        'kind': 'GOODS',
        'price_minor': 1500,
        'currency_code': 'SYP',
        'is_favorite': 1,
        'is_active': 1,
        'created_at': 0,
        'updated_at': 0,
      }),
    );
    await pump(tester, const SaleScreen());
    await tester.tap(find.text('Sugar'));
    await settleRounds(tester, 26);
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await settleRounds(tester, 26);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settleRounds(tester, 24);
    expect(find.byType(SaleInvoiceScreen), findsOneWidget);
  }

  test('the command: a pulse on pin 2, then one on pin 5', () {
    expect(EscPos.openDrawer, [
      0x1B, 0x70, 0, 0x19, 0xFA, //
      0x1B, 0x70, 1, 0x19, 0xFA,
    ]);
  });

  test('when it opens by itself, and only on a printer that can', () {
    expect(DrawerOpening.none.opensFor(paidNow: true), isFalse);
    expect(DrawerOpening.never.opensFor(paidNow: true), isFalse);
    expect(DrawerOpening.cash.opensFor(paidNow: true), isTrue);
    expect(DrawerOpening.cash.opensFor(paidNow: false), isFalse);
    expect(DrawerOpening.all.opensFor(paidNow: false), isTrue);
    expect(DrawerOpening.fromDb('SOMETHING NEW'), DrawerOpening.none);
    for (final opening in DrawerOpening.values) {
      final settings = InvoiceSettings(cashDrawer: opening);
      expect(
        InvoiceSettings.fromMap(settings.toMap()).cashDrawer,
        opening,
      );
      expect(settings.canOpenDrawer, isFalse, reason: 'no printer');
    }
  });

  testWidgets('a cash sale opens it, and the log says with which sale',
      (tester) async {
    await printer(tester);
    await sellSomething(tester);
    expect(kicks(), 1);
    final line = (await openings(tester)).single;
    final details = jsonDecode(line['details']! as String) as Map;
    expect(details['invoice_no'], 1);
    expect(details.containsKey('by_hand'), isFalse);
  });

  testWidgets('no drawer, "never", or a printer in label mode: a sale sends '
      'nothing', (tester) async {
    for (final (language, drawer) in [
      ('ESCPOS', ''),
      ('ESCPOS', 'NEVER'),
      ('TSPL', 'ALL'),
    ]) {
      await tester.runAsync(() => database.db.delete('products'));
      await printer(tester, language: language, drawer: drawer);
      await sellSomething(tester);
      expect(bridge.printed, isEmpty, reason: '$language $drawer');
    }
    expect(await openings(tester), isEmpty);
  });

  testWidgets('the printer is off: the sale is saved all the same, it is '
      'said, and the log says nothing', (tester) async {
    await printer(tester);
    bridge.printError = const OutputException(OutputFailure.printerUnreachable);
    await sellSomething(tester);
    await settleRounds(tester, 24);
    expect(key('drawer-not-opened'), findsOneWidget);
    expect(await openings(tester), isEmpty);
    final sales =
        await tester.runAsync(() => database.db.query('invoices'));
    expect(sales, hasLength(1));
  });

  testWidgets('by hand from the sale menu: opened and logged without a sale; '
      'no button without a drawer', (tester) async {
    await printer(tester, drawer: 'NEVER');
    await pump(tester, const SaleScreen());
    await tester.tap(find.byType(PopupMenuButton<void>));
    await settleRounds(tester, 20);
    await tester.tap(key('sale-menu-drawer'));
    await settleRounds(tester, 20);
    expect(kicks(), 1);
    final line = (await openings(tester)).single;
    expect(jsonDecode(line['details']! as String), {'by_hand': 1});

    await printer(tester, drawer: '');
    await pump(tester, const SaleScreen());
    await tester.tap(find.byType(PopupMenuButton<void>));
    await settleRounds(tester, 20);
    expect(find.text('Quick item'), findsOneWidget);
    expect(key('sale-menu-drawer'), findsNothing);
  });

  testWidgets('the setting: switched on it opens on cash sales, and can be '
      'changed; in label mode it is greyed and says why', (tester) async {
    await printer(tester, drawer: '');
    await pump(tester, const InvoiceSettingsScreen());
    Future<String> stored() async => (await tester.runAsync(
          () => database.db.query(
            'settings',
            where: "key = 'cash_drawer'",
          ),
        ))!
            .single['value']! as String;
    await tester.ensureVisible(key('cash-drawer'));
    expect(key('cash-drawer-all'), findsNothing);
    await tester.tap(key('cash-drawer'));
    await settleRounds(tester, 10);
    expect(await stored(), 'CASH');
    await tester.ensureVisible(key('cash-drawer-all'));
    await tester.tap(key('cash-drawer-all'));
    await settleRounds(tester, 10);
    expect(await stored(), 'ALL');

    await printer(tester, language: 'TSPL', drawer: 'ALL');
    await pump(tester, const InvoiceSettingsScreen());
    await tester.ensureVisible(key('cash-drawer'));
    final tile = tester.widget<SwitchListTile>(key('cash-drawer'));
    expect(tile.onChanged, isNull);
    expect(tile.value, isFalse);
    expect(find.textContaining('Not possible in label mode'), findsOneWidget);
  });
}
