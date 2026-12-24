import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/platform/native_bridge.dart';
import 'package:souqi/core/reports/xlsx_reader.dart';
import 'package:souqi/core/reports/xlsx_writer.dart';
import 'package:souqi/core/utils/normalize.dart';
import 'package:souqi/data/repositories/import_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/domain/models/product_import.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/products/import_screen.dart';
import 'package:souqi/features/products/import_text.dart';
import 'package:souqi/features/products/products_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'invoice_test_utils.dart' show FakeNativeBridge;
import 'permissions/permissions_test_kit.dart' show PermShop;
import 'purchases/purchase_test_kit.dart';

/// PRODUCTS FROM AN EXCEL FILE, ON SCREEN (app 2.0.6,
/// docs/inventory-design.md, Q20): the template, what the file would do, the
/// import and taking it back. What a row does: test/data/import_test.dart.
void main() {
  group('the words', () {
    const scope = ImportScope(
      places: {1: 'Shop', 7: 'المستودع'},
      suppliers: true,
    );

    test('every header of the template is understood in all three languages',
        () {
      final headers = importHeaders(scope);
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = lookupAppLocalizations(locale);
        final names = <String>{};
        for (final column in importColumns(scope)) {
          final name = importColumnName(l10n, column, scope.places);
          expect(headers[normalizeName(name)], column, reason: name);
          expect(names.add(normalizeName(name)), isTrue, reason: name);
        }
      }
    });

    test('a bare "Stock" only where there is one place; costs and stock only '
        'for whoever may', () {
      expect(importHeaders(scope)[normalizeName('Stock')], isNull);
      const one = ImportScope(places: {1: 'Shop'});
      expect(
        importHeaders(one)[normalizeName('الكمية')],
        importColumn(ImportField.stock, 1),
      );
      const less = ImportScope(places: {1: 'Shop'}, costs: false, stock: false);
      expect(importHeaders(less)[normalizeName('Cost')], isNull);
      expect(importHeaders(less)[normalizeName('Stock: Shop')], isNull);
      expect(
        importColumns(less).map((column) => column.field),
        isNot(contains(ImportField.supplier)),
      );
    });

    test('every problem says something in every language', () {
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = lookupAppLocalizations(locale);
        for (final problem in ImportProblem.values) {
          expect(
            importIssueText(
              l10n,
              ImportIssue(
                problem,
                column: importColumn(ImportField.packagePrice, 2),
                text: 'x',
                otherRow: 4,
                otherName: 'Y',
              ),
              places: scope.places,
              locale: locale.languageCode,
            ),
            isNotEmpty,
          );
        }
      }
    });
  });

  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late BuyingShop shop;
  late Directory folder;

  setUp(() => folder = Directory.systemTemp.createTempSync('souqi-import'));
  tearDown(() {
    DeviceGate.reset();
    folder.deleteSync(recursive: true);
  });

  /// The page's own menu, not that of a product on it.
  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.descendant(
      of: find.byType(AppBar),
      matching: find.byType(PopupMenuButton<void>),
    ));
    await animated(tester);
  }

  Future<void> open(WidgetTester tester, {PermShop? users}) async {
    shop = await onDb(
      tester,
      () => BuyingShop.open(
        database: users?.database,
        features: const [Feature.packages],
      ),
    );
    addTearDown(() => shop.shop.close());
  }

  Future<void> show(WidgetTester tester, Widget screen, {int? userId}) =>
      pumpAs(
        tester,
        shop.shop.database,
        screen,
        userId: userId,
        outputDir: folder,
      );

  FakeNativeBridge bridge(WidgetTester tester) =>
      appOf(tester).read(nativeBridgeProvider) as FakeNativeBridge;

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 600 && !done(); i++) {
      await settle(tester, 2);
    }
    expect(done(), isTrue, reason: 'timed out waiting');
    await settle(tester, 4);
  }

  bool shown(String name) => key(name).evaluate().isNotEmpty;

  Future<void> tap(WidgetTester tester, String name) =>
      reachAndTap(tester, key(name));

  /// Picks a file with [rows] and waits for the answer.
  Future<void> pick(WidgetTester tester, List<List<Object?>> rows) async {
    final bytes = XlsxWorkbook(
      moneyDecimals: 0,
      sheets: [
        XlsxSheet(
          name: 'A',
          rows: [
            for (final row in rows)
              [
                for (final cell in row)
                  switch (cell) {
                    null => null,
                    final int number => XlsxInt(number),
                    _ => XlsxText('$cell'),
                  },
              ],
          ],
        ),
      ],
    ).encode();
    final path = p.join(folder.path, 'list.xlsx');
    File(path).writeAsBytesSync(bytes);
    bridge(tester).anyFileToPick = PickedFile(name: 'list.xlsx', path: path);
    await tap(tester, 'import-pick');
    await until(tester, () => shown('import-rows') || shown('import-error'));
  }

  Future<int> products(WidgetTester tester) => onDb(
        tester,
        () async => (await shop.shop.db.query('products')).length,
      );

  permTest('the template is read back by the app: every column known, no row',
      (tester) async {
    await open(tester);
    await show(tester, const ProductsScreen());
    await openMenu(tester);
    await tester.tap(key('products-import'));
    await animated(tester);
    expect(find.byType(ProductImportScreen), findsOneWidget);
    await tap(tester, 'import-template');
    await until(tester, () => bridge(tester).saved.isNotEmpty);
    final path = bridge(tester).saved.single.path;
    final (rows, check) = await onDb(tester, () async {
      final rows = readXlsx(await File(path).readAsBytes());
      return (
        rows,
        checkImport(
          rows,
          headers: importHeaders(
            ImportScope(places: {shop.shop.place: 'The shop'}, suppliers: true),
          ),
          book: await ImportRepository(shop.shop.db).book(),
        ),
      );
    });
    expect(rows, hasLength(1));
    expect(check.rows, isEmpty);
    expect(
      check.columns.length + check.ignoredColumns.length,
      rows.single.cells.length,
    );
    // (The place is called by its name on this phone.)
    expect(check.ignoredColumns.length, lessThanOrEqualTo(1));

    bridge(tester).anyFileToPick = PickedFile(name: 't.xlsx', path: path);
    await tap(tester, 'import-pick');
    await until(tester, () => shown('import-error'));
    expect(textOf(tester, 'import-error'), 'No products in this file');
  });

  permTest('preview, import, and the whole of it taken back', (tester) async {
    await open(tester);
    final before = await products(tester);
    await show(tester, const ProductImportScreen());
    await pick(tester, [
      ['Name', 'Barcode', 'Price', 'Unit', 'Stock', 'Colour', 'Group'],
      ['Rice', '6211111111111', 5000, 'piece', 40, 'white', 'Food'],
      ['Sugar', null, 1500, null, 12, null, null],
      ['Salt', '6211111111111', 300, 'piece', null, null, null],
      ['Soap', null, 'cheap', 'barrel', null, null, null],
      ['Bulgur', null, 700, null, null, null, null],
    ]);
    // What is wrong comes first, and says why.
    expect(find.textContaining('is twice in the file (row 2)'), findsOneWidget);
    expect(find.textContaining('there is no unit'), findsOneWidget);
    expect(find.textContaining('is not a valid number'), findsOneWidget);
    expect(find.textContaining('Colour'), findsOneWidget);
    expect(find.textContaining('Food'), findsOneWidget);
    await tap(tester, 'import-show-update');
    expect(find.textContaining('1,500'), findsOneWidget);
    await tap(tester, 'import-show-fresh');
    expect(key('import-row-2'), findsOneWidget);
    expect(key('import-row-6'), findsOneWidget);
    expect(find.text('Import 3 products'), findsOneWidget);
    await tap(tester, 'import-update');
    expect(find.text('Import 2 products'), findsOneWidget);
    await tap(tester, 'import-update');

    expect(await products(tester), before, reason: 'nothing before yes');
    await tester.tap(key('import-start'));
    await animated(tester);
    await tester.tap(key('import-sure'));
    await until(tester, () => shown('import-last'));
    expect(find.text('The import is finished'), findsOneWidget);
    expect(textOf(tester, 'import-facts'), contains('New: 2'));
    expect(await products(tester), before + 2);
    expect(
      await onDb(tester, () async => (await shop.shop.has(shop.shop.sugar))!),
      12,
    );
    expect(
      await onDb(tester, () => shop.shop.audit('PRODUCT_IMPORT')),
      hasLength(1),
    );

    await tap(tester, 'import-undo');
    await tester.tap(key('import-undo-sure'));
    await until(tester, () => shown('import-undone'));
    expect(shown('import-last'), isFalse);
    final sugar = await onDb(tester, () => shop.shop.product(shop.shop.sugar));
    expect(sugar.priceMinor, isNot(1500));
    expect(
      await onDb(tester, () async => await shop.shop.has(shop.shop.sugar) ?? -1),
      -1,
      reason: 'not counted, as before',
    );
  });

  permTest('back from the preview is back to the page; nothing happened',
      (tester) async {
    await open(tester);
    await show(tester, const ProductImportScreen());
    await pick(tester, [
      ['Name', 'Price'],
      ['Rice', 5000],
    ]);
    await tester.binding.handlePopRoute();
    await animated(tester);
    expect(key('import-page'), findsOneWidget);
    expect(shown('import-last'), isFalse);
  });

  permTest('a file that is none, and one without headers, say so',
      (tester) async {
    await open(tester);
    await show(tester, const ProductImportScreen());
    final path = p.join(folder.path, 'x.pdf');
    File(path).writeAsStringSync('%PDF-1.7 nothing');
    bridge(tester).anyFileToPick = PickedFile(name: 'x.pdf', path: path);
    await tap(tester, 'import-pick');
    await until(tester, () => shown('import-error'));
    expect(textOf(tester, 'import-error'), contains('not an Excel file'));
    await pick(tester, [
      ['a', 'b'],
      [1, 2],
    ]);
    expect(textOf(tester, 'import-error'), contains('column headers'));
  });

  permTest('one that was cut short goes on from the page', (tester) async {
    await open(tester);
    await onDb(tester, () async {
      final repository = ImportRepository(shop.shop.db);
      final check = checkImport(
        [
          const XlsxRow(1, {0: XlsxValue('Name'), 1: XlsxValue('Price')}),
          for (var i = 2; i < 5; i++)
            XlsxRow(i, {0: XlsxValue('P$i'), 1: const XlsxValue('5')}),
        ],
        headers: importHeaders(const ImportScope(places: {})),
        book: await repository.book(),
      );
      await repository.prepare(
        check,
        options: const ImportOptions(),
        fileName: 'half.xlsx',
      );
      return true;
    });
    final before = await products(tester);
    await show(tester, const ProductImportScreen());
    await settle(tester);
    expect(textOf(tester, 'import-stopped'), contains('0 of 3'));
    await tap(tester, 'import-resume');
    await until(tester, () => !shown('import-stopped') && shown('import-last'));
    expect(await products(tester), before + 3);
  });

  permTest('not while stock is off', (tester) async {
    await open(tester);
    FeatureGate.reset();
    await show(tester, const ProductsScreen());
    await openMenu(tester);
    expect(key('products-merge-duplicates'), findsOneWidget);
    expect(key('products-import'), findsNothing);
  });

  permTest('greyed on a counter', (tester) async {
    await open(tester);
    DeviceGate.role = DeviceRole.client;
    await show(tester, const ProductsScreen());
    await openMenu(tester);
    expect(
      tester.widget<PopupMenuItem<void>>(key('products-import')).enabled,
      isFalse,
    );
  });

  permTest('who sees no costs and may not count gets neither column',
      (tester) async {
    final users = await onDb(tester, PermShop.open);
    await open(tester, users: users);
    await show(
      tester,
      const ProductImportScreen(),
      userId: users.cashier.id,
    );
    await pick(tester, [
      ['Name', 'Price', 'Cost', 'Stock'],
      ['Rice', 5000, 4000, 9],
    ]);
    expect(textOf(tester, 'import-ignored'), contains('Cost'));
    expect(textOf(tester, 'import-ignored'), contains('Stock'));
  });
}
