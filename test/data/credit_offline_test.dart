import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';

/// SELLING ON CREDIT ON A DEVICE THAT IS OUT OF TOUCH (app 1.4.1; design
/// §9.2, Q8): the shop's setting `credit_offline_rule` and what the sale
/// itself does with it (`DebtRepository.planSale`).
///
/// - WARN (default): the limit is judged on the balance this device knows,
///   exactly as on any device.
/// - STRICT: a client that is not connected and last synced over an hour
///   ago needs the override of a sale over the limit for ANY new debt of a
///   customer who has a limit — logged as that override, marked "offline".
/// - A cash sale, a customer without a limit, a device that is connected
///   or fresh, the main device and a device on its own: never.
void main() {
  setUpAll(sqfliteFfiInit);

  late TestShop shop;
  late int omar;

  setUp(() async {
    shop = await TestShop.open();
    // Ahmad may owe up to 50,000; Omar has no limit.
    await shop.db.update(
      'customers',
      {'credit_limit_base_minor': 50000},
      where: 'id = ?',
      whereArgs: [shop.ahmad],
    );
    omar = await shop.customers.insert(const Customer(name: 'Omar'));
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
      } else if ((rows.first['value']! as int) < base) {
        // Once: the numbers this device already gave out stay behind it.
        await db().update(
          'counters',
          {'value': base},
          where: 'name = ?',
          whereArgs: [name],
        );
      }
    }
  }

  /// The shop's rule, as it arrives from the main device.
  Future<void> shopRule(String rule) async {
    await setRole('S');
    await SettingsRepository(db())
        .setString(SettingsKeys.creditOfflineRule, rule);
  }

  /// This device is a client that last synced [ago] ago and is
  /// [connected] to the main device right now, or not.
  Future<void> client({Duration? synced, bool connected = false}) async {
    await setRole('C', deviceNo: 1);
    final store = SyncStore(db());
    final now = DateTime.now().toUtc();
    await store.write(
      SyncStore.lastSyncAt,
      synced == null ? null : now.subtract(synced).millisecondsSinceEpoch,
    );
    await store.write(
      SyncStore.hubLiveAt,
      connected ? now.millisecondsSinceEpoch : 0,
    );
  }

  Invoice draft({int? customer, int price = 8000}) => Invoice.fromCart(
        cart: const Cart().add(shop.sugar(price: price)),
        ctx: shop.ctx,
        createdAt: TestShop.saleTime.toUtc(),
        customerId: customer,
        customerName: customer == null
            ? null
            : customer == shop.ahmad
                ? 'Ahmad'
                : 'Omar',
      );

  Future<Invoice> onCredit(
    int customer, {
    int paid = 0,
    bool approved = false,
    int price = 8000,
  }) =>
      shop.invoices.save(
        draft(customer: customer, price: price),
        payment: SalePayment(paidMinor: paid, overrideCreditLimit: approved),
      );

  Future<List<Map<String, Object?>>> overrides() async => [
        for (final row
            in await shop.audit(AuditAction.creditLimitOverride.db))
          (jsonDecode(row['details']! as String) as Map)
              .cast<String, Object?>(),
      ];

  final needsApproval = throwsA(isA<CreditOfflineApprovalException>());
  const stale = Duration(minutes: 61);
  const fresh = Duration(minutes: 30);

  group('the setting', () {
    test('is the shop\'s, "warn" unless the shop says otherwise', () async {
      expect(SettingsKeys.defaults[SettingsKeys.creditOfflineRule],
          SettingsKeys.creditOfflineWarn);
      expect(SettingsKeys.scopeOf(SettingsKeys.creditOfflineRule),
          SettingScope.shop);
      expect(SettingsKeys.localKeys, isNot(contains('credit_offline_rule')));
      expect(
        await SettingsRepository(db())
            .getString(SettingsKeys.creditOfflineRule),
        'WARN',
      );
    });

    test('is changed on the main device: a client is refused', () async {
      await client(synced: fresh);
      await expectLater(
        SettingsRepository(db()).setString(
          SettingsKeys.creditOfflineRule,
          SettingsKeys.creditOfflineStrict,
        ),
        throwsA(isA<HubOnlyException>()),
      );
      expect(
        await SettingsRepository(db())
            .getString(SettingsKeys.creditOfflineRule),
        'WARN',
      );
    });
  });

  group('what a device knows about itself', () {
    test('the main device and a device on its own are never "offline"',
        () async {
      await shopRule(SettingsKeys.creditOfflineStrict);
      await SyncStore(db()).write(SyncStore.lastSyncAt, 1);
      expect((await shop.debts.creditOffline()).offline, isFalse);
      await setRole('H');
      final hub = await shop.debts.creditOffline();
      expect(hub.offline, isFalse);
      expect(hub.approvalNeeded, isFalse);
    });

    test('a client that is connected right now is not', () async {
      await shopRule(SettingsKeys.creditOfflineStrict);
      await client(synced: const Duration(days: 3), connected: true);
      final state = await shop.debts.creditOffline();
      expect(state.offline, isFalse);
      expect(state.approvalNeeded, isFalse);
    });

    test('a client that is not connected says since when — and asks for '
        'an approval only under the strict rule, after an hour', () async {
      await client(synced: stale);
      var state = await shop.debts.creditOffline();
      expect(state.offline, isTrue);
      expect(state.approvalNeeded, isFalse, reason: 'warn');
      expect(
        DateTime.now().toUtc().difference(state.lastSyncAt!).inMinutes,
        inInclusiveRange(61, 62),
      );

      await shopRule(SettingsKeys.creditOfflineStrict);
      await client(synced: fresh);
      state = await shop.debts.creditOffline();
      expect(state.offline, isTrue);
      expect(state.approvalNeeded, isFalse, reason: 'strict, synced 30 min');

      await client(synced: stale);
      expect((await shop.debts.creditOffline()).approvalNeeded, isTrue);

      // Never synced at all, as far as the database says: out of touch.
      await client();
      state = await shop.debts.creditOffline();
      expect(state.lastSyncAt, isNull);
      expect(state.approvalNeeded, isTrue);
    });
  });

  group('warn (the default)', () {
    test('a client out of touch for days sells on credit within the limit '
        'it knows — no approval, no line in the audit log', () async {
      await client(synced: const Duration(days: 3));
      final saved = await onCredit(shop.ahmad);
      expect(saved.id, isNotNull);
      expect((await shop.ledgerRows()).single['amount_base_minor'], 8000);
      expect(await overrides(), isEmpty);
    });

    test('over the limit it knows: the override of every device, logged as '
        'it always was', () async {
      await client(synced: const Duration(days: 3));
      await expectLater(
        onCredit(shop.ahmad, price: 60000),
        throwsA(isA<CreditLimitExceededException>()),
      );
      await onCredit(shop.ahmad, price: 60000, approved: true);
      final line = (await overrides()).single;
      expect(line['limit'], 50000);
      expect(line['new_balance'], 60000);
      expect(line.containsKey('offline'), isFalse);
    });
  });

  group('strict ("require manager approval")', () {
    setUp(() => shopRule(SettingsKeys.creditOfflineStrict));

    test('out of touch: new debt of a customer with a limit is refused '
        'without an approval — on credit and partly paid — and nothing is '
        'written', () async {
      await client(synced: stale);
      await expectLater(onCredit(shop.ahmad), needsApproval);
      await expectLater(onCredit(shop.ahmad, paid: 3000), needsApproval);
      expect(await shop.count('invoices'), 0);
      expect(await shop.ledgerRows(), isEmpty);
      expect(await overrides(), isEmpty);
    });

    test('with the approval it is saved and logged as a credit-limit '
        'override that says it was the offline rule', () async {
      await client(synced: stale);
      final saved = await onCredit(shop.ahmad, approved: true);
      expect((await shop.ledgerRows()).single['amount_base_minor'], 8000);
      final line = (await overrides()).single;
      expect(line['offline'], 1);
      expect(line['customer'], 'Ahmad');
      expect(line['invoice_no'], saved.invoiceNo);
      expect(line['balance'], 0);
      expect(line['new_balance'], 8000);
      expect(line['limit'], 50000);
    });

    test('over the limit AND out of touch: one line, with both', () async {
      await client(synced: stale);
      await expectLater(
        onCredit(shop.ahmad, price: 60000),
        throwsA(isA<CreditLimitExceededException>()),
      );
      await onCredit(shop.ahmad, price: 60000, approved: true);
      final line = (await overrides()).single;
      expect(line['offline'], 1);
      expect(line['new_balance'], 60000);
    });

    test('a customer without a limit is not asked about', () async {
      await client(synced: stale);
      await onCredit(omar);
      expect(await shop.count('invoices'), 1);
      expect(await overrides(), isEmpty);
    });

    test('a cash sale is not touched: with no customer, with a customer, '
        'paid in full through the sheet', () async {
      await client(synced: stale);
      await shop.invoices.save(draft());
      await shop.invoices.save(draft(customer: shop.ahmad));
      await onCredit(shop.ahmad, paid: 8000);
      expect(await shop.count('invoices'), 3);
      expect(await shop.ledgerRows(), isEmpty);
      expect(await overrides(), isEmpty);
    });

    test('a client that synced within the hour, or is connected right '
        'now, sells on credit as always', () async {
      await client(synced: fresh);
      await onCredit(shop.ahmad);
      await client(synced: const Duration(days: 2), connected: true);
      await onCredit(shop.ahmad);
      expect(await shop.count('invoices'), 2);
      expect(await overrides(), isEmpty);
    });

    test('the main device and a device on its own never ask', () async {
      await SyncStore(db()).write(SyncStore.lastSyncAt, 1);
      await onCredit(shop.ahmad);
      await setRole('H');
      await onCredit(shop.ahmad);
      expect(await shop.count('invoices'), 2);
      expect(await overrides(), isEmpty);
    });
  });
}
