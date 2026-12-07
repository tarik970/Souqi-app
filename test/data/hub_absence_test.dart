import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/licensing/license_status.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/hub_absence_repository.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/data/repositories/invoice_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/hub_absence.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';
import 'profit_test_kit.dart' show returnOfLine;

/// "STOP SELLING IF THE MAIN DEVICE HAS NOT BEEN SEEN" (app 1.4.1, design
/// §11.3 / Q13) — the rule (`HubAbsence`), where it is read from
/// (`HubAbsenceRepository`) and what it stops (`SellingGuard`, in front of
/// every write the license stands in front of).
///
/// A client is made the way `client_mode_test.dart` makes one; "time
/// passes" by writing an older "last seen" into `sync_state` and by the
/// clock handed to the guard.
void main() {
  setUpAll(sqfliteFfiInit);

  late TestShop shop;

  /// "Now", for the guard and the repository.
  var now = DateTime.utc(2026, 12, 7, 9);

  setUp(() async {
    shop = await TestShop.open();
    now = DateTime.utc(2026, 12, 7, 9);
  });

  tearDown(() => shop.close());

  Database db() => shop.db;

  Future<void> setRole(String role, {int deviceNo = 0}) async {
    await db().update(
      'local_state',
      {
        'role': role,
        'device_no': deviceNo,
        'ro_mask': role == 'C' ? SyncSchema.clientReadOnlyMask : 0,
      },
      where: 'id = 1',
    );
    for (final name in const ['invoice_no', 'return_no', 'receipt_no']) {
      final base = deviceNo * SyncSchema.numberSpan;
      final rows = await db()
          .query('counters', where: 'name = ?', whereArgs: [name]);
      if (rows.isEmpty) {
        await db().insert('counters', {'name': name, 'value': base});
      } else if (deviceNo > 0) {
        await db().update(
          'counters',
          {'value': base},
          where: 'name = ?',
          whereArgs: [name],
        );
      }
    }
  }

  /// A client that last met the main device [ago] before [now] (the join
  /// writes both stamps, like `ShopCopy`).
  Future<void> clientSeen(Duration ago) async {
    await setRole('C', deviceNo: 1);
    final at = now.subtract(ago).millisecondsSinceEpoch;
    final store = SyncStore(db());
    await store.write(SyncStore.lastSeenAt, at);
    await store.write(SyncStore.lastSyncAt, at);
  }

  HubAbsenceRepository rule() => HubAbsenceRepository(db(), clock: () => now);
  SellingGuard guard({LicenseGuard? license}) =>
      SellingGuard(db(), license: license, clock: () => now);
  InvoiceRepository invoices() =>
      InvoiceRepository(db(), codeCipher: shop.cipher, guard: guard());
  InvoiceCorrectionRepository corrections() => InvoiceCorrectionRepository(
        db(),
        codeCipher: shop.cipher,
        guard: guard(),
      );
  DebtRepository debts() => DebtRepository(db(), guard: guard());

  Invoice draft({bool customer = false}) => Invoice.fromCart(
        cart: const Cart().add(shop.sugar()),
        ctx: shop.ctx,
        createdAt: TestShop.saleTime.toUtc(),
        customerId: customer ? shop.ahmad : null,
        customerName: customer ? 'Ahmad' : null,
      );

  Future<int> head() async =>
      (await db().rawQuery('SELECT COALESCE(MAX(seq), 0) AS s FROM change_log'))
          .first['s']! as int;

  final absent = throwsA(isA<HubAbsentException>());

  group('the rule', () {
    // January: no clock change anywhere in the days these tests count.
    final seen = DateTime(2026, 1, 5, 14);
    HubAbsence at(DateTime when, {int limit = 30, DateTime? until}) =>
        HubAbsence(
          now: when.toUtc(),
          limitDays: limit,
          lastSeen: seen.toUtc(),
          extendedUntil: until?.toUtc(),
        );

    test('no "last seen", no rule', () {
      expect(HubAbsence.none.applies, isFalse);
      expect(HubAbsence.none.blocked, isFalse);
      expect(HubAbsence.none.warns, isFalse);
      expect(HubAbsence.none.daysLeft, isNull);
      expect(HubAbsence.none.deadline, isNull);
    });

    test('sells for the whole limit and stops at its end, to the minute', () {
      expect(at(DateTime(2026, 1, 5, 14)).blocked, isFalse);
      expect(at(DateTime(2026, 2, 4, 13, 59)).blocked, isFalse);
      final stopped = at(DateTime(2026, 2, 4, 14));
      expect(stopped.blocked, isTrue);
      expect(stopped.daysAbsent, 30);
      expect(stopped.daysLeft, 0);
      expect(stopped.warns, isFalse, reason: 'stopped is not a countdown');
      expect(at(DateTime(2026, 3, 1, 8)).daysAbsent, 54);
    });

    test('the countdown is by the calendar: 3, 2, 1, today — and nothing '
        'before', () {
      // Selling stops on 4 February at 14:00.
      expect(at(DateTime(2026, 1, 31, 23, 59)).warns, isFalse);
      expect(at(DateTime(2026, 1, 31, 23, 59)).daysLeft, 4);
      for (final (day, left) in const [(1, 3), (2, 2), (3, 1), (4, 0)]) {
        for (final hour in const [0, 9, 13]) {
          final state = at(DateTime(2026, 2, day, hour));
          expect(state.blocked, isFalse, reason: '$day Feb $hour:00');
          expect(state.warns, isTrue, reason: '$day Feb $hour:00');
          expect(state.daysLeft, left, reason: '$day Feb $hour:00');
        }
      }
      // Late on the day before, the day is still "1 left".
      expect(at(DateTime(2026, 2, 3, 23, 59)).daysLeft, 1);
    });

    test('a shorter limit counts the same way', () {
      final state = at(DateTime(2026, 1, 10, 9), limit: 7);
      expect(state.daysLeft, 2);
      expect(state.warns, isTrue);
      expect(at(DateTime(2026, 1, 12, 14), limit: 7).blocked, isTrue);
    });

    test('the Owner\'s extension moves the end — only when it is later', () {
      final until = DateTime(2026, 3, 6, 10);
      final extended = at(DateTime(2026, 2, 20, 9), until: until);
      expect(extended.blocked, isFalse);
      expect(extended.onExtension, isTrue);
      expect(extended.deadline, until.toUtc());
      expect(extended.daysLeft, 14);
      expect(at(DateTime(2026, 3, 6, 10), until: until).blocked, isTrue);
      // The countdown runs at the end of an extension too.
      expect(at(DateTime(2026, 3, 4, 9), until: until).warns, isTrue);
      expect(at(DateTime(2026, 3, 4, 9), until: until).daysLeft, 2);

      // An extension that ends before the rule does changes nothing.
      final early = at(DateTime(2026, 1, 20), until: DateTime(2026, 1, 25));
      expect(early.deadline, seen.toUtc().add(const Duration(days: 30)));
      expect(early.onExtension, isFalse);
    });

    test('a clock that stands before the last meeting stops nothing', () {
      final state = at(DateTime(2025, 12, 1));
      expect(state.blocked, isFalse);
      expect(state.daysAbsent, 0);
    });

    test('it is a refusal of the device, not an error', () {
      final refusal = HubAbsentException(at(DateTime(2026, 3, 1)));
      expect(isDeviceRefusal(refusal), isTrue);
      expect(isHubOnlyError(refusal), isFalse);
    });
  });

  group('where it applies', () {
    test('never on a device on its own or on the main device — whatever '
        'the database holds', () async {
      final store = SyncStore(db());
      await store.write(
        SyncStore.lastSeenAt,
        now.subtract(const Duration(days: 400)).millisecondsSinceEpoch,
      );
      expect((await rule().status()).applies, isFalse);
      await invoices().save(draft());

      await setRole('H');
      expect((await rule().status()).applies, isFalse);
      await invoices().save(draft());
      // Nothing to extend, nothing written.
      final before = await head();
      expect((await rule().extend()).applies, isFalse);
      expect(await head(), before);
      expect(await shop.audit(AuditAction.hubAbsenceExtend.db), isEmpty);
    });

    test('a client that has just joined sells, and is not warned', () async {
      await clientSeen(Duration.zero);
      final state = await rule().status();
      expect(state.applies, isTrue);
      expect(state.blocked, isFalse);
      expect(state.warns, isFalse);
      expect(state.limitDays, 30);
      await invoices().save(draft());
    });

    test('a client whose database says nothing about the sync counts from '
        'the day it was added — and one that knows not even that is not '
        'stopped', () async {
      // Nothing at all: no rule.
      await setRole('C', deviceNo: 1);
      expect((await rule().status()).applies, isFalse);
      await invoices().save(draft());

      // Its own row in `devices` (the main device's table): the day it
      // was added.
      await setRole('S');
      final added = now.subtract(const Duration(days: 12));
      await db().insert('devices', {
        'device_no': 1,
        'install_id': 'this-phone',
        'name': 'Till 2',
        'paired_at': added.millisecondsSinceEpoch,
      });
      await setRole('C', deviceNo: 1);
      final state = await rule().status();
      expect(state.lastSeen, added);
      expect(state.daysAbsent, 12);
      expect(state.blocked, isFalse);
    });

    test('the newest sign of the main device counts: the greeting, the '
        'last rows taken, or "it is at the other end right now"', () async {
      await clientSeen(const Duration(days: 45));
      expect((await rule().status()).blocked, isTrue);

      final store = SyncStore(db());
      final synced = now.subtract(const Duration(days: 2));
      await store.write(SyncStore.lastSyncAt, synced.millisecondsSinceEpoch);
      var state = await rule().status();
      expect(state.blocked, isFalse);
      expect(state.lastSeen, synced);

      // A connection that has been open for weeks without a new greeting.
      await store.write(SyncStore.lastSyncAt, 0);
      await store.write(SyncStore.hubLiveAt, now.millisecondsSinceEpoch);
      state = await rule().status();
      expect(state.blocked, isFalse);
      expect(state.lastSeen, now);
    });

    test('the limit is the shop\'s setting, 7 to 60 days, 30 when it says '
        'nothing sensible', () async {
      Future<void> stored(String value) async {
        // (The shop's setting arrives from the main device; written here
        // before the device is a client.)
        await setRole('S');
        await SettingsRepository(db())
            .setString(SettingsKeys.syncHubAbsenceDays, value);
        await setRole('C', deviceNo: 1);
      }

      await clientSeen(const Duration(days: 8));
      expect(await rule().limitDays(), 30);
      expect((await rule().status()).blocked, isFalse);

      await stored('7');
      expect(await rule().limitDays(), 7);
      expect((await rule().status()).blocked, isTrue);

      await stored('3');
      expect(await rule().limitDays(), 7);
      await stored('90');
      expect(await rule().limitDays(), 60);
      await stored('soon');
      expect(await rule().limitDays(), 30);
      expect(SettingsKeys.scopeOf(SettingsKeys.syncHubAbsenceDays),
          SettingScope.shop);
    });
  });

  group('a client past the limit', () {
    late Invoice cash;
    late Invoice onCredit;

    setUp(() async {
      // While it was in touch it sold: one cash sale, one on credit.
      await clientSeen(Duration.zero);
      cash = await invoices().save(draft());
      onCredit = await invoices().save(
        draft(customer: true),
        payment: const SalePayment(paidMinor: 0),
      );
      // …and then did not meet the main device for 31 days.
      now = now.add(const Duration(days: 31));
    });

    test('does not sell — cash or credit — and nothing is written', () async {
      final state = await rule().status();
      expect(state.blocked, isTrue);
      expect(state.daysAbsent, 31);

      final before = await head();
      final count = await shop.count('invoices');
      await expectLater(invoices().save(draft()), absent);
      await expectLater(
        invoices().save(
          draft(customer: true),
          payment: const SalePayment(paidMinor: 0),
        ),
        absent,
      );
      expect(await shop.count('invoices'), count);
      expect(await head(), before);
    });

    test('says for how long, so the screen can', () async {
      Object? caught;
      try {
        await invoices().save(draft());
      } on HubAbsentException catch (e) {
        caught = e;
        expect(e.absence.daysAbsent, 31);
        expect(e.absence.limitDays, 30);
      }
      expect(caught, isNotNull);
    });

    test('takes nothing back: no void, no return', () async {
      final before = await head();
      await expectLater(
        corrections().voidInvoice(cash.id!, reason: 'wrong item'),
        absent,
      );
      await expectLater(
        corrections().saveReturn(returnOfLine(cash, 0, 1000)),
        absent,
      );
      expect(await shop.count('invoice_returns'), 0);
      expect(
        (await db().query('invoices', where: 'id = ?', whereArgs: [cash.id]))
            .single['status'],
        isNot('VOID'),
      );
      expect(await head(), before);
    });

    test('writes nothing into the debt ledger: no payment, no opening '
        'balance, no adjustment, no reversal', () async {
      final before = await head();
      final rows = await shop.count('debt_transactions');
      await expectLater(
        debts().recordPayment(
          customerId: shop.ahmad,
          amountMinor: 1000,
          currencyCode: 'SYP',
          currencyDecimals: 0,
          baseCode: 'SYP',
          baseDecimals: 0,
        ),
        absent,
      );
      await expectLater(
        debts().addOpeningBalance(customerId: shop.ahmad, amountBaseMinor: 500),
        absent,
      );
      final entry = (await shop.ledgerRows()).single;
      await expectLater(
        debts().reverse(entry['id']! as int, reason: 'mistake'),
        absent,
      );
      expect(await shop.count('debt_transactions'), rows);
      expect(await head(), before);
      expect(onCredit.id, isNotNull);
    });

    test('keeps everything and reads everything; printing is not sales',
        () async {
      expect(await shop.count('invoices'), 2);
      expect(
        (await debts().accountSummary(shop.ahmad, now: now)).balanceBaseMinor,
        8000,
      );
      expect((await invoices().getById(cash.id!))?.totalMinor, 8000);
      // The papers of what was sold still print.
      await guard().ensureCanPrint();
      // What it made and has not sent is still there to send.
      expect(await head(), greaterThan(0));
    });

    test('the license is asked first: an unlicensed client says so',
        () async {
      final license = _Unlicensed();
      await expectLater(
        guard(license: license).ensureCanSell(),
        throwsA(isA<LicenseRequiredException>()),
      );
      await expectLater(
        guard(license: license).ensureCanRecordDebt(),
        throwsA(isA<LicenseRequiredException>()),
      );
      // A licensed one is stopped by the rule; printing by neither.
      await expectLater(guard(license: _Licensed()).ensureCanSell(), absent);
      await guard(license: _Licensed()).ensureCanPrint();
    });

    test('meeting the main device again is all it takes', () async {
      await SyncStore(db())
          .write(SyncStore.lastSeenAt, now.millisecondsSinceEpoch);
      expect((await rule().status()).blocked, isFalse);
      await invoices().save(draft());
      await corrections().voidInvoice(cash.id!, reason: 'wrong item');
    });
  });

  group('the Owner allows more days', () {
    setUp(() => clientSeen(const Duration(days: 31)));

    test('for the shop\'s limit again from now — written to the audit log, '
        'which goes up to the main device', () async {
      expect((await rule().status()).blocked, isTrue);
      final before = await head();

      final after = await rule().extend(approvedBy: 'Samer');
      expect(after.blocked, isFalse);
      expect(after.onExtension, isTrue);
      expect(after.extendedUntil, now.add(const Duration(days: 30)));
      expect(
        await SyncStore(db()).readInt(SyncStore.absenceExtendedUntil),
        now.add(const Duration(days: 30)).millisecondsSinceEpoch,
      );

      final lines = await shop.audit(AuditAction.hubAbsenceExtend.db);
      expect(lines, hasLength(1));
      final details =
          (jsonDecode(lines.single['details']! as String) as Map)
              .cast<String, Object?>();
      expect(details, {
        'days': 30,
        'until': now.add(const Duration(days: 30)).millisecondsSinceEpoch,
        'absent_days': 31,
        'approved_by': 'Samer',
      });
      // The line is in this device's change log: it is sent with the rest.
      expect(await head(), greaterThan(before));

      await invoices().save(draft());
    });

    test('a shop with no PIN at all: the line says nobody was asked',
        () async {
      await rule().extend(confirmedWithoutPin: true);
      final details = jsonDecode(
        (await shop.audit(AuditAction.hubAbsenceExtend.db)).single['details']!
            as String,
      ) as Map;
      expect(details['no_pin'], 1);
      expect(details.containsKey('approved_by'), isFalse);
    });

    test('the extension ends too — and can be given again', () async {
      await rule().extend();
      now = now.add(const Duration(days: 29, hours: 23));
      expect((await rule().status()).blocked, isFalse);
      expect((await rule().status()).warns, isTrue);
      now = now.add(const Duration(hours: 1));
      expect((await rule().status()).blocked, isTrue);
      await expectLater(invoices().save(draft()), absent);

      await rule().extend();
      expect((await rule().status()).blocked, isFalse);
      expect(await shop.audit(AuditAction.hubAbsenceExtend.db), hasLength(2));
    });

    test('the first meeting with the main device ends the extension: the '
        'rule counts from that meeting, whatever the limit is by then',
        () async {
      // The shop allowed 60 days when the Owner extended.
      await setRole('S');
      await SettingsRepository(db())
          .setInt(SettingsKeys.syncHubAbsenceDays, 60);
      await clientSeen(const Duration(days: 61));
      await rule().extend();
      final store = SyncStore(db());
      expect(await store.readInt(SyncStore.absenceExtendedUntil), isPositive);

      // Two days later the device meets the main device — and brings back
      // a shorter limit.
      now = now.add(const Duration(days: 2));
      await setRole('S');
      await SettingsRepository(db())
          .setInt(SettingsKeys.syncHubAbsenceDays, 7);
      await setRole('C', deviceNo: 1);
      await store.write(SyncStore.lastSeenAt, now.millisecondsSinceEpoch);

      var state = await rule().status();
      expect(state.extendedUntil, isNull);
      expect(state.onExtension, isFalse);
      expect(state.deadline, now.add(const Duration(days: 7)));
      expect(await store.read(SyncStore.absenceExtendedUntil), isNull);
      expect(await store.read(HubAbsenceRepository.grantedAtKey), isNull);

      // Eight days without the main device: stopped, extension or not.
      now = now.add(const Duration(days: 8));
      state = await rule().status();
      expect(state.blocked, isTrue);
    });
  });
}

class _Unlicensed implements LicenseGuard {
  @override
  Future<void> ensureCanSell() async => throw LicenseRequiredException(
        LicensedAction.sell,
        LicenseStatus.unrestricted,
      );

  @override
  Future<void> ensureCanRecordDebt() async => throw LicenseRequiredException(
        LicensedAction.recordDebt,
        LicenseStatus.unrestricted,
      );

  @override
  Future<void> ensureCanPrint() async {}

  @override
  Future<void> saleSaved() async {}
}

class _Licensed implements LicenseGuard {
  @override
  Future<void> ensureCanSell() async {}

  @override
  Future<void> ensureCanRecordDebt() async {}

  @override
  Future<void> ensureCanPrint() async {}

  @override
  Future<void> saleSaved() async {}
}
