import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/security/pin_hash.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// The ground the 1.3.0 features stand on, end to end on one database: the
/// device row, the sync triggers, users, a shift. Each part has its own
/// thorough test file; this one fails first when the ground itself moves.
void main() {
  sqfliteFfiInit();

  late AppDatabase appDb;
  late Database db;

  setUp(() async {
    appDb = await openTestDb();
    db = appDb.db;
  });

  tearDown(() => appDb.close());

  Future<Map<String, Object?>> row(String table, int id) async =>
      (await db.query(table, where: 'id = ?', whereArgs: [id])).first;

  test('a new database knows which device it is', () async {
    final identity = await SyncRepository(db).identity();
    expect(identity, isNotNull);
    // An install id of its own; in its shop of one it is device 0.
    expect(SyncRepository.isInstallId(identity!.deviceId), isTrue);
    expect(identity.deviceNo, 0);
    expect(identity.role, DeviceRole.standalone);
    expect(identity.numberPrefix, '');
    expect(await SyncRepository(db).currentUserId(), isNull);
  });

  test('every synchronisable table has the columns, a unique uuid index and '
      'the three triggers', () async {
    for (final table in SyncSchema.tables) {
      final columns = {
        for (final c in await db.rawQuery('PRAGMA table_info("$table")'))
          c['name'],
      };
      expect(columns, containsAll(SyncSchema.columns.keys), reason: table);
      final triggers = {
        for (final t in await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'trigger' "
          'AND tbl_name = ?',
          [table],
        ))
          t['name'],
      };
      for (final event in ['ai', 'au', 'ad']) {
        expect(
          triggers,
          contains(SyncSchema.triggerName(table, event)),
          reason: table,
        );
      }
    }
  });

  test('the rows a new database starts with all have a uuid', () async {
    for (final table in SyncSchema.tables) {
      final missing = (await db.rawQuery(
        'SELECT COUNT(*) AS n FROM "$table" WHERE uuid IS NULL',
      ))
          .first['n'];
      expect(missing, 0, reason: table);
    }
    var roles = await UserRepository(db).roles();
    expect(roles.map((r) => r.presetKey), ['OWNER', 'MANAGER', 'CASHIER']);
    // The lists schema 13 wrote, read with what they meant (app 1.4.5:
    // nobody loses what they could do; the stock permissions of 2.0.0 the
    // owner gives, and the cash drawer's of 2.0.5)…
    expect(
      roles[1].permissions,
      defaultManagerPermissions
          .difference({...stockPermissions, Permission.openDrawer}),
    );
    expect(roles[2].permissions.containsAll(v1CashierPermissions), isTrue);
    // …and written the new way on the app's first start: nobody has the
    // presets yet, so they are today's (`role_upgrade_test.dart`).
    expect(await UserRepository(db).upgradeRoles(), 2);
    roles = await UserRepository(db).roles();
    expect(roles[1].permissions, defaultManagerPermissions);
    expect(roles[2].permissions, defaultCashierPermissions);
  });

  test('insert, update and delete: uuid, version, device, change log, '
      'tombstone', () async {
    // A row carries the NUMBER of the device that wrote it, as text.
    final device = '${(await SyncRepository(db).identity())!.deviceNo}';
    expect(device, '0');
    final before = await SyncRepository(db).changeCount();

    final id = await insertProduct(db, name: 'Tea');
    var product = await row('products', id);
    expect(SyncSchema.isUuid(product['uuid']), isTrue);
    expect(product['row_version'], 1);
    expect(product['device_id'], device);
    expect(product['created_by_user_id'], isNull);

    await db.update('products', {'name': 'Green tea'},
        where: 'id = ?', whereArgs: [id]);
    product = await row('products', id);
    expect(product['row_version'], 2);
    expect(product['name'], 'Green tea');

    await db.delete('products', where: 'id = ?', whereArgs: [id]);
    final tombstone = await db.query(
      'deleted_rows',
      where: 'row_uuid = ?',
      whereArgs: [product['uuid']],
    );
    expect(tombstone, hasLength(1));
    expect(SyncSchema.tableOf(tombstone.first['tbl']! as int), 'products');
    expect(tombstone.first['row_version'], 3);
    expect(tombstone.first['device_no'], 0);

    final log = await SyncRepository(db).changes(afterSeq: 0);
    final uuid = SyncSchema.uuidText(product['uuid']);
    final mine = log.where((e) => e.rowUuid == uuid).toList();
    expect(mine.map((e) => e.op), ['I', 'U', 'D']);
    expect(mine.map((e) => e.table).toSet(), {'products'});
    expect(mine.map((e) => e.deviceNo).toSet(), {0});
    expect(await SyncRepository(db).changeCount(), before + 3);
  });

  test('a setting keeps its uuid when its value changes', () async {
    final settings = SettingsRepository(db);
    await settings.setString('shop_name', 'A');
    final first = (await db.query('settings',
            where: 'key = ?', whereArgs: ['shop_name']))
        .first;
    await settings.setString('shop_name', 'B');
    await settings.setMany({'shop_name': 'C', 'header_text': 'x'});
    final later = (await db.query('settings',
            where: 'key = ?', whereArgs: ['shop_name']))
        .first;
    expect(later['value'], 'C');
    expect(later['uuid'], first['uuid']);
    expect(later['row_version'], 3);
    // The same value again is not a change.
    await settings.setString('shop_name', 'C');
    final same = (await db.query('settings',
            where: 'key = ?', whereArgs: ['shop_name']))
        .first;
    expect(same['row_version'], 3);
  });

  test('users: the first is the owner with the shop PIN; what they write '
      'carries their id', () async {
    final users = UserRepository(db);
    await expectLater(
      users.createPrimaryOwner(name: 'Tarek'),
      throwsA(isA<OwnerPinRequiredException>()),
    );
    await PinRepository(SettingsRepository(db)).set('1234');
    final owner = await users.createPrimaryOwner(name: 'Tarek');
    expect(owner.isPrimary, isTrue);
    expect(await users.verifyPin(owner.id!, '1234'), isA<PinCorrect>());

    final cashierRole =
        (await users.roles()).firstWhere((r) => r.presetKey == 'CASHIER');
    final cashier = await users.createUser(
      name: 'Sami',
      roleId: cashierRole.id!,
      pin: '5678',
    );
    expect(await users.verifyPin(cashier.id!, '5678'), isA<PinCorrect>());
    expect(await users.verifyPin(cashier.id!, '0000'), isA<PinWrong>());
    expect(isValidPin('5678'), isTrue);

    await expectLater(
      users.remove(owner.id!),
      throwsA(isA<OwnerProtectedException>()),
    );
    await expectLater(
      db.delete('users', where: 'id = ?', whereArgs: [cashier.id]),
      throwsA(isA<DatabaseException>()),
    );
    await expectLater(
      db.update('users', {'is_active': 0},
          where: 'id = ?', whereArgs: [owner.id]),
      throwsA(isA<DatabaseException>()),
    );

    await SyncRepository(db).setCurrentUser(cashier.id);
    final invoiceId = await insertInvoice(db, invoiceNo: 1);
    final invoice = await row('invoices', invoiceId);
    expect(invoice['created_by_user_id'], cashier.id);
    expect(invoice['cashier_name'], 'Sami');
    expect(invoice['series_no'], 1);
    expect(invoice['series_prefix'], isNull);
    expect(invoice['shift_id'], isNull);
  });

  test('a shift: opening, a cash sale, cash in and out, closing, frozen',
      () async {
    final shifts = ShiftRepository(db);
    expect(await shifts.current(), isNull);
    final opened = await shifts.open(openingMinor: {'SYP': 5000});
    expect(opened.isOpen, isTrue);
    expect(opened.shiftNo, 1);
    await expectLater(
      shifts.open(),
      throwsA(isA<ShiftAlreadyOpenException>()),
    );

    final invoiceId = await insertInvoice(db, invoiceNo: 7);
    expect((await row('invoices', invoiceId))['shift_id'], opened.id);

    await shifts.cashIn(
      shiftId: opened.id,
      amountMinor: 300,
      currencyCode: 'SYP',
      reason: 'change',
    );
    await shifts.cashOut(
      shiftId: opened.id,
      amountMinor: 100,
      currencyCode: 'SYP',
      reason: 'tea',
    );

    final live = (await shifts.current())!;
    final line = live.cash.single;
    expect(line.currencyCode, 'SYP');
    expect(line.flow.openingMinor, 5000);
    expect(line.flow.salesMinor, 1000);
    expect(line.flow.cashInMinor, 300);
    expect(line.flow.cashOutMinor, 100);
    expect(line.expectedMinor, 6200);

    await expectLater(
      shifts.close(opened.id, counts: const []),
      throwsA(isA<CurrencyNotCountedException>()),
    );
    final closed = await shifts.close(
      opened.id,
      counts: [
        ShiftCount.byDenomination('SYP', {5000: 1, 1000: 1, 100: 1}),
      ],
      note: 'ok',
    );
    expect(closed.isOpen, isFalse);
    expect(closed.cash.single.countedMinor, 6100);
    expect(closed.cash.single.differenceMinor, -100);
    expect(closed.differenceBaseMinor, -100);
    expect(closed.summary!.invoiceCount, 1);
    expect(closed.summary!.salesBaseMinor, 1000);
    expect(closed.cash.single.denominations, {5000: 1, 1000: 1, 100: 1});

    // Closed is closed.
    await expectLater(
      db.update('shifts', {'note': 'changed'},
          where: 'id = ?', whereArgs: [opened.id]),
      throwsA(isA<DatabaseException>()),
    );
    await expectLater(
      db.update('shift_cash', {'counted_minor': 6200},
          where: 'shift_id = ?', whereArgs: [opened.id]),
      throwsA(isA<DatabaseException>()),
    );
    await expectLater(
      shifts.cashIn(
        shiftId: opened.id,
        amountMinor: 1,
        currencyCode: 'SYP',
        reason: 'late',
      ),
      throwsA(isA<ShiftClosedException>()),
    );

    // A correction is an entry of its own.
    await shifts.adjust(
      shiftId: opened.id,
      amountMinor: 100,
      currencyCode: 'SYP',
      reason: 'found under the tray',
    );
    final corrected = (await shifts.byId(opened.id))!;
    expect(corrected.differenceBaseMinor, -100);
    expect(corrected.adjustedDifferenceBaseMinor, 0);

    // A sale after closing belongs to no shift; a new shift is number 2.
    final later = await insertInvoice(db, invoiceNo: 8);
    expect((await row('invoices', later))['shift_id'], isNull);
    expect((await shifts.open()).shiftNo, 2);
  });
}
