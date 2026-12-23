import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/activity_repository.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/currency_repository.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/activity.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/expense.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';
import 'profit_test_kit.dart';

/// WHAT THE ACTIVITY LOG HOLDS (app 2.0.4): everything a person does in the
/// shop is a line — who, which device, when, what it was and what it is —
/// written in the transaction of the thing itself; and what the list, the
/// filters and the scope of a role make of it.
void main() {
  setUpAll(sqfliteFfiInit);

  late TestShop shop;
  late Database db;

  setUp(() async {
    shop = await TestShop.open();
    db = shop.db;
    await SettingsRepository(db).setString(SettingsKeys.setupDone, '1');
  });
  tearDown(() => shop.close());

  Future<List<AuditEntry>> lines([AuditAction? action]) async => [
        for (final entry in await AuditRepository(db).list())
          if (action == null || entry.action == action.db) entry,
      ];

  /// The lines [work] wrote, oldest first.
  Future<List<AuditEntry>> written(Future<void> Function() work) async {
    final before = {for (final entry in await lines()) entry.id};
    await work();
    return [
      for (final entry in await lines())
        if (!before.contains(entry.id)) entry,
    ]..sort((a, b) => a.id.compareTo(b.id));
  }

  Map<String, Object?> facts(AuditEntry entry) => entry.details;

  test('every action is in at least one type, so that no line is out of every '
      'filter', () {
    for (final action in AuditAction.values) {
      expect(
        ActivityKind.values.where((kind) => kind.actions.contains(action)),
        isNotEmpty,
        reason: action.name,
      );
    }
    expect(
      {for (final action in AuditAction.values) action.db},
      hasLength(AuditAction.values.length),
    );
  });

  group('what is written', () {
    test('a sale: one line, with its number, its total, whose it is', () async {
      late Invoice sale;
      final said = await written(() async {
        sale = await shop.sell([shop.sugar(qty: 2000), shop.tea()],
            customer: true, paid: 10000);
      });
      final line = said.singleWhere((e) => e.action == AuditAction.sale.db);
      expect(facts(line), {
        'invoice_no': sale.invoiceNo,
        'amount': 19000,
        'customer': 'Ahmad',
        'items': 2,
        'unpaid': 9000,
      });
      expect(line.customerId, shop.ahmad);
      expect(line.amountMinor, 19000);
      expect(line.entityId, sale.id);
      // Small rows: a sale of any size is one short line.
      final stored = (await db.query('audit_log',
              where: 'id = ?', whereArgs: [line.id]))
          .single['details']! as String;
      expect(stored.length, lessThan(200));
    });

    test('a sale that is not saved leaves no line', () async {
      final before = (await lines()).length;
      await db.execute('CREATE TRIGGER t_stop BEFORE INSERT ON invoice_items '
          "BEGIN SELECT RAISE(ABORT, 'no'); END");
      await expectLater(shop.sell([shop.sugar()]), throwsA(anything));
      expect(await lines(), hasLength(before));
    });

    test('a discount and a line under its cost say so beside the sale',
        () async {
      await ProfitScenario.setCost(shop, shop.teaId, 2500);
      final said = await written(() => shop.sell(
            [shop.sugar(qty: 2000), shop.tea(price: 2000)],
            discount: const Discount.percent(1000),
          ));
      expect([for (final e in said) e.action], [
        AuditAction.sale.db,
        AuditAction.saleDiscount.db,
        AuditAction.saleBelowCost.db,
      ]);
      expect(said[1].details['discount_bp'], 1000);
      expect(said[1].amountMinor, 1800);
      final below = said[2];
      expect(below.productId, shop.teaId);
      expect(below.productName, 'Tea');
      expect(below.details['cost'], 2500);
      expect(below.details['sold_for'], 1800);
      expect(below.amountMinor, -700);
    });

    test('a void and a return', () async {
      final one = await shop.sell([shop.sugar()], customer: true);
      final two = await shop.sell([shop.sugar(qty: 3000)]);
      final said = await written(() async {
        await shop.corrections.voidInvoice(one.id!, reason: 'wrong');
        await shop.corrections.saveReturn(returnOfLine(two, 0, 1000));
      });
      final voided =
          said.singleWhere((e) => e.action == AuditAction.invoiceVoid.db);
      expect(voided.details['reason'], 'wrong');
      expect(voided.amountMinor, 8000);
      expect(voided.customerId, shop.ahmad);
      final back =
          said.singleWhere((e) => e.action == AuditAction.invoiceReturn.db);
      expect(back.amountMinor, 8000);
    });

    test('a price: from, to, currency — from the form, from the sale page, at '
        'a level; nothing when nothing changed', () async {
      final products = ProductRepository(db);
      final sugar = (await products.getById(shop.sugarId))!;
      final said = await written(() async {
        await products.update(sugar.copyWith(priceMinor: 9000));
        await products.update((await products.getById(shop.sugarId))!);
        await products.updatePriceFromSale(
          shop.sugarId,
          priceMinor: 9500,
          currencyCode: 'SYP',
        );
        await PricingRepository(db).setLevelPrice(shop.sugarId, 2, 8500);
        await PricingRepository(db).setLevelPrice(shop.sugarId, 2, 8400);
        await PricingRepository(db).setLevelPrice(shop.sugarId, 2, null);
      });
      expect(
        [
          for (final e in said)
            (e.action, e.details['from'], e.details['to'], e.details['level']),
        ],
        [
          (AuditAction.priceChange.db, sugar.priceMinor, 9000, null),
          (AuditAction.priceChange.db, 9000, 9500, null),
          (AuditAction.priceChange.db, null, 8500, 2),
          (AuditAction.priceChange.db, 8500, 8400, 2),
          (AuditAction.priceChange.db, 8400, null, 2),
        ],
      );
      expect(said.first.productId, shop.sugarId);
      expect(said.first.productName, 'Sugar');
    });

    test('a cost, a name, a barcode, switched off and on, new, deleted',
        () async {
      final products = ProductRepository(db);
      final tea = (await products.getById(shop.teaId))!;
      late int made;
      final said = await written(() async {
        await products.setCost(shop.teaId, costMinor: 2600, currencyCode: 'SYP');
        await products.update((await products.getById(shop.teaId))!
            .copyWith(name: 'Black tea', barcode: () => '6221000000012'));
        await products.setActive(shop.teaId, false);
        await products.setActive(shop.teaId, true);
        made = await products.insert(tea.copyWith(
          id: null,
          name: 'Coffee',
          barcode: null,
        ));
        await products.delete(made);
      });
      final kinds = [for (final e in said) e.action];
      expect(kinds, [
        AuditAction.costChange.db,
        AuditAction.productEdit.db,
        AuditAction.productOff.db,
        AuditAction.productOn.db,
        AuditAction.productCreate.db,
        AuditAction.productDelete.db,
      ]);
      expect(said[0].details['to'], 2600);
      expect((said[1].details['changes']! as Map)['name'],
          ['Tea', 'Black tea']);
      expect((said[1].details['changes']! as Map)['barcode'],
          [null, '6221000000012']);
      expect(said.last.productName, 'Coffee', reason: 'what is gone keeps '
          'its name in the log');
    });

    test('a customer: new, the limit from and to, switched off', () async {
      late int sara;
      final said = await written(() async {
        sara = await shop.customers.insert(const Customer(name: 'Sara'));
        final row = (await shop.customers.getById(sara))!;
        await shop.customers.update(row.copyWith(creditLimitBaseMinor: () => 50000));
        await shop.customers.setActive(sara, false);
      });
      expect([for (final e in said) e.action], [
        AuditAction.customerCreate.db,
        AuditAction.customerEdit.db,
        AuditAction.customerOff.db,
      ]);
      expect((said[1].details['changes']! as Map)['credit_limit_base_minor'],
          [null, 50000]);
      expect({for (final e in said) e.customerId}, {sara});
    });

    test('debts: added, paid, corrected, taken back — each with its amount',
        () async {
      final said = await written(() async {
        await shop.debts
            .addManualDebt(customerId: shop.ahmad, amountBaseMinor: 20000);
        final paid = await shop.debts.recordPayment(
          customerId: shop.ahmad,
          amountMinor: 5000,
          currencyCode: 'SYP',
          currencyDecimals: 0,
          baseCode: 'SYP',
          baseDecimals: 0,
        );
        await shop.debts.addAdjustment(
          customerId: shop.ahmad,
          amountBaseMinor: 1000,
          increasesDebt: false,
          reason: 'an old mistake',
        );
        await shop.debts.reverse(paid.id, reason: 'twice');
      });
      expect([for (final e in said) e.action], [
        AuditAction.debtAdd.db,
        AuditAction.debtPayment.db,
        AuditAction.debtAdjustment.db,
        AuditAction.debtReversal.db,
      ]);
      expect([for (final e in said) e.amountMinor!.abs()],
          [20000, 5000, 1000, 5000]);
      expect({for (final e in said) e.customerId}, {shop.ahmad});
    });

    test('a shift: opened, cash out, closed with what was counted and what is '
        'missing', () async {
      final shifts = ShiftRepository(db);
      final said = await written(() async {
        final shift = await shifts.open(openingMinor: {'SYP': 1000});
        await shifts.close(
          shift.id,
          counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 400)],
        );
      });
      expect([for (final e in said) e.action],
          [AuditAction.shiftOpen.db, AuditAction.shiftClose.db]);
      expect(said.last.details['counted'], {'SYP': 400});
      expect(said.last.amountMinor, -600);
    });

    test('an expense, the exchange rate, a setting', () async {
      final expenses = ExpenseRepository(db);
      final rent = (await expenses.categories()).first;
      final said = await written(() async {
        final id = await expenses.add(ExpenseDraft(
          categoryId: rent.id!,
          amountMinor: 700,
          currencyCode: 'SYP',
          spentAt: DateTime(2026, 11, 5),
        ));
        await expenses.delete(id, categoryLabel: 'Rent');
        await CurrencyRepository(db, SettingsRepository(db))
            .updateRate('USD', const RateFraction(14000, 1));
        await SettingsRepository(db)
            .setString(SettingsKeys.shopName, 'Al-Baraka');
        await SettingsRepository(db)
            .setString(SettingsKeys.shopName, 'Al-Baraka');
      });
      expect([for (final e in said) e.action], [
        AuditAction.expenseAdd.db,
        AuditAction.expenseDelete.db,
        AuditAction.rateChange.db,
        AuditAction.settingChange.db,
      ]);
      expect(said.last.details['key'], SettingsKeys.shopName);
      expect(said.last.details['to'], 'Al-Baraka');
    });

    test('a count of the stock: from and to; goods written off', () async {
      final stock = StockRepository(db);
      await stock.switchOn();
      final place = (await stock.here())!.id;
      final said = await written(() async {
        await stock.count(
          productId: shop.sugarId,
          locationId: place,
          countedThousandths: 12000,
        );
        await stock.count(
          productId: shop.sugarId,
          locationId: place,
          countedThousandths: 9000,
          note: 'three were broken',
        );
      });
      expect([for (final e in said) e.action],
          [AuditAction.stockCount.db, AuditAction.stockCount.db]);
      expect(said.last.details['qty_from'], 12000);
      expect(said.last.details['qty_to'], 9000);
      expect(said.last.details['note'], 'three were broken');
      expect(said.last.productId, shop.sugarId);
    });

    test('A WRONG PIN is a line, without what was typed; a right one is none',
        () async {
      final pins = PinRepository(SettingsRepository(db));
      await pins.set('1234');
      final said = await written(() async {
        await pins.verify('9876');
        await pins.verify('1234');
      });
      expect(said.single.action, AuditAction.pinFailed.db);
      expect(said.single.details['attempts'], 1);
      for (final row in await db.query('audit_log')) {
        expect('$row', isNot(contains('9876')));
        expect('$row', isNot(contains('1234')));
      }
    });

    test('a wrong PIN of a user is about that user', () async {
      final users = UserRepository(db);
      await PinRepository(SettingsRepository(db)).set('1234');
      await users.createPrimaryOwner(name: 'Tarek');
      final cashier = await users.createUser(
        name: 'Sami',
        roleId: (await users.roles())
            .firstWhere((r) => r.presetKey == RolePreset.cashier)
            .id!,
        pin: '5678',
      );
      final said = await written(() => users.verifyPin(cashier.id!, '0001'));
      expect(said.single.action, AuditAction.pinFailed.db);
      expect(said.single.entityId, cashier.id);
      expect(said.single.details['user'], 'Sami');
      final page = await ActivityRepository(db)
          .page(ActivityFilter(userId: cashier.id));
      expect([for (final e in page.entries) e.id], [said.single.id]);
    });
  });

  group('the list', () {
    late ActivityRepository log;
    setUp(() => log = ActivityRepository(db));

    /// Plants [count] lines, one a minute.
    Future<void> plant(int count, {int from = 0}) => db.transaction((txn) async {
          for (var i = from; i < from + count; i++) {
            await txn.insert('audit_log', {
              'created_at': 1000000 + i * 60000,
              'action': i.isEven ? AuditAction.sale.db : AuditAction.cashIn.db,
              'amount_minor': i * 100,
              'search': '#$i line ',
            });
          }
        });

    Future<List<int?>> amounts(ActivityFilter filter) async => [
          for (final entry in (await log.page(filter)).entries)
            entry.amountMinor,
        ];

    test('newest first, page by page: every line once, also with many of the '
        'same moment', () async {
      await db.transaction((txn) async {
        for (var i = 0; i < 205; i++) {
          await txn.insert('audit_log', {
            'created_at': 5000 + i ~/ 70,
            'action': AuditAction.cashIn.db,
            'amount_minor': i,
          });
        }
      });
      final seen = <int>[];
      ActivityCursor? after;
      const filter = ActivityFilter(kind: ActivityKind.cash);
      var pages = 0;
      do {
        final page = await log.page(filter, after: after);
        seen.addAll([for (final e in page.entries) e.amountMinor!]);
        after = page.next;
        pages++;
      } while (after != null);
      expect(seen, [for (var i = 204; i >= 0; i--) i]);
      expect(pages, 4);
    });

    test('a line that arrives late, from another device, stands where it '
        'belongs', () async {
      await plant(10);
      await db.insert('audit_log', {
        'created_at': 1000000 + 4 * 60000 + 1,
        'action': AuditAction.cashIn.db,
        'amount_minor': 77,
      });
      expect(
        await amounts(const ActivityFilter(kind: ActivityKind.cash)),
        [900, 700, 500, 77, 300, 100],
      );
    });

    test('by type, amount (without its sign), date — and all of them together',
        () async {
      await plant(10);
      await db.insert('audit_log', {
        'created_at': 2000000,
        'action': AuditAction.shiftClose.db,
        'amount_minor': -650,
      });
      expect(await amounts(const ActivityFilter(minAmount: 600, maxAmount: 700)),
          [-650, 700, 600]);
      expect(
        await amounts(const ActivityFilter(
            minAmount: 600, maxAmount: 700, kind: ActivityKind.sales)),
        [600],
      );
      final from = DateTime.fromMillisecondsSinceEpoch(1000000 + 3 * 60000);
      expect(
        await amounts(ActivityFilter(
          from: from,
          to: from.add(const Duration(minutes: 2)),
        )),
        [400, 300],
      );
    });

    test('by product: its own lines and the documents it is in; by customer; '
        'by both', () async {
      final both =
          await shop.sell([shop.sugar(), shop.tea()], customer: true);
      final tea = await shop.sell([shop.tea()]);
      await shop.corrections.voidInvoice(tea.id!, reason: 'x');
      await ProductRepository(db)
          .setCost(shop.teaId, costMinor: 10, currencyCode: 'SYP');
      Future<List<(String, int?)>> of(ActivityFilter filter) async => [
            for (final e in (await log.page(filter)).entries)
              (e.action, e.entityId),
          ];
      expect(await of(ActivityFilter(productId: shop.teaId)), unorderedEquals([
        (AuditAction.costChange.db, shop.teaId),
        (AuditAction.invoiceVoid.db, tea.id),
        (AuditAction.sale.db, tea.id),
        (AuditAction.sale.db, both.id),
      ]));
      expect(
        await of(ActivityFilter(
            productId: shop.teaId, customerId: shop.ahmad)),
        [(AuditAction.sale.db, both.id)],
      );
      expect(
        await of(ActivityFilter(
            customerId: shop.ahmad, kind: ActivityKind.sales)),
        [(AuditAction.sale.db, both.id)],
      );
    });

    test('the search: a customer in any spelling, a reason, the number of a '
        'document — 1 is not 10 —, the word for the action, who did it',
        () async {
      await PinRepository(SettingsRepository(db)).set('1234');
      await UserRepository(db).createPrimaryOwner(name: 'Tarek');
      final owner = (await UserRepository(db).users()).single;
      for (var i = 0; i < 10; i++) {
        await shop.sell([shop.sugar()], customer: i == 3);
      }
      await SyncRepository(db).setCurrentUser(owner.id);
      final last = await shop.sell([shop.tea()]);
      await shop.corrections.voidInvoice(last.id!, reason: 'wrong price');
      await SyncRepository(db).setCurrentUser(null);

      Future<List<(String, Object?)>> found(String text) async => [
            for (final e in (await log.page(
              ActivityFilter(text: text),
              labels: {AuditAction.invoiceVoid.db: 'Invoice voided'},
            ))
                .entries)
              (e.action, e.details['invoice_no'] ?? e.details['customer']),
          ];
      expect(
        [for (final e in await found('AHMAD')) if (e.$1 == 'SALE') e.$2],
        [4],
      );
      expect(await found('wrong pr'), [(AuditAction.invoiceVoid.db, 11)]);
      expect(
        [for (final e in await found('1')) if (e.$1 == 'SALE') e.$2],
        [1],
      );
      expect(
        [for (final e in await found('#10')) if (e.$1 == 'SALE') e.$2],
        [10],
      );
      expect(await found('voided'), [(AuditAction.invoiceVoid.db, 11)]);
      expect(await found('tarek void'), [(AuditAction.invoiceVoid.db, 11)]);
      expect(await found("100%' OR 1=1"), isEmpty);
      // A short number in a name is a word of its own.
      await AuditRepository(db).log(
        AuditAction.customerCreate,
        details: {'customer': 'Counter 77'},
      );
      expect(await found('counter 77'), hasLength(1));
      expect(await found('counter 7'), isEmpty);
    });

    test('a list that is no longer wanted stops at the next step', () async {
      await plant(5);
      final page = await log.page(ActivityFilter.none, cancelled: () => true);
      expect(page.entries, isEmpty);
      expect(page.next, isNull);
    });

    test('all of it, for a file: up to a limit, and it says when there was '
        'more', () async {
      final base = (await log.all(ActivityFilter.none, max: 5000)).entries;
      await plant(1200);
      final some = await log.all(ActivityFilter.none, max: 700);
      expect(some.entries, hasLength(700));
      expect(some.more, isTrue);
      final all = await log.all(ActivityFilter.none, max: 5000);
      expect(all.entries, hasLength(1200 + base.length));
      expect(all.more, isFalse);
    });

    test('SCOPE: one device, one user, own lines — never more than that; a '
        'user nobody knows shows nothing', () async {
      final users = UserRepository(db);
      await PinRepository(SettingsRepository(db)).set('1234');
      await users.createPrimaryOwner(name: 'Tarek');
      final cashier = await users.createUser(
        name: 'Sami',
        roleId: (await users.roles())
            .firstWhere((r) => r.presetKey == RolePreset.cashier)
            .id!,
        pin: '5678',
      );
      await SyncRepository(db).setCurrentUser(cashier.id);
      await shop.sell([shop.tea()]);
      await SyncRepository(db).setCurrentUser(null);
      await db.update('local_state', {'paused': 1});
      await db.insert('audit_log', {
        'created_at': 1,
        'action': AuditAction.cashIn.db,
        'uuid': SyncSchema.uuidFromText('0192f0c1-0000-7000-8000-000000000001'),
        'device_id': '2',
        'row_version': 1,
        'updated_at': 1,
      });
      await db.update('local_state', {'paused': 0});

      Future<Set<String>> read(ActivityReach reach,
              [ActivityFilter filter = ActivityFilter.none]) async =>
          {
            for (final e in (await log.page(filter, reach: reach)).entries)
              e.action,
          };
      final everything = await log.reach(ActivityScope.all);
      expect(everything, (userId: null, deviceNo: null));

      final two = await log.reach(ActivityScope.device(2));
      expect(await read(two), {AuditAction.cashIn.db});
      expect(await read(two, const ActivityFilter(deviceNo: 0)), isEmpty,
          reason: 'a filter never opens more than the scope');

      final his = await log.reach(await log.scopeOfUser(cashier.id!));
      expect(await read(his), {AuditAction.sale.db});
      final own = await log.reach(ActivityScope.own, reader: cashier.id);
      expect(own, his);

      for (final nobody in [
        null,
        ActivityScope.user('0192f0c1000070008000000000000009'),
        ActivityScope.own,
      ]) {
        expect(await read(await log.reach(nobody)), isEmpty,
            reason: '${nobody?.wire}');
      }
    });
  });

  test('the facts are plain JSON a cloud can read later', () async {
    await shop.sell([shop.sugar()], customer: true);
    for (final row in await db.query('audit_log')) {
      expect(SyncSchema.isUuid(row['uuid']), isTrue);
      expect(row['device_id'], isNotNull);
      final details = row['details'] as String?;
      if (details != null) expect(jsonDecode(details), isA<Map<Object?, Object?>>());
    }
  });
}
