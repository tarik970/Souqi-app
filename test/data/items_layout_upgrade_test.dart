import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/utils/normalize.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/invoice/invoice_view.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// THE 1.0.3 CUSTOMER UPDATES (app 1.4.4).
///
/// 1.0.3+4, on the hotfix line (branch `hotfix/1.0.x`, schema 9), wrote the
/// "Items layout" setting as one settings row, `invoice_items_layout` =
/// `list` / `table`. A shop that chose Table there and installs this
/// version over it must still get its table: the row goes through every
/// migration from 9 to today untouched, and the invoice reads it.
///
/// The old database is built the way migration_test builds one: main's own
/// migrations 1–9 — byte for byte the hotfix line's (on that branch
/// `lib/data/db` is exactly 1.0.2's; main only ADDED migrations 10–14) —
/// then filled with raw inserts, as 1.0.3 wrote its rows.
void main() {
  setUpAll(sqfliteFfiInit);

  /// A database exactly as 1.0.3+4 left it, with [layout] stored (null =
  /// no row: a shop that never touched the setting).
  Future<String> oldShop(String name, {required String? layout}) async {
    final dir = await databaseFactoryFfi.getDatabasesPath();
    final path = '$dir/souqi_items_layout_$name.db';
    await databaseFactoryFfi.deleteDatabase(path);
    final old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 9,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          for (final m in AppDatabase.migrations) {
            if (m.version <= 9) await m.apply(db);
          }
        },
      ),
    );
    expect(await old.getVersion(), 9);
    await old.insert('settings',
        {'key': 'shop_name', 'value': 'بقالة البركة', 'updated_at': 1});
    if (layout != null) {
      // What 1.0.3's settings notifier wrote when the owner chose it.
      await old.insert('settings', {
        'key': 'invoice_items_layout',
        'value': layout,
        'updated_at': 2,
      });
    }
    final invoice = await insertInvoice(old,
        invoiceNo: 1, subtotalMinor: 21250 + 9000);
    Future<void> item(String product, String? code, String? unit, int qty,
        int price, int order) async {
      await old.insert('invoice_items', {
        'invoice_id': invoice,
        'sort_order': order,
        'product_name': product,
        'product_name_norm': normalizeName(product),
        'product_code': code,
        'kind': 'GOODS',
        'unit_name': unit,
        'qty_thousandths': qty,
        'orig_unit_price_minor': price,
        'orig_currency_code': 'SYP',
        'orig_rate_num': 1,
        'orig_rate_den': 1,
        'unit_price_minor': price,
        'line_total_minor': price * qty ~/ 1000,
      });
    }

    await item('سكر', '101', 'كغ', 2500, 8500, 0);
    await item('شاي', null, null, 2000, 4500, 1);
    await old.close();
    return path;
  }

  Future<({AppDatabase database, ProviderContainer container})> update(
      WidgetTester tester, String path) async {
    final database =
        await AppDatabase.open(factory: databaseFactoryFfi, path: path);
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(database)],
    );
    addTearDown(() async {
      container.dispose();
      await tester.runAsync(database.close);
    });
    return (database: database, container: container);
  }

  testWidgets('a 1.0.3+4 shop that chose Table gets its table after the '
      'update, without doing anything', (tester) async {
    final opened = (await tester.runAsync(() async {
      final path = await oldShop('table', layout: 'table');
      final now = await update(tester, path);
      expect(await now.database.db.getVersion(), AppDatabase.schemaVersion);
      expect(AppDatabase.schemaVersion, 14);
      // The row went through every migration as it was.
      final row = (await now.database.db.query('settings',
              where: 'key = ?', whereArgs: [SettingsKeys.invoiceItemsLayout]))
          .single;
      expect(row['value'], 'table');
      final settings =
          await now.container.read(invoiceSettingsProvider.future);
      final invoice =
          await now.container.read(invoiceRepositoryProvider).getByNumber(1);
      final currencies = await now.container.read(currenciesProvider.future);
      return (
        settings: settings,
        invoice: invoice!,
        currencies: {for (final c in currencies) c.code: c},
      );
    }))!;
    expect(opened.settings.itemsLayout, InvoiceItemsLayout.table);
    expect(opened.invoice.items, hasLength(2));

    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: opened.settings.printableDots.toDouble(),
          child: InvoiceView(
            invoice: opened.invoice,
            settings: opened.settings,
            currencies: opened.currencies,
          ),
        ),
      ),
    );
    final table = find.byKey(const ValueKey('invoice-items-table'));
    expect(table, findsOneWidget);
    expect(find.descendant(of: table, matching: find.text('الصنف')),
        findsOneWidget);
    expect(find.descendant(of: table, matching: find.text('2.5 كغ')),
        findsOneWidget);
    expect(find.descendant(of: table, matching: find.text('21,250')),
        findsOneWidget);
    expect(find.descendant(of: table, matching: find.text('شاي')),
        findsOneWidget);
    expect(find.text('×'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (name, stored) in [('no row', null), ('list', 'list'),
    ('a later value', 'grid')]) {
    testWidgets('a 1.0.3+4 shop with $name keeps the list', (tester) async {
      final settings = (await tester.runAsync(() async {
        final now = await update(tester, await oldShop(
            name.replaceAll(' ', '_'),
            layout: stored));
        final rows = await now.database.db.query('settings',
            where: 'key = ?', whereArgs: [SettingsKeys.invoiceItemsLayout]);
        // Nothing invents a row; nothing rewrites one.
        expect(rows.map((r) => r['value']), stored == null ? isEmpty : [stored]);
        return now.container.read(invoiceSettingsProvider.future);
      }))!;
      expect(settings.itemsLayout, InvoiceItemsLayout.list);
    });
  }
}
