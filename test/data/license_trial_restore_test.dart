import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/core/backup/backup_crypto.dart';
import 'package:souqi/core/backup/backup_file.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/document_number.dart';
import 'package:souqi/core/licensing/license_service.dart';
import 'package:souqi/core/licensing/license_status.dart';
import 'package:souqi/core/licensing/license_store.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/backup/backup_service.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/invoice_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/licensing/license_test_kit.dart';
import 'db_test_utils.dart';
import 'quick_database.dart';

/// A TRIAL'S INVOICE COUNT SURVIVES A RESTORE (app 1.4.5).
///
/// The hole these tests close: the trial counted "invoice counter − the
/// counter when the trial began", and the invoice counter lives in the
/// database. Restoring a backup from the trial's fifth invoice put the
/// counter back at five — and twenty-five invoices of the trial with it, as
/// often as the backup was restored.
///
/// Everything here is the real thing: database FILES, sales saved by
/// `InvoiceRepository` with the license as its guard, backups made and
/// restored by `BackupService` (the real swap of `RestoreJournal`), and a
/// NEW `LicenseService` after every restore — what the app's start-over
/// makes. The "phone" is its Keystore ([keys]), which no restore replaces.
void main() {
  setUpAll(sqfliteFfiInit);

  /// Fast for the tests; the app uses `backupKdfIterations`.
  const iterations = 1000;
  const password = 'souq-2026';

  late TestDeveloper developer;
  late Directory root;
  late AppDatabase database;
  late InMemoryKeyStore keys;
  late FakeLicensePlatform phone;
  late TestClock clock;
  late BackupService backups;
  var backupNo = 0;

  final t0 = DateTime.utc(2026, 12, 13, 10);

  final ctx = CurrencyContext.of(
    [
      Currency(
        code: 'SYP',
        nameAr: 'SYP',
        nameEn: 'SYP',
        decimalPlaces: 0,
        rate: RateFraction.one,
        rateUpdatedAt: DateTime.utc(2026),
      ),
    ],
    baseCode: 'SYP',
  );

  setUpAll(() async => developer = await TestDeveloper.create());

  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-trial-restore-');
    final dir = Directory(p.join(root.path, 'databases'));
    await dir.create(recursive: true);
    database = await AppDatabase.open(
      factory: quickDatabaseFactory,
      path: p.join(dir.path, AppDatabase.fileName),
    );
    keys = InMemoryKeyStore();
    phone = FakeLicensePlatform();
    clock = TestClock(t0);
    backups = BackupService(
      factory: databaseFactoryFfi,
      keys: keys,
      workDir: () async => Directory(p.join(root.path, 'work')),
    );
    await insertProduct(database.db, name: 'Sugar', code: '101');
  });

  tearDown(() async {
    await database.close();
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  });

  /// The license check of an app start on the database as it is NOW.
  Future<LicenseService> appStart({SecretKeyStore? keystore}) async {
    final service = testLicenseService(
      db: database.db,
      keys: keystore ?? keys,
      platform: phone,
      clock: clock,
      developer: developer,
    );
    await service.start();
    return service;
  }

  /// [count] cash sales, each saved the way the sale screen saves one: the
  /// license asked before, and told after.
  Future<void> sell(LicenseService license, int count) async {
    final invoices = InvoiceRepository(database.db, guard: license);
    for (var i = 0; i < count; i++) {
      await invoices.save(Invoice.fromCart(
        cart: const Cart().add(const CartLine(
          name: 'Sugar',
          unitPriceMinor: 1000,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 1000,
        )),
        ctx: ctx,
        createdAt: clock.now,
      ));
    }
  }

  Future<int> invoiceCount() async =>
      (await database.db.rawQuery('SELECT COUNT(*) AS n FROM invoices'))
          .first['n']! as int;

  Future<int> invoiceCounter() async =>
      (await database.db.query(
        'counters',
        where: "name = 'invoice_no'",
      ))
          .first['value']! as int;

  /// A backup of the shop as it is now.
  Future<String> backUp() async {
    final created = await backups.create(
      database.db,
      key: await newBackupKey(password, iterations: iterations),
      appVersion: '1.4.5+13',
      outPath: p.join(root.path, 'out', 'backup-${++backupNo}.$backupExtension'),
    );
    return created.path;
  }

  /// Restores [path] over the shop — the real swap — and leaves [database]
  /// on the restored data, as the app's start-over does.
  Future<void> restore(String path) async {
    final unlocked =
        await backups.unlock(await backups.inspect(path), password);
    database = await backups.restore(
      unlocked,
      live: database,
      closeLive: database.close,
    );
  }

  LicenseMemory inKeystore() => LicenseMemory.fromJson(
        jsonDecode(keys.values[LicenseStore.keyName]!),
      );

  Future<LicenseMemory> inDatabase() async => LicenseMemory.fromJson(
        jsonDecode(
          (await SettingsRepository(database.db)
              .getStringOrNull(SettingsKeys.licenseState))!,
        ),
      );

  Future<Matcher> refuses(LicensedAction action) async =>
      throwsA(isA<LicenseRequiredException>()
          .having((e) => e.action, 'action', action));

  group('a backup from earlier in the trial is restored', () {
    test('thirty used, the backup made at five: still used up — selling is '
        'refused, the thirtieth can still be printed', () async {
      var license = await appStart();
      await sell(license, 5);
      final atFive = await backUp();
      await sell(license, 25);
      expect(license.status.reason, UnlicensedReason.trialInvoicesOver);
      expect(license.trialInvoicesUsed, 30);

      await restore(atFive);
      expect(await invoiceCount(), 5, reason: 'the backup is really back');
      expect(await invoiceCounter(), 5);
      // THE HOLE, as it was: counter − base says five are used.
      expect(
        seriesNumberOf(await invoiceCounter()) -
            (await inDatabase()).trialInvoiceBase,
        5,
      );

      license = await appStart();
      expect(license.status.mode, LicenseMode.unlicensed);
      expect(license.status.reason, UnlicensedReason.trialInvoicesOver);
      expect(license.trialInvoicesUsed, 30);
      expect(license.status.canSell, isFalse);
      await expectLater(
        license.ensureCanSell(),
        await refuses(LicensedAction.sell),
      );
      await expectLater(sell(license, 1), await refuses(LicensedAction.sell));
      expect(await invoiceCount(), 5, reason: 'nothing was sold');
      // The thirtieth invoice can still be handed to its customer, as
      // before the restore — until the seven days are over too.
      await license.ensureCanPrint();
      clock.advance(const Duration(days: 8));
      await expectLater(
        license.ensureCanPrint(),
        await refuses(LicensedAction.print),
      );
    });

    test('and restoring it again, and again, gives nothing back either',
        () async {
      var license = await appStart();
      await sell(license, 5);
      final atFive = await backUp();
      await sell(license, 25);

      for (var round = 0; round < 3; round++) {
        await restore(atFive);
        license = await appStart();
        expect(license.trialInvoicesUsed, 30, reason: 'round $round');
        expect(license.status.canSell, isFalse, reason: 'round $round');
        // A second start on the same data: the same.
        expect((await appStart()).trialInvoicesUsed, 30);
      }
    });

    test('ten used, the backup made at two: twenty are left, and the next '
        'sale leaves nineteen', () async {
      var license = await appStart();
      await sell(license, 2);
      final atTwo = await backUp();
      await sell(license, 8);
      expect(license.status.trialInvoicesLeft, 20);
      final endsAt = license.status.trialEndsAt;

      await restore(atTwo);
      expect(await invoiceCounter(), 2);
      license = await appStart();
      expect(license.status.mode, LicenseMode.trial);
      expect(license.status.trialInvoicesLeft, 20);
      expect(license.trialInvoicesUsed, 10);
      expect(license.status.trialEndsAt, endsAt, reason: 'the days are kept');

      await sell(license, 1);
      expect(await invoiceCounter(), 3);
      expect(license.status.trialInvoicesLeft, 19);
      expect(license.trialInvoicesUsed, 11);
      // And the next start counts the same eleven.
      expect((await appStart()).status.trialInvoicesLeft, 19);

      // The trial still ends at thirty: nineteen more, not twenty-seven.
      await sell(license, 19);
      expect(license.status.reason, UnlicensedReason.trialInvoicesOver);
      await expectLater(sell(license, 1), await refuses(LicensedAction.sell));
      expect(await invoiceCounter(), 22);
    });

    test('it is written down in both copies, at the counter as it stands '
        'now', () async {
      var license = await appStart();
      await sell(license, 2);
      final atTwo = await backUp();
      await sell(license, 8);
      expect(inKeystore().trialPeak, 10);
      expect(inKeystore().trialPeakAt, 10);
      expect((await inDatabase()).trialPeak, 10);

      await restore(atTwo);
      // The database's copy is the backup's; the Keystore's is the phone's.
      expect((await inDatabase()).trialPeak, 2);
      expect(inKeystore().trialPeak, 10);

      license = await appStart();
      for (final copy in [inKeystore(), await inDatabase()]) {
        expect(copy.trialPeak, 10);
        expect(copy.trialPeakAt, 2);
        expect(copy.trialInvoiceBase, -8, reason: '2 − 10');
        expect(copy.trialStartMs, t0.millisecondsSinceEpoch);
      }
    });

    test('a shop that had invoices before its trial, put back to a day '
        'before the trial began: what was used stays used', () async {
      // 480 invoices from before licensing — and a backup of that day.
      await setInvoiceCounter(database.db, 480);
      final before = await backUp();
      await setInvoiceCounter(database.db, 500);
      var license = await appStart();
      await sell(license, 10);
      expect(await invoiceCounter(), 510);
      expect(license.status.trialInvoicesLeft, 20);

      await restore(before);
      expect(await invoiceCounter(), 480);
      expect(
        await SettingsRepository(database.db)
            .getStringOrNull(SettingsKeys.licenseState),
        isNull,
        reason: 'the backup knows of no trial at all',
      );
      license = await appStart();
      expect(license.status.trialInvoicesLeft, 20);
      await sell(license, 1);
      expect(license.status.trialInvoicesLeft, 19);
      expect((await appStart()).status.trialInvoicesLeft, 19);
    });

    test('the daily job\'s engine sees the same and writes nothing',
        () async {
      final license = await appStart();
      await sell(license, 5);
      final atFive = await backUp();
      await sell(license, 25);
      await restore(atFive);

      final keystoreBefore = Map.of(keys.values);
      final databaseBefore = await SettingsRepository(database.db)
          .getStringOrNull(SettingsKeys.licenseState);
      final engine = testLicenseService(
        db: database.db,
        keys: keys,
        platform: phone,
        clock: clock,
        developer: developer,
      );
      final status = await engine.start(readOnly: true);
      expect(status.reason, UnlicensedReason.trialInvoicesOver);
      expect(engine.trialInvoicesUsed, 30);
      expect(keys.values, keystoreBefore);
      expect(
        await SettingsRepository(database.db)
            .getStringOrNull(SettingsKeys.licenseState),
        databaseBefore,
      );
    });
  });

  group('a licensed phone', () {
    test('a restore changes nothing: licensed before, licensed after, the '
        'same license', () async {
      var license = await appStart();
      await sell(license, 3);
      final atThree = await backUp();
      final expires = t0.add(const Duration(days: 365));
      final code = await developer.license(
        device: phone.device,
        id: 77,
        issuedAt: clock.now,
        expiresAt: expires,
        shop: 'Al Noor Market',
        maxDevices: 3,
      );
      expect((await license.activate(code)).ok, isTrue);
      await sell(license, 40);
      final before = license.status;
      expect(before.mode, LicenseMode.licensed);

      await restore(atThree);
      expect(await invoiceCounter(), 3);
      license = await appStart();
      expect(license.status, before);
      expect(license.status.mode, LicenseMode.licensed);
      expect(license.status.license!.licenseId, 77);
      expect(license.status.license!.expiresAt, expires);
      expect(license.status.maxDevices, 3);
      expect(license.status.trialInvoicesLeft, isNull);
      await license.ensureCanSell();
      await license.ensureCanPrint();
      await sell(license, 2);
      expect(await invoiceCounter(), 5);
      expect(license.status, before);
      // The trial's count is not given back by it either: at least what
      // the Keystore last had written down.
      expect(license.trialInvoicesUsed, greaterThanOrEqualTo(3 + 2));
    });

    test('its sales do not write the Keystore one by one; a trial\'s do',
        () async {
      final license = await appStart();
      await sell(license, 1);
      expect(inKeystore().trialPeak, 1);
      await sell(license, 1);
      expect(inKeystore().trialPeak, 2);
      expect(inKeystore().trialPeakAt, 2);

      final code = await developer.license(
        device: phone.device,
        issuedAt: clock.now,
        shop: 'Al Noor Market',
      );
      expect((await license.activate(code)).ok, isTrue);
      final written = keys.values[LicenseStore.keyName];
      await sell(license, 5);
      expect(keys.values[LicenseStore.keyName], written);
      expect(license.trialInvoicesUsed, 7, reason: 'counted all the same');
      // With the clock, an hour on, the next look writes it.
      clock.advance(const Duration(hours: 1, minutes: 1));
      await license.refresh();
      expect(inKeystore().trialPeak, 7);
      expect(inKeystore().trialPeakAt, 7);
    });
  });

  group('the Keystore\'s copy is lost', () {
    test('the settings\' copy still holds: the same count, the same days, '
        'and the Keystore has its copy again', () async {
      var license = await appStart();
      await sell(license, 10);
      final endsAt = license.status.trialEndsAt;

      keys.values.remove(LicenseStore.keyName);
      license = await appStart();
      expect(license.status.mode, LicenseMode.trial);
      expect(license.status.trialInvoicesLeft, 20);
      expect(license.status.trialEndsAt, endsAt);
      expect(inKeystore().trialPeak, 10);
      expect(inKeystore().trialStartMs, t0.millisecondsSinceEpoch);

      await sell(license, 1);
      expect(license.status.trialInvoicesLeft, 19);
    });

    test('a Keystore that does not answer: the same, and nothing is '
        'written to it', () async {
      var license = await appStart();
      await sell(license, 10);
      final silent = _SilentKeyStore();
      license = await appStart(keystore: silent);
      expect(license.status.trialInvoicesLeft, 20);
      await sell(license, 1);
      expect(license.status.trialInvoicesLeft, 19);
      expect(silent.writes, 0);
      // The database's copy went on counting.
      expect((await inDatabase()).trialPeak, 11);
    });

    test('the database\'s copy lost instead (its row deleted): the '
        'Keystore\'s holds', () async {
      var license = await appStart();
      await sell(license, 10);
      await database.db.delete(
        'settings',
        where: 'key = ?',
        whereArgs: [SettingsKeys.licenseState],
      );
      license = await appStart();
      expect(license.status.trialInvoicesLeft, 20);
      expect((await inDatabase()).trialPeak, 10);
    });

    test('THE LIMIT — the Keystore\'s copy gone AND an older database put '
        'back: nothing on the phone remembers more than the backup does',
        () async {
      var license = await appStart();
      await sell(license, 2);
      final atTwo = await backUp();
      await sell(license, 8);

      keys.values.remove(LicenseStore.keyName);
      await restore(atTwo);
      license = await appStart();
      // Not a reset to thirty, and not the day the trial began anew: the
      // backup's own two, and its start.
      expect(license.status.trialInvoicesLeft, 28);
      expect(
        license.status.trialEndsAt,
        t0.add(const Duration(days: 7)),
      );
    });
  });

  group('a database swapped some other way', () {
    test('joining a shop: a license check made AFTER the swap now knows by '
        'itself how many were used', () async {
      final license = await appStart();
      await sell(license, 12);

      // The swap: another database file with the numbers of device 6, the
      // same phone and Keystore.
      final other = await AppDatabase.open(
        factory: quickDatabaseFactory,
        path: p.join(root.path, 'joined.db'),
      );
      addTearDown(other.close);
      const counter = 6 * deviceNumberSpan;
      await setInvoiceCounter(other.db, counter);
      final after = testLicenseService(
        db: other.db,
        keys: keys,
        platform: phone,
        clock: clock,
        developer: developer,
      );
      expect((await after.start()).trialInvoicesLeft, 18);
      // And what `rebaseTrialInvoices` is told changes nothing more.
      expect(
        (await after.rebaseTrialInvoices(counter, usedBefore: 12))
            .trialInvoicesLeft,
        18,
      );
      await setInvoiceCounter(other.db, counter + 1);
      await after.saleSaved();
      expect(after.status.trialInvoicesLeft, 17);
    });

    test('a counter put back with no restore at all is found at the next '
        'start, and every number given from there counts', () async {
      var license = await appStart();
      await sell(license, 10);
      await setInvoiceCounter(database.db, 4);
      license = await appStart();
      expect(license.trialInvoicesUsed, 10);
      expect(license.status.trialInvoicesLeft, 20);
      // Ten numbers on, the counter is past where it once stood: ten more
      // are used, not four.
      await setInvoiceCounter(database.db, 14);
      expect((await license.refresh()).trialInvoicesLeft, 10);
      expect(license.trialInvoicesUsed, 20);
    });

    test('a running check that finds its counter gone back keeps the count '
        'too', () async {
      final license = await appStart();
      await sell(license, 10);
      await setInvoiceCounter(database.db, 4);
      expect((await license.refresh()).trialInvoicesLeft, 20);
      await setInvoiceCounter(database.db, 5);
      await license.saleSaved();
      expect(license.status.trialInvoicesLeft, 19);
      expect(inKeystore().trialPeak, 11);
      expect(inKeystore().trialPeakAt, 5);
    });
  });

  group('the memory as it is stored', () {
    test('a memory written by 1.4.4 has no count written down, and reads '
        'and writes as it did', () {
      const old = '{"v":1,"trial":1700000000000,"base":7,"latest":5,'
          '"last":4,"issued":0,"resets":{}}';
      final memory = LicenseMemory.fromJson(jsonDecode(old));
      expect(memory.trialPeakAt, isNull);
      expect(memory.trialPeak, 0);
      expect(memory.trialUsedByWitness(100), isNull);
      expect(jsonEncode(memory.toJson()), old);
    });

    test('the count written down goes there and back', () {
      const memory = LicenseMemory(
        trialStartMs: 1700000000000,
        trialInvoiceBase: -8,
        trialPeak: 10,
        trialPeakAt: 2,
      );
      final json = memory.toJson();
      expect(json['peak'], 10);
      expect(json['peakAt'], 2);
      expect(LicenseMemory.fromJson(jsonDecode(jsonEncode(json))), memory);
    });

    test('what a written-down count says for a counter', () {
      const memory = LicenseMemory(trialPeak: 10, trialPeakAt: 40);
      // The counter where it was, and further on: one more for each number.
      expect(memory.trialUsedByWitness(40), 10);
      expect(memory.trialUsedByWitness(47), 17);
      // The counter below its mark — it went back: no fewer than counted.
      expect(memory.trialUsedByWitness(39), 10);
      expect(memory.trialUsedByWitness(0), 10);
    });

    test('of two copies the higher count is kept; a copy without one never '
        'hides the other\'s', () {
      const keystore = LicenseMemory(
        trialStartMs: 5,
        trialPeak: 30,
        trialPeakAt: 30,
      );
      const database = LicenseMemory(
        trialStartMs: 5,
        trialPeak: 5,
        trialPeakAt: 5,
      );
      const bare = LicenseMemory(trialStartMs: 5);
      for (final merged in [
        LicenseMemory.merge(keystore, database),
        LicenseMemory.merge(database, keystore),
        LicenseMemory.merge(keystore, bare),
        LicenseMemory.merge(bare, keystore),
      ]) {
        expect(merged.trialPeak, 30);
        expect(merged.trialPeakAt, 30);
      }
      expect(LicenseMemory.merge(bare, bare).trialPeakAt, isNull);
      // Alike: the one marked lower on the counter counts more from there.
      const lower = LicenseMemory(trialPeak: 30, trialPeakAt: 12);
      expect(LicenseMemory.merge(keystore, lower).trialPeakAt, 12);
      expect(LicenseMemory.merge(lower, keystore).trialPeakAt, 12);
    });

    test('a count that is not a number is no count', () {
      final memory = LicenseMemory.fromJson(
        jsonDecode('{"trial":5,"base":0,"peak":"many","peakAt":"x"}'),
      );
      expect(memory.trialPeakAt, isNull);
      expect(memory.trialPeak, 0);
      final negative = LicenseMemory.fromJson(
        jsonDecode('{"trial":5,"base":0,"peak":-4,"peakAt":3}'),
      );
      expect(negative.trialPeak, 0);
      expect(negative.trialPeakAt, 3);
    });
  });
}

/// A Keystore that does not answer: reading throws, and every write is
/// counted (none is expected).
class _SilentKeyStore implements SecretKeyStore {
  int writes = 0;

  @override
  Future<String?> read(String name) async => throw StateError('no keystore');

  @override
  Future<void> write(String name, String value) async => writes++;

  @override
  Future<void> delete(String name) async => writes++;
}
