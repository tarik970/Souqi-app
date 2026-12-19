import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/app_root.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/backup/backup_crypto.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/licensing/license_service.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/backup/backup_service.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/invoice_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/year_archive_repository.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/data/sync/correction_claims.dart';
import 'package:souqi/data/sync/hub_restore.dart' show ForeignBackupException;
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/settings/storage_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/licensing/license_test_kit.dart';
import 'correction_test_kit.dart';
import 'db_test_utils.dart';
import 'profit_test_kit.dart' show returnOfLine;
import 'quick_database.dart';

/// "THIS DEVICE IS A CLIENT" (app 1.4a): a read copy of the shop plus its
/// own cash sales — and, since app 1.4.1, its own credit sales, products,
/// prices and refunds onto an account, which go up to the main device (the
/// tests below say which is which). What the app does so that a client never runs into the
/// database's own guard (`souqi:hub_only`) — and that a standalone device,
/// every shop that never paired, does exactly what it always did.
///
/// A client is made the way pairing makes one: `local_state` says role C
/// and a device number, `ro_mask` closes every table that is not in
/// `SyncSchema.clientWritable`, and the counters start at the device's
/// base. What the shop held before that moment carries the Hub's device
/// number ('0') — as the rows a client receives from its Hub do.
void main() {
  setUpAll(sqfliteFfiInit);

  late TestShop shop;

  setUp(() async => shop = await TestShop.open());

  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    await shop.close();
  });

  Database db() => shop.db;

  Future<void> setRole(Database db, String role, {int deviceNo = 0}) async {
    await db.update(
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
      final rows = await db.query(
        'counters',
        columns: ['value'],
        where: 'name = ?',
        whereArgs: [name],
      );
      if (rows.isEmpty) {
        await db.insert('counters', {'name': name, 'value': base});
      } else if (deviceNo > 0) {
        await db.update(
          'counters',
          {'value': base},
          where: 'name = ?',
          whereArgs: [name],
        );
      }
    }
  }

  Future<void> makeClient([Database? on]) =>
      setRole(on ?? db(), 'C', deviceNo: 1);

  Future<int> head() async =>
      (await db().rawQuery('SELECT COALESCE(MAX(seq), 0) AS s FROM change_log'))
          .first['s']! as int;

  /// The tables with a line in the change log after [seq].
  Future<Set<String>> touchedSince(int seq) async => {
        for (final row in await db().rawQuery(
          'SELECT DISTINCT tbl FROM change_log WHERE seq > ?',
          [seq],
        ))
          SyncSchema.tableOf(row['tbl']! as int) ?? '?',
      };

  /// Every row of every table a client may not write (the settings that
  /// stay on the device left out): what must read the same before and
  /// after anything a client does.
  Future<String> hubState([Database? on]) async {
    final database = on ?? db();
    final out = StringBuffer();
    for (final table in SyncSchema.tables) {
      if (SyncSchema.clientWritable.contains(table)) continue;
      final rows = table == 'settings'
          ? await database.rawQuery(
              'SELECT * FROM settings WHERE key NOT IN '
              '(SELECT key FROM local_setting_keys) ORDER BY key',
            )
          : await database.query(table);
      out.writeln('$table: $rows');
    }
    return out.toString();
  }

  Future<int> counter(String name) async => (await db().query(
        'counters',
        columns: ['value'],
        where: 'name = ?',
        whereArgs: [name],
      ))
          .single['value']! as int;

  Invoice draftOf(
    List<CartLine> lines, {
    bool customer = false,
    bool withAccount = false,
    bool updatePrices = false,
  }) {
    var cart = const Cart();
    for (final line in lines) {
      cart = cart.add(line);
    }
    final attach = customer || withAccount;
    return Invoice.fromCart(
      cart: cart,
      ctx: shop.ctx,
      createdAt: TestShop.saleTime.toUtc(),
      updateProductPrices: updatePrices,
      customerId: attach ? shop.ahmad : null,
      customerName: attach ? 'Ahmad' : null,
      customerPhone: attach ? '0944 111 222' : null,
      accountId: withAccount ? shop.accountId : null,
      accountNumber: withAccount ? '0011-2233' : null,
      accountProvider: withAccount ? 'MTN' : null,
    );
  }

  /// A line typed into the sale (no product), asking to become one.
  CartLine typed(String name, {String? barcode}) => CartLine(
        name: name,
        unitPriceMinor: 2500,
        priceCurrencyCode: 'SYP',
        qtyThousandths: 1000,
        saveAsProduct: true,
        barcode: barcode,
      );

  /// Sugar with the price changed at the sale (list 8,000 → 9,000).
  CartLine repriced() => CartLine(
        productId: shop.sugarId,
        name: 'Sugar',
        unitPriceMinor: 9000,
        priceCurrencyCode: 'SYP',
        listPriceMinor: 8000,
        listCurrencyCode: 'SYP',
        qtyThousandths: 1000,
      );

  Future<Map<String, Object?>> product(int id) async =>
      (await db().query('products', where: 'id = ?', whereArgs: [id])).single;

  Matcher refuses(HubOnlyReason reason) => throwsA(
        isA<HubOnlyException>().having((e) => e.reason, 'reason', reason),
      );

  test('the text of the database guard is the one the helper looks for',
      () {
    expect(hubOnlyDatabaseError, SyncSchema.hubOnlyError);
  });

  group('the sale on a client', () {
    test('a cash sale saves, with this device\'s number, and writes only '
        'the tables a client may write', () async {
      await makeClient();
      final before = await hubState();
      final seq = await head();

      final saved = await shop.sell([shop.sugar(), shop.tea()]);

      expect(saved.invoiceNo, SyncSchema.numberSpan + 1);
      final row = (await db().query('invoices')).single;
      expect(row['device_id'], '1');
      expect(row['series_no'], 1);
      expect(await shop.count('invoice_items'), 2);
      expect(
        await touchedSince(seq),
        everyElement(isIn(SyncSchema.clientWritable)),
      );
      expect(await touchedSince(seq), containsAll(['invoices', 'invoice_items']));
      expect(await hubState(), before);
    });

    test('paid in full to a named customer: saved, nothing on the ledger, '
        'nothing of the customer changed', () async {
      await makeClient();
      final before = await hubState();
      final seq = await head();

      // The sale screen's one-tap Save with the ledger on.
      final saved = await shop.sell([shop.sugar()], customer: true, paid: 8000);

      expect(saved.customerId, shop.ahmad);
      expect(saved.paidMinor, 8000);
      expect(await shop.count('debt_transactions'), 0);
      expect(
        await touchedSince(seq),
        everyElement(isIn(SyncSchema.clientWritable)),
      );
      expect(await hubState(), before);
    });

    // WHAT A SALE DOES TO THE CATALOG is a client's own to write since app
    // 1.4.1 (1.4.0 left the typed item a line and the price alone): the
    // rows go up to the main device with the sale.
    test('a typed item becomes a product with its barcode, as on any device '
        '— the new row is on its way to the main device', () async {
      await makeClient();
      final before = await hubState();
      final seq = await head();
      final products = await shop.count('products');

      final saved = await shop.invoices.save(
        draftOf([typed('Bag', barcode: '6281000000017')], updatePrices: true),
      );

      expect(await shop.count('products'), products + 1);
      final bag = await product(saved.items.single.productId!);
      expect(bag['name'], 'Bag');
      expect(bag['barcode'], '6281000000017');
      final line = (await db().query('invoice_items')).single;
      expect(line['product_id'], bag['id']);
      expect(await touchedSince(seq), contains('products'));
      expect(
        await touchedSince(seq),
        everyElement(isIn(SyncSchema.clientWritable)),
      );
      expect(await hubState(), before);
    });

    test('a typed item with the name of a product that was switched off is '
        'pointed at it, and the product comes back — as on any device',
        () async {
      await db().update(
        'products',
        {'is_active': 0},
        where: 'id = ?',
        whereArgs: [shop.teaId],
      );
      await makeClient();
      final before = await hubState();
      final products = await shop.count('products');

      final saved = await shop.invoices.save(draftOf([typed('Tea')]));

      expect(saved.items.single.productId, shop.teaId);
      expect(await shop.count('products'), products);
      expect((await product(shop.teaId))['is_active'], 1);
      expect(await hubState(), before);
    });

    test('a price changed at the sale is written back to the product, with '
        'the shop\'s setting on — as on any device', () async {
      await makeClient();
      final before = await hubState();
      final seq = await head();

      final saved =
          await shop.invoices.save(draftOf([repriced()], updatePrices: true));

      expect(saved.items.single.unitPriceMinor, 9000);
      expect((await product(shop.sugarId))['price_minor'], 9000);
      expect(await touchedSince(seq), contains('products'));
      expect(await hubState(), before);
    });

    test('without the shop\'s setting a changed price is this sale\'s alone',
        () async {
      await makeClient();
      final saved = await shop.invoices.save(draftOf([repriced()]));
      expect(saved.items.single.unitPriceMinor, 9000);
      expect((await product(shop.sugarId))['price_minor'], 1000);
    });

    Future<void> expectNothingWritten(
      Future<void> Function() action,
      HubOnlyReason? reason, {
      Matcher? throwing,
    }) async {
      final before = await hubState();
      final seq = await head();
      final number = await counter('invoice_no');
      await expectLater(action(), throwing ?? refuses(reason!));
      expect(await shop.count('invoices'), 0);
      expect(await shop.count('invoice_items'), 0);
      expect(await shop.count('audit_log'), isZero);
      expect(await head(), seq);
      expect(await counter('invoice_no'), number);
      expect(await hubState(), before);
    }

    test('on credit — something stays unpaid — is saved with its entry on '
        'the ledger (1.4.1; 1.4.0 refused it); without a customer it is '
        'refused as on any device', () async {
      await makeClient();
      final before = await hubState();
      final seq = await head();

      final saved =
          await shop.sell([shop.sugar()], customer: true, paid: 3000);

      expect(saved.invoiceNo, SyncSchema.numberSpan + 1);
      expect(saved.paidMinor, 3000);
      final entry = (await db().query('debt_transactions')).single;
      expect(entry['customer_id'], shop.ahmad);
      expect(entry['type'], 'DEBT');
      expect(entry['amount_base_minor'], 5000);
      expect(
        await touchedSince(seq),
        containsAll(['invoices', 'invoice_items', 'debt_transactions']),
      );
      expect(
        await touchedSince(seq),
        everyElement(isIn(SyncSchema.clientWritable)),
      );
      expect(await hubState(), before);

      // Without a customer nothing can go onto an account: the reason is
      // the sale, not the device — and nothing more is written.
      final number = await counter('invoice_no');
      final after = await head();
      await expectLater(
        shop.sell([shop.sugar()], paid: 0),
        throwsA(isA<DebtCustomerRequiredException>()),
      );
      expect(await shop.count('invoices'), 1);
      expect(await counter('invoice_no'), number);
      expect(await head(), after);
    });

    test('a renewal of a customer\'s account saves like any sale (app '
        '1.4.3; 1.4.1 refused it): the account\'s dates move on this '
        'device, and only tables a client may write are written', () async {
      await makeClient();
      final seq = await head();
      final saved =
          await shop.sell([shop.package()], withAccount: true, paid: 35000);
      expect(saved.id, isNotNull);
      final account = await shop.account();
      expect(account.lastRenewalAt!.toLocal(), TestShop.saleTime);
      expect(account.nextDueAt!.toLocal(), DateTime(2026, 12, 25));
      expect(
        await touchedSince(seq),
        everyElement(isIn(SyncSchema.clientWritable)),
      );
      expect(
        await touchedSince(seq),
        containsAll(['invoices', 'customer_accounts']),
      );
    });

    test('a card from the code stock is refused while this counter was '
        'handed none of the codes, and they stay in stock (1.4.2: it sells '
        'the codes of its own block; 1.4.1 refused every card)', () async {
      await shop.loadCodes('1111222233334444\n5555666677778888');
      await makeClient();
      // The audit line of loading the codes was written on the Hub.
      await db().delete('audit_log');
      await expectNothingWritten(
        () => shop.sell([shop.card()]),
        null,
        throwing: throwsA(
          isA<InsufficientCodeStockException>()
              .having((e) => e.requested, 'requested', 1)
              .having((e) => e.available, 'available', 0),
        ),
      );
      expect(await shop.codeStatuses(), ['AVAILABLE', 'AVAILABLE']);
    });

    test('with the card codes feature off the same product sells as a '
        'service line and takes no code', () async {
      await shop.loadCodes('1111222233334444');
      await makeClient();
      final before = await hubState();

      // No cipher = the feature is off (`InvoiceRepository.codeCipher`).
      final saved = await InvoiceRepository(db()).save(draftOf([shop.card()]));

      expect(saved.items.single.productId, shop.cardId);
      expect(await shop.codeStatuses(), ['AVAILABLE']);
      expect(await hubState(), before);
    });
  });

  group('the same sales on a standalone device are what they always were',
      () {
    test('a typed item becomes a product with its barcode; a changed price '
        'is written back', () async {
      final products = await shop.count('products');

      final saved = await shop.invoices.save(draftOf(
        [typed('Bag', barcode: '6281000000017'), repriced()],
        updatePrices: true,
      ));

      expect(saved.invoiceNo, 1);
      expect(await shop.count('products'), products + 1);
      final bag = await product(saved.items.first.productId!);
      expect(bag['name'], 'Bag');
      expect(bag['barcode'], '6281000000017');
      expect((await product(shop.sugarId))['price_minor'], 9000);
    });

    test('an inactive product sold again by name comes back', () async {
      await db().update(
        'products',
        {'is_active': 0},
        where: 'id = ?',
        whereArgs: [shop.teaId],
      );
      final saved = await shop.invoices.save(draftOf([typed('Tea')]));
      expect(saved.items.single.productId, shop.teaId);
      expect((await product(shop.teaId))['is_active'], 1);
    });

    test('credit, a renewal and a card from stock all save — on a '
        'standalone device and on the Hub', () async {
      await shop.loadCodes('1111222233334444\n5555666677778888');
      for (final role in const ['S', 'H']) {
        await setRole(db(), role);
        if (role == 'H') {
          // Becoming the Hub makes every code the Hub's (`DeviceRepository`):
          // in a shop with several devices a code has exactly one owner.
          await db().update('voucher_codes', {'reserved_device_id': '0'});
        }
        final ledger = await shop.count('debt_transactions');
        await shop.sell([shop.sugar()], customer: true, paid: 3000);
        expect(await shop.count('debt_transactions'), greaterThan(ledger));
        await shop.sell([shop.card()]);
      }
      expect(await shop.codeStatuses(), ['SOLD', 'SOLD']);
      await setRole(db(), 'S');
      await shop.sell([shop.package()], withAccount: true, paid: 35000);
      expect(
        (await shop.account()).lastRenewalAt!.toLocal(),
        TestShop.saleTime,
      );
    });
  });

  group('corrections on a client', () {
    test('its own cash invoice is voided — only its own tables are written',
        () async {
      await makeClient();
      final own = await shop.sell([shop.sugar(), shop.tea()]);
      final before = await hubState();
      final seq = await head();

      expect(await shop.corrections.clientRefusal(own.id!), isNull);
      final voided = await shop.corrections.voidInvoice(
        own.id!,
        reason: 'wrong item',
        now: TestShop.saleTime,
      );

      expect(voided.isVoided, isTrue);
      expect(await shop.audit('INVOICE_VOID'), hasLength(1));
      expect(
        await touchedSince(seq),
        everyElement(isIn(SyncSchema.clientWritable)),
      );
      expect(await hubState(), before);
    });

    test('its own cash invoice is returned for cash, with this device\'s '
        'return number', () async {
      await makeClient();
      final own = await shop.sell([shop.sugar(qty: 2000)], customer: true);
      final before = await hubState();
      final seq = await head();

      final saved = await shop.corrections.saveReturn(
        returnOfLine(own, 0, 1000),
        now: TestShop.saleTime,
      );

      expect(saved.returnNo, SyncSchema.numberSpan + 1);
      expect(saved.refundMinor, 8000);
      expect(await shop.count('invoice_returns'), 1);
      expect(await shop.count('debt_transactions'), 0);
      expect(
        await touchedSince(seq),
        everyElement(isIn(SyncSchema.clientWritable)),
      );
      expect(await hubState(), before);
    });

    test('a refund onto the account of its own invoice is a client\'s too '
        '(1.4.1; 1.4.0 left it to the Hub): off the debt, or kept as '
        'credit', () async {
      await makeClient();
      // Two of sugar, nothing paid: the customer owes for both.
      final own =
          await shop.sell([shop.sugar(qty: 2000)], customer: true, paid: 0);
      final before = await hubState();
      final seq = await head();
      for (final method in const [RefundMethod.debt, RefundMethod.credit]) {
        final ledger = await shop.count('debt_transactions');
        final saved = await shop.corrections.saveReturn(
          ReturnDraft(
            invoiceId: own.id!,
            lines: [
              ReturnLineRequest(
                invoiceItemId: own.items.single.id!,
                qtyThousandths: 1000,
              ),
            ],
            method: method,
          ),
          now: TestShop.saleTime,
        );
        expect(saved.refundMinor, 8000, reason: '$method');
        // On the customer's ledger, by an entry this device made.
        expect(
          await shop.count('debt_transactions'),
          greaterThan(ledger),
          reason: '$method',
        );
      }
      expect(await shop.count('invoice_returns'), 2);
      expect(await counter('return_no'), SyncSchema.numberSpan + 2);
      expect(
        await touchedSince(seq),
        everyElement(isIn(SyncSchema.clientWritable)),
      );
      expect(await hubState(), before);
    });

    test('an invoice another device made is voided or returned here only '
        'with the main device\'s yes (app 1.4.3; before that: never)',
        () async {
      // Sold while the shop's data was the Hub's: device 0.
      final hubs = await shop.sell([shop.sugar(qty: 2000)]);
      await makeClient();
      // As a client holds it: it came from the main device — this device
      // has no line of its own about it.
      await db().delete('change_log');
      expect(
        (await db().query('invoices')).single['device_id'],
        '0',
      );
      final before = await hubState();

      final uuid = await shop.corrections.needsClaim(hubs.id!);
      expect(uuid, isNotNull);
      // The main device is out of reach: said before anything is asked.
      expect(
        await shop.corrections.clientRefusal(hubs.id!),
        HubOnlyReason.needsHub,
      );
      await expectLater(
        shop.corrections
            .voidInvoice(hubs.id!, reason: 'x', now: TestShop.saleTime),
        refuses(HubOnlyReason.needsHub),
      );
      await expectLater(
        shop.corrections
            .saveReturn(returnOfLine(hubs, 0, 1000), now: TestShop.saleTime),
        refuses(HubOnlyReason.needsHub),
      );
      // It is there, and has not been asked: the screen goes on to ask —
      // the correction itself still takes nothing but the yes.
      await SyncStore(db()).write(
        SyncStore.hubLiveAt,
        DateTime.now().toUtc().millisecondsSinceEpoch,
      );
      expect(await shop.corrections.clientRefusal(hubs.id!), isNull);
      await expectLater(
        shop.corrections
            .voidInvoice(hubs.id!, reason: 'x', now: TestShop.saleTime),
        refuses(HubOnlyReason.needsHub),
      );
      expect((await db().query('invoices')).single['voided_at'], isNull);
      expect(await shop.count('invoice_returns'), 0);
      expect(await db().query('change_log'), isEmpty);
      expect(await hubState(), before);

      // With its yes (`ClientRuntime.claim`): this device's own return of
      // it — and the yes is used up.
      await CorrectionClaims.take(db(), CorrectionClaims.invoice, uuid);
      final saved = await shop.corrections
          .saveReturn(returnOfLine(hubs, 0, 1000), now: TestShop.saleTime);
      expect(saved.returnNo, SyncSchema.numberSpan + 1);
      expect(
        await CorrectionClaims.holds(db(), CorrectionClaims.invoice, uuid),
        isFalse,
      );
      // …which the device goes on naming until the return has gone up.
      expect(await CorrectionClaims.held(db()), ['inv:$uuid']);
      await expectLater(
        shop.corrections
            .saveReturn(returnOfLine(hubs, 0, 1000), now: TestShop.saleTime),
        refuses(HubOnlyReason.needsHub),
      );
      expect(await shop.count('invoice_returns'), 1);
      expect(
        await touchedSince(0),
        everyElement(isIn(SyncSchema.clientWritable)),
      );
      expect(await hubState(), before);
    });

    test('card codes and a renewal on an invoice are no reason to refuse '
        'any more (app 1.4.3): undone here like the rest of the sale — and '
        'a sale the main device has needs its yes, whatever is on it',
        () async {
      await shop.loadCodes('1111222233334444\n5555666677778888');
      final restocked = await shop.sell([shop.card()]);
      final used = await shop.sell([shop.card()]);
      final renewal =
          await shop.sell([shop.package()], withAccount: true, paid: 35000);
      await makeClient();
      // Made by this device (numbers of its series, well above the ones it
      // is about to give out; the codes of its own block) and sent up long
      // ago: it has no line of its own about them.
      await db().execute('UPDATE local_state SET paused = 1');
      await db().rawUpdate(
        'UPDATE invoices SET invoice_no = invoice_no + ?, device_id = ?',
        [SyncSchema.numberSpan + 500, '1'],
      );
      await db().rawUpdate("UPDATE voucher_codes SET reserved_device_id = '1'");
      await db().execute('UPDATE local_state SET paused = 0');
      await db().delete('change_log');
      // Their secrets under this device's own key, as a counter is handed
      // them (`CodeLeases.cipherPrefix`; a sale does not drop them).
      for (final row in await db().query('voucher_codes')) {
        await SyncStore(db())
            .write(CodeLeases.cipherKey(row['uuid']), row['code_cipher']);
      }

      for (final invoice in [restocked, used, renewal]) {
        expect(
          await shop.corrections.clientRefusal(invoice.id!),
          HubOnlyReason.needsHub,
        );
        await expectLater(
          shop.corrections
              .voidInvoice(invoice.id!, reason: 'x', now: TestShop.saleTime),
          refuses(HubOnlyReason.needsHub),
        );
      }
      expect(await shop.codeStatuses(), ['SOLD', 'SOLD']);
      expect(
        (await shop.account()).nextDueAt!.toLocal(),
        isNot(TestShop.accountDue),
      );

      Future<void> yes(Invoice invoice) async => CorrectionClaims.take(
            db(),
            CorrectionClaims.invoice,
            await shop.corrections.needsClaim(invoice.id!),
          );
      await yes(restocked);
      await shop.corrections.voidInvoice(
        restocked.id!,
        reason: 'wrong card',
        codes: CodeDisposal.returnToStock,
        now: TestShop.saleTime,
      );
      await yes(used);
      await shop.corrections
          .voidInvoice(used.id!, reason: 'x', now: TestShop.saleTime);
      // Back in this device's own block, sellable again — or used for good.
      expect(await shop.codeStatuses(), ['AVAILABLE', 'VOID']);
      expect(
        [
          for (final row in await db().query('voucher_codes', orderBy: 'id'))
            row['reserved_device_id'],
        ],
        ['1', '1'],
      );
      expect(await shop.vouchers.availableByProduct(), {shop.cardId: 1});
      // The renewal is taken back with its invoice.
      await yes(renewal);
      await shop.corrections
          .voidInvoice(renewal.id!, reason: 'x', now: TestShop.saleTime);
      // (The same instant: the account is read back as UTC.)
      expect((await shop.account()).nextDueAt!.toLocal(), TestShop.accountDue);
      expect(
        await touchedSince(0),
        everyElement(isIn(SyncSchema.clientWritable)),
      );

      // A sale on credit is this device's own to correct while the main
      // device has not seen it — offline too, with nothing asked…
      final onCredit = await shop.sell([shop.sugar()], customer: true, paid: 0);
      expect(await shop.corrections.needsClaim(onCredit.id!), isNull);
      expect(await shop.corrections.clientRefusal(onCredit.id!), isNull);
      // …and once the main device has it (everything was sent), only with
      // its yes.
      await db().delete('change_log');
      expect(
        await shop.corrections.clientRefusal(onCredit.id!),
        HubOnlyReason.needsHub,
      );
      await expectLater(
        shop.corrections
            .voidInvoice(onCredit.id!, reason: 'x', now: TestShop.saleTime),
        refuses(HubOnlyReason.needsHub),
      );
      expect((await shop.invoices.getById(onCredit.id!))!.isVoided, isFalse);
      await yes(onCredit);
      expect(await shop.corrections.clientRefusal(onCredit.id!), isNull);
      final ledger = await shop.count('debt_transactions');
      final voided = await shop.corrections
          .voidInvoice(onCredit.id!, reason: 'x', now: TestShop.saleTime);
      expect(voided.isVoided, isTrue);
      // The debt was taken back on the ledger, by this device.
      expect(await shop.count('debt_transactions'), greaterThan(ledger));
    });

    test('on a standalone device and on the Hub every invoice is corrected '
        'as before', () async {
      final a = await shop.sell([shop.sugar()], customer: true, paid: 0);
      final b = await shop.sell([shop.tea()]);
      expect(await shop.corrections.clientRefusal(a.id!), isNull);
      await shop.corrections
          .voidInvoice(a.id!, reason: 'x', now: TestShop.saleTime);
      // The debt was reversed on the ledger.
      expect(await shop.count('debt_transactions'), greaterThan(1));
      await setRole(db(), 'H');
      expect(await shop.corrections.clientRefusal(b.id!), isNull);
      await shop.corrections
          .saveReturn(returnOfLine(b, 0, 1000), now: TestShop.saleTime);
      expect(await shop.count('invoice_returns'), 1);
    });
  });

  group('what only the Hub does', () {
    test('a client never deletes invoices — not one, not a range', () async {
      final hubs = await shop.sell([shop.sugar()]);
      await makeClient();
      final own = await shop.sell([shop.tea()]);
      final archive = ArchiveRepository(db());

      await expectLater(
        archive.deleteInvoice(own.id!),
        refuses(HubOnlyReason.deleteInvoices),
      );
      await expectLater(
        archive.deleteInvoice(hubs.id!),
        refuses(HubOnlyReason.deleteInvoices),
      );
      await expectLater(
        archive.deleteMatchingChunk(const ArchiveFilter()),
        refuses(HubOnlyReason.deleteInvoices),
      );
      expect(await shop.count('invoices'), 2);

      // Standalone: as always.
      await setRole(db(), 'S');
      expect(await archive.deleteInvoice(hubs.id!), isTrue);
      expect(await archive.deleteMatchingChunk(const ArchiveFilter()), 1);
    });

    test('a client loads no card codes', () async {
      await makeClient();
      final before = await hubState();
      await expectLater(
        shop.loadCodes('1111222233334444'),
        refuses(HubOnlyReason.cardStock),
      );
      expect(await hubState(), before);

      await setRole(db(), 'H');
      await shop.loadCodes('1111222233334444');
      expect(await shop.codeStatuses(), ['AVAILABLE']);
    });

    test('settings: this device\'s own are written, the shop\'s are the '
        'Hub\'s', () async {
      final settings = SettingsRepository(db());
      await settings.setString(SettingsKeys.shopName, 'Al Noor');
      await makeClient();
      final before = await hubState();

      // A device setting and a printer setting.
      await settings.setString(SettingsKeys.outputMode, 'SHARE');
      await settings.setInt(SettingsKeys.feedLines, 5);
      expect(await settings.getString(SettingsKeys.outputMode), 'SHARE');
      expect(await settings.getInt(SettingsKeys.feedLines), 5);

      // A shop setting written back as it is — stored, or only a default —
      // is no change, and no error.
      await settings.setString(SettingsKeys.shopName, 'Al Noor');
      await settings.setBool(SettingsKeys.autoFavorites, true);
      await settings.setMany({
        SettingsKeys.saveNewItemsAsProducts: '1',
        SettingsKeys.updateProductPriceFromSales: '1',
        SettingsKeys.autoFavorites: '1',
        SettingsKeys.showCashReceived: '1',
      });
      expect(await settings.getBool(SettingsKeys.showCashReceived), isTrue);

      // One that would change is refused, with the typed exception…
      await expectLater(
        settings.setString(SettingsKeys.shopName, 'Other'),
        refuses(HubOnlyReason.generic),
      );
      // …after what is the device's own in the same save was written.
      await expectLater(
        settings.setMany({
          SettingsKeys.shopName: 'Other',
          SettingsKeys.paperWidthMm: '58',
        }),
        refuses(HubOnlyReason.generic),
      );
      expect(await settings.getString(SettingsKeys.paperWidthMm), '58');
      expect(await settings.getString(SettingsKeys.shopName), 'Al Noor');
      expect(await hubState(), before);
    });

    test('what the database itself refuses is recognised as "Hub only"',
        () async {
      await makeClient();
      // A product is a client's own to write since 1.4.1…
      await insertProduct(db(), name: 'Salt');
      // …a unit is still the main device's.
      Object? caught;
      try {
        await insertUnit(db());
      } on DatabaseException catch (error) {
        caught = error;
      }
      expect(caught, isNotNull);
      expect(isHubOnlyError(caught), isTrue);
      expect(isDeviceRefusal(caught), isTrue);
      expect(hubOnlyReasonOf(caught), HubOnlyReason.generic);
      expect(isHubOnlyError(StateError('disk full')), isFalse);
      expect(isHubOnlyError(const HubOnlyException()), isTrue);
      expect(
        isHubOnlyError(const PairedDeviceException(PairedRefusal.restore)),
        isFalse,
      );
      expect(
        isDeviceRefusal(const PairedDeviceException(PairedRefusal.restore)),
        isTrue,
      );
    });
  });

  group('any paired device', () {
    test('a client archives no year: it refuses to begin and to remove '
        '(the main device archives since 1.4.3, sync_archive_test.dart); a '
        'standalone device goes on', () async {
      await shop.sell([shop.sugar()], at: DateTime(2025, 3, 1, 12));
      await shop.sell([shop.tea()], at: DateTime(2025, 6, 1, 12));
      final archive = YearArchiveRepository(db());
      final from = DateTime(2025);
      final to = DateTime(2026);
      final now = DateTime(2026, 12, 1, 10);
      final facts = await archive.facts(from, to);
      Future<ArchiveRun> begin() => archive.begin(
            from: from,
            to: to,
            label: '2025',
            fileName: 'souqi-archive-2025.souqiarc',
            exported: facts,
            now: now,
          );
      final refusal = throwsA(
        isA<PairedDeviceException>()
            .having((e) => e.what, 'what', PairedRefusal.archive),
      );

      for (final role in const ['C']) {
        await setRole(db(), role, deviceNo: role == 'C' ? 1 : 0);
        await expectLater(begin(), refusal);
        expect(await shop.count('archive_runs'), 0);
      }

      await setRole(db(), 'S');
      await db().update(
        'counters',
        {'value': 2},
        where: 'name = ?',
        whereArgs: ['invoice_no'],
      );
      final run = await begin();
      final decimals = await archive.baseDecimals();

      // A run left half way on a device that then became a counter.
      for (final role in const ['C']) {
        await setRole(db(), role);
        await expectLater(
          archive.removeChunk(run, baseDecimals: decimals),
          refusal,
        );
        expect(await shop.count('invoices'), 2);
        expect(await shop.count('archived_days'), 0);
      }

      await setRole(db(), 'S');
      expect(await archive.removeChunk(run, baseDecimals: decimals), 2);
      expect(await shop.count('invoices'), 0);
    });

    test('restores no backup: refused on a client before anything is '
        'touched — and on the Hub ANOTHER shop\'s backup (1.4.3: the Hub '
        'restores its own, sync_restore_test.dart); a standalone device '
        'restores', () async {
      final root = await Directory.systemTemp.createTemp('souqi-client-test-');
      addTearDown(() async {
        try {
          await root.delete(recursive: true);
        } on FileSystemException {
          // Windows may still hold a handle for a moment.
        }
      });
      Future<({AppDatabase db, BackupService service})> phone(
        String name,
      ) async {
        final dir = Directory(p.join(root.path, name, 'databases'));
        await dir.create(recursive: true);
        return (
          db: await AppDatabase.open(
            factory: quickDatabaseFactory,
            path: p.join(dir.path, AppDatabase.fileName),
          ),
          service: BackupService(
            factory: databaseFactoryFfi,
            keys: InMemoryKeyStore(),
            workDir: () async => Directory(p.join(root.path, name, 'work')),
          ),
        );
      }

      final a = await phone('a');
      await insertProduct(a.db.db, name: 'From the backup');
      final created = await a.service.create(
        a.db.db,
        key: await newBackupKey('souq-2026', iterations: 1000),
        appVersion: '1.4.0',
        outPath: p.join(root.path, 'a.souqi'),
      );
      await a.db.close();

      var b = await phone('b');
      await insertProduct(b.db.db, name: 'Its own');
      Future<UnlockedBackup> unlocked() async => b.service.unlock(
            await b.service.inspect(created.path),
            'souq-2026',
          );
      Future<List<Object?>> names() async => [
            for (final row in await b.db.db.query('products', orderBy: 'id'))
              row['name'],
          ];

      for (final role in const ['H', 'C']) {
        await setRole(b.db.db, role, deviceNo: role == 'C' ? 1 : 0);
        var closed = false;
        await expectLater(
          b.service.restore(
            await unlocked(),
            live: b.db,
            closeLive: () async => closed = true,
          ),
          throwsA(
            role == 'H'
                // Phone a's data is no part of the shop phone b runs.
                ? isA<ForeignBackupException>()
                : isA<PairedDeviceException>()
                    .having((e) => e.what, 'what', PairedRefusal.restore),
          ),
        );
        expect(closed, isFalse, reason: 'the live database stays open ($role)');
        expect(await names(), ['Its own']);
      }

      await setRole(b.db.db, 'S');
      final restored = await b.service.restore(
        await unlocked(),
        live: b.db,
        closeLive: b.db.close,
      );
      b = (db: restored, service: b.service);
      expect(await names(), ['From the backup']);
      await restored.close();
    });
  });

  group('what the app does without being asked, on a client', () {
    test('a start reads what this device is, refreshes the local setting '
        'keys and changes nothing of the shop\'s — shifts, the ledger and '
        'the customers are all on (a client has its own shifts since '
        '1.4.1)', () async {
      // The shop uses shifts and deletes old invoices (the Hub's settings).
      final settings = SettingsRepository(db());
      await settings.setBool(SettingsKeys.shiftsEnabled, true);
      await settings.setInt(SettingsKeys.autoDeleteDays, 30);
      // A key a later version keeps on the device is not known yet.
      await db().delete(
        'local_setting_keys',
        where: 'key = ?',
        whereArgs: [SettingsKeys.outputMode],
      );
      await makeClient();
      final before = await hubState();
      final seq = await head();

      final start = await AppStart.load(
        shop.database,
        keys: InMemoryKeyStore(),
        platform: FakeLicensePlatform(),
      );

      expect(DeviceGate.isClient, isTrue);
      expect(DeviceGate.isPaired, isTrue);
      expect(DeviceGate.isHub, isFalse);
      expect(DeviceGate.deviceNo, 1);
      expect(start.license.status.canSell, isTrue);
      expect(featureOn(Feature.shifts), isTrue);
      expect(FeatureGate.isAvailable(Feature.shifts), isTrue);
      expect(featureOn(Feature.debt), isTrue);
      expect(featureOn(Feature.customers), isTrue);
      expect(
        await db().query(
          'local_setting_keys',
          where: 'key = ?',
          whereArgs: [SettingsKeys.outputMode],
        ),
        hasLength(1),
      );
      // Nothing of the shop's was written, nothing is in the outbox.
      expect(await hubState(), before);
      expect(await head(), seq);

      // The same shop on the main device: shifts are on there too.
      await setRole(db(), 'H');
      await AppStart.load(
        shop.database,
        keys: InMemoryKeyStore(),
        platform: FakeLicensePlatform(),
      );
      expect(DeviceGate.isHub, isTrue);
      expect(DeviceGate.isClient, isFalse);
      expect(featureOn(Feature.shifts), isTrue);

      DeviceGate.reset();
      expect(DeviceGate.role, DeviceRole.standalone);
      expect(DeviceGate.isPaired, isFalse);
      expect(DeviceGate.deviceNo, 0);
    });

    test('this device\'s own activation code names the shop differently '
        'than the main device does: the code is accepted, the app starts, '
        'and the name on the papers stays the shop\'s', () async {
      await SettingsRepository(db())
          .setString(SettingsKeys.shopName, 'The Shop');
      await makeClient();
      final before = await hubState();
      final seq = await head();

      final developer = await TestDeveloper.create();
      final keys = InMemoryKeyStore();
      final platform = FakeLicensePlatform();
      final clock = TestClock(DateTime.utc(2026, 12, 1, 9));
      LicenseService service() => testLicenseService(
            db: db(),
            keys: keys,
            platform: platform,
            clock: clock,
            developer: developer,
          );

      final first = service();
      await first.start();
      final result = await first.activate(await developer.license(
        device: platform.device,
        issuedAt: clock.now.subtract(const Duration(hours: 1)),
        shop: 'The Shop (counter 2)',
      ));
      expect(result.ok, isTrue, reason: '${result.error}');
      expect(first.status.isLicensed, isTrue);
      expect(await SettingsRepository(db()).getString(SettingsKeys.shopName),
          'The Shop');

      // The next start of the app, with the code it kept.
      clock.advance(const Duration(days: 1));
      final status = await service().start();
      expect(status.isLicensed, isTrue);
      expect(status.canSell, isTrue);
      expect(await SettingsRepository(db()).getString(SettingsKeys.shopName),
          'The Shop');
      // Nothing of the shop's was written; the outbox holds the audit line
      // of the activation and nothing else.
      expect(await hubState(), before);
      expect(await touchedSince(seq), {'audit_log'});
    });

    test('the start-up housekeeping deletes no invoice, stamps nothing and '
        'leaves a pending archive alone; the change log is still folded',
        () async {
      // Sold on the Hub long ago; the shop deletes after 30 days.
      await shop.sell([shop.sugar()], at: DateTime(2026, 1, 5, 12));
      await shop.sell([shop.tea()], at: DateTime(2026, 11, 25, 12));
      final settings = SettingsRepository(db());
      await settings.setInt(SettingsKeys.autoDeleteDays, 30);
      await db().insert('archive_runs', {
        'created_at': DateTime(2026, 12, 1).millisecondsSinceEpoch,
        'range_from': DateTime(2025).millisecondsSinceEpoch,
        'range_to': DateTime(2026, 2).millisecondsSinceEpoch,
        'label': '2025',
        'invoice_count': 1,
        'return_count': 0,
        'total_base_minor': 8000,
        'file_name': 'souqi-archive-2025.souqiarc',
      });
      await makeClient();
      final before = await hubState();
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(shop.database)],
      );
      addTearDown(container.dispose);
      final housekeeping = container.read(housekeepingProvider.notifier);
      final now = DateTime(2026, 12, 6, 9);

      expect(await housekeeping.applyRetentionDaily(now: now), 0);
      expect(await housekeeping.applyRetention(now: now), 0);
      expect(await housekeeping.continueArchive(), isNull);
      await housekeeping.compactChangeLog(now: now);
      await housekeeping.runOnAppStart();

      expect(await shop.count('invoices'), 2);
      expect(await settings.getInt(SettingsKeys.autoDeleteLastRunAt), 0);
      expect(container.read(retentionNoticeProvider), isNull);
      expect(await hubState(), before);

      // The same morning on a standalone device: the old invoice goes.
      await setRole(db(), 'S');
      await db().delete('archive_runs');
      expect(await housekeeping.applyRetentionDaily(now: now), 1);
      expect(await shop.count('invoices'), 1);
      expect(
        await settings.getInt(SettingsKeys.autoDeleteLastRunAt),
        now.millisecondsSinceEpoch,
      );
    });

    test('codes are parsed and nothing else: a client that only looks at '
        'the shop writes nothing', () async {
      await shop.loadCodes('1111222233334444');
      await shop.sell([shop.sugar()], customer: true, paid: 0);
      await makeClient();
      final before = await hubState();
      final seq = await head();

      // What the screens of a client read.
      await shop.debts.debtors(now: TestShop.saleTime);
      await shop.vouchers.stockOverview(now: TestShop.saleTime);
      await shop.customers.dueCounts(now: TestShop.saleTime, soonDays: 3);
      await shop.corrections.voidPlan(
        (await db().query('invoices')).single['id']! as int,
        now: TestShop.saleTime,
      );

      expect(await head(), seq);
      expect(await hubState(), before);
    });
  });
}
