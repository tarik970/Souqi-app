import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/reports/xlsx_reader.dart';
import 'package:souqi/core/reports/xlsx_writer.dart';
import 'package:souqi/core/utils/normalize.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/average_costs.dart';
import 'package:souqi/data/repositories/import_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/purchase_repository.dart';
import 'package:souqi/data/repositories/purchase_switch.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/supplier_repository.dart';
import 'package:souqi/data/repositories/unit_repository.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/product_import.dart';
import 'package:souqi/domain/models/purchase.dart';
import 'package:souqi/domain/models/supplier.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// PRODUCTS FROM AN EXCEL FILE (app 2.0.6, docs/inventory-design.md, Q20).
void main() {
  setUpAll(sqfliteFfiInit);

  group('reading .xlsx', () {
    test('what the app writes itself comes back', () {
      final bytes = XlsxWorkbook(
        moneyDecimals: 2,
        sheets: [
          XlsxSheet(name: 'A', rows: [
            [const XlsxText('الاسم'), null, const XlsxText('a & <b> "c"')],
            [],
            [const XlsxInt(-1234), const XlsxMoney(1999, decimals: 2)],
          ]),
          XlsxSheet(name: 'B', rows: [
            [const XlsxText('no')],
          ]),
        ],
      ).encode();
      final rows = readXlsx(bytes);
      expect([for (final row in rows) row.number], [1, 3]);
      expect(rows.first.cells, {
        0: const XlsxValue('الاسم'),
        2: const XlsxValue('a & <b> "c"'),
      });
      expect(rows.last.cells, {
        0: const XlsxValue('-1234', isNumber: true),
        1: const XlsxValue('19.99', isNumber: true),
      });
    });

    test('what Excel writes: shared strings with several runs, prefixes, '
        'formulas, errors, hidden sheets, cells without a reference', () {
      Uint8List book(Map<String, String> parts) {
        final archive = Archive();
        for (final e in parts.entries) {
          archive.addFile(ArchiveFile.string(e.key, e.value));
        }
        return ZipEncoder().encodeBytes(archive);
      }

      final rows = readXlsx(book({
        'xl/workbook.xml': '<x:workbook xmlns:r="r"><x:sheets>'
            '<x:sheet name="old" sheetId="1" state="hidden" r:id="rId7"/>'
            '<x:sheet name="new" sheetId="2" r:id="rId9"/></x:sheets></x:workbook>',
        'xl/_rels/workbook.xml.rels': '<Relationships>'
            '<Relationship Id="rId7" Target="worksheets/sheet1.xml"/>'
            '<Relationship Id="rId9" Target="/xl/worksheets/Sheet5.xml"/>'
            '</Relationships>',
        'xl/worksheets/sheet1.xml': '<worksheet/>',
        'xl/worksheets/sheet5.xml': '''<?xml version="1.0"?><!-- <row> -->
<x:worksheet><x:cols><x:col min="1"/></x:cols><x:sheetData>
<x:row r="4"><x:c r="B4" t="s"><x:v>1</x:v></x:c><x:c r="AA4" s="3"><x:v>6.2100000000000E+12</x:v></x:c></x:row>
<x:row><x:c t="str"><x:f>A1&amp;"x"</x:f><x:v>sum</x:v></x:c><x:c t="e"><x:v>#N/A</x:v></x:c><x:c/><x:c t="b"><x:v>1</x:v></x:c></x:row>
<x:row r="9" spans="1:2"/>
</x:sheetData><x:row r="99"><x:c><x:v>1</x:v></x:c></x:row></x:worksheet>''',
        'xl/sharedStrings.xml': '<sst><si><t>zero</t></si>'
            '<si><r><rPr/><t xml:space="preserve">Tea </t></r><r><t>&#1571;_x000D_</t></r>'
            '<rPh><t>no</t></rPh></si></sst>',
      }));
      expect([for (final row in rows) row.number], [4, 5]);
      expect(rows.first.cells, {
        1: const XlsxValue('Tea أ'),
        26: const XlsxValue('6210000000000', isNumber: true),
      });
      expect(rows.last.cells, {
        0: const XlsxValue('sum'),
        1: const XlsxValue('#N/A'),
        3: const XlsxValue('1'),
      });
    });

    test('a number is the one Excel shows, not the bits it keeps', () {
      expect(plainNumber('19.989999999999998'), '19.99');
      expect(plainNumber('0.1'), '0.1');
      expect(plainNumber('1.0000000000000001E-2'), '0.01');
      expect(plainNumber('-2.50'), '-2.5');
      expect(plainNumber('5449000000996'), '5449000000996');
      expect(plainNumber('5.449000000996E+12'), '5449000000996');
      expect(plainNumber('100'), '100');
      expect(plainNumber('1E2'), '100');
      expect(plainNumber('0'), '0');
      expect(plainNumber('0.0'), '0');
      expect(plainNumber('abc'), isNull);
      expect(plainNumber('1e300'), isNull);
    });

    test('files that are no workbook say so', () {
      XlsxProblem? problem(List<int> bytes) {
        try {
          readXlsx(Uint8List.fromList(bytes));
          return null;
        } on XlsxReadException catch (e) {
          return e.problem;
        }
      }

      expect(problem([]), XlsxProblem.notAWorkbook);
      expect(problem(utf8.encode('name,price')), XlsxProblem.notAWorkbook);
      expect(
        problem([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1]),
        XlsxProblem.oldOrLocked,
      );
      expect(problem([0x50, 0x4B, 3, 4, 9, 9, 9, 9]), XlsxProblem.notAWorkbook);
      final zip = Archive()..addFile(ArchiveFile.string('a.txt', 'a'));
      expect(
        problem(ZipEncoder().encodeBytes(zip)),
        XlsxProblem.notAWorkbook,
      );
    });
  });

  late AppDatabase app;
  late Database db;
  late ImportRepository imports;
  late StockRepository stock;
  late int place;
  late int piece;
  late int carton;
  late int sugar;

  setUp(() async {
    app = await openTestDb();
    db = app.db;
    imports = ImportRepository(db);
    stock = StockRepository(db);
    await stock.switchOn();
    place = (await stock.here())!.id;
    piece = await UnitRepository(db).ensureUnit('قطعة', 'piece');
    carton = await UnitRepository(db).ensureUnit('كرتونة', 'carton');
    sugar = await insertProduct(db, name: 'Sugar', unitId: piece);
    await db.update(
      'products',
      {'barcode': '5449000000996', 'code': 'S1', 'price_minor': 5000},
      where: 'id = ?',
      whereArgs: [sugar],
    );
  });
  tearDown(() => app.close());

  final headers = {
    for (final e in {
      'Name': importColumn(ImportField.name),
      'Code': importColumn(ImportField.code),
      'Barcode': importColumn(ImportField.barcode),
      'Unit': importColumn(ImportField.unit),
      'Price': importColumn(ImportField.price),
      'Currency': importColumn(ImportField.currency),
      'Cost': importColumn(ImportField.cost),
      'Cost currency': importColumn(ImportField.costCurrency),
      'Group': importColumn(ImportField.group),
      'Supplier': importColumn(ImportField.supplier),
      'P1': importColumn(ImportField.packageUnit, 1),
      'P1 x': importColumn(ImportField.packageFactor, 1),
      'P1 b': importColumn(ImportField.packageBarcode, 1),
      'P1 p': importColumn(ImportField.packagePrice, 1),
      'P2': importColumn(ImportField.packageUnit, 2),
      'P2 x': importColumn(ImportField.packageFactor, 2),
    }.entries)
      normalizeName(e.key): e.value,
  };

  /// Rows as a person types them: a number is a number cell.
  Future<ImportCheck> check(List<List<Object?>> rows) async => checkImport(
        [
          for (final (at, row) in rows.indexed)
            XlsxRow(at + 1, {
              for (final (column, cell) in row.indexed)
                if (cell != null)
                  column: XlsxValue('$cell', isNumber: cell is num),
            }),
        ],
        headers: {
          ...headers,
          'stock': importColumn(ImportField.stock, place),
        },
        book: await imports.book(language: 'en'),
      );

  Future<int> import(
    ImportCheck checked, [
    ImportOptions options = const ImportOptions(),
  ]) async {
    final id =
        await imports.prepare(checked, options: options, fileName: 'list.xlsx');
    await imports.resume(id);
    return id;
  }

  List<Object?> problems(ImportRow row) =>
      [for (final issue in row.issues) issue.problem];

  Future<Map<String, Object?>> product(String name) async =>
      (await db.query('products', where: 'name = ?', whereArgs: [name])).single;

  Future<int?> level(int id) async => (await db.query(
        'stock_levels',
        where: 'product_id = ? AND counted_at IS NOT NULL',
        whereArgs: [id],
      ))
          .firstOrNull?['qty_thousandths'] as int?;

  /// Everything an import touches, without the stamps.
  Future<String> picture() async => jsonEncode([
        await db.rawQuery('SELECT id, name, name_norm, code, barcode, unit_id, '
            'price_minor, currency_code, cost_minor, cost_currency_code, '
            'group_id, supplier_id, is_active FROM products '
            'WHERE is_active = 1 ORDER BY id'),
        await db.rawQuery('SELECT id, product_id, unit_id, factor_thousandths, '
            'barcode, price_minor FROM product_packages k WHERE EXISTS '
            '(SELECT 1 FROM products p WHERE p.id = k.product_id '
            'AND p.is_active = 1) ORDER BY id'),
        await db.rawQuery('SELECT product_id, qty_thousandths, counted_at '
            'FROM stock_levels WHERE counted_at IS NOT NULL '
            'ORDER BY product_id, location_id'),
        await db.rawQuery('SELECT id FROM product_groups WHERE is_active = 1'),
        await db.rawQuery('SELECT id FROM suppliers WHERE is_active = 1'),
      ]);

  group('checking', () {
    test('the header row is found under a title, whatever the order; what is '
        'not known is left out', () async {
      final checked = await check([
        ['My shop'],
        [],
        ['Price', 'Colour', 'NAME', 'Price'],
        [100, 'red', 'Tea'],
      ]);
      expect(checked.columns.keys, [0, 2]);
      expect(checked.ignoredColumns, ['Colour', 'Price']);
      expect(checked.rows.single.name, 'Tea');
      expect(checked.rows.single.number, 4);
      await expectLater(
        check([
          ['a', 'b'],
          ['Tea', 1],
        ]),
        throwsA(isA<ImportHeaderException>()),
      );
    });

    test('new, changed, the same; found by barcode, code or name', () async {
      final checked = await check([
        ['Name', 'Barcode', 'Code', 'Price'],
        ['Tea', null, null, 700],
        ['Sugar 1 kg', 5449000000996, null, 5000],
        [null, null, 's-1', 5000],
      ]);
      expect([for (final row in checked.rows) row.kind], [
        ImportKind.fresh,
        ImportKind.update,
        ImportKind.error, // the same product again
      ]);
      expect(checked.rows[1].changes.single.to, 'Sugar 1 kg');
      expect(problems(checked.rows[2]), [ImportProblem.productTwice]);
      expect(checked.rows[2].issues.single.otherRow, 3);
      final again = await check([
        ['Name', 'Price'],
        [' sugar ', 5000],
      ]);
      // (Only the way it is written differs: that is a change of the name.)
      expect(again.rows.single.changes.single.column.field, ImportField.name);
      final same = await check([
        ['Code', 'Price'],
        ['S1', 5000],
      ]);
      expect(same.rows.single.kind, ImportKind.same);
    });

    test('every row says what is wrong with it', () async {
      await db.insert('product_packages', {
        'product_id': sugar,
        'unit_id': carton,
        'factor_thousandths': 24000,
        'barcode': '999',
        'created_at': 1,
      });
      Future<List<Object?>> one(Map<String, Object?> cells) async => problems(
            (await check([
              ['Name', ...cells.keys],
              ['New', ...cells.values],
            ]))
                .rows
                .single,
          );
      expect(await one({'Price': 1}), isEmpty);
      expect(await one({'Price': null, 'Group': 'x'}),
          [ImportProblem.priceMissing]);
      expect(await one({'Price': 'x'}), [ImportProblem.badNumber]);
      expect(await one({'Price': -1}), [ImportProblem.badNumber]);
      expect(await one({'Price': 1.5}), [ImportProblem.badNumber]);
      expect(await one({'Price': '1,500'}), [ImportProblem.badNumber]);
      expect(await one({'Price': '1,500,000'}), isEmpty);
      expect(await one({'Price': 1, 'Cost': 1.5}), isEmpty);
      expect(await one({'Price': 1, 'Cost': '1,500'}),
          [ImportProblem.badNumber]);
      expect(await one({'Price': 1, 'Unit': 'barrel'}),
          [ImportProblem.unknownUnit]);
      expect(await one({'Price': 1, 'Unit': 'Koli'}), isEmpty);
      expect(await one({'Price': 1, 'Currency': 'XXX'}),
          [ImportProblem.unknownCurrency]);
      expect(await one({'Price': 1, 'Barcode': '999'}),
          [ImportProblem.barcodeTaken]);
      expect(await one({'Price': 1, 'P1': 'carton'}),
          [ImportProblem.packageFactorMissing]);
      expect(await one({'Price': 1, 'P1': 'carton', 'P1 x': 0}),
          [ImportProblem.badNumber]);
      expect(await one({'Price': 1, 'P1 x': 5}),
          [ImportProblem.packageUnitMissing]);
      expect(await one({'Price': 1, 'P1': 'piece', 'P1 x': 5}),
          [ImportProblem.packageUnitTwice]);
      expect(
        await one({'Price': 1, 'P1': 'carton', 'P1 x': 5, 'P1 b': '5449000000996'}),
        [ImportProblem.barcodeTaken],
      );
      expect(await one({'Price': 1, 'stock': 'many'}),
          [ImportProblem.badNumber]);
      expect(await one({'Price': 1, 'stock': 0}), isEmpty);

      final twice = await check([
        ['Name', 'Barcode', 'Price', 'P1', 'P1 x', 'P1 b'],
        ['A', '111', 1, null, null, null],
        ['B', '111', 1, null, null, null],
        ['C', '222', 1, 'carton', 5, '111'],
        ['a', '333', 1, null, null, null],
        ['Sugar', '444', 1, null, null, null],
      ]);
      expect([for (final row in twice.rows) problems(row)], [
        <Object>[],
        [ImportProblem.barcodeTwice],
        [ImportProblem.barcodeTwice],
        [ImportProblem.nameTwice],
        [ImportProblem.barcodeDiffers],
      ]);
      expect(twice.rows[2].issues.single.otherRow, 2);

      final sugarRow = await check([
        ['Code', 'Unit', 'Currency'],
        ['S1', 'kg', 'USD'],
      ]);
      expect(problems(sugarRow.rows.single),
          [ImportProblem.unitDiffers, ImportProblem.currencyDiffers]);
    });
  });

  test('a file is imported in one go, said once, and taken back whole',
      () async {
    final before = await picture();
    final lines = (await db.query('audit_log')).length;
    final checked = await check([
      [
        'Name', 'Barcode', 'Unit', 'Price', 'Cost', 'Group', 'Supplier', //
        'P1', 'P1 x', 'P1 b', 'P1 p', 'stock',
      ],
      ['Tea', '111', 'piece', 700, 500, 'Drinks', 'Ahmad', 'carton', 12, '112', 8000, 30],
      ['Coffee', null, null, '1500', null, 'drinks', null, null, null, null, null, null],
      ['Sugar', 5449000000996, null, 5500, 4000, 'Dry', 'Ahmad', 'carton', 24, null, null, 7.5],
      ['Bad', null, 'barrel', 1, null, 'Nothing', null, null, null, null, null, null],
    ]);
    expect(checked.newGroups, ['Drinks', 'Dry']);
    expect(checked.newSuppliers, ['Ahmad']);
    final id = await import(checked);
    final run = (await imports.last())!;
    expect(run.status, ImportStatus.done);
    expect((run.created, run.updated, run.counted, run.failed), (2, 1, 2, 0));

    final tea = await product('Tea');
    expect(tea['barcode'], '111');
    expect(tea['price_minor'], 700);
    expect(tea['cost_minor'], 500);
    expect(tea['group_id'], (await product('Coffee'))['group_id']);
    expect((await product('Coffee'))['price_minor'], 1500);
    expect(await level(tea['id']! as int), 30000);
    expect(await level(sugar), 7500);
    final packages = await db.query('product_packages', orderBy: 'id');
    expect(packages.first['price_minor'], 8000);
    expect(packages.last['factor_thousandths'], 24000);
    expect((await product('Sugar'))['price_minor'], 5500);
    final log = (await db.query('audit_log', orderBy: 'id')).skip(lines);
    expect(log.single['action'], 'PRODUCT_IMPORT');
    expect(jsonDecode(log.single['details']! as String), {
      'file': 'list.xlsx',
      'created': 2,
      'updated': 1,
      'counted': 2,
    });

    // The same file again: nothing left to do but one name to keep.
    final again = await check([
      ['Name', 'Barcode', 'Price', 'P1', 'P1 x', 'P1 b', 'stock'],
      ['Tea', '111', 700, 'carton', 12, '112', 99],
    ]);
    expect(again.rows.single.kind, ImportKind.same);
    expect(again.rows.single.stockKept, [place]);

    final undone = await imports.undo(id);
    expect((undone.deleted, undone.switchedOff, undone.restored, undone.kept),
        (1, 1, 1, 0));
    expect(await picture(), before);
    expect(await imports.last(), isNull);
    expect((await db.query('audit_log', orderBy: 'id')).last['action'],
        'PRODUCT_IMPORT_UNDO');
    // Tea was counted: switched off, found again by a corrected file.
    expect((await product('Tea'))['is_active'], 0);
    final corrected = await check([
      ['Name', 'Barcode', 'Price', 'stock'],
      ['Tea', '111', 750, 31],
    ]);
    expect(corrected.rows.single.switchesOn, isTrue);
    await import(corrected);
    expect((await product('Tea'))['is_active'], 1);
    expect(await level(tea['id']! as int), 31000);
  });

  test('only new ones, or only those that are there', () async {
    final checked = await check([
      ['Name', 'Price'],
      ['Tea', 700],
      ['Sugar', 6000],
    ]);
    await import(checked, const ImportOptions(update: false));
    expect((await product('Sugar'))['price_minor'], 5000);
    expect((await product('Tea'))['price_minor'], 700);
    await import(
      await check([
        ['Name', 'Price'],
        ['Rice', 700],
        ['Sugar', 6000],
      ]),
      const ImportOptions(create: false),
    );
    expect((await product('Sugar'))['price_minor'], 6000);
    expect(await db.query('products', where: "name = 'Rice'"), isEmpty);
  });

  test('cut short, it goes on where it stopped — and can be taken back from '
      'there', () async {
    final before = await picture();
    final checked = await check([
      ['Name', 'Price', 'stock'],
      for (var i = 0; i < 60; i++) ['P$i', 100 + i, i],
    ]);
    final id = await imports.prepare(
      checked,
      options: const ImportOptions(),
      fileName: 'a.xlsx',
    );
    // "The app is closed": the callback after the first step throws.
    await expectLater(
      imports.resume(id, onProgress: (_) => throw StateError('closed')),
      throwsStateError,
    );
    var run = (await imports.last())!;
    expect((run.status, run.done, run.rows), (ImportStatus.running, 10, 60));
    final seen = <int>[];
    await imports.resume(id, onProgress: seen.add);
    expect(seen, [20, 30, 40, 50, 60]);
    run = (await imports.last())!;
    expect((run.status, run.created), (ImportStatus.done, 60));

    await expectLater(
      imports.undo(id, onProgress: (_) => throw StateError('closed')),
      throwsStateError,
    );
    run = (await imports.last())!;
    expect(run.status, ImportStatus.undoing);
    // It cannot be imported any further, only taken back.
    await imports.resume(id);
    expect((await imports.last())!.status, ImportStatus.undoing);
    final undone = await imports.undo(id);
    expect(undone.switchedOff, 60);
    expect(await picture(), before);
  });

  test('the undo never overwrites a newer decision', () async {
    final id = await import(await check([
      ['Name', 'Price', 'Code', 'stock'],
      ['Sugar', 6000, 'S2', 10],
      ['Tea', 700, null, null],
      ['Rice', 800, null, null],
    ]));
    final products = ProductRepository(db);
    final now = (await products.getById(sugar))!;
    await products.update(now.copyWith(priceMinor: 6500));
    final rice = (await product('Rice'))['id']! as int;
    await insertInvoiceItem(
      db,
      invoiceId: await insertInvoice(db, invoiceNo: 1),
      productId: rice,
    );
    // Counted again since: that count stays right.
    await stock.count(
      productId: sugar,
      locationId: place,
      countedThousandths: 4000,
    );
    final undone = await imports.undo(id);
    expect((undone.deleted, undone.switchedOff, undone.restored, undone.kept),
        (1, 1, 0, 1));
    expect((await product('Sugar'))['price_minor'], 6500);
    expect((await product('Sugar'))['code'], 'S1');
    expect(await level(sugar), 4000);
    expect((await product('Rice'))['is_active'], 0);
  });

  test('a product with an average gets the cost as an entry, and the old '
      'average back', () async {
    await PurchaseSwitch(db).on();
    final ahmad = await SupplierRepository(db).save(const Supplier(name: 'Ahmad'));
    await PurchaseRepository(db).receive(PurchaseDraft(
      supplierId: ahmad,
      currencyCode: 'SYP',
      lines: [
        PurchaseLine(
          productId: sugar,
          name: 'Sugar',
          baseUnitName: 'piece',
          qtyThousandths: 10000,
          priceMinor: 4000,
        ),
      ],
    ));
    final was = await AverageCosts.now(db, sugar);
    expect(was.averageE6, 4000 * 1000000);
    expect(
      (await check([
        ['Name', 'Cost'],
        ['Sugar', 4000],
      ]))
          .rows
          .single
          .kind,
      ImportKind.same,
    );
    final id = await import(await check([
      ['Name', 'Cost'],
      ['Sugar', 4500],
    ]));
    expect((await AverageCosts.now(db, sugar)).averageE6, 4500 * 1000000);
    final undone = await imports.undo(id);
    expect(undone.restored, 1);
    expect(await AverageCosts.now(db, sugar), was);
  });

  test('what was taken since the file was checked fails alone', () async {
    final checked = await check([
      ['Name', 'Barcode', 'Price'],
      ['Tea', '111', 1],
      ['Rice', '222', 1],
      ['Sugar', '5449000000996', 1],
    ]);
    final id = await imports.prepare(
      checked,
      options: const ImportOptions(),
      fileName: 'a.xlsx',
    );
    await insertProduct(db, name: 'Other', unitId: piece).then((other) =>
        db.update('products', {'barcode': '111'},
            where: 'id = ?', whereArgs: [other]));
    await imports.resume(id);
    final run = (await imports.last())!;
    expect((run.created, run.updated, run.failed), (1, 1, 1));
  });

  test('a counter does not import', () async {
    final checked = await check([
      ['Name', 'Price'],
      ['Tea', 1],
    ]);
    await db.update('local_state', {'role': 'C'});
    await expectLater(
      imports.prepare(
        checked,
        options: const ImportOptions(),
        fileName: 'a.xlsx',
      ),
      throwsA(isA<HubOnlyException>()),
    );
  });

  Future<void> many(int rows) async {
    final checked = await check([
      ['Name', 'Barcode', 'Price', 'P1', 'P1 x', 'P1 b', 'stock'],
      for (var i = 0; i < rows; i++)
        ['Product $i', 'B$i', 100 + i, 'carton', 12, 'C$i', i % 50],
    ]);
    expect(checked.count(ImportKind.fresh), rows);
    final id = await imports.prepare(
      checked,
      options: const ImportOptions(),
      fileName: 'big.xlsx',
    );
    var through = 0;
    final watch = Stopwatch()..start();
    var longest = 0;
    final waits = <int>[];
    final done = imports.resume(id, onProgress: (n) => through = n);
    var running = true;
    final sales = () async {
      while (running) {
        final from = through;
        final asked = watch.elapsedMilliseconds;
        await db.transaction((txn) => insertInvoice(txn, invoiceNo: waits.length + 1));
        // How many rows went in between asking and having it.
        waits.add(through - from);
        final waited = watch.elapsedMilliseconds - asked;
        if (waited > longest) longest = waited;
      }
    }();
    await done;
    final took = watch.elapsedMilliseconds;
    running = false;
    await sales;
    // ignore: avoid_print
    print('$rows rows in: $took ms, ${waits.length} sales meanwhile, '
        'the longest wait $longest ms');
    expect((await imports.last())!.created, rows);
    expect(waits.length, greaterThan(rows ~/ 100));
    waits.sort();
    expect(waits.last, lessThanOrEqualTo(20), reason: 'at most two steps');
    watch.reset();
    final undone = await imports.undo(id);
    // ignore: avoid_print
    print('…and out again: ${watch.elapsedMilliseconds} ms');
    expect(undone.switchedOff, rows);
  }

  test('a sale made while the rows come in never waits for the whole',
      () => many(600));

  test('… nor with 5,200 of them',
      tags: 'slow',
      () => many(5200),
      timeout: const Timeout(Duration(minutes: 5)));
}
