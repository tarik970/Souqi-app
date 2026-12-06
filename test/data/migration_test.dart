import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/db/migrations/migration_v1.dart';
import 'package:souqi/data/db/migrations/migration_v2.dart';
import 'package:souqi/data/db/migrations/migration_v3.dart';
import 'package:souqi/data/db/migrations/migration_v4.dart';
import 'package:souqi/data/db/migrations/migration_v7.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/utils/due_dates.dart';
import 'package:souqi/core/utils/normalize.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/profit_repository.dart';
import 'package:souqi/data/repositories/stats_repository.dart';
import 'package:souqi/domain/models/expense.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/data/repositories/price_change_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/domain/models/price_change.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';
import 'v13_test_kit.dart';

/// A package row as versions 10 and 11 of the app wrote it: today's
/// `PricingRepository.savePackages` also writes the cost column that came
/// with version 12, which an old database does not have.
Future<int> insertOldPackage(
  DatabaseExecutor db, {
  required int productId,
  required int unitId,
  required String barcode,
}) =>
    db.insert('product_packages', {
      'product_id': productId,
      'unit_id': unitId,
      'factor_thousandths': 12000,
      'barcode': barcode,
      'round_price': 0,
      'sort_order': 0,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late Database db;

  setUp(() async {
    appDb = await openTestDb();
    db = appDb.db;
  });

  tearDown(() => appDb.close());

  group('schema', () {
    test('user_version is the latest migration', () async {
      final rows = await db.rawQuery('PRAGMA user_version');
      expect(rows.first.values.first, 13);
      expect(AppDatabase.schemaVersion, 13);
    });

    test('foreign keys are enforced', () async {
      final rows = await db.rawQuery('PRAGMA foreign_keys');
      expect(rows.first.values.first, 1);
    });

    test('all tables exist', () async {
      final rows = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table'");
      final names = rows.map((r) => r['name']).toSet();
      expect(
        names.containsAll([
          'settings',
          'counters',
          'currencies',
          'units',
          'products',
          'customers',
          'customer_accounts',
          'invoices',
          'invoice_items',
          'voucher_batches',
          'voucher_codes',
          'audit_log',
          'debt_transactions',
        ]),
        isTrue,
        reason: 'missing tables from: $names',
      );
    });

    test('seeds: SYP base + USD, preset units, counter, settings', () async {
      final syp = (await db
              .query('currencies', where: 'code = ?', whereArgs: ['SYP']))
          .single;
      expect(syp['decimal_places'], 0);
      expect(syp['rate_num'], 1);
      expect(syp['rate_den'], 1);
      expect(syp['rate_updated_at'], isNotNull);

      final usd = (await db
              .query('currencies', where: 'code = ?', whereArgs: ['USD']))
          .single;
      expect(usd['decimal_places'], 2);
      expect(usd['rate_updated_at'], isNull,
          reason: 'USD rate must be marked as never updated');

      final units =
          await db.query('units', where: 'is_preset = 1', orderBy: 'sort_order');
      expect(units, hasLength(6));
      expect(units.first['name_en'], 'kg');

      final counter = (await db
              .query('counters', where: 'name = ?', whereArgs: ['invoice_no']))
          .single;
      expect(counter['value'], 0);

      final base = (await db.query('settings',
              where: 'key = ?', whereArgs: ['base_currency_code']))
          .single;
      expect(base['value'], 'SYP');
    });
  });

  group('products constraints', () {
    test('duplicate short code is rejected, two NULL codes are fine', () async {
      await insertProduct(db, name: 'A', code: '101');
      expect(() => insertProduct(db, name: 'B', code: '101'),
          throwsA(isA<DatabaseException>()));
      await insertProduct(db, name: 'C');
      await insertProduct(db, name: 'D');
    });

    test('SERVICE products may not carry a unit', () async {
      final unitId = await insertUnit(db);
      expect(
        () => insertProduct(db, kind: 'SERVICE', unitId: unitId),
        throwsA(isA<DatabaseException>()),
      );
      await insertProduct(db, kind: 'SERVICE'); // without unit: ok
    });

    test('unknown currency code is rejected', () async {
      expect(() => insertProduct(db, currency: 'XXX'),
          throwsA(isA<DatabaseException>()));
    });
  });

  group('customers are protected (ON DELETE RESTRICT)', () {
    test('cannot delete a customer that has accounts', () async {
      final customerId = await insertCustomer(db);
      await db.insert('customer_accounts', {
        'customer_id': customerId,
        'account_number': '001-234',
        'account_number_norm': '001234',
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });
      expect(
        () => db.delete('customers', where: 'id = ?', whereArgs: [customerId]),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('cannot delete a customer that has debt transactions', () async {
      final customerId = await insertCustomer(db);
      await db.insert('debt_transactions', {
        'customer_id': customerId,
        'created_at': DateTime.now().millisecondsSinceEpoch,
        'recorded_at': DateTime.now().millisecondsSinceEpoch,
        'type': 'DEBT',
        'direction': 1,
        'amount_base_minor': 5000,
      });
      expect(
        () => db.delete('customers', where: 'id = ?', whereArgs: [customerId]),
        throwsA(isA<DatabaseException>()),
      );
    });
  });

  group('invoice deletion', () {
    test('cascades to items, keeps voucher sale snapshot', () async {
      final productId =
          await insertProduct(db, kind: 'SERVICE', soldFromCodeStock: 1);
      final batchId = await insertVoucherBatch(db, productId: productId);
      final codeId = await insertVoucherCode(db,
          productId: productId, batchId: batchId, codeHash: 'H1');

      final invoiceId = await insertInvoice(db, invoiceNo: 1);
      final itemId =
          await insertInvoiceItem(db, invoiceId: invoiceId, productId: productId);

      final now = DateTime.now().millisecondsSinceEpoch;
      await db.update(
        'voucher_codes',
        {
          'status': 'SOLD',
          'status_changed_at': now,
          'sold_at': now,
          'invoice_id': invoiceId,
          'invoice_item_id': itemId,
          'sold_invoice_no': 1,
          'sold_customer_name': 'Ahmad',
          'sold_account_number': '001234',
        },
        where: 'id = ?',
        whereArgs: [codeId],
      );

      await db.delete('invoices', where: 'id = ?', whereArgs: [invoiceId]);

      final items = await db.query('invoice_items',
          where: 'invoice_id = ?', whereArgs: [invoiceId]);
      expect(items, isEmpty, reason: 'items must cascade');

      final code = (await db
              .query('voucher_codes', where: 'id = ?', whereArgs: [codeId]))
          .single;
      expect(code['invoice_id'], isNull);
      expect(code['invoice_item_id'], isNull);
      expect(code['status'], 'SOLD');
      expect(code['sold_invoice_no'], 1);
      expect(code['sold_customer_name'], 'Ahmad');
      expect(code['sold_account_number'], '001234');
      expect(code['sold_at'], now);
    });
  });

  group('voucher codes', () {
    test('duplicate code hash per product is rejected', () async {
      final productId =
          await insertProduct(db, kind: 'SERVICE', soldFromCodeStock: 1);
      final batchId = await insertVoucherBatch(db, productId: productId);
      await insertVoucherCode(db,
          productId: productId, batchId: batchId, codeHash: 'SAME');
      expect(
        () => insertVoucherCode(db,
            productId: productId, batchId: batchId, codeHash: 'SAME'),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('same hash under a different product is allowed', () async {
      final p1 = await insertProduct(db, kind: 'SERVICE', soldFromCodeStock: 1);
      final p2 = await insertProduct(
          db, name: 'Other', kind: 'SERVICE', soldFromCodeStock: 1);
      final b1 = await insertVoucherBatch(db, productId: p1);
      final b2 = await insertVoucherBatch(db, productId: p2);
      await insertVoucherCode(db, productId: p1, batchId: b1, codeHash: 'X');
      await insertVoucherCode(db, productId: p2, batchId: b2, codeHash: 'X');
    });
  });

  group('v1 → latest', () {
    test('recomputes name_norm, backfills the snapshot search columns',
        () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v2_test.db';
      await databaseFactoryFfi.deleteDatabase(path);

      // A database as version 1 of the app left it: name_norm was only
      // trimmed and lowercased.
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
          onCreate: (db, _) => const MigrationV1().apply(db),
        ),
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      Future<int> oldProduct(String name) => old.insert('products', {
            'name': name,
            'name_norm': name.trim().toLowerCase(),
            'kind': 'GOODS',
            'price_minor': 1000,
            'currency_code': 'SYP',
            'created_at': now,
            'updated_at': now,
          });
      final sugarId = await oldProduct('السكر الناعم');
      final coffeeId = await oldProduct('قهوة');
      final riceId = await oldProduct('أرز');
      final teaId = await oldProduct('Tea');
      await old.insert('customers', {
        'name': 'أحمد',
        'name_norm': 'أحمد',
        'created_at': now,
      });
      // Written the way version 1 wrote them: no *_norm columns on the
      // snapshots at all — those arrive with v3 and must be backfilled.
      final invoiceId = await old.insert('invoices', {
        'invoice_no': 1,
        'created_at': now,
        'currency_code': 'SYP',
        'base_currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
        'subtotal_minor': 1000,
        'total_minor': 1000,
        'total_base_minor': 1000,
        'customer_name': 'أحمد',
        'customer_phone': '0944 123 456',
        'account_number': '0011-2233',
      });
      await old.insert('invoice_items', {
        'invoice_id': invoiceId,
        'product_id': sugarId,
        'product_name': 'السكر الناعم',
        'kind': 'GOODS',
        'qty_thousandths': 1000,
        'orig_unit_price_minor': 1000,
        'orig_currency_code': 'SYP',
        'orig_rate_num': 1,
        'orig_rate_den': 1,
        'unit_price_minor': 1000,
        'line_total_minor': 1000,
      });
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect((await db.rawQuery('PRAGMA user_version')).first.values.first,
          AppDatabase.schemaVersion);

      Future<Map<String, Object?>> product(int id) async =>
          (await db.query('products', where: 'id = ?', whereArgs: [id])).single;
      expect((await product(sugarId))['name'], 'السكر الناعم');
      expect((await product(sugarId))['name_norm'], 'سكر ناعم');
      expect((await product(coffeeId))['name_norm'], 'قهوه');
      expect((await product(riceId))['name_norm'], 'ارز');
      expect((await product(teaId))['name_norm'], 'tea');
      expect((await db.query('customers')).single['name_norm'], 'احمد');

      // Nothing else moved: the invoice and its item are still there.
      expect(await db.query('invoices'), hasLength(1));
      final item = (await db.query('invoice_items')).single;
      expect(item['product_id'], sugarId);

      // v3: the snapshots are untouched and are now searchable.
      expect(item['product_name'], 'السكر الناعم');
      expect(item['product_name_norm'], 'سكر ناعم');
      final invoice = (await db.query('invoices')).single;
      expect(invoice['customer_name'], 'أحمد');
      expect(invoice['customer_name_norm'], 'احمد');
      expect(invoice['customer_phone'], '0944 123 456');
      expect(invoice['customer_phone_norm'], '0944123456');
      expect(invoice['account_number'], '0011-2233');
      expect(invoice['account_number_norm'], '00112233');

      // And the old product is now found the new way.
      final found = await ProductRepository(db).list(query: 'سكر');
      expect(found.single.id, sugarId);

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });
  });

  group('v3 → v4 (prepaid card codes)', () {
    test('a populated version-3 database upgrades without losing a row',
        () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v3_test.db';
      await databaseFactoryFfi.deleteDatabase(path);

      // A database exactly as version 3 of the app (phase 4b) left it.
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 3,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
          onCreate: (db, _) async {
            await const MigrationV1().apply(db);
            await const MigrationV2().apply(db);
            await const MigrationV3().apply(db);
          },
        ),
      );
      final sugarId = await insertProduct(old, name: 'Sugar', code: '101');
      final cardId = await insertProduct(
        old,
        name: 'Card 5000',
        kind: 'SERVICE',
        soldFromCodeStock: 1,
      );
      await old.update('products', {'low_stock_threshold': 5},
          where: 'id = ?', whereArgs: [cardId]);
      final customerId = await insertCustomer(old, name: 'Ahmad');
      await old.insert('customer_accounts', {
        'customer_id': customerId,
        'account_number': '0011-2233',
        'account_number_norm': '00112233',
        'created_at': 1,
      });
      await old.insert('settings',
          {'key': 'shop_name', 'value': 'Al-Baraka', 'updated_at': 1});
      await old.update('counters', {'value': 2},
          where: 'name = ?', whereArgs: ['invoice_no']);

      final firstInvoice = await insertInvoice(old,
          invoiceNo: 1, customerName: 'Ahmad', accountNumber: '0011-2233');
      await insertInvoiceItem(old, invoiceId: firstInvoice, productId: sugarId);
      final secondInvoice = await insertInvoice(old, invoiceNo: 2);
      final cardItem = await insertInvoiceItem(old,
          invoiceId: secondInvoice, productId: cardId, name: 'Card 5000');

      // Voucher rows: version 3 never wrote any through the app, but the
      // tables were there since version 1 — the migration must carry
      // whatever they hold.
      final batchId = await old.insert('voucher_batches', {
        'product_id': cardId,
        'created_at': 1000,
        'code_count': 2,
        'cost_per_card_minor': 4500,
        'cost_currency_code': 'SYP',
        'note': 'first batch',
      });
      final cipher = CodeCipher(InMemoryKeyStore());
      Future<int> oldCode(String code, Map<String, Object?> extra) async =>
          old.insert('voucher_codes', {
            'product_id': cardId,
            'batch_id': batchId,
            'code_cipher': await cipher.encrypt(code),
            'code_hash': await cipher.hash(code),
            'created_at': 1000,
            ...extra,
          });
      final soldCode = await oldCode('1111222233334444', {
        'serial': 'SN1',
        'status': 'SOLD',
        'status_changed_at': 2000,
        'sold_at': 2000,
        'invoice_id': secondInvoice,
        'invoice_item_id': cardItem,
        'sold_invoice_no': 2,
        'sold_customer_name': 'Ahmad',
      });
      final freeCode = await oldCode('5555666677778888', {'expiry_at': 9000});
      await old.insert('audit_log', {
        'created_at': 3000,
        'action': 'CODE_REVEAL',
        'entity_type': 'code',
        'entity_id': soldCode,
        'details': '{"tail":"4444"}',
      });

      Future<Map<String, int>> counts(DatabaseExecutor db) async => {
            for (final table in [
              'products',
              'customers',
              'customer_accounts',
              'invoices',
              'invoice_items',
              'voucher_batches',
              'voucher_codes',
              'audit_log',
              'settings',
              'currencies',
              'units',
            ])
              table: (await db.rawQuery('SELECT COUNT(*) FROM $table'))
                  .first
                  .values
                  .first! as int,
          };
      final before = await counts(old);
      final codesBefore = await old.query('voucher_codes', orderBy: 'id');
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect((await db.rawQuery('PRAGMA user_version')).first.values.first,
          AppDatabase.schemaVersion);

      // Not a row lost, in any table.
      expect(await counts(db), before);

      // Every old column of every code is exactly what it was.
      final codesAfter = await db.query('voucher_codes', orderBy: 'id');
      for (var i = 0; i < codesBefore.length; i++) {
        for (final column in codesBefore[i].keys) {
          expect(codesAfter[i][column], codesBefore[i][column],
              reason: 'voucher_codes.$column of row $i');
        }
      }
      // The new columns are there and empty.
      for (final row in codesAfter) {
        expect(row.containsKey('status_note'), isTrue);
        expect(row['status_note'], isNull);
        expect(row['sold_price_base_minor'], isNull);
        expect(row['sold_cost_base_minor'], isNull);
      }
      final batch = (await db.query('voucher_batches')).single;
      expect(batch['note'], 'first batch');
      expect(batch['cost_per_card_minor'], 4500);
      expect(batch.containsKey('expiry_at'), isTrue);
      expect(batch['expiry_at'], isNull);
      final log = (await db.query('audit_log')).single;
      expect(log['action'], 'CODE_REVEAL');
      expect(log['details'], '{"tail":"4444"}');
      expect(log.containsKey('product_id'), isTrue);
      expect(log['product_name'], isNull);

      // The rest of the shop is untouched.
      expect((await db.query('settings',
              where: 'key = ?', whereArgs: ['shop_name']))
          .single['value'], 'Al-Baraka');
      expect((await db.query('counters')).single['value'], 2);
      final card = (await db.query('products',
              where: 'id = ?', whereArgs: [cardId]))
          .single;
      expect(card['sold_from_code_stock'], 1);
      expect(card['low_stock_threshold'], 5);

      final indexes = {
        for (final row in await db.rawQuery(
            "SELECT name FROM sqlite_master WHERE type = 'index'"))
          row['name'],
      };
      expect(
        indexes.containsAll([
          'idx_codes_item',
          'idx_codes_hash_lookup',
          'idx_codes_sold',
          'idx_codes_batch',
          'idx_codes_status',
        ]),
        isTrue,
        reason: 'indexes: $indexes',
      );

      // And the new code works on the old rows.
      final vouchers = VoucherRepository(db, cipher);
      final stock = (await vouchers.stockOverview(
              now: DateTime.fromMillisecondsSinceEpoch(5000)))
          .single;
      expect(stock.product.id, cardId);
      expect((stock.available, stock.sold), (1, 1));
      final found = (await vouchers.lookup('1111 2222 3333 4444')).single;
      expect(found.status, VoucherStatus.sold);
      expect(found.soldInvoiceNo, 2);
      expect(found.soldCustomerName, 'Ahmad');
      expect(await vouchers.reveal(freeCode), '5555666677778888');
      expect((await AuditRepository(db).list()).first.productName, 'Card 5000');

      // Deleting the old invoice keeps the sold-code record.
      await ArchiveRepository(db).deleteInvoice(secondInvoice);
      final sold = (await db.query('voucher_codes',
              where: 'id = ?', whereArgs: [soldCode]))
          .single;
      expect(sold['status'], 'SOLD');
      expect(sold['invoice_id'], isNull);
      expect(sold['invoice_item_id'], isNull);
      expect(sold['sold_invoice_no'], 2);

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('a fresh install and an upgraded one have the same schema',
        () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v3_schema_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (db, _) async {
            await const MigrationV1().apply(db);
            await const MigrationV2().apply(db);
            await const MigrationV3().apply(db);
          },
        ),
      );
      await old.close();
      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);

      Future<Map<String, Set<String>>> columns(Database database) async {
        final tables = await database.rawQuery(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%' AND name != 'android_metadata'");
        return {
          for (final table in tables)
            table['name'] as String: {
              for (final column in await database
                  .rawQuery('PRAGMA table_info(${table['name']})'))
                column['name'] as String,
            },
        };
      }

      Future<Set<Object?>> indexes(Database database) async => {
            for (final row in await database.rawQuery(
                "SELECT name FROM sqlite_master WHERE type = 'index' "
                "AND name NOT LIKE 'sqlite_%'"))
              row['name'],
          };

      // `db` is the fresh in-memory database of setUp.
      expect(await columns(upgraded.db), await columns(db));
      expect(await indexes(upgraded.db), await indexes(db));

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });
  });

  group('v4 → v5 (debt ledger)', () {
    /// A database exactly as version 4 of the app (phase 4c) left it.
    Future<Database> openV4(String path) => databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 4,
            onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
            onCreate: (db, _) async {
              await const MigrationV1().apply(db);
              await const MigrationV2().apply(db);
              await const MigrationV3().apply(db);
              await const MigrationV4().apply(db);
            },
          ),
        );

    test('a populated version-4 database upgrades without losing a row',
        () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v4_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      final old = await openV4(path);

      final sugarId = await insertProduct(old, name: 'Sugar', code: '101');
      final ahmad = await insertCustomer(old, name: 'Ahmad');
      final sara = await insertCustomer(old, name: 'Sara');
      await old.insert('customer_accounts', {
        'customer_id': ahmad,
        'account_number': '0011-2233',
        'account_number_norm': '00112233',
        'created_at': 1,
      });
      await old.insert('settings',
          {'key': 'shop_name', 'value': 'Al-Baraka', 'updated_at': 1});
      await old.update('counters', {'value': 2},
          where: 'name = ?', whereArgs: ['invoice_no']);
      final firstInvoice = await insertInvoice(old,
          invoiceNo: 1, customerName: 'Ahmad', accountNumber: '0011-2233');
      await insertInvoiceItem(old, invoiceId: firstInvoice, productId: sugarId);
      final secondInvoice = await insertInvoice(old, invoiceNo: 2);
      await insertInvoiceItem(old, invoiceId: secondInvoice, productId: sugarId);
      await old.insert('audit_log', {
        'created_at': 3000,
        'action': 'PIN_SET',
      });

      // Ledger rows in the old shape. The app never wrote any before this
      // version, but the table was there since version 1 and the migration
      // carries whatever it holds — every type the old CHECK allowed.
      const day = Duration.millisecondsPerDay;
      final debtId = await old.insert('debt_transactions', {
        'customer_id': ahmad,
        'invoice_id': secondInvoice,
        'created_at': 10 * day,
        'type': 'DEBT',
        'amount_base_minor': 9000,
        'note': 'on the slate',
      });
      final paymentId = await old.insert('debt_transactions', {
        'customer_id': ahmad,
        'created_at': 12 * day,
        'type': 'PAYMENT',
        'amount_base_minor': 2600,
        'orig_amount_minor': 20,
        'orig_currency_code': 'USD',
        'orig_rate_num': 13000,
        'orig_rate_den': 1,
      });
      final adjustmentId = await old.insert('debt_transactions', {
        'customer_id': sara,
        'created_at': 13 * day,
        'type': 'ADJUSTMENT',
        'amount_base_minor': 400,
      });

      Future<Map<String, int>> counts(DatabaseExecutor db) async => {
            for (final table in [
              'products',
              'customers',
              'customer_accounts',
              'invoices',
              'invoice_items',
              'voucher_batches',
              'voucher_codes',
              'audit_log',
              'settings',
              'currencies',
              'units',
              'debt_transactions',
            ])
              table: (await db.rawQuery('SELECT COUNT(*) FROM $table'))
                  .first
                  .values
                  .first! as int,
          };
      final before = await counts(old);
      final invoicesBefore = await old.query('invoices', orderBy: 'id');
      final customersBefore = await old.query('customers', orderBy: 'id');
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect((await db.rawQuery('PRAGMA user_version')).first.values.first,
          AppDatabase.schemaVersion);

      // Not a row lost, in any table; the scratch copy is gone.
      expect(await counts(db), before);
      expect(
        await db.rawQuery("SELECT name FROM sqlite_master "
            "WHERE name = 'debt_transactions_v1'"),
        isEmpty,
      );
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);

      // Every old column of every invoice and customer is what it was, and
      // the new ones are there and empty: an old invoice prints as before.
      final invoicesAfter = await db.query('invoices', orderBy: 'id');
      for (var i = 0; i < invoicesBefore.length; i++) {
        for (final column in invoicesBefore[i].keys) {
          expect(invoicesAfter[i][column], invoicesBefore[i][column],
              reason: 'invoices.$column of row $i');
        }
        for (final column in [
          'paid_minor',
          'credit_used_minor',
          'prev_balance_base_minor',
          'new_balance_base_minor',
        ]) {
          expect(invoicesAfter[i].containsKey(column), isTrue);
          expect(invoicesAfter[i][column], isNull);
        }
      }
      final customersAfter = await db.query('customers', orderBy: 'id');
      for (var i = 0; i < customersBefore.length; i++) {
        for (final column in customersBefore[i].keys) {
          expect(customersAfter[i][column], customersBefore[i][column],
              reason: 'customers.$column of row $i');
        }
        expect(customersAfter[i].containsKey('credit_limit_base_minor'), isTrue);
        expect(customersAfter[i]['credit_limit_base_minor'], isNull);
        expect(customersAfter[i]['default_due_days'], isNull);
      }

      // The old ledger rows, ids kept, in the new shape.
      final debt = (await db.query('debt_transactions',
              where: 'id = ?', whereArgs: [debtId]))
          .single;
      expect(debt['type'], 'DEBT');
      expect(debt['direction'], 1);
      expect(debt['amount_base_minor'], 9000);
      expect(debt['note'], 'on the slate');
      expect(debt['invoice_id'], secondInvoice);
      expect(debt['invoice_no'], 2, reason: 'snapshotted from the invoice');
      expect(debt['created_at'], 10 * day);
      expect(debt['recorded_at'], 10 * day);
      expect(debt['due_at'], 40 * day);
      expect(debt['receipt_no'], isNull);
      expect(debt['reverses_id'], isNull);
      final payment = (await db.query('debt_transactions',
              where: 'id = ?', whereArgs: [paymentId]))
          .single;
      expect(payment['direction'], -1);
      expect(payment['due_at'], isNull);
      expect(payment['orig_amount_minor'], 20);
      expect(payment['orig_currency_code'], 'USD');
      expect(payment['orig_rate_num'], 13000);
      expect(payment['invoice_no'], isNull);
      final adjustment = (await db.query('debt_transactions',
              where: 'id = ?', whereArgs: [adjustmentId]))
          .single;
      expect(adjustment['type'], 'ADJUSTMENT');
      expect(adjustment['direction'], 1);

      final names = {
        for (final row in await db.rawQuery("SELECT name FROM sqlite_master "
            "WHERE type IN ('index', 'trigger')"))
          row['name'],
      };
      expect(
        names.containsAll([
          'idx_debt_customer',
          'idx_debt_fifo',
          'idx_debt_invoice',
          'idx_debt_created',
          'idx_debt_reverses',
          'idx_debt_receipt',
          'trg_debt_no_update',
          'trg_debt_no_delete',
        ]),
        isTrue,
        reason: 'indexes and triggers: $names',
      );

      // The rest of the shop is untouched.
      expect((await db.query('settings',
              where: 'key = ?', whereArgs: ['shop_name']))
          .single['value'], 'Al-Baraka');
      expect(
        (await db.query('counters',
                where: 'name = ?', whereArgs: ['invoice_no']))
            .single['value'],
        2,
      );

      // And the new code works on the old rows.
      final debts = DebtRepository(db);
      expect(await debts.balanceOf(ahmad), 6400);
      expect(await debts.balanceOf(sara), 400);
      final lines = await debts.ledger(ahmad);
      expect(lines.map((l) => l.balanceAfterBaseMinor), [6400, 9000]);
      expect(lines.first.entry.origRate, const RateFraction(13000, 1));
      final snapshot = await debts.debtors(
          now: DateTime.fromMillisecondsSinceEpoch(50 * day, isUtc: true));
      expect(snapshot.totalOutstandingBaseMinor, 6800);
      expect(snapshot.overdueCount, 2);
      // New entries continue after the old ids, and receipts start at 1.
      final receipt = await debts.recordPayment(
        customerId: ahmad,
        amountMinor: 400,
        currencyCode: 'SYP',
        currencyDecimals: 0,
        baseCode: 'SYP',
        baseDecimals: 0,
      );
      expect(receipt.id, greaterThan(adjustmentId));
      expect(receipt.receiptNo, 1);
      final reversal = await debts.reverse(debtId, reason: 'entered twice');
      expect(reversal.reversedInvoiceNo, 2);
      expect(await debts.balanceOf(ahmad), -3000);

      // Deleting the old invoice keeps the old debt, number and all.
      await ArchiveRepository(db).deleteInvoice(secondInvoice);
      final kept = (await db.query('debt_transactions',
              where: 'id = ?', whereArgs: [debtId]))
          .single;
      expect(kept['invoice_id'], isNull);
      expect(kept['invoice_no'], 2);
      expect(kept['amount_base_minor'], 9000);

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('a fresh install and an upgraded one have the same schema',
        () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v4_schema_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      await (await openV4(path)).close();
      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);

      // The full CREATE text of everything: tables with their CHECKs,
      // indexes with their WHERE, triggers with their bodies.
      Future<Map<Object?, Object?>> schema(Database database) async => {
            for (final row in await database.rawQuery(
                "SELECT name, sql FROM sqlite_master "
                "WHERE name NOT LIKE 'sqlite_%' AND name != 'android_metadata'"))
              row['name']: row['sql'],
          };

      // `db` is the fresh in-memory database of setUp.
      final fresh = await schema(db);
      final migrated = await schema(upgraded.db);
      expect(migrated.keys.toSet(), fresh.keys.toSet());
      for (final name in const [
        'debt_transactions',
        'idx_debt_customer',
        'idx_debt_fifo',
        'idx_debt_invoice',
        'idx_debt_created',
        'idx_debt_reverses',
        'idx_debt_receipt',
        'trg_debt_no_update',
        'trg_debt_no_delete',
      ]) {
        expect(migrated[name], fresh[name], reason: name);
        expect(fresh[name], isNotNull, reason: name);
      }

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('ledger ids are AUTOINCREMENT: an id is never handed out twice',
        () async {
      final sql = (await db.rawQuery("SELECT sql FROM sqlite_master "
              "WHERE name = 'debt_transactions'"))
          .single['sql'] as String;
      expect(sql, contains('AUTOINCREMENT'));
    });
  });

  group('v5 → v6 (bulk price change undo)', () {
    Future<Database> openV5(String path) => databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 5,
            onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
            onCreate: (db, _) async {
              for (final m in AppDatabase.migrations) {
                if (m.version <= 5) await m.apply(db);
              }
            },
          ),
        );

    test('a populated version-5 database upgrades without losing a row',
        () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v5_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      final old = await openV5(path);
      final sugar = await insertProduct(old, name: 'Sugar', code: '101');
      final tea = await insertProduct(old, name: 'Tea', code: '102');
      final ahmad = await insertCustomer(old);
      final invoice = await insertInvoice(old, invoiceNo: 1);
      await insertInvoiceItem(old, invoiceId: invoice, productId: sugar);
      // Written as version 5 wrote it: today's repository writes columns
      // (the return link of version 8) this old table does not have.
      await old.insert('debt_transactions', {
        'customer_id': ahmad,
        'type': 'MANUAL_DEBT',
        'direction': 1,
        'amount_base_minor': 5000,
        'created_at': 1000,
        'recorded_at': 1000,
      });
      Future<Map<String, int>> counts(DatabaseExecutor db) async => {
            for (final table in [
              'products',
              'customers',
              'invoices',
              'invoice_items',
              'debt_transactions',
              'settings',
              'audit_log',
            ])
              table: (await db.rawQuery('SELECT COUNT(*) FROM $table'))
                  .first
                  .values
                  .first! as int,
          };
      final before = await counts(old);
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect((await db.rawQuery('PRAGMA user_version')).first.values.first,
          AppDatabase.schemaVersion);
      expect(await counts(db), before);
      expect(await db.query('price_changes'), isEmpty);
      expect(await db.query('price_change_items'), isEmpty);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);

      // The new tables work on the old rows…
      final prices = PriceChangeRepository(db);
      final plan = await prices.preview(
        basisPoints: 1000,
        rounding: PriceRounding.none,
        scope: PriceChangeScope.all,
      );
      expect(await prices.apply(plan), 2);
      expect((await ProductRepository(db).getById(sugar))!.priceMinor, 1100);
      // …and a deleted product takes its undo line with it.
      await db.delete('products', where: 'id = ?', whereArgs: [tea]);
      expect(await db.query('price_change_items'), hasLength(1));

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('a database from a NEWER version is refused, not relabelled',
        () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_newer_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      await (await AppDatabase.open(factory: databaseFactoryFfi, path: path))
          .close();
      final raw = await databaseFactoryFfi.openDatabase(path);
      await raw.execute('PRAGMA user_version = 99');
      await raw.close();

      await expectLater(
        AppDatabase.open(factory: databaseFactoryFfi, path: path),
        throwsA(isA<NewerDatabaseException>()),
      );
      expect(
        await AppDatabase.fileVersion(path, factory: databaseFactoryFfi),
        99,
        reason: 'the file is left as it was',
      );
      await databaseFactoryFfi.deleteDatabase(path);
    });
  });

  group('v6 → v7 (one barcode, one product; codes as they are looked up)',
      () {
    Future<Database> openV6(String path) => databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 6,
            onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
            onCreate: (db, _) async {
              for (final m in AppDatabase.migrations) {
                if (m.version <= 6) await m.apply(db);
              }
            },
          ),
        );

    Future<int> product(
      Database db,
      String name, {
      String? barcode,
      String? code,
      bool active = true,
    }) async {
      final id = await insertProduct(db, name: name);
      await db.update(
        'products',
        {'barcode': barcode, 'code': code, 'is_active': active ? 1 : 0},
        where: 'id = ?',
        whereArgs: [id],
      );
      return id;
    }

    Future<Map<int, String?>> column(Database db, String name) async => {
          for (final row in await db.query('products', orderBy: 'id'))
            row['id'] as int: row[name] as String?,
        };

    test('duplicates keep the barcode on the product a scan finds; the '
        'others lose only their barcode, and the count is logged', () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v6_dupes_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      final old = await openV6(path);
      // Two active products on one barcode: the older one keeps it.
      final sugar = await product(old, 'Sugar', barcode: '111');
      final sugar2 = await product(old, 'Sugar 2', barcode: '111');
      // A deactivated product and an active one: a scan finds the active
      // one today, so that is the one that keeps it.
      final oldTea = await product(old, 'Old tea', barcode: '222', active: false);
      final tea = await product(old, 'Tea', barcode: '222');
      // Stored with spaces and Arabic-Indic digits: rewritten, and then a
      // duplicate of the next one.
      final rice = await product(old, 'Rice', barcode: '٤٤٤ ٥');
      final rice2 = await product(old, 'Rice 2', barcode: '4445');
      final blank = await product(old, 'Blank', barcode: '  ');
      final oil = await product(old, 'Oil', barcode: '333');
      final none = await product(old, 'No barcode');
      final invoice = await insertInvoice(old, invoiceNo: 1);
      await insertInvoiceItem(old, invoiceId: invoice, productId: sugar2);
      final productsBefore = await old.query('products', orderBy: 'id');
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect((await db.rawQuery('PRAGMA user_version')).first.values.first,
          AppDatabase.schemaVersion);

      expect(await column(db, 'barcode'), {
        sugar: '111',
        sugar2: null,
        oldTea: null,
        tea: '222',
        rice: '4445',
        rice2: null,
        blank: null,
        oil: '333',
        none: null,
      });
      // Nothing but the barcode changed, and no row went anywhere.
      final productsAfter = await db.query('products', orderBy: 'id');
      expect(productsAfter, hasLength(productsBefore.length));
      for (var i = 0; i < productsBefore.length; i++) {
        final before = Map.of(productsBefore[i])..remove('barcode');
        // (`tax_rate_bp` came with version 11: NULL on every old product.)
        final after = Map.of(productsAfter[i])..remove('barcode');
        expect(after.remove('tax_rate_bp'), isNull);
        // (…and the cost with version 12: unknown on every old product.)
        expect(after.remove('cost_minor'), isNull);
        expect(after.remove('cost_currency_code'), isNull);
        // (…and with version 13 a uuid, this device, version 1.)
        expect(expectV13Stamp('products', after), before,
            reason: '${before['name']}');
      }
      expect(await db.query('invoice_items'), hasLength(1));
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);

      // How many, and which, is in the audit log.
      final log = await AuditRepository(db).list();
      expect(log.single.action, MigrationV7.auditAction);
      expect(log.single.details['products'], 3);
      expect(log.single.details['names'], 'Sugar 2, Rice 2, Old tea');

      // The rule is now the database's own…
      await expectLater(
        db.update('products', {'barcode': '111'},
            where: 'id = ?', whereArgs: [none]),
        throwsA(isA<DatabaseException>()),
      );
      // …products without a barcode stay as many as they like…
      expect(
        (await db.query('products', where: 'barcode IS NULL')).length,
        greaterThan(1),
      );
      // …and the lookup uses the new index.
      final plan = await db.rawQuery(
        'EXPLAIN QUERY PLAN SELECT id FROM products WHERE barcode = ?',
        ['111'],
      );
      expect(plan.map((r) => '${r['detail']}').join(' '),
          contains('idx_products_barcode'));
      expect((await ProductRepository(db).findByBarcode('222'))!.id, tea);

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('a database without duplicates upgrades untouched and gets no '
        'audit line; the index is the one a new install has', () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v6_clean_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      final old = await openV6(path);
      final a = await product(old, 'A', barcode: '6221234567890');
      final b = await product(old, 'B', barcode: 'ABC123');
      await product(old, 'C');
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      expect(await column(upgraded.db, 'barcode'),
          containsPair(a, '6221234567890'));
      expect(await column(upgraded.db, 'barcode'), containsPair(b, 'ABC123'));
      expect(await upgraded.db.query('audit_log'), isEmpty);

      Future<Object?> indexSql(Database db) async => (await db.rawQuery(
            "SELECT sql FROM sqlite_master WHERE name = 'idx_products_barcode'",
          ))
              .single['sql'];
      expect(await indexSql(upgraded.db), await indexSql(db));
      expect('${await indexSql(db)}', contains('UNIQUE'));

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('short codes are rewritten the way they are looked up; one whose '
        'normal form is taken is left as it was', () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v6_codes_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      final old = await openV6(path);
      final arabic = await product(old, 'Arabic digits', code: '١٠٢');
      final lower = await product(old, 'Lower case', code: 'a-5');
      final plain = await product(old, 'Plain', code: '101');
      final clash = await product(old, 'Clash', code: '١٠١');
      final blank = await product(old, 'Blank', code: ' ');
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      expect(await column(upgraded.db, 'code'), {
        arabic: '102',
        lower: 'A5',
        plain: '101',
        clash: '١٠١',
        blank: null,
      });
      // Typed on either keyboard, the code is found now.
      final products = ProductRepository(upgraded.db);
      expect((await products.getByExactCode('١٠٢'))!.id, arabic);
      expect((await products.getByExactCode('a5'))!.id, lower);

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });
  });

  group('v7 → v8 (void and returns; the ledger gets the RETURN type)', () {
    /// A database exactly as version 7 of the app (phase 6) left it.
    Future<Database> openV7(String path) => databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 7,
            onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
            onCreate: (db, _) async {
              for (final m in AppDatabase.migrations) {
                if (m.version <= 7) await m.apply(db);
              }
            },
          ),
        );

    const day = Duration.millisecondsPerDay;

    /// A ledger row in the version-7 shape.
    Future<int> entry(
      Database db, {
      required int customerId,
      required String type,
      required int direction,
      required int amount,
      required int at,
      int? invoiceId,
      int? invoiceNo,
      int? receiptNo,
      int? balanceBefore,
      int? reversesId,
      int? dueAt,
      String? method,
      String? note,
      int? origAmount,
    }) =>
        db.insert('debt_transactions', {
          'customer_id': customerId,
          'type': type,
          'direction': direction,
          'amount_base_minor': amount,
          'orig_amount_minor': origAmount,
          'orig_currency_code': origAmount == null ? null : 'USD',
          'orig_rate_num': origAmount == null ? null : 13000,
          'orig_rate_den': origAmount == null ? null : 1,
          'payment_method': method,
          'due_at': dueAt,
          'receipt_no': receiptNo,
          'balance_before_base_minor': balanceBefore,
          'invoice_id': invoiceId,
          'invoice_no': invoiceNo,
          'reverses_id': reversesId,
          'note': note,
          'created_at': at,
          'recorded_at': at + 1000,
        });

    test('a populated version-7 database upgrades without losing a row: '
        'every ledger entry is what it was, id and all', () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v7_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      final old = await openV7(path);

      final sugar = await insertProduct(old, name: 'Sugar', code: '101');
      final adsl = await insertProduct(old, name: 'ADSL', kind: 'SERVICE');
      final card = await insertProduct(old,
          name: 'Card 5000', kind: 'SERVICE', soldFromCodeStock: 1);
      final ahmad = await insertCustomer(old, name: 'Ahmad');
      final sara = await insertCustomer(old, name: 'Sara');
      final renewedAt = 20 * day + 9 * 3600000;
      final account = await old.insert('customer_accounts', {
        'customer_id': ahmad,
        'account_number': '0011-2233',
        'account_number_norm': '00112233',
        'renewal_days': 30,
        'last_renewal_at': renewedAt,
        'next_due_at': 50 * day,
        'created_at': 1,
      });
      await old.insert('settings',
          {'key': 'shop_name', 'value': 'Al-Baraka', 'updated_at': 1});
      await old.update('counters', {'value': 3},
          where: 'name = ?', whereArgs: ['invoice_no']);
      await old.insert('counters', {'name': 'receipt_no', 'value': 2});

      // Invoice 1: goods, paid. Invoice 2: an earlier renewal. Invoice 3:
      // the renewal in force, on credit, with a card.
      final first = await insertInvoice(old,
          invoiceNo: 1,
          subtotalMinor: 2000,
          createdAt: DateTime.fromMillisecondsSinceEpoch(5 * day));
      final firstItem = await insertInvoiceItem(old,
          invoiceId: first, productId: sugar, qtyThousandths: 2000);
      Future<int> renewal(int no, int at, {int total = 35000}) async {
        final id = await insertInvoice(old,
            invoiceNo: no,
            createdAt: DateTime.fromMillisecondsSinceEpoch(at),
            subtotalMinor: total,
            customerName: 'Ahmad',
            accountNumber: '0011-2233');
        await old.update(
            'invoices',
            {
              'customer_id': ahmad,
              'account_id': account,
              'paid_minor': no == 3 ? 5000 : null,
            },
            where: 'id = ?',
            whereArgs: [id]);
        await old.insert('invoice_items', {
          'invoice_id': id,
          'product_id': adsl,
          'product_name': 'ADSL',
          'product_name_norm': 'adsl',
          'kind': 'SERVICE',
          'qty_thousandths': 1000,
          'orig_unit_price_minor': 35000,
          'orig_currency_code': 'SYP',
          'orig_rate_num': 1,
          'orig_rate_den': 1,
          'unit_price_minor': 35000,
          'line_total_minor': 35000,
        });
        return id;
      }

      final second = await renewal(2, 8 * day);
      final third = await renewal(3, renewedAt, total: 40000);
      final cardItem = await old.insert('invoice_items', {
        'invoice_id': third,
        'product_id': card,
        'sort_order': 1,
        'product_name': 'Card 5000',
        'product_name_norm': 'card 5000',
        'kind': 'SERVICE',
        'qty_thousandths': 1000,
        'orig_unit_price_minor': 5000,
        'orig_currency_code': 'SYP',
        'orig_rate_num': 1,
        'orig_rate_den': 1,
        'unit_price_minor': 5000,
        'line_total_minor': 5000,
      });
      final batch = await insertVoucherBatch(old, productId: card);
      final code = await insertVoucherCode(old,
          productId: card, batchId: batch, codeHash: 'h1');
      await old.update(
          'voucher_codes',
          {
            'status': 'SOLD',
            'sold_at': renewedAt,
            'invoice_id': third,
            'invoice_item_id': cardItem,
            'sold_invoice_no': 3,
          },
          where: 'id = ?',
          whereArgs: [code]);
      await old.insert('audit_log', {'created_at': 3000, 'action': 'PIN_SET'});

      // The ledger, every type version 7 knew — with a reversed payment and
      // its reversal, which is what makes the old table hard to drop.
      final opening = await entry(old,
          customerId: sara,
          type: 'OPENING_BALANCE',
          direction: 1,
          amount: 12000,
          at: 2 * day,
          dueAt: 32 * day,
          note: 'from the notebook');
      final debt = await entry(old,
          customerId: ahmad,
          type: 'DEBT',
          direction: 1,
          amount: 35000,
          at: renewedAt,
          invoiceId: third,
          invoiceNo: 3,
          dueAt: 50 * day);
      final wrong = await entry(old,
          customerId: sara,
          type: 'PAYMENT',
          direction: -1,
          amount: 9000,
          at: 21 * day,
          receiptNo: 1,
          balanceBefore: 12000,
          method: 'CASH');
      final reversal = await entry(old,
          customerId: sara,
          type: 'REVERSAL',
          direction: 1,
          amount: 9000,
          at: 21 * day + 5000,
          reversesId: wrong,
          note: 'wrong customer');
      final payment = await entry(old,
          customerId: ahmad,
          type: 'PAYMENT',
          direction: -1,
          amount: 13000,
          at: 22 * day,
          receiptNo: 2,
          balanceBefore: 35000,
          method: 'TRANSFER',
          origAmount: 100);
      final adjustment = await entry(old,
          customerId: sara,
          type: 'ADJUSTMENT',
          direction: -1,
          amount: 2000,
          at: 23 * day,
          note: 'rounding');
      final manual = await entry(old,
          customerId: sara,
          type: 'MANUAL_DEBT',
          direction: 1,
          amount: 700,
          at: 24 * day,
          dueAt: 54 * day);

      const tables = [
        'products',
        'customers',
        'customer_accounts',
        'invoices',
        'invoice_items',
        'voucher_batches',
        'voucher_codes',
        'audit_log',
        'settings',
        'currencies',
        'units',
        'debt_transactions',
        'price_changes',
        'price_change_items',
      ];
      Future<Map<String, int>> counts(DatabaseExecutor db) async => {
            for (final table in tables)
              table: (await db.rawQuery('SELECT COUNT(*) FROM $table'))
                  .first
                  .values
                  .first! as int,
          };
      final before = await counts(old);
      final ledgerBefore = await old.query('debt_transactions', orderBy: 'id');
      final invoicesBefore = await old.query('invoices', orderBy: 'id');
      final codesBefore = await old.query('voucher_codes', orderBy: 'id');
      final sequenceBefore = (await old.rawQuery(
        "SELECT seq FROM sqlite_sequence WHERE name = 'debt_transactions'",
      ))
          .single['seq'];
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect((await db.rawQuery('PRAGMA user_version')).first.values.first,
          AppDatabase.schemaVersion);

      // Not a row lost, in any table; the scratch copy is gone; nothing
      // dangles.
      expect(await counts(db), before);
      expect(
        await db.rawQuery("SELECT name FROM sqlite_master "
            "WHERE name LIKE 'debt_transactions_v%'"),
        isEmpty,
      );
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(await db.rawQuery('PRAGMA integrity_check'), [
        {'integrity_check': 'ok'},
      ]);

      // Every entry of the ledger, column by column, id by id — and the two
      // new columns are there and empty.
      final ledgerAfter = await db.query('debt_transactions', orderBy: 'id');
      expect(ledgerAfter, hasLength(ledgerBefore.length));
      for (var i = 0; i < ledgerBefore.length; i++) {
        for (final column in ledgerBefore[i].keys) {
          expect(ledgerAfter[i][column], ledgerBefore[i][column],
              reason: 'debt_transactions.$column of entry '
                  '${ledgerBefore[i]['id']}');
        }
        expect(ledgerAfter[i].containsKey('return_id'), isTrue);
        expect(ledgerAfter[i]['return_id'], isNull);
        expect(ledgerAfter[i]['return_no'], isNull);
      }
      expect(
        ledgerAfter.map((row) => row['id']),
        [opening, debt, wrong, reversal, payment, adjustment, manual],
      );
      // An id is never handed out twice.
      expect(
        (await db.rawQuery(
          "SELECT seq FROM sqlite_sequence WHERE name = 'debt_transactions'",
        ))
            .single['seq'],
        sequenceBefore,
      );

      // Every invoice is what it was; the new columns say "live" and "no
      // previous dates stored". The card code still points at its line.
      final invoicesAfter = await db.query('invoices', orderBy: 'id');
      for (var i = 0; i < invoicesBefore.length; i++) {
        for (final column in invoicesBefore[i].keys) {
          expect(invoicesAfter[i][column], invoicesBefore[i][column],
              reason: 'invoices.$column of row $i');
        }
        expect(invoicesAfter[i]['voided_at'], isNull);
        expect(invoicesAfter[i]['void_reason'], isNull);
        expect(invoicesAfter[i]['renewal_prev_stored'], 0);
        expect(invoicesAfter[i]['prev_last_renewal_at'], isNull);
        expect(invoicesAfter[i]['prev_next_due_at'], isNull);
        expect(invoicesAfter[i]['renewal_undone'], 0);
      }
      // (Without what version 13 added: a uuid, this device, version 1.)
      expect(
        [
          for (final row in await db.query('voucher_codes', orderBy: 'id'))
            expectV13Stamp('voucher_codes', row),
        ],
        codesBefore,
      );

      // What is new is there, and empty.
      expect(await db.query('invoice_returns'), isEmpty);
      expect(await db.query('invoice_return_items'), isEmpty);
      // No return number was drawn yet: the first return will be number 1.
      expect(await db.query('counters', where: "name = 'return_no'"), isEmpty);
      final names = {
        for (final row in await db.rawQuery("SELECT name FROM sqlite_master "
            "WHERE type IN ('index', 'trigger')"))
          row['name'],
      };
      expect(
        names.containsAll([
          'idx_debt_customer',
          'idx_debt_fifo',
          'idx_debt_invoice',
          'idx_debt_created',
          'idx_debt_reverses',
          'idx_debt_receipt',
          'idx_debt_return',
          'trg_debt_no_update',
          'trg_debt_no_delete',
          'idx_returns_invoice',
          'idx_returns_created',
          'idx_return_items_return',
          'idx_return_items_item',
          'idx_invoices_voided',
          'idx_invoices_account',
        ]),
        isTrue,
        reason: 'indexes and triggers: $names',
      );

      // The rest of the shop is untouched.
      expect((await db.query('settings',
              where: 'key = ?', whereArgs: ['shop_name']))
          .single['value'], 'Al-Baraka');
      expect(
        (await db.query('counters', where: "name = 'invoice_no'"))
            .single['value'],
        3,
      );

      // THE LEDGER STILL REFUSES TO BE EDITED…
      await expectLater(
        db.update('debt_transactions', {'amount_base_minor': 1},
            where: 'id = ?', whereArgs: [debt]),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.update('debt_transactions', {'invoice_id': first},
            where: 'id = ?', whereArgs: [debt]),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.delete('debt_transactions', where: 'id = ?', whereArgs: [manual]),
        throwsA(isA<DatabaseException>()),
      );
      // …and the old reversal is still the only one its entry may have.
      await expectLater(
        entry(db,
            customerId: sara,
            type: 'REVERSAL',
            direction: 1,
            amount: 9000,
            at: 30 * day,
            reversesId: wrong),
        throwsA(isA<DatabaseException>()),
      );

      // The new code works on the old rows.
      final debts = DebtRepository(db);
      expect(await debts.balanceOf(ahmad), 22000);
      expect(await debts.balanceOf(sara), 10700);
      final saraLedger = await debts.ledger(sara);
      expect(saraLedger.map((l) => l.entry.id),
          [manual, adjustment, reversal, wrong, opening]);
      expect(saraLedger[3].entry.isReversed, isTrue);
      expect(saraLedger[2].entry.reversedReceiptNo, 1);
      final receipt = await debts.recordPayment(
        customerId: ahmad,
        amountMinor: 2000,
        currencyCode: 'SYP',
        currencyDecimals: 0,
        baseCode: 'SYP',
        baseDecimals: 0,
      );
      expect(receipt.id, greaterThan(manual));
      expect(receipt.receiptNo, 3);

      // A RETURN from an old invoice: its own number, a ledger entry of the
      // new type, the invoice untouched.
      final corrections = InvoiceCorrectionRepository(db);
      await db.update('invoices', {'customer_id': sara, 'customer_name': 'Sara'},
          where: 'id = ?', whereArgs: [first]);
      final back = await corrections.saveReturn(ReturnDraft(
        invoiceId: first,
        method: RefundMethod.debt,
        lines: [
          ReturnLineRequest(invoiceItemId: firstItem, qtyThousandths: 500),
        ],
      ));
      expect(back.returnNo, 1);
      // A quarter of 2 kg for 2,000.
      expect(back.refundMinor, 500);
      expect(await debts.balanceOf(sara), 10200);
      expect(
        (await debts.ledger(sara)).first.entry.type,
        DebtEntryType.saleReturn,
      );

      // A VOID of the old credit renewal: the debt is reversed, the card is
      // voided, and — no previous dates having been stored by version 7 —
      // the account goes back to the renewal before it (invoice 2).
      final plan = await corrections.voidPlan(third,
          now: DateTime.fromMillisecondsSinceEpoch(renewedAt + day));
      expect(plan.debtBaseMinor, 35000);
      expect(plan.soldCodes, 1);
      expect(plan.renewal!.applies, isTrue);
      await corrections.voidInvoice(third,
          reason: 'duplicate',
          now: DateTime.fromMillisecondsSinceEpoch(renewedAt + day));
      // 35,000 debt − 13,000 − 2,000 paid, less the reversed 35,000.
      expect(await debts.balanceOf(ahmad), -15000);
      expect(
        (await db.query('voucher_codes')).single['status'],
        'VOID',
      );
      final restored = (await db.query('customer_accounts')).single;
      expect(restored['last_renewal_at'], 8 * day);
      expect(
        restored['next_due_at'],
        nextDueAfter(
          DateTime.fromMillisecondsSinceEpoch(8 * day, isUtc: true),
          30,
        ).toUtc().millisecondsSinceEpoch,
      );
      expect(second, isNot(third));

      // Deleting the old invoices keeps every entry, numbers and all.
      await ArchiveRepository(db).deleteMatchingChunk(const ArchiveFilter());
      expect(await db.query('invoices'), isEmpty);
      expect(await db.query('invoice_returns'), isEmpty);
      final kept = await db.query('debt_transactions', orderBy: 'id');
      expect(kept.length, ledgerBefore.length + 3);
      expect(kept.every((row) => row['invoice_id'] == null), isTrue);
      expect(kept.firstWhere((row) => row['id'] == debt)['invoice_no'], 3);
      expect(kept.firstWhere((row) => row['type'] == 'RETURN')['return_no'], 1);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('a fresh install and an upgraded one have the same schema — every '
        'table, index and trigger', () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v7_schema_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      await (await openV7(path)).close();
      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);

      Future<Map<Object?, Object?>> schema(Database database) async => {
            for (final row in await database.rawQuery(
                "SELECT name, sql FROM sqlite_master "
                "WHERE name NOT LIKE 'sqlite_%' AND name != 'android_metadata'"))
              row['name']: row['sql'],
          };

      // `db` is the fresh in-memory database of setUp.
      final fresh = await schema(db);
      final migrated = await schema(upgraded.db);
      expect(migrated.keys.toSet(), fresh.keys.toSet());
      for (final name in fresh.keys) {
        expect(migrated[name], fresh[name], reason: '$name');
      }
      final ledger = '${fresh['debt_transactions']}';
      expect(ledger, contains("'RETURN'"));
      expect(ledger, contains('AUTOINCREMENT'));
      expect(ledger, contains('return_id'));
      // The self-reference points at the table itself, not at the copy.
      expect(ledger, isNot(contains('debt_transactions_v7')));
      expect('${fresh['trg_debt_no_update']}', contains('NEW.return_id'));

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('an empty ledger upgrades too', () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v7_empty_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      final old = await openV7(path);
      final customer = await insertCustomer(old);
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      expect(await upgraded.db.query('debt_transactions'), isEmpty);
      final debt = await DebtRepository(upgraded.db)
          .addManualDebt(customerId: customer, amountBaseMinor: 500);
      expect(debt.id, 1);
      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('a link of an entry may be cleared and nothing else may change',
        () async {
      // `db` is the fresh database of setUp.
      final customer = await insertCustomer(db);
      final invoice = await insertInvoice(db, invoiceNo: 1);
      final other = await insertInvoice(db, invoiceNo: 2);
      final id = await entry(db,
          customerId: customer,
          type: 'DEBT',
          direction: 1,
          amount: 4000,
          at: day,
          invoiceId: invoice,
          invoiceNo: 1);
      for (final change in <Map<String, Object?>>[
        {'invoice_id': other},
        {'invoice_no': 2},
        {'return_no': 5},
        {'note': 'edited'},
        {'direction': -1},
        {'created_at': 2 * day},
      ]) {
        await expectLater(
          db.update('debt_transactions', change,
              where: 'id = ?', whereArgs: [id]),
          throwsA(isA<DatabaseException>()),
          reason: '$change',
        );
      }
      // The one thing that may happen to it: its invoice is deleted.
      await db.delete('invoices', where: 'id = ?', whereArgs: [invoice]);
      final row =
          (await db.query('debt_transactions', where: 'id = $id')).single;
      expect(row['invoice_id'], isNull);
      expect(row['invoice_no'], 1);
      expect(row['amount_base_minor'], 4000);
      // The type RETURN is a credit and nothing else.
      await expectLater(
        entry(db,
            customerId: customer,
            type: 'RETURN',
            direction: 1,
            amount: 100,
            at: day),
        throwsA(isA<DatabaseException>()),
      );
    });
  });

  group('v8 → v9 (every barcode in the one canonical form)', () {
    Future<Database> openV8(String path) => databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 8,
            onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
            onCreate: (db, _) async {
              for (final m in AppDatabase.migrations) {
                if (m.version <= 8) await m.apply(db);
              }
            },
          ),
        );

    Future<int> product(
      Database db,
      String name, {
      String? barcode,
      bool active = true,
    }) async {
      final id = await insertProduct(db, name: name);
      await db.update(
        'products',
        {'barcode': barcode, 'is_active': active ? 1 : 0},
        where: 'id = ?',
        whereArgs: [id],
      );
      return id;
    }

    test('UPC-A, UPC-E, GTIN-14 and invisible characters are rewritten; a '
        'clash keeps the barcode on the product a scan finds and is logged',
        () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v8_barcodes_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      final old = await openV8(path);
      // The same cola twice: stored as EAN-13 on a product put away, and
      // as UPC-A (the form a camera read reported) on the one in use.
      final oldCola =
          await product(old, 'Old cola', barcode: '0036000291452', active: false);
      final cola = await product(old, 'Cola', barcode: '036000291452');
      // A UPC-E that is not also an EAN-8: expanded.
      final gum = await product(old, 'Gum', barcode: '04252614');
      // A direction mark from a keyboard, then the same code as GTIN-14.
      final biscuits =
          await product(old, 'Biscuits', barcode: '\u200E4006381333931');
      final biscuits14 =
          await product(old, 'Biscuits 14', barcode: '04006381333931');
      // Untouched: an EAN-8, a Code 39 label, an EAN-13 whose check digit
      // is wrong (a shop's own label), and no barcode at all.
      final ean8 = await product(old, 'Small', barcode: '96385074');
      final label = await product(old, 'Label', barcode: 'ABC123');
      final own = await product(old, 'Own', barcode: '6221234567890');
      final none = await product(old, 'No barcode');
      final productsBefore = await old.query('products', orderBy: 'id');
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect((await db.rawQuery('PRAGMA user_version')).first.values.first,
          AppDatabase.schemaVersion);

      final barcodes = {
        for (final row in await db.query('products', orderBy: 'id'))
          row['id'] as int: row['barcode'] as String?,
      };
      expect(barcodes, {
        oldCola: null,
        cola: '0036000291452',
        gum: '0042100005264',
        biscuits: '4006381333931',
        biscuits14: null,
        ean8: '96385074',
        label: 'ABC123',
        own: '6221234567890',
        none: null,
      });
      // Nothing but the barcode changed.
      final productsAfter = await db.query('products', orderBy: 'id');
      for (var i = 0; i < productsBefore.length; i++) {
        final before = Map.of(productsBefore[i])..remove('barcode');
        // (`tax_rate_bp` came with version 11: NULL on every old product.)
        final after = Map.of(productsAfter[i])..remove('barcode');
        expect(after.remove('tax_rate_bp'), isNull);
        // (…and the cost with version 12: unknown on every old product.)
        expect(after.remove('cost_minor'), isNull);
        expect(after.remove('cost_currency_code'), isNull);
        // (…and with version 13 a uuid, this device, version 1.)
        expect(expectV13Stamp('products', after), before,
            reason: '${before['name']}');
      }

      final log = await AuditRepository(db).list();
      expect(log.single.action, MigrationV7.auditAction);
      expect(log.single.details['products'], 2);
      expect(log.single.details['names'], 'Biscuits 14, Old cola');

      // Every spelling of a code finds its product now.
      final products = ProductRepository(db);
      expect((await products.findByBarcode('036000291452'))!.id, cola);
      expect((await products.getByExactCode('0036000291452'))!.id, cola);
      expect((await products.getByExactCode('00036000291452'))!.id, cola);
      expect((await products.findByBarcode('04252614'))!.id, gum);
      expect((await products.findByBarcode('042100005264'))!.id, gum);
      expect((await products.getByExactCode(' 4006381333931\n'))!.id, biscuits);
      expect(
        (await products.list(query: '036000291452')).first.id,
        cola,
      );
      // Still one barcode, one product.
      await expectLater(
        db.update('products', {'barcode': '0036000291452'},
            where: 'id = ?', whereArgs: [none]),
        throwsA(isA<DatabaseException>()),
      );

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('a database whose barcodes are already canonical gets no audit line',
        () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v8_clean_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      final old = await openV8(path);
      final a = await product(old, 'A', barcode: '0036000291452');
      final b = await product(old, 'B', barcode: 'ABC123');
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final rows = await upgraded.db.query('products', orderBy: 'id');
      expect(rows.map((r) => (r['id'], r['barcode'])),
          [(a, '0036000291452'), (b, 'ABC123')]);
      expect(await upgraded.db.query('audit_log'), isEmpty);
      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });
  });

  group('v9 → v10 (wholesale: price levels, packages, A4)', () {
    /// A database exactly as version 9 of the app (release 1.0.2) left it.
    Future<Database> openV9(String path) => databaseFactoryFfi.openDatabase(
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

    /// Every row of every table, by table — what "nothing was lost" is
    /// checked against.
    Future<Map<String, List<Map<String, Object?>>>> dump(Database db) async {
      final tables = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite_%' AND name != 'android_metadata' "
          'ORDER BY name');
      return {
        for (final table in tables)
          table['name'] as String: [
            for (final row in await db.rawQuery(
                'SELECT * FROM ${table['name']} ORDER BY rowid'))
              Map<String, Object?>.of(row),
          ],
      };
    }

    test('a populated version-9 database upgrades without losing a row: '
        'every product keeps its price as its level-1 price and has no '
        'package', () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v9_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      final old = await openV9(path);

      // A shop that has been selling for a while: goods with units,
      // barcodes and two currencies, a service, a card product with stock,
      // customers, invoices, a return, a debt, a bulk price change that can
      // still be undone, its settings.
      final kg = await insertUnit(old);
      final sugar =
          await insertProduct(old, name: 'Sugar', code: '101', unitId: kg);
      final tea = await insertProduct(old, name: 'Tea', currency: 'USD');
      final adsl = await insertProduct(old, name: 'ADSL', kind: 'SERVICE');
      final card = await insertProduct(old,
          name: 'Card 5000', kind: 'SERVICE', soldFromCodeStock: 1);
      final oldStock = await insertProduct(old, name: 'Old stock');
      await old.update('products',
          {'price_minor': 8500, 'barcode': '6221234567890', 'is_favorite': 1},
          where: 'id = ?', whereArgs: [sugar]);
      await old.update('products', {'price_minor': 250},
          where: 'id = ?', whereArgs: [tea]);
      await old.update('products', {'price_minor': 35000},
          where: 'id = ?', whereArgs: [adsl]);
      await old.update('products', {'price_minor': 0, 'is_active': 0},
          where: 'id = ?', whereArgs: [oldStock]);
      await old.update(
        'currencies',
        {'rate_num': 13000, 'rate_den': 1, 'rate_updated_at': 5},
        where: 'code = ?',
        whereArgs: ['USD'],
      );
      final ahmad = await insertCustomer(old, name: 'Ahmad');
      await insertCustomer(old, name: 'Sara');
      await old.insert('customer_accounts', {
        'customer_id': ahmad,
        'account_number': '0011-2233',
        'account_number_norm': '00112233',
        'renewal_days': 30,
        'created_at': 1,
      });
      await old.insert('settings',
          {'key': 'shop_name', 'value': 'Al-Baraka', 'updated_at': 1});
      await old.insert('settings',
          {'key': 'shop_type', 'value': 'GROCERY', 'updated_at': 1});
      await old.update('counters', {'value': 2},
          where: 'name = ?', whereArgs: ['invoice_no']);
      final first = await insertInvoice(old,
          invoiceNo: 1, subtotalMinor: 21250, customerName: 'Ahmad');
      final sugarItem = await insertInvoiceItem(old,
          invoiceId: first,
          productId: sugar,
          qtyThousandths: 2500,
          unitPriceMinor: 8500);
      final second = await insertInvoice(old,
          invoiceNo: 2,
          currency: 'USD',
          rateNum: 13000,
          subtotalMinor: 500,
          totalBaseMinor: 65000);
      await insertInvoiceItem(old,
          invoiceId: second,
          productId: tea,
          name: 'Tea',
          qtyThousandths: 2000,
          unitPriceMinor: 250,
          currency: 'USD',
          rateNum: 13000);
      await insertInvoiceItem(old,
          invoiceId: second, name: 'A quick item', sortOrder: 1);
      final returned = await old.insert('invoice_returns', {
        'return_no': 1,
        'invoice_id': first,
        'invoice_no': 1,
        'created_at': 2000,
        'currency_code': 'SYP',
        'base_currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
        'refund_minor': 8500,
        'refund_base_minor': 8500,
        'refund_method': 'CASH',
        'cash_minor': 8500,
      });
      await old.insert('invoice_return_items', {
        'return_id': returned,
        'invoice_item_id': sugarItem,
        'product_id': sugar,
        'product_name': 'Sugar',
        'product_name_norm': 'sugar',
        'kind': 'GOODS',
        'unit_name': 'kg',
        'qty_thousandths': 1000,
        'gross_minor': 8500,
        'refund_minor': 8500,
      });
      await DebtRepository(old)
          .addManualDebt(customerId: ahmad, amountBaseMinor: 5000);
      final batch = await insertVoucherBatch(old, productId: card);
      await insertVoucherCode(old,
          productId: card, batchId: batch, codeHash: 'h1');
      // The last bulk price change, as version 6…9 recorded it: +10 % on
      // two products, not undone.
      final change = await old.insert('price_changes', {
        'created_at': 3000,
        'percent_bp': 1000,
        'rounding_step': 50,
        'scope': 'ALL',
        'product_count': 2,
      });
      for (final (product, before, after) in [
        (sugar, 7750, 8500),
        (adsl, 31800, 35000),
      ]) {
        await old.insert('price_change_items', {
          'change_id': change,
          'product_id': product,
          'currency_code': 'SYP',
          'old_price_minor': before,
          'new_price_minor': after,
        });
      }
      final before = await dump(old);
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect((await db.rawQuery('PRAGMA user_version')).first.values.first,
          AppDatabase.schemaVersion);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(await db.rawQuery('PRAGMA integrity_check'),
          [{'integrity_check': 'ok'}]);

      // NOTHING WAS LOST AND NOTHING CHANGED: every table of version 9 has
      // every row it had, and every column it had holds what it held.
      final after = await dump(db);
      expect(after.keys, containsAll(before.keys));
      for (final MapEntry(key: table, value: rows) in before.entries) {
        expect(after[table], hasLength(rows.length), reason: table);
        for (var i = 0; i < rows.length; i++) {
          final now = after[table]![i];
          for (final MapEntry(key: column, :value) in rows[i].entries) {
            expect(now[column], value, reason: '$table[$i].$column');
          }
        }
      }
      // Only the audit line of each migration could have been added, and
      // this one writes none.
      expect(after['audit_log'], hasLength(before['audit_log']!.length));

      // EVERY PRODUCT: its level-1 (Retail) price IS its current price,
      // there is no price at any other level, and no package.
      final levels = await PricingRepository(db).levelMap();
      expect(levels.keys, [1, 2, 3, 4, 5]);
      expect(levels[1]!.isRetail, isTrue);
      expect([for (final level in levels.values) level.isActive],
          [true, true, false, false, false]);
      for (final MapEntry(key: id, value: price) in {
        sugar: 8500,
        tea: 250,
        adsl: 35000,
        card: 1000,
        oldStock: 0,
      }.entries) {
        final pricing = (await PricingRepository(db).pricingFor(id))!;
        expect(pricing.retailMinor, price, reason: 'product $id');
        expect(pricing.levelPrices, isEmpty);
        expect(pricing.packages, isEmpty);
        expect(pricing.roundStepMinor, 1);
        // At Retail — and at every other level, which has nothing of its
        // own yet — the product costs what it cost yesterday.
        for (final level in [null, 1, 2, 3]) {
          expect(
            resolvePrice(pricing: pricing, levels: levels, levelId: level),
            ResolvedPrice(price, PriceSource.level),
            reason: 'product $id at level $level',
          );
        }
      }
      for (final table in [
        'product_level_prices',
        'product_packages',
        'package_level_prices',
        'customer_prices',
      ]) {
        expect(await db.query(table), isEmpty, reason: table);
      }

      // The new columns say "nothing" on every old row.
      for (final (table, columns) in [
        ('customers', ['price_level_id', 'address']),
        ('invoices', ['price_level_id', 'price_level_name', 'customer_address']),
        (
          'invoice_items',
          [
            'price_source',
            'package_id',
            'package_factor_thousandths',
            'base_qty_thousandths',
            'base_unit_name',
          ]
        ),
        (
          'invoice_return_items',
          ['package_factor_thousandths', 'base_qty_thousandths', 'base_unit_name']
        ),
      ]) {
        for (final row in await db.query(table)) {
          for (final column in columns) {
            expect(row[column], isNull, reason: '$table.$column');
          }
        }
      }
      expect(
        [for (final row in await db.query('currencies')) row['price_round_minor']],
        everyElement(1),
      );
      // The bulk change is a Retail change of two products' own prices…
      expect((await db.query('price_changes')).single['level_id'], 1);
      expect(
        [
          for (final row in await db.query('price_change_items',
              orderBy: 'product_id'))
            (row['product_id'], row['package_id'], row['old_price_minor'])
        ],
        [(sugar, 0, 7750), (adsl, 0, 31800)],
      );
      // …and a deleted product still takes its undo line with it.
      await db.delete('products', where: 'id = ?', whereArgs: [adsl]);
      expect(await db.query('price_change_items'), hasLength(1));

      // The old shop sells on: an old product gets a wholesale price and a
      // carton, and the statistics read old and new lines alike.
      final carton = await db.insert('units', {
        'name_ar': 'كرتونة',
        'name_en': 'carton',
        'is_preset': 0,
        'is_active': 1,
        'sort_order': 60,
      });
      final pricing = PricingRepository(db);
      await pricing.setLevelPrice(sugar, 2, 8000);
      final saved = await pricing.savePackages(sugar, [
        ProductPackage(
          productId: sugar,
          unitId: carton,
          factorThousandths: 10000,
          barcode: '5901234123457',
        ),
      ]);
      // A barcode an old product carries is not free for a package.
      await expectLater(
        pricing.savePackages(sugar, [
          ProductPackage(
            productId: sugar,
            unitId: carton,
            factorThousandths: 10000,
            barcode: '6221234567890',
          ),
        ]),
        throwsA(isA<PackageBarcodeTakenException>()),
      );
      expect(
        resolvePrice(
          pricing: (await pricing.pricingFor(sugar))!,
          levels: levels,
          levelId: 2,
          packageId: saved.single.id,
        ),
        const ResolvedPrice(80000, PriceSource.level),
      );

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('a fresh install and an upgraded one have the same schema — every '
        'table, index and trigger', () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v9_schema_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      await (await openV9(path)).close();
      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);

      Future<Map<Object?, Object?>> schema(Database database) async => {
            for (final row in await database.rawQuery(
                "SELECT name, sql FROM sqlite_master "
                "WHERE name NOT LIKE 'sqlite_%' AND name != 'android_metadata'"))
              row['name']: row['sql'],
          };

      // `db` is the fresh in-memory database of setUp.
      final fresh = await schema(db);
      final migrated = await schema(upgraded.db);
      expect(migrated.keys.toSet(), fresh.keys.toSet());
      for (final name in fresh.keys) {
        expect(migrated[name], fresh[name], reason: '$name');
      }
      for (final name in [
        'price_levels',
        'product_level_prices',
        'product_packages',
        'package_level_prices',
        'customer_prices',
        'idx_packages_barcode',
        'trg_package_barcode_insert',
        'trg_package_barcode_update',
        'trg_product_barcode_insert',
        'trg_product_barcode_update',
        'trg_package_delete_prices',
      ]) {
        expect(fresh.keys, contains(name));
      }
      // The undo table was made again under its own name, with its index.
      expect(fresh.keys, isNot(contains('price_change_items_v6')));
      expect('${fresh['price_change_items']}', contains('package_id'));
      expect(fresh.keys, contains('idx_price_change_product'));
      // And the same seeded levels either way.
      // (Each with a uuid of its own since version 13 — the rest is the
      // same.)
      expect(
        [
          for (final row
              in await upgraded.db.query('price_levels', orderBy: 'id'))
            expectV13Stamp('price_levels', row),
        ],
        [
          for (final row in await db.query('price_levels', orderBy: 'id'))
            expectV13Stamp('price_levels', row),
        ],
      );

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('an empty version-9 database upgrades too, and nothing but SQL '
        'that sqlite 3.9 knows is in the step', () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v9_empty_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      await (await openV9(path)).close();
      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      expect(await upgraded.db.query('price_changes'), isEmpty);
      expect(await upgraded.db.query('price_levels'), hasLength(5));
      // No UPSERT, no window function, no RENAME COLUMN, no generated
      // column anywhere in the schema it leaves behind.
      final sql = [
        for (final row in await upgraded.db
            .rawQuery('SELECT sql FROM sqlite_master WHERE sql IS NOT NULL'))
          '${row['sql']}'.toUpperCase(),
      ].join('\n');
      for (final banned in [
        'ON CONFLICT(',
        ' OVER (',
        'GENERATED ALWAYS',
      ]) {
        expect(sql, isNot(contains(banned)), reason: banned);
      }
      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });
  });

  group('v10 → v11 (Turkish: tax columns, Turkish letters in the search '
      'columns)', () {
    /// A database exactly as version 10 of the app (release 1.1.0) left it.
    Future<Database> openV10(String path) => databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 10,
            onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
            onCreate: (db, _) async {
              for (final m in AppDatabase.migrations) {
                if (m.version <= 10) await m.apply(db);
              }
            },
          ),
        );

    Future<Map<String, List<Map<String, Object?>>>> dump(Database db) async {
      final tables = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite_%' AND name != 'android_metadata' "
          'ORDER BY name');
      return {
        for (final table in tables)
          table['name'] as String: [
            for (final row in await db.rawQuery(
                'SELECT * FROM ${table['name']} ORDER BY rowid'))
              Map<String, Object?>.of(row),
          ],
      };
    }

    /// What release 1.1.0 stored as the normalized form of a name with
    /// Turkish letters: Dart's own lowercase — "İ" became "i" + a combining
    /// dot, "I" became "i", "ı" stayed "ı".
    String oldNorm(String name) => name.toLowerCase();

    /// The populated shop of the two tests below. Returns nothing: the
    /// tests read the rows back by name.
    Future<void> populate(Database old, {required bool turkishNames}) async {
      final kg = await insertUnit(old);
      final names = turkishNames
          ? [
              'İSTANBUL Çayı',
              'ışık',
              'IŞIK Ampul',
              'Şeker',
              'سكر ناعم',
              'SÜT 1 L',
              'Kuru soğan',
              'Gözlük',
              'Sugar',
            ]
          : ['Tea', 'Lamp', 'Bulb', 'Sugar', 'سكر ناعم', 'قهوة عربية ١ كغ'];
      final ids = <int>[];
      for (final name in names) {
        final id = await insertProduct(old, name: name, unitId: kg);
        await old.update('products', {'name_norm': oldNorm(name)},
            where: 'id = ?', whereArgs: [id]);
        ids.add(id);
      }
      await old.update(
          'products', {'price_minor': 8500, 'barcode': '6221234567890'},
          where: 'id = ?', whereArgs: [ids[0]]);
      // Wholesale data of version 10: a level price and a package.
      final carton = await old.insert('units', {
        'name_ar': 'كرتونة',
        'name_en': 'carton',
        'is_preset': 0,
        'is_active': 1,
        'sort_order': 60,
      });
      await PricingRepository(old).setLevelPrice(ids[0], 2, 8000);
      await insertOldPackage(old,
          productId: ids[0], unitId: carton, barcode: '5901234123457');

      final customerName = turkishNames ? 'İbrahim IŞIK' : 'Ibrahim';
      final customer = await insertCustomer(old, name: customerName);
      await old.update('customers', {'name_norm': oldNorm(customerName)},
          where: 'id = ?', whereArgs: [customer]);
      await insertCustomer(old, name: 'Sara');
      await old.insert('settings',
          {'key': 'shop_name', 'value': 'Al-Baraka', 'updated_at': 1});
      await old.update('counters', {'value': 2},
          where: 'name = ?', whereArgs: ['invoice_no']);

      final first = await insertInvoice(old,
          invoiceNo: 1, subtotalMinor: 21250, customerName: customerName);
      await old.update(
          'invoices', {'customer_name_norm': oldNorm(customerName)},
          where: 'id = ?', whereArgs: [first]);
      final item = await insertInvoiceItem(old,
          invoiceId: first,
          productId: ids[0],
          name: names[0],
          qtyThousandths: 2500,
          unitPriceMinor: 8500);
      await old.update(
          'invoice_items', {'product_name_norm': oldNorm(names[0])},
          where: 'id = ?', whereArgs: [item]);
      final second = await insertInvoice(old, invoiceNo: 2);
      await insertInvoiceItem(old, invoiceId: second, name: 'A quick item');
      final returned = await old.insert('invoice_returns', {
        'return_no': 1,
        'invoice_id': first,
        'invoice_no': 1,
        'created_at': 2000,
        'currency_code': 'SYP',
        'base_currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
        'refund_minor': 8500,
        'refund_base_minor': 8500,
        'refund_method': 'CASH',
        'cash_minor': 8500,
        'customer_name': customerName,
        'customer_name_norm': oldNorm(customerName),
      });
      await old.insert('invoice_return_items', {
        'return_id': returned,
        'invoice_item_id': item,
        'product_id': ids[0],
        'product_name': names[0],
        'product_name_norm': oldNorm(names[0]),
        'kind': 'GOODS',
        'unit_name': 'kg',
        'qty_thousandths': 1000,
        'gross_minor': 8500,
        'refund_minor': 8500,
      });
      await DebtRepository(old)
          .addManualDebt(customerId: customer, amountBaseMinor: 5000);
    }

    /// The (table, normalized column) pairs the step may rewrite.
    const normColumns = {
      'products': 'name_norm',
      'customers': 'name_norm',
      'invoice_items': 'product_name_norm',
      'invoices': 'customer_name_norm',
      'invoice_returns': 'customer_name_norm',
      'invoice_return_items': 'product_name_norm',
    };

    test('a populated version-10 database upgrades without losing a row: '
        'no tax anywhere, and the Turkish names are found in any casing',
        () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v10_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      final old = await openV10(path);
      await populate(old, turkishNames: true);
      final before = await dump(old);
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect((await db.rawQuery('PRAGMA user_version')).first.values.first,
          AppDatabase.schemaVersion);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(await db.rawQuery('PRAGMA integrity_check'),
          [{'integrity_check': 'ok'}]);

      // NOTHING WAS LOST: every table has every row it had, and every
      // column holds what it held — except the normalized form of a name
      // (never the name itself), checked right below.
      final after = await dump(db);
      expect(after.keys.toSet().containsAll(before.keys), isTrue,
          reason: 'version 11 adds no table (later versions do)');
      for (final MapEntry(key: table, value: rows) in before.entries) {
        expect(after[table], hasLength(rows.length), reason: table);
        for (var i = 0; i < rows.length; i++) {
          final now = after[table]![i];
          for (final MapEntry(key: column, :value) in rows[i].entries) {
            if (normColumns[table] == column) continue;
            expect(now[column], value, reason: '$table[$i].$column');
          }
        }
      }

      // THE SEARCH COLUMNS: every İ / ı / I is the one letter "i" now, ş ç
      // ğ ö ü are s c g o u, and a name without those letters kept the
      // value it had, byte for byte.
      Future<Map<Object?, Object?>> norms(
        String table,
        String name,
        String norm,
      ) async =>
          {
            for (final row in await db.query(table, orderBy: 'id'))
              if (row[name] != null) row[name]: row[norm],
          };
      expect(await norms('products', 'name', 'name_norm'), {
        'İSTANBUL Çayı': 'istanbul cayi',
        'ışık': 'isik',
        'IŞIK Ampul': 'isik ampul',
        'Şeker': 'seker',
        'سكر ناعم': 'سكر ناعم',
        'SÜT 1 L': 'sut 1 l',
        'Kuru soğan': 'kuru sogan',
        'Gözlük': 'gozluk',
        'Sugar': 'sugar',
      });
      expect(await norms('customers', 'name', 'name_norm'), {
        'İbrahim IŞIK': 'ibrahim isik',
        'Sara': 'sara',
      });
      expect(
        await norms('invoices', 'customer_name', 'customer_name_norm'),
        {'İbrahim IŞIK': 'ibrahim isik'},
      );
      expect(
        await norms('invoice_items', 'product_name', 'product_name_norm'),
        {'İSTANBUL Çayı': 'istanbul cayi', 'A quick item': 'a quick item'},
      );
      expect(
        await norms('invoice_returns', 'customer_name', 'customer_name_norm'),
        {'İbrahim IŞIK': 'ibrahim isik'},
      );
      expect(
        await norms(
            'invoice_return_items', 'product_name', 'product_name_norm'),
        {'İSTANBUL Çayı': 'istanbul cayi'},
      );
      // No stored normalized name holds a letter the search folds.
      for (final MapEntry(key: table, value: column) in normColumns.entries) {
        for (final row in await db.query(table)) {
          final norm = row[column] as String?;
          if (norm == null) continue;
          expect(hasFoldedLatinLetter(norm), isFalse,
              reason: '$table: $norm');
        }
      }
      // No stored normalized name holds a combining dot any more.
      for (final MapEntry(key: table, value: column) in normColumns.entries) {
        expect(
          await db.rawQuery(
            'SELECT 1 FROM $table WHERE instr($column, ?) > 0',
            [String.fromCharCode(0x0307)],
          ),
          isEmpty,
          reason: table,
        );
      }

      // …so the search of the app finds them, in any casing.
      final products = ProductRepository(db);
      for (final typed in ['istanbul', 'İSTANBUL', 'ISTANBUL']) {
        expect(
          [for (final p in await products.list(query: typed)) p.name],
          ['İSTANBUL Çayı'],
          reason: typed,
        );
      }
      expect((await products.findByName('IŞIK'))?.name, 'ışık');
      expect((await products.findByName('Işık ampul'))?.name, 'IŞIK Ampul');
      // …and typed without the Turkish letters.
      const plain = {
        'sut': 'SÜT 1 L',
        'süt': 'SÜT 1 L',
        'sogan': 'Kuru soğan',
        'gozluk': 'Gözlük',
        'GÖZLÜK': 'Gözlük',
        'cay': 'İSTANBUL Çayı',
        'seker': 'Şeker',
        'sugar': 'Sugar',
      };
      for (final MapEntry(key: typed, value: name) in plain.entries) {
        expect(
          [for (final p in await products.list(query: typed)) p.name],
          [name],
          reason: typed,
        );
      }
      expect((await products.findByName('isik'))?.name, 'ışık');
      expect((await products.findByName('sut 1 l'))?.name, 'SÜT 1 L');
      final archive = ArchiveRepository(db);
      for (final typed in ['ibrahim', 'İBRAHİM', 'ışık', 'isik', 'ISIK']) {
        final found = await archive.page(
          filter: ArchiveFilter(customerQuery: typed),
        );
        expect([for (final row in found) row.invoiceNo], [1], reason: typed);
      }

      // THE TAX COLUMNS say "no tax" on every old row.
      for (final row in await db.query('products')) {
        expect(row['tax_rate_bp'], isNull);
      }
      for (final row in await db.query('invoice_items')) {
        expect(row['tax_rate_bp'], isNull);
      }
      for (final row in await db.query('invoices')) {
        expect(row['tax_mode'], isNull);
        expect(row['tax_minor'], 0);
        expect(row['tax_base_minor'], 0);
        expect(row['tax_breakdown'], isNull);
      }
      expect((await db.query('invoice_returns')).single['tax_base_minor'], 0);
      // An old invoice reads back as what it is: one without tax.
      final invoice = (await archive.getById(1))!;
      expect(invoice.tax, isNull);
      expect(invoice.taxBaseMinor, 0);
      expect(invoice.totalMinor, 21250);
      expect(invoice.items.single.taxRateBp, isNull);
      expect((await products.findByName('Şeker'))!.taxRateBp, isNull);

      // The rules of the new columns are the database's own.
      final tea = (await products.findByName('istanbul çayı'))!.id;
      await db.update('products', {'tax_rate_bp': 2000},
          where: 'id = ?', whereArgs: [tea]);
      await db.update('products', {'tax_rate_bp': 0},
          where: 'id = ?', whereArgs: [tea]);
      for (final bad in [-1, 10001]) {
        await expectLater(
          db.update('products', {'tax_rate_bp': bad},
              where: 'id = ?', whereArgs: [tea]),
          throwsA(isA<DatabaseException>()),
          reason: '$bad',
        );
      }
      await expectLater(
        db.update('invoices', {'tax_mode': 'SOMETIMES'},
            where: 'id = ?', whereArgs: [1]),
        throwsA(isA<DatabaseException>()),
      );

      // The wholesale data of version 10 is where it was.
      final pricing = (await PricingRepository(db).pricingFor(tea!))!;
      expect(pricing.retailMinor, 8500);
      expect(pricing.levelPrices[2], 8000);
      expect(pricing.packages.single.barcode, '5901234123457');

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('a shop without Turkish letters: not one stored value is rewritten',
        () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v10_plain_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      final old = await openV10(path);
      await populate(old, turkishNames: false);
      // A normalized value no version would write: if the step rewrote rows
      // it had no reason to touch, this would come back as "sugar".
      await old.update('products', {'name_norm': 'kept-as-it-was'},
          where: 'name = ?', whereArgs: ['Sugar']);
      final before = await dump(old);
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final after = await dump(upgraded.db);
      for (final MapEntry(key: table, value: rows) in before.entries) {
        expect(after[table], hasLength(rows.length), reason: table);
        for (var i = 0; i < rows.length; i++) {
          for (final MapEntry(key: column, :value) in rows[i].entries) {
            expect(after[table]![i][column], value,
                reason: '$table[$i].$column');
          }
        }
      }
      // No audit line: the step changes nothing a shop would ask about.
      expect(after['audit_log'], hasLength(before['audit_log']!.length));

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('a fresh install and an upgraded one have the same schema — every '
        'table, index and trigger', () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v10_schema_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      await (await openV10(path)).close();
      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);

      Future<Map<Object?, Object?>> schema(Database database) async => {
            for (final row in await database.rawQuery(
                "SELECT name, sql FROM sqlite_master "
                "WHERE name NOT LIKE 'sqlite_%' AND name != 'android_metadata'"))
              row['name']: row['sql'],
          };

      // `db` is the fresh in-memory database of setUp.
      final fresh = await schema(db);
      final migrated = await schema(upgraded.db);
      expect(migrated.keys.toSet(), fresh.keys.toSet());
      for (final name in fresh.keys) {
        expect(migrated[name], fresh[name], reason: '$name');
      }
      for (final (table, column) in [
        ('products', 'tax_rate_bp'),
        ('invoice_items', 'tax_rate_bp'),
        ('invoices', 'tax_mode'),
        ('invoices', 'tax_minor'),
        ('invoices', 'tax_base_minor'),
        ('invoices', 'tax_breakdown'),
        ('invoice_returns', 'tax_base_minor'),
      ]) {
        expect('${fresh[table]}', contains(column), reason: '$table.$column');
      }
      // The debt ledger and its triggers are exactly what they were.
      final v10Path = '$dir/souqi_migration_v10_ledger_test.db';
      await databaseFactoryFfi.deleteDatabase(v10Path);
      final v10 = await openV10(v10Path);
      final was = await schema(v10);
      for (final name in was.keys) {
        if ('$name'.contains('debt')) {
          // (Version 13 appended columns to the ledger table and changed
          // nothing else of it: see the v12 → v13 group.)
          expect(sqlBefore13(name, fresh[name]), was[name], reason: '$name');
        }
      }
      await v10.close();
      await databaseFactoryFfi.deleteDatabase(v10Path);

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('an empty version-10 database upgrades too, with SQL that sqlite '
        '3.9 knows', () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v10_empty_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      await (await openV10(path)).close();
      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      expect(
          (await upgraded.db.rawQuery('PRAGMA user_version'))
              .first
              .values
              .first,
          AppDatabase.schemaVersion);
      expect(await upgraded.db.query('products'), isEmpty);
      final sql = [
        for (final row in await upgraded.db
            .rawQuery('SELECT sql FROM sqlite_master WHERE sql IS NOT NULL'))
          '${row['sql']}'.toUpperCase(),
      ].join('\n');
      for (final banned in [
        'ON CONFLICT(',
        ' OVER (',
        'GENERATED ALWAYS',
      ]) {
        expect(sql, isNot(contains(banned)), reason: banned);
      }
      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });
  });

  group('v11 → v12 (profit & reports: costs, expenses, archived days)', () {
    /// A database exactly as version 11 of the app (release 1.1.1) left it.
    Future<Database> openV11(String path) => databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 11,
            onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
            onCreate: (db, _) async {
              for (final m in AppDatabase.migrations) {
                if (m.version <= 11) await m.apply(db);
              }
            },
          ),
        );

    Future<Map<String, List<Map<String, Object?>>>> dump(Database db) async {
      final tables = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite_%' AND name != 'android_metadata' "
          'ORDER BY name');
      return {
        for (final table in tables)
          table['name'] as String: [
            for (final row in await db.rawQuery(
                'SELECT * FROM ${table['name']} ORDER BY rowid'))
              Map<String, Object?>.of(row),
          ],
      };
    }

    /// A shop of release 1.1.1 with a bit of everything: products with a
    /// tax rate, a level price and a package, a card batch with a cost and a
    /// sold code, two invoices (one with tax), a return, a debt, a bulk
    /// price change and settings.
    Future<void> populate(Database old) async {
      final kg = await insertUnit(old);
      final tea = await insertProduct(old, name: 'Tea', unitId: kg);
      final sugar = await insertProduct(old, name: 'Sugar', unitId: kg);
      final card = await insertProduct(old,
          name: 'Card 10', kind: 'SERVICE', soldFromCodeStock: 1);
      await old.update('products', {'tax_rate_bp': 2000, 'price_minor': 8500},
          where: 'id = ?', whereArgs: [tea]);
      final carton = await old.insert('units', {
        'name_ar': 'كرتونة',
        'name_en': 'carton',
        'is_preset': 0,
        'is_active': 1,
        'sort_order': 60,
      });
      await PricingRepository(old).setLevelPrice(tea, 2, 8000);
      await insertOldPackage(old,
          productId: tea, unitId: carton, barcode: '5901234123457');

      final customer = await insertCustomer(old, name: 'Ibrahim');
      await old.insert('settings',
          {'key': 'shop_name', 'value': 'Al-Baraka', 'updated_at': 1});
      await old.update('counters', {'value': 2},
          where: 'name = ?', whereArgs: ['invoice_no']);

      final first = await insertInvoice(old,
          invoiceNo: 1, subtotalMinor: 21250, customerName: 'Ibrahim');
      await old.update(
          'invoices',
          {
            'tax_mode': 'INCLUDED',
            'tax_minor': 3542,
            'tax_base_minor': 3542,
          },
          where: 'id = ?',
          whereArgs: [first]);
      final item = await insertInvoiceItem(old,
          invoiceId: first,
          productId: tea,
          name: 'Tea',
          qtyThousandths: 2500,
          unitPriceMinor: 8500);
      await old.update('invoice_items', {'tax_rate_bp': 2000},
          where: 'id = ?', whereArgs: [item]);
      final second = await insertInvoice(old, invoiceNo: 2);
      await insertInvoiceItem(old,
          invoiceId: second, productId: sugar, name: 'Sugar');
      final cardItem = await insertInvoiceItem(old,
          invoiceId: second, productId: card, name: 'Card 10');
      final batch = await insertVoucherBatch(old, productId: card);
      await old.update(
          'voucher_batches', {'cost_per_card_minor': 700, 'cost_currency_code': 'SYP'},
          where: 'id = ?', whereArgs: [batch]);
      final code = await insertVoucherCode(old,
          productId: card, batchId: batch, codeHash: 'h-1');
      await old.update(
          'voucher_codes',
          {
            'status': 'SOLD',
            'invoice_id': second,
            'invoice_item_id': cardItem,
            'sold_at': 1500,
            'sold_price_base_minor': 1000,
            'sold_cost_base_minor': 700,
          },
          where: 'id = ?',
          whereArgs: [code]);

      final returned = await old.insert('invoice_returns', {
        'return_no': 1,
        'invoice_id': first,
        'invoice_no': 1,
        'created_at': 2000,
        'currency_code': 'SYP',
        'base_currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
        'refund_minor': 8500,
        'refund_base_minor': 8500,
        'refund_method': 'CASH',
        'cash_minor': 8500,
        'customer_name': 'Ibrahim',
        'customer_name_norm': 'ibrahim',
      });
      await old.insert('invoice_return_items', {
        'return_id': returned,
        'invoice_item_id': item,
        'product_id': tea,
        'product_name': 'Tea',
        'product_name_norm': 'tea',
        'kind': 'GOODS',
        'unit_name': 'kg',
        'qty_thousandths': 1000,
        'gross_minor': 8500,
        'refund_minor': 8500,
      });
      await DebtRepository(old)
          .addManualDebt(customerId: customer, amountBaseMinor: 5000);
    }

    /// Every column version 12 adds, by table.
    const added = {
      'products': ['cost_minor', 'cost_currency_code'],
      'product_packages': ['cost_minor'],
      'invoice_items': [
        'cost_unit_minor',
        'cost_currency_code',
        'cost_rate_num',
        'cost_rate_den',
        'cost_basis',
        'cost_base_minor',
        'net_base_minor',
      ],
      'invoice_return_items': ['cost_base_minor', 'net_base_minor'],
    };

    const newTables = {
      'cost_changes',
      'cost_change_items',
      'expense_categories',
      'expenses',
      'recurring_expenses',
      'archive_runs',
      'archived_days',
    };

    test('a populated version-11 database upgrades without losing a row: '
        'no cost anywhere, five expense categories, and an old sale is '
        'counted in the sales and in no profit', () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v11_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      final old = await openV11(path);
      await populate(old);
      final before = await dump(old);
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect((await db.rawQuery('PRAGMA user_version')).first.values.first,
          13);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(await db.rawQuery('PRAGMA integrity_check'),
          [{'integrity_check': 'ok'}]);

      // NOTHING WAS LOST AND NOTHING CHANGED: every table has every row it
      // had and every column holds what it held.
      final after = await dump(db);
      expect(
        after.keys.toSet(),
        {...before.keys, ...newTables, ...v13NewTables},
      );
      for (final MapEntry(key: table, value: rows) in before.entries) {
        expect(after[table], hasLength(rows.length), reason: table);
        for (var i = 0; i < rows.length; i++) {
          for (final MapEntry(key: column, :value) in rows[i].entries) {
            expect(after[table]![i][column], value,
                reason: '$table[$i].$column');
          }
        }
      }
      // The ledger above all: byte for byte.
      expect(
        [
          for (final row in after['debt_transactions']!)
            expectV13Stamp('debt_transactions', row),
        ],
        before['debt_transactions'],
      );

      // EVERY NEW COLUMN IS NULL on every old row: "cost unknown".
      for (final MapEntry(key: table, value: columns) in added.entries) {
        expect(after[table], isNotEmpty, reason: table);
        for (final row in after[table]!) {
          for (final column in columns) {
            expect(row.containsKey(column), isTrue, reason: '$table.$column');
            expect(row[column], isNull, reason: '$table.$column');
          }
        }
      }

      // THE NEW TABLES are empty, but for the five expense categories.
      for (final table in newTables) {
        if (table == 'expense_categories') continue;
        expect(after[table], isEmpty, reason: table);
      }
      expect(
        [for (final row in after['expense_categories']!) row['preset_key']],
        ['RENT', 'ELECTRICITY', 'SALARIES', 'TRANSPORT', 'OTHER'],
      );
      for (final row in after['expense_categories']!) {
        expect(row['name'], isNull, reason: 'the built-in name, translated');
        expect(row['is_active'], 1);
      }

      // What the app reads from the old rows.
      final products = ProductRepository(db);
      final tea = (await products.findByName('Tea'))!;
      expect(tea.costMinor, isNull);
      expect(tea.costCurrencyCode, isNull);
      expect(tea.taxRateBp, 2000);
      final pricing = (await PricingRepository(db).pricingFor(tea.id!))!;
      expect(pricing.levelPrices[2], 8000);
      expect(pricing.packages.single.barcode, '5901234123457');
      expect(pricing.packages.single.costMinor, isNull);
      final invoice = (await ArchiveRepository(db).getById(1))!;
      expect(invoice.items.single.cost, isNull);
      expect(invoice.items.single.netBaseMinor, isNull);
      expect(invoice.items.single.profitBaseMinor, isNull);

      // AN OLD SALE IS IN THE SALES AND IN NO PROFIT: the period's net sales
      // are the invoice totals without the tax, less the return; nothing of
      // it is covered, so there is no profit and the coverage is 0 %.
      final profit = ProfitRepository(db);
      final figures = await profit.summary(
        from: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        to: DateTime.now().add(const Duration(days: 1)),
      );
      expect(figures.netSalesBaseMinor, (21250 - 3542) + 1000 - 8500);
      expect(figures.coveredNetBaseMinor, 0);
      expect(figures.cogsBaseMinor, 0);
      expect(figures.grossProfitBaseMinor, 0);
      expect(figures.hasCost, isFalse);
      expect(figures.coverageBp, 0);
      expect(figures.includesArchived, isFalse);
      final ofInvoice = await profit.ofInvoice(1);
      expect(ofInvoice.hasSnapshots, isFalse);
      expect(
        await profit.byProduct(
          from: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
          to: DateTime.now().add(const Duration(days: 1)),
        ),
        isEmpty,
      );
      // The statistics count what they counted.
      final stats = await StatsRepository(db).summary(
        from: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        to: DateTime.now().add(const Duration(days: 1)),
        baseDecimals: 0,
      );
      expect(stats.invoiceCount, 2);
      expect(stats.totalBaseMinor, 22250);
      expect(stats.returnsBaseMinor, 8500);
      expect(stats.includesArchived, isFalse);

      // The rules of the new columns are the database's own.
      await db.update('products', {'cost_minor': 0, 'cost_currency_code': 'USD'},
          where: 'id = ?', whereArgs: [tea.id]);
      await expectLater(
        db.update('products', {'cost_minor': -1},
            where: 'id = ?', whereArgs: [tea.id]),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.update('invoice_items', {'cost_basis': 'GUESS'}),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.insert('expenses', {
          'category_id': 1,
          'amount_minor': 0,
          'currency_code': 'SYP',
          'rate_num': 1,
          'rate_den': 1,
          'amount_base_minor': 0,
          'spent_at': 1,
          'created_at': 1,
          'updated_at': 1,
        }),
        throwsA(isA<DatabaseException>()),
        reason: 'an expense of nothing',
      );
      // An expense, and its category cannot be deleted from under it.
      final expenses = ExpenseRepository(db);
      final rent = (await expenses.categories()).first;
      final id = await expenses.add(ExpenseDraft(
        categoryId: rent.id!,
        amountMinor: 50000,
        currencyCode: 'SYP',
        spentAt: DateTime.now(),
      ));
      expect((await expenses.get(id))!.amountBaseMinor, 50000);
      await expectLater(
        db.delete('expense_categories', where: 'id = ?', whereArgs: [rent.id]),
        throwsA(isA<DatabaseException>()),
      );

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('a fresh install and an upgraded one have the same schema — every '
        'table, index and trigger — and the ledger is what it was', () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v11_schema_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      await (await openV11(path)).close();
      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);

      Future<Map<Object?, Object?>> schema(Database database) async => {
            for (final row in await database.rawQuery(
                "SELECT name, sql FROM sqlite_master "
                "WHERE name NOT LIKE 'sqlite_%' AND name != 'android_metadata'"))
              row['name']: row['sql'],
          };

      // `db` is the fresh in-memory database of setUp.
      final fresh = await schema(db);
      final migrated = await schema(upgraded.db);
      expect(migrated.keys.toSet(), fresh.keys.toSet());
      for (final name in fresh.keys) {
        expect(migrated[name], fresh[name], reason: '$name');
      }
      for (final MapEntry(key: table, value: columns) in added.entries) {
        for (final column in columns) {
          expect('${fresh[table]}', contains(column),
              reason: '$table.$column');
        }
      }
      expect(fresh.keys.toSet().containsAll(newTables), isTrue);
      // The debt ledger and its triggers are exactly what they were.
      final v11Path = '$dir/souqi_migration_v11_ledger_test.db';
      await databaseFactoryFfi.deleteDatabase(v11Path);
      final v11 = await openV11(v11Path);
      final was = await schema(v11);
      for (final name in was.keys) {
        if ('$name'.contains('debt')) {
          // (Version 13 appended columns to the ledger table and changed
          // nothing else of it: see the v12 → v13 group.)
          expect(sqlBefore13(name, fresh[name]), was[name], reason: '$name');
        }
      }
      // …and so is every table and trigger version 12 did not add a column
      // to.
      for (final name in was.keys) {
        if (added.containsKey(name)) continue;
        expect(sqlBefore13(name, fresh[name]), was[name], reason: '$name');
      }
      await v11.close();
      await databaseFactoryFfi.deleteDatabase(v11Path);

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('an empty version-11 database upgrades too, with SQL that sqlite '
        '3.9 knows', () async {
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_v11_empty_test.db';
      await databaseFactoryFfi.deleteDatabase(path);
      await (await openV11(path)).close();
      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      expect(
          (await upgraded.db.rawQuery('PRAGMA user_version'))
              .first
              .values
              .first,
          13);
      expect(await upgraded.db.query('products'), isEmpty);
      expect(await upgraded.db.query('expense_categories'), hasLength(5));
      final sql = [
        for (final row in await upgraded.db
            .rawQuery('SELECT sql FROM sqlite_master WHERE sql IS NOT NULL'))
          '${row['sql']}'.toUpperCase(),
      ].join('\n');
      for (final banned in [
        'ON CONFLICT(',
        ' OVER (',
        'GENERATED ALWAYS',
      ]) {
        expect(sql, isNot(contains(banned)), reason: banned);
      }
      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });
  });

  group('reopening', () {
    test('an existing file reopens without running migrations again',
        () async {
      // In-memory DBs vanish on close, so use a temp file.
      final dir = await databaseFactoryFfi.getDatabasesPath();
      final path = '$dir/souqi_migration_test.db';
      await databaseFactoryFfi.deleteDatabase(path);

      var a = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      await insertCustomer(a.db, name: 'Keep Me');
      await a.close();

      a = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final rows = await a.db.query('customers');
      expect(rows.single['name'], 'Keep Me');
      await a.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });
  });
}
