import 'package:souqi/core/format/series_number.dart';
import 'package:souqi/data/repositories/counter_repository.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/expense.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';
import 'profit_test_kit.dart';

/// ONE DATABASE THAT HOLDS THE WORK OF SEVERAL DEVICES — what the main
/// device's database looks like once the others have uploaded.
///
/// HOW A FOREIGN DEVICE'S ROWS ARE PLANTED: nothing is written by hand. For
/// the time of [as] the database IS that device — `local_state.device_no`
/// is its number and the four document counters stand in its own block
/// (`device × 10⁹ + n`, exactly what `ShopCopy.prepare` gives a device that
/// joins) — and the app's own repositories do the selling, returning,
/// voiding, paying, spending and the shifts. So every stamp the reports
/// tell a device by (`device_id`, `opened_device_id`, the document numbers,
/// `shift_id`) is the one the real code writes on that device.
class DeviceStage {
  DeviceStage(this.db);

  final Database db;

  static const _counters = [
    CounterRepository.invoiceNo,
    CounterRepository.receiptNo,
    CounterRepository.returnNo,
    CounterRepository.shiftNo,
  ];

  /// Where each device's counters stand between two visits.
  final Map<int, Map<String, int>> _kept = {};

  Future<Map<String, int>> _read() async => {
        for (final row in await db.query('counters'))
          row['name']! as String: row['value']! as int,
      };

  Future<void> _write(Map<String, int> values) async {
    for (final name in _counters) {
      final value = values[name];
      if (value == null) continue;
      final updated = await db.update(
        'counters',
        {'value': value},
        where: 'name = ?',
        whereArgs: [name],
      );
      if (updated == 0) {
        await db.insert('counters', {'name': name, 'value': value});
      }
    }
  }

  /// Runs [work] as device [deviceNo], then puts the database back to being
  /// the main device (0).
  Future<T> as<T>(int deviceNo, Future<T> Function() work) async {
    final main = await _read();
    _kept[0] = {
      for (final name in _counters) name: main[name] ?? 0,
    };
    await db.update('local_state', {'device_no': deviceNo}, where: 'id = 1');
    await _write(
      _kept[deviceNo] ??
          {for (final name in _counters) name: deviceNo * deviceNumberSpan},
    );
    try {
      return await work();
    } finally {
      final now = await _read();
      _kept[deviceNo] = {
        for (final name in _counters) name: now[name] ?? 0,
      };
      await db.update('local_state', {'device_no': 0}, where: 'id = 1');
      await _write(_kept[0]!);
    }
  }
}

/// A DAY OF A SHOP WITH THREE DEVICES, small enough to work out by hand.
/// Every amount is in pounds (the base currency, no decimals); sugar costs
/// 6,000 a kilo, tea 2,500.
///
/// WEDNESDAY 25 NOVEMBER 2026
///
/// | device   | what                                         | sales  | cost   |
/// |----------|----------------------------------------------|--------|--------|
/// | 0 main   | 10:00 2 kg sugar, cash                       | 16,000 | 12,000 |
/// |          | 11:00 tea to Ahmad, all on his account       |  3,000 |  2,500 |
/// |          | 12:00 expense 1,000 FROM THE DRAWER          |        |        |
/// | 1 "B"    | 10:30 1 kg sugar, cash                       |  8,000 |  6,000 |
/// |          | 11:30 2 tea, cash — VOIDED at 11:45          |    (0) |        |
/// |          | 12:30 2 kg sugar, cash                       | 16,000 | 12,000 |
/// |          | 13:00 return of 1 kg of it, cash             | −8,000 | −6,000 |
/// |          | 14:00 Ahmad pays 2,000 in cash               |        |        |
/// |          | 15:00 expense 500 (not from the drawer)      |        |        |
/// | 2 "C"    | 16:00 tea, cash                              |  3,000 |  2,500 |
/// |          | 17:00 1 kg sugar to Ahmad, 1,000 paid        |  8,000 |  6,000 |
///
/// |                 | main   | B      | C      | SHOP   |
/// |-----------------|--------|--------|--------|--------|
/// | invoices        |      2 |      2 |      2 |      6 |
/// | sales           | 19,000 | 24,000 | 11,000 | 54,000 |
/// | returns         |      0 |  8,000 |      0 |  8,000 |
/// | net sales       | 19,000 | 16,000 | 11,000 | 46,000 |
/// | cost of goods   | 14,500 | 12,000 |  8,500 | 35,000 |
/// | gross profit    |  4,500 |  4,000 |  2,500 | 11,000 |
/// | expenses        |  1,000 |    500 |      0 |  1,500 |
/// | cash sales      | 16,000 | 24,000 |  4,000 | 44,000 |
/// | cash refunds    |      0 |  8,000 |      0 |  8,000 |
/// | drawer expenses |  1,000 |      0 |      0 |  1,000 |
/// | cash payments   |      0 |  2,000 |      0 |  2,000 |
/// | EXPECTED CASH   | 15,000 | 18,000 |  4,000 | 37,000 |
/// | new debt        |  3,000 |      0 |  7,000 | 10,000 |
/// | collected       |      0 |  2,000 |      0 |  2,000 |
/// | counted (shift) | 15,000 | 17,500 |  4,200 |        |
/// | over / short    |      0 |   −500 |   +200 |   −300 |
///
/// Each device's sales are made inside its own shift (main 08:00–20:00,
/// B 09:00–21:00, C 09:30–19:00).
///
/// THE DAY BEFORE (24 November): B sold 1 kg sugar (8,000, cash) and one
/// card (5,000) at 12:00; Salma took a manual debt of 4,000 on the main
/// device and Rami one of 1,500 on C. So Ahmad owes 8,000 and has entries
/// from all three devices, Salma only from the main device, Rami only
/// from C.
class ThreeDeviceShop {
  ThreeDeviceShop._(this.shop, this.stage);

  final TestShop shop;
  final DeviceStage stage;

  Database get db => shop.db;

  static final day = DateTime(2026, 11, 25);
  static final nextDay = DateTime(2026, 11, 26);
  static final dayBefore = DateTime(2026, 11, 24);

  static const main = 0;
  static const b = 1;
  static const c = 2;
  static const devices = [main, b, c];

  late final int salma;
  late final int rami;
  late final Invoice mainCash;
  late final Invoice mainCredit;
  late final Invoice bCash;
  late final Invoice bVoided;
  late final Invoice bReturnedFrom;
  late final InvoiceReturn bReturn;
  late final Invoice cCash;
  late final Invoice cCredit;
  late final Invoice bDayBefore;
  late final Invoice bCard;
  final Map<int, int> shiftIds = {};

  static DateTime at(int hour, [int minute = 0]) =>
      DateTime(2026, 11, 25, hour, minute);

  Future<Shift> _open(DateTime at) =>
      ShiftRepository(db, clock: () => at).open();

  Future<void> _close(int deviceNo, DateTime at, int counted) async {
    await ShiftRepository(db, clock: () => at).close(
      shiftIds[deviceNo]!,
      counts: [ShiftCount(currencyCode: 'SYP', countedMinor: counted)],
    );
  }

  Future<int> _spend(int amount, DateTime at, {bool fromDrawer = false}) async {
    final expenses = ExpenseRepository(db);
    final rent = (await expenses.categories()).first;
    return expenses.add(
      ExpenseDraft(
        categoryId: rent.id!,
        amountMinor: amount,
        currencyCode: 'SYP',
        spentAt: at,
        fromDrawer: fromDrawer,
      ),
    );
  }

  static Future<ThreeDeviceShop> seed() async {
    final shop = await TestShop.open();
    final world = ThreeDeviceShop._(shop, DeviceStage(shop.db));
    await world._seed();
    return world;
  }

  Future<void> _seed() async {
    await ProfitScenario.setCost(shop, shop.sugarId, 6000);
    await ProfitScenario.setCost(shop, shop.teaId, 2500);
    salma = await shop.customers.insert(const Customer(name: 'Salma'));
    rami = await shop.customers.insert(const Customer(name: 'Rami'));

    // ---- The day before ----------------------------------------------------
    await shop.loadCodes('CARD-1111\nCARD-2222');
    await shop.debts.addManualDebt(
      customerId: salma,
      amountBaseMinor: 4000,
      at: DateTime(2026, 11, 24, 9),
    );
    await stage.as(b, () async {
      bDayBefore = await shop.sell(
        [shop.sugar()],
        at: DateTime(2026, 11, 24, 12),
      );
      bCard = await shop.sell([shop.card()], at: DateTime(2026, 11, 24, 12));
    });
    await stage.as(c, () async {
      await shop.debts.addManualDebt(
        customerId: rami,
        amountBaseMinor: 1500,
        at: DateTime(2026, 11, 24, 13),
      );
    });

    // ---- The day: every device opens its shift -----------------------------
    shiftIds[main] = (await _open(at(8))).id;
    await stage.as(b, () async => shiftIds[b] = (await _open(at(9))).id);
    await stage.as(c, () async => shiftIds[c] = (await _open(at(9, 30))).id);

    // ---- …and works, in the order of the clock -----------------------------
    mainCash = await shop.sell([shop.sugar(qty: 2000)], at: at(10));
    await stage.as(b, () async {
      bCash = await shop.sell([shop.sugar()], at: at(10, 30));
    });
    mainCredit = await shop.sell(
      [shop.tea()],
      customer: true,
      paid: 0,
      at: at(11),
    );
    await stage.as(b, () async {
      bVoided = await shop.sell([shop.tea(qty: 2000)], at: at(11, 30));
      await shop.corrections.voidInvoice(
        bVoided.id!,
        reason: 'wrong item',
        now: at(11, 45),
      );
    });
    await _spend(1000, at(12), fromDrawer: true);
    await stage.as(b, () async {
      bReturnedFrom = await shop.sell([shop.sugar(qty: 2000)], at: at(12, 30));
      bReturn = await shop.corrections.saveReturn(
        returnOfLine(bReturnedFrom, 0, 1000),
        now: at(13),
      );
      await shop.debts.recordPayment(
        customerId: shop.ahmad,
        amountMinor: 2000,
        currencyCode: 'SYP',
        currencyDecimals: 0,
        baseCode: 'SYP',
        baseDecimals: 0,
        at: at(14),
      );
      await _spend(500, at(15));
    });
    await stage.as(c, () async {
      cCash = await shop.sell([shop.tea()], at: at(16));
      cCredit = await shop.sell(
        [shop.sugar()],
        customer: true,
        paid: 1000,
        at: at(17),
      );
    });

    // ---- …and counts its drawer --------------------------------------------
    await stage.as(c, () => _close(c, at(19), 4200));
    await _close(main, at(20), 15000);
    await stage.as(b, () => _close(b, at(21), 17500));
  }

  Future<void> close() => shop.close();
}
