import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/migrations/migration_v14.dart';
import 'package:souqi/data/db/soft_link_repair.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/schema14_followup.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';
import 'v13_test_kit.dart';

/// One link of a planted shop: the audit line it is on (by the name the
/// test gave it), its column, and the id it holds.
typedef _Link = ({String line, String column, int value});

/// The shop [_plant] makes.
class _Shop {
  /// name → id of every audit line.
  final lines = <String, int>{};

  /// Links that are right and must stay; links whose row is there but is
  /// not (or cannot be proven to be) the one that was meant; links whose
  /// row is gone.
  final right = <_Link>[];
  final wrong = <_Link>[];
  final gone = <_Link>[];

  /// Lines whose number is no link of this kind: untouched.
  final other = <_Link>[];

  late final int ahmad;
  late final int soldCode;
  late final int lostCode;
}

/// LINKS THAT POINT AT THE WRONG ROW (app 1.4.1; `SoftLinkRepair`).
///
/// Before schema 14 nothing cleared a link the schema never declared when
/// its row was deleted; when the deleted row was the newest of its table,
/// the next row took its id, and the old link pointed at it. Schema 14
/// stopped that from happening; these tests are about what was ALREADY in
/// a database: a link stays only when it is proven right, what is cleared
/// is counted in one line of the audit log — on a database that comes from
/// version 13 (the migration) and on one app 1.4.0 had already brought to
/// 14 (once, after it is opened).
void main() {
  setUpAll(sqfliteFfiInit);

  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-links-test-');
  });

  tearDown(() async {
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  });

  String pathOf(String name) => p.join(root.path, name);

  // Four moments of a shop's life, a day apart — and a moment far ahead of
  // all of them: what a phone stamps while its clock is wrong (after a flat
  // battery it may show a date a year ahead, until somebody sets it).
  const t0 = 1772600000000;
  const t1 = t0 + Duration.millisecondsPerDay;
  const t2 = t1 + Duration.millisecondsPerDay;
  const t3 = t2 + Duration.millisecondsPerDay;
  const ahead = t3 + 300 * Duration.millisecondsPerDay;

  Future<int> product(DatabaseExecutor db, String name, int at) =>
      db.insert('products', {
        'name': name,
        'name_norm': name.toLowerCase(),
        'kind': 'SERVICE',
        'price_minor': 1000,
        'currency_code': 'SYP',
        'created_at': at,
        'updated_at': at,
      });

  Future<int> customer(DatabaseExecutor db, String name, int at) =>
      db.insert('customers', {
        'name': name,
        'name_norm': name.toLowerCase(),
        'created_at': at,
      });

  Future<int> batch(DatabaseExecutor db, int productId, int at) =>
      db.insert('voucher_batches', {
        'product_id': productId,
        'created_at': at,
        'code_count': 10,
      });

  Future<int> line(
    DatabaseExecutor db,
    int at,
    String action, {
    int? productId,
    String? entityType,
    int? entityId,
  }) =>
      db.insert('audit_log', {
        'created_at': at,
        'action': action,
        'product_id': productId,
        'product_name': productId == null ? null : 'as it was called',
        'entity_type': entityType,
        'entity_id': entityId,
      });

  Future<Map<String, Object?>> auditLine(Database db, int id) async =>
      (await db.query('audit_log', where: 'id = ?', whereArgs: [id])).single;

  Future<Object?> buyerOf(Database db, int id) async =>
      (await db.query('voucher_codes', where: 'id = ?', whereArgs: [id]))
          .single['sold_customer_id'];

  Future<List<Map<String, Object?>>> repairLines(Database db) => db.query(
        'audit_log',
        where: 'action = ?',
        whereArgs: [SoftLinkRepair.auditAction],
      );

  Future<int?> counter(Database db, String name) async {
    final rows =
        await db.query('counters', where: 'name = ?', whereArgs: [name]);
    return rows.isEmpty ? null : rows.single['value'] as int?;
  }

  /// A SHOP OF RELEASE 1.3 WITH EVERY KIND OF LINK — right ones, links to
  /// rows that are gone, and links whose id a later row took, made the way
  /// it really happens: the newest row is deleted and the next one gets its
  /// id.
  Future<_Shop> plant(Database old) async {
    final shop = _Shop();

    /// Writes an audit line named [name] and files each of its links under
    /// what must become of it.
    Future<void> write(
      String name,
      int at,
      String action, {
      int? productId,
      List<_Link> product = const [],
      String? entityType,
      int? entityId,
      List<_Link> entity = const [],
    }) async {
      shop.lines[name] = await line(
        old,
        at,
        action,
        productId: productId,
        entityType: entityType,
        entityId: entityId,
      );
      if (productId != null) {
        product.add((line: name, column: 'product_id', value: productId));
      }
      if (entityId != null) {
        entity.add((line: name, column: 'entity_id', value: entityId));
      }
    }

    // ---- PRODUCTS --------------------------------------------------------
    // "Tea cards" was made while the phone's clock was AHEAD: every line
    // about it is stamped earlier than the product itself.
    final tea = await product(old, 'Tea cards', ahead);
    // "Mistake" is made, written about, deleted — and the next product
    // takes its id.
    final mistake = await product(old, 'Mistake', t0);
    await write('mistake: export', t1, 'CODE_EXPORT',
        productId: mistake, product: shop.wrong);
    await write(
      'mistake: merge',
      t1,
      'PRODUCT_MERGE',
      productId: mistake,
      product: shop.wrong,
      entityType: 'product',
      entityId: mistake,
      entity: shop.wrong,
    );
    await old.delete('products', where: 'id = ?', whereArgs: [mistake]);
    final coffee = await product(old, 'Coffee cards', t3);
    expect(coffee, mistake, reason: 'the id came back');
    // What is written about the new product is right (made before the
    // line).
    await write('coffee: export', t3 + 5, 'CODE_EXPORT',
        productId: coffee, product: shop.right);

    // ---- BATCHES OF CARDS ------------------------------------------------
    final batchA = await batch(old, tea, t0);
    await write(
      'batch A: import',
      t0,
      'CODE_IMPORT',
      productId: tea,
      product: shop.right,
      entityType: 'batch',
      entityId: batchA,
      entity: shop.right,
    );
    // The wrong file is loaded and deleted — twice; the batch loaded third
    // has the id of both. Every line about a deleted batch (its own delete
    // included) names the third batch today.
    for (final (index, at) in [t1, t2].indexed) {
      final name = index == 0 ? 'wrong file' : 'wrong file again';
      final loaded = await batch(old, tea, at);
      expect(loaded, batchA + 1, reason: 'the id came back');
      await write(
        '$name: import',
        at,
        'CODE_IMPORT',
        productId: tea,
        product: shop.right,
        entityType: 'batch',
        entityId: loaded,
        entity: shop.wrong,
      );
      if (index == 1) {
        await write(
          '$name: expiry',
          at + 1000,
          'CODE_EXPIRY_CHANGE',
          productId: tea,
          product: shop.right,
          entityType: 'batch',
          entityId: loaded,
          entity: shop.wrong,
        );
      }
      await old.delete('voucher_batches', where: 'id = ?', whereArgs: [loaded]);
      await write(
        '$name: delete',
        at + 60000,
        'BATCH_DELETE',
        productId: tea,
        product: shop.right,
        entityType: 'batch',
        entityId: loaded,
        entity: shop.wrong,
      );
    }
    // The right file — loaded while the clock was ahead: the batch is
    // "newer" than the lines about it, and still the batch they mean. The
    // log says so, not the clock.
    final rightFile = await batch(old, tea, ahead);
    expect(rightFile, batchA + 1, reason: 'the id came back');
    await write(
      'right file: import',
      t3,
      'CODE_IMPORT',
      productId: tea,
      product: shop.right,
      entityType: 'batch',
      entityId: rightFile,
      entity: shop.right,
    );
    await write(
      'right file: expiry',
      t3 + 60000,
      'CODE_EXPIRY_CHANGE',
      productId: tea,
      product: shop.right,
      entityType: 'batch',
      entityId: rightFile,
      entity: shop.right,
    );
    await write(
      'batch A: expiry',
      t3 + 90000,
      'CODE_EXPIRY_CHANGE',
      productId: tea,
      product: shop.right,
      entityType: 'batch',
      entityId: batchA,
      entity: shop.right,
    );

    // ---- CUSTOMERS are never deleted: one that is there is the one that
    // was meant — even "made" a day after the line about them.
    final ahmad = shop.ahmad = await customer(old, 'Ahmad', t2);
    // A product without cards, made before the line: the clock proves it.
    final sugar = await product(old, 'Sugar', t0);
    await write(
      'sugar: special price',
      t1,
      'CUSTOMER_PRICE_SET',
      productId: sugar,
      product: shop.right,
      entityType: 'customer',
      entityId: ahmad,
      entity: shop.right,
    );
    // A product without cards, made while the clock was ahead: nothing can
    // prove the link, and it goes. (The line keeps the name it stored.)
    final rice = await product(old, 'Rice', ahead);
    await write(
      'rice: special price',
      t1,
      'CUSTOMER_PRICE_SET',
      productId: rice,
      product: shop.wrong,
      entityType: 'customer',
      entityId: ahmad,
      entity: shop.right,
    );
    // A card product made while the clock was ahead, whose batch was loaded
    // by a version that… never mind how: no import line. The line about
    // one of its codes is proof enough — a code never changes its product.
    final gift = await product(old, 'Gift cards', ahead);
    final giftBatch = await batch(old, gift, ahead);
    final giftCode = await insertVoucherCode(old,
        productId: gift, batchId: giftBatch, codeHash: 'g1');
    await write(
      'gift: reveal',
      t1,
      'CODE_REVEAL',
      productId: gift,
      product: shop.right,
      entityType: 'code',
      entityId: giftCode,
      entity: shop.other,
    );

    shop.soldCode = await insertVoucherCode(old,
        productId: tea, batchId: batchA, codeHash: 'h1');
    await old.update(
      'voucher_codes',
      {'sold_customer_id': ahmad, 'sold_at': t1},
      where: 'id = ?',
      whereArgs: [shop.soldCode],
    );

    // ---- GONE: no row has the id.
    await write('gone product', t1, 'CODE_EXPORT',
        productId: gift + 500, product: shop.gone);
    await write(
      'gone customer',
      t1,
      'CUSTOMER_PRICE_SET',
      productId: sugar,
      product: shop.right,
      entityType: 'customer',
      entityId: ahmad + 500,
      entity: shop.gone,
    );
    await write(
      'gone batch',
      t1,
      'CODE_EXPIRY_CHANGE',
      productId: tea,
      product: shop.right,
      entityType: 'batch',
      entityId: giftBatch + 500,
      entity: shop.gone,
    );
    shop.lostCode = await insertVoucherCode(old,
        productId: tea, batchId: batchA, codeHash: 'h2');
    await old.update(
      'voucher_codes',
      {'sold_customer_id': ahmad + 500, 'sold_at': t1},
      where: 'id = ?',
      whereArgs: [shop.lostCode],
    );

    // ---- NOT LINKS OF THIS KIND: a subject that is no row of the shop,
    // and one in a table whose ids never come back (AUTOINCREMENT).
    await write('price change', t1, 'PRICE_BULK_CHANGE',
        entityType: 'price_change', entityId: 999, entity: shop.other);
    await write('an invoice', t1, 'INVOICE_VOID',
        entityType: 'invoice', entityId: 12345, entity: shop.other);
    return shop;
  }

  /// What [plant] holds that is not proven: 4 links to rows that are gone
  /// (a product, a batch, a customer on a line, a customer on a code) and 9
  /// to a wrong row — 3 to the product whose id was taken, 1 to a product
  /// nothing can prove, 5 to the batch that was loaded third.
  const planted = {
    'links': 13,
    'product': 5,
    'batch': 6,
    'customer': 2,
    'gone': 4,
    'wrong': 9,
  };

  /// What must be true of the links of [plant] after a repair.
  Future<void> expectRepaired(Database db, _Shop shop) async {
    expect(shop.wrong, hasLength(9));
    expect(shop.gone, hasLength(3), reason: 'and the code of a lost customer');
    Future<Object?> of(_Link link) async =>
        (await auditLine(db, shop.lines[link.line]!))[link.column];

    for (final link in [...shop.wrong, ...shop.gone]) {
      expect(await of(link), isNull, reason: '${link.line}.${link.column}');
    }
    for (final link in [...shop.right, ...shop.other]) {
      expect(await of(link), link.value,
          reason: '${link.line}.${link.column}');
    }
    // Only the link goes: the line keeps what it stored.
    for (final name in shop.lines.keys) {
      final row = await auditLine(db, shop.lines[name]!);
      if (name == 'price change' || name == 'an invoice') continue;
      expect(row['product_name'], 'as it was called', reason: name);
    }
    expect(
      (await auditLine(db, shop.lines['mistake: merge']!))['entity_type'],
      'product',
    );
    expect(await buyerOf(db, shop.soldCode), shop.ahmad);
    expect(await buyerOf(db, shop.lostCode), isNull);
  }

  test('the proofs cover every link of SyncSchema.softLinks — a link a '
      'later version adds must say whether old rows need the repair', () {
    String name(String table, String column, String parent, String? value) =>
        '$table.$column → $parent${value == null ? '' : ' ($value)'}';
    expect(
      {
        for (final proof in SoftLinkRepair.proofs)
          name(proof.table, proof.column, proof.parent, proof.whenValue),
      },
      {
        for (final link in SyncSchema.softLinks)
          name(link.table, link.column, link.parent, link.whenValue),
      },
    );
    expect(SoftLinkRepair.proofs, hasLength(SyncSchema.softLinks.length));
    // Customers are never deleted: being there is their proof. Everything
    // else has one of its own.
    expect(
      {
        for (final proof in SoftLinkRepair.proofs)
          if (proof.proof == null) proof.parent,
      },
      {'customers'},
    );
    // The audit line the migration writes by hand is the model's.
    expect(SoftLinkRepair.auditAction, AuditAction.linkRepair.db);
    expect(AuditAction.fromDb('LINK_REPAIR'), AuditAction.linkRepair);
  });

  group('a database that comes from version 13 (the migration)', () {
    test('a populated shop with planted links: wrong and gone ones are '
        'cleared, right ones stay, one audit line counts them, and nothing '
        'of it is a change in the log', () async {
      final path = pathOf('links13.db');
      final old = await openAtVersion(path, 13);
      final shop = await plant(old);
      final linesBefore = (await old.query('audit_log')).length;
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect(
        (await db.rawQuery('PRAGMA user_version')).single.values.single,
        AppDatabase.schemaVersion,
      );
      await expectRepaired(db, shop);

      // ONE line says what went.
      final repair = (await repairLines(db)).single;
      expect(jsonDecode(repair['details']! as String), planted);
      expect((await db.query('audit_log')).length, linesBefore + 1);
      // It is the shop's own row like any other — device 0's, with a
      // schema-14 id — and nobody's signature is on it.
      expect(SyncSchema.isUuid(repair['uuid']), isTrue);
      expect(repair['device_id'], '0');
      expect(repair['row_version'], 1);
      expect(repair['updated_at'], repair['created_at']);
      expect(repair['created_by_user_id'], isNull);
      expect(
        SyncSchema.uuidTime(repair['uuid']! as Uint8List)
            .millisecondsSinceEpoch,
        repair['created_at'],
      );
      // As the audit screen reads it.
      final entry = (await AuditRepository(db).list())
          .singleWhere((e) => e.action == AuditAction.linkRepair.db);
      expect(entry.details['links'], 13);
      expect(entry.userName, isNull);

      // The migration's own work is not a change a device made.
      expect(await db.query('change_log'), isEmpty);
      expect(await db.query('deleted_rows'), isEmpty);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);

      // AGAIN: nothing is left to find — by the rule itself, and by the
      // check a database gets once after it is opened.
      final again = await SoftLinkRepair.run(db);
      expect(again.total, 0);
      expect(again.details, {'links': 0});
      final once = await Schema14Followup(db).repairLinksOnce();
      expect(once!.total, 0);
      expect(await repairLines(db), hasLength(1));
      expect(await counter(db, Schema14Followup.linksCounter),
          Schema14Followup.done);
      expect(await Schema14Followup(db).repairLinksOnce(), isNull);
      expect(await db.query('change_log'), isEmpty);
      await expectRepaired(db, shop);
      await upgraded.close();
    });

    test('a shop with nothing to repair gets no line', () async {
      final path = pathOf('clean13.db');
      final old = await openAtVersion(path, 13);
      final tea = await product(old, 'Tea cards', t0);
      final ahmad = await customer(old, 'Ahmad', t0);
      final cards = await batch(old, tea, t0);
      final kept = await line(old, t1, 'CODE_IMPORT',
          productId: tea, entityType: 'batch', entityId: cards);
      final price = await line(old, t1, 'CUSTOMER_PRICE_SET',
          productId: tea, entityType: 'customer', entityId: ahmad);
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect(await repairLines(db), isEmpty);
      expect((await auditLine(db, kept))['entity_id'], cards);
      expect((await auditLine(db, kept))['product_id'], tea);
      expect((await auditLine(db, price))['entity_id'], ahmad);
      await upgraded.close();
    });

    test('where only the clock can speak: a line written in the very '
        'millisecond its product was made is right, one stamped a '
        'millisecond before it cannot be proven', () async {
      final path = pathOf('same13.db');
      final old = await openAtVersion(path, 13);
      final sugar = await product(old, 'Sugar', t1);
      final same = await line(old, t1, 'CUSTOMER_PRICE_REMOVE', productId: sugar);
      final before =
          await line(old, t1 - 1, 'CUSTOMER_PRICE_REMOVE', productId: sugar);
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect((await auditLine(db, same))['product_id'], sugar);
      expect((await auditLine(db, before))['product_id'], isNull);
      expect(
        jsonDecode((await repairLines(db)).single['details']! as String),
        {'links': 1, 'product': 1, 'wrong': 1},
      );
      await upgraded.close();
    });

    // A card product is made by mistake, loaded, emptied and deleted; the
    // next product takes its id AND, with its first batch, the batch's id.
    // The batch the new product has today proves nothing about the lines
    // from before: the log shows that batch number was deleted in between.
    for (final clockSetBack in [false, true]) {
      test(
          'a deleted card product whose id and batch id the next product '
          'took — ${clockSetBack ? 'with the clock set BACK in between: '
              'the one case the rule cannot see' : 'every old link goes'}',
          () async {
        final path = pathOf('cards13-$clockSetBack.db');
        final old = await openAtVersion(path, 13);
        final trial = await product(old, 'Trial cards', t0);
        final trialBatch = await batch(old, trial, t0);
        final imported = await line(old, t0, 'CODE_IMPORT',
            productId: trial, entityType: 'batch', entityId: trialBatch);
        await old.delete('voucher_batches',
            where: 'id = ?', whereArgs: [trialBatch]);
        final deleted = await line(old, t1, 'BATCH_DELETE',
            productId: trial, entityType: 'batch', entityId: trialBatch);
        await old.delete('products', where: 'id = ?', whereArgs: [trial]);

        final madeAt = clockSetBack ? t0 - 5000 : t2;
        final real = await product(old, 'Real cards', madeAt);
        expect(real, trial, reason: 'the id came back');
        final realBatch = await batch(old, real, madeAt);
        expect(realBatch, trialBatch, reason: 'the id came back');
        final realImport = await line(old, t2, 'CODE_IMPORT',
            productId: real, entityType: 'batch', entityId: realBatch);
        await old.close();

        final upgraded =
            await AppDatabase.open(factory: databaseFactoryFfi, path: path);
        final db = upgraded.db;
        // What is written about the product that is there stays.
        expect((await auditLine(db, realImport))['entity_id'], realBatch);
        expect((await auditLine(db, realImport))['product_id'], real);
        // The batch links of the old lines go, whatever the clock says.
        expect((await auditLine(db, imported))['entity_id'], isNull);
        expect((await auditLine(db, deleted))['entity_id'], isNull);
        final details =
            jsonDecode((await repairLines(db)).single['details']! as String);
        if (clockSetBack) {
          // The new product is stamped earlier than the old lines, and for
          // a product the clock is the witness that is left: the two old
          // product links stay. Known, reported, and harmless today (no
          // screen follows them; the lines show the name they stored).
          expect((await auditLine(db, imported))['product_id'], real);
          expect((await auditLine(db, deleted))['product_id'], real);
          expect(details, {'links': 2, 'batch': 2, 'wrong': 2});
        } else {
          expect((await auditLine(db, imported))['product_id'], isNull);
          expect((await auditLine(db, deleted))['product_id'], isNull);
          expect(
            details,
            {'links': 4, 'product': 2, 'batch': 2, 'wrong': 4},
          );
        }
        await upgraded.close();
      });
    }
  });

  group('a database app 1.4.0 had already brought to 14 (once, after it is '
      'opened)', () {
    /// The shop of [plant] as app 1.4.0 left it: migrated by a version-14
    /// step that cleared only the links to rows that were GONE. Made by
    /// planting the wrong-row links again in the migrated database — the
    /// rows they name are there, so schema 14's own triggers let them in.
    Future<({AppDatabase database, _Shop shop})> asLeftBy140(
      String name,
    ) async {
      final path = pathOf(name);
      final old = await openAtVersion(path, 13);
      final shop = await plant(old);
      await old.close();
      final database =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = database.db;
      // 1.4.0 wrote no repair line and no notes of this kind…
      await db.update('local_state', {'paused': 1}, where: 'id = 1');
      await db.delete('audit_log',
          where: 'action = ?', whereArgs: [SoftLinkRepair.auditAction]);
      await db.delete('counters', where: "name LIKE 'schema14_%'");
      // …and left the links whose row is there where they were.
      for (final link in shop.wrong) {
        await db.update(
          'audit_log',
          {link.column: link.value},
          where: 'id = ?',
          whereArgs: [shop.lines[link.line]],
        );
      }
      await db.update('local_state', {'paused': 0}, where: 'id = 1');
      expect(await db.query('change_log'), isEmpty);
      return (database: database, shop: shop);
    }

    /// The nine links to a wrong row; those to rows that are gone went with
    /// 1.4.0's own migration.
    const left = {'links': 9, 'product': 4, 'batch': 5, 'wrong': 9};

    test('a shop of one device: repaired once, with its line — and the '
        'second start finds it settled', () async {
      final (:database, :shop) = await asLeftBy140('standalone14.db');
      final db = database.db;
      final followup = Schema14Followup(db);
      expect(await counter(db, Schema14Followup.linksCounter), isNull);

      final result = await followup.repairLinksOnce();
      expect(result!.details, left);
      await expectRepaired(db, shop);
      final repair = (await repairLines(db)).single;
      expect(jsonDecode(repair['details']! as String), left);
      expect(SyncSchema.isUuid(repair['uuid']), isTrue);
      expect(await counter(db, Schema14Followup.linksCounter),
          Schema14Followup.done);

      final lines = await db.query('audit_log');
      final log = await SyncRepository(db).head();
      expect(await followup.repairLinksOnce(), isNull);
      expect(await db.query('audit_log'), lines);
      expect(await SyncRepository(db).head(), log);
      await database.close();
    });

    test('the main device of a shop: what it clears is in its change log, '
        'so every other device gets it with the ordinary sync', () async {
      final (:database, :shop) = await asLeftBy140('hub14.db');
      final db = database.db;
      await SyncRepository(db).ensureIdentity();
      await DeviceRepository(db).becomeHub(
        publicKey: Uint8List(32),
        appVersion: '1.4.1+9',
      );
      expect(await SyncRepository(db).role(), DeviceRole.hub);
      final head = await SyncRepository(db).head();

      final result = await Schema14Followup(db).repairLinksOnce();
      expect(result!.details, left);
      await expectRepaired(db, shop);

      // Every audit line that lost a link is an update in the log, and the
      // repair's own line is new.
      final changes = await db.rawQuery(
        'SELECT c.op, a.id FROM change_log c '
        'JOIN audit_log a ON a.uuid = c.row_uuid '
        'WHERE c.seq > ? AND c.tbl = ? ORDER BY c.seq',
        [head, SyncSchema.tableNo['audit_log']],
      );
      final repair = (await repairLines(db)).single;
      expect(
        {
          for (final change in changes)
            if (change['op'] == SyncSchema.opUpdate) change['id'],
        },
        {for (final link in shop.wrong) shop.lines[link.line]},
      );
      expect(
        [
          for (final change in changes)
            if (change['op'] == SyncSchema.opInsert) change['id'],
        ],
        [repair['id']],
      );
      await database.close();
    });

    test('a client does nothing — its copy is corrected by the main device '
        '— and is looked at again when it is on its own', () async {
      final (:database, :shop) = await asLeftBy140('client14.db');
      final db = database.db;
      await db.update(
        'local_state',
        {
          'role': 'C',
          'device_no': 1,
          'ro_mask': SyncSchema.clientReadOnlyMask,
        },
        where: 'id = 1',
      );
      final before = await db.query('audit_log');
      final head = await SyncRepository(db).head();

      expect(await Schema14Followup(db).repairLinksOnce(), isNull);
      expect(await db.query('audit_log'), before);
      expect(await SyncRepository(db).head(), head);
      expect(await counter(db, Schema14Followup.linksCounter), isNull);

      // On its own again (it left the shop): now it is this device's to
      // repair.
      await db.update(
        'local_state',
        {'role': 'S', 'device_no': 0, 'ro_mask': 0},
        where: 'id = 1',
      );
      final result = await Schema14Followup(db).repairLinksOnce();
      expect(result!.details, left);
      await expectRepaired(db, shop);
      await database.close();
    });

    test('a new database: looked at once, nothing found, no line', () async {
      final database = await openTestDb();
      final db = database.db;
      final result = await Schema14Followup(db).repairLinksOnce();
      expect(result!.total, 0);
      expect(await repairLines(db), isEmpty);
      expect(await counter(db, Schema14Followup.linksCounter),
          Schema14Followup.done);
      expect(await Schema14Followup(db).repairLinksOnce(), isNull);
      await database.close();
    });

    test('a link written since schema 14 is kept honest by the database '
        'itself: the repair has nothing to add', () async {
      final database = await openTestDb();
      final db = database.db;
      final tea = await insertProduct(db, name: 'Tea cards');
      final now = DateTime.now().millisecondsSinceEpoch;
      final kept = await line(db, now + 1000, 'CODE_EXPORT', productId: tea);
      final gone = await insertProduct(db, name: 'Mistake');
      final about = await line(db, now + 1000, 'CODE_EXPORT', productId: gone);
      await db.delete('products', where: 'id = ?', whereArgs: [gone]);
      // Schema 14 cleared the link with the row; the next product takes
      // the id and nothing points at it.
      expect((await auditLine(db, about))['product_id'], isNull);
      expect(await insertProduct(db, name: 'Coffee cards'), gone);

      final result = await Schema14Followup(db).repairLinksOnce();
      expect(result!.total, 0);
      expect((await auditLine(db, kept))['product_id'], tea);
      expect(MigrationV14.vacuumCounter, Schema14Followup.vacuumCounter);
      await database.close();
    });
  });
}
