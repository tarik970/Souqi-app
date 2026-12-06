import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_report_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// SALES, RETURNS, DISCOUNTS, VOIDS AND OVER/SHORT PER USER (app 1.3.0),
/// against rows written by hand: who did what is what the database stamped
/// when the row was written — never who is signed in when the report is
/// read.
void main() {
  sqfliteFfiInit();

  late AppDatabase appDb;
  late Database db;
  late UserReportRepository reports;
  late SyncRepository sync;
  late AppUser owner;
  late AppUser cashier;

  // The period: December 2026. One row on each side of each edge.
  final from = DateTime(2026, 12);
  final to = DateTime(2027);
  final inside = DateTime(2026, 12, 10, 11);
  final firstMoment = from;
  final lastMoment = to.subtract(const Duration(milliseconds: 1));
  final before = from.subtract(const Duration(milliseconds: 1));
  final after = to;

  var invoiceNo = 0;
  var returnNo = 0;

  setUp(() async {
    appDb = await openTestDb();
    db = appDb.db;
    reports = UserReportRepository(db);
    sync = SyncRepository(db);
    invoiceNo = 0;
    returnNo = 0;
  });

  tearDown(() => appDb.close());

  Future<void> makeUsers() async {
    final users = UserRepository(db);
    await PinRepository(SettingsRepository(db)).set('1234');
    owner = await users.createPrimaryOwner(name: 'Tarek');
    final role =
        (await users.roles()).firstWhere((r) => r.presetKey == 'CASHIER');
    cashier = await users.createUser(name: 'Sami', roleId: role.id!, pin: '5678');
  }

  /// A sale by whoever [by] is (null = nobody signed in).
  Future<int> sale(
    AppUser? by, {
    required DateTime at,
    int subtotal = 1000,
    int discount = 0,
    String currency = 'SYP',
    int rateNum = 1,
    int? totalBase,
  }) async {
    await sync.setCurrentUser(by?.id);
    return insertInvoice(
      db,
      invoiceNo: ++invoiceNo,
      createdAt: at,
      subtotalMinor: subtotal,
      discountMinor: discount,
      currency: currency,
      rateNum: rateNum,
      totalBaseMinor: totalBase,
    );
  }

  Future<void> voidInvoice(AppUser? by, int id, DateTime at) async {
    await sync.setCurrentUser(by?.id);
    await db.update(
      'invoices',
      {'voided_at': at.toUtc().millisecondsSinceEpoch, 'void_reason': 'test'},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> giveBack(
    AppUser? by,
    int invoiceId, {
    required DateTime at,
    required int refund,
  }) async {
    await sync.setCurrentUser(by?.id);
    final invoice =
        (await db.query('invoices', where: 'id = ?', whereArgs: [invoiceId]))
            .single;
    await db.insert('invoice_returns', {
      'return_no': ++returnNo,
      'invoice_id': invoiceId,
      'invoice_no': invoice['invoice_no'],
      'created_at': at.toUtc().millisecondsSinceEpoch,
      'currency_code': 'SYP',
      'base_currency_code': 'SYP',
      'rate_num': 1,
      'rate_den': 1,
      'refund_minor': refund,
      'refund_base_minor': refund,
      'refund_method': 'CASH',
      'cash_minor': refund,
    });
  }

  Future<UserReport> december({bool withShifts = false}) => reports.report(
        from: from,
        to: to,
        baseDecimals: 0,
        withShifts: withShifts,
      );

  UserFigures of(UserReport report, AppUser? user) =>
      report.rows.singleWhere((r) => r.userId == user?.id);

  test('a shop without users has none: nothing to tell apart', () async {
    expect(await reports.shopHasUsers(), isFalse);
    await sale(null, at: inside);
    // Asked anyway: everything is on the one line without a user.
    final report = await december();
    expect(report.rows, hasLength(1));
    expect(report.rows.single.userId, isNull);
    expect(report.rows.single.userName, isNull);
    expect(report.rows.single.invoiceCount, 1);
    expect(report.rows.single.salesBaseMinor, 1000);
  });

  test('an empty period: no line, also when the shop has users', () async {
    await makeUsers();
    expect(await reports.shopHasUsers(), isTrue);
    final report = await december();
    expect(report.isEmpty, isTrue);
    expect(report.rows, isEmpty);
    expect(report.withShifts, isFalse);
  });

  test('sales and discounts per user, the line without a user last',
      () async {
    // Before the shop had users.
    await sale(null, at: inside, subtotal: 700);
    await makeUsers();
    // Tarek: 3 sales, one with a discount, one in dollars.
    await sale(owner, at: inside, subtotal: 5000);
    await sale(owner, at: inside, subtotal: 2000, discount: 250);
    // 2 USD at 13,000 SYP: the stored base total is what counts.
    await db.update('currencies', {'rate_num': 13000, 'rate_den': 1},
        where: 'code = ?', whereArgs: ['USD']);
    await sale(
      owner,
      at: inside,
      subtotal: 200,
      discount: 100,
      currency: 'USD',
      rateNum: 13000,
      totalBase: 13000,
    );
    // Sami: 2 sales, both discounted.
    await sale(cashier, at: inside, subtotal: 1000, discount: 100);
    await sale(cashier, at: inside, subtotal: 3000, discount: 500);

    final report = await december();
    expect(report.rows.map((r) => r.userName), ['Tarek', 'Sami', null]);

    final tarek = of(report, owner);
    expect(tarek.invoiceCount, 3);
    expect(tarek.salesBaseMinor, 5000 + 1750 + 13000);
    expect(tarek.discountCount, 2);
    // 250 SYP, and 1.00 USD (two decimals) at 13,000 = 13,000 SYP.
    expect(tarek.discountBaseMinor, 250 + 13000);
    expect(tarek.returnCount, 0);
    expect(tarek.voidCount, 0);

    final sami = of(report, cashier);
    expect(sami.invoiceCount, 2);
    expect(sami.salesBaseMinor, 900 + 2500);
    expect(sami.discountCount, 2);
    expect(sami.discountBaseMinor, 600);

    final nobody = of(report, null);
    expect(nobody.invoiceCount, 1);
    expect(nobody.salesBaseMinor, 700);
    expect(nobody.discountCount, 0);

    // Who is signed in when the report is read changes nothing.
    await sync.setCurrentUser(cashier.id);
    final again = await december();
    expect(of(again, owner).salesBaseMinor, tarek.salesBaseMinor);
    expect(of(again, cashier).salesBaseMinor, sami.salesBaseMinor);

    // The whole of it is what the statistics count for the period.
    final total = (await db.rawQuery(
      'SELECT SUM(total_base_minor) AS t FROM invoices WHERE voided_at IS NULL',
    ))
        .single['t'];
    expect(
      report.rows.fold<int>(0, (sum, r) => sum + r.salesBaseMinor),
      total,
    );
  });

  test('the edges of the period: the first moment is in, the end is not',
      () async {
    await makeUsers();
    await sale(cashier, at: before, subtotal: 11);
    await sale(cashier, at: firstMoment, subtotal: 100);
    await sale(cashier, at: lastMoment, subtotal: 20);
    await sale(cashier, at: after, subtotal: 3000);
    final sami = of(await december(), cashier);
    expect(sami.invoiceCount, 2);
    expect(sami.salesBaseMinor, 120);

    // The month before has the one sale before the edge, and only it.
    final november = await reports.report(
      from: DateTime(2026, 11),
      to: from,
      baseDecimals: 0,
    );
    expect(of(november, cashier).salesBaseMinor, 11);
  });

  test('a void is the voider\'s, on the day of the void — and no longer a '
      'sale of anybody', () async {
    await makeUsers();
    final kept = await sale(cashier, at: inside, subtotal: 1000);
    final voided = await sale(cashier, at: inside, subtotal: 4000, discount: 400);
    // A sale of November, voided in December by the owner.
    final old = await sale(cashier, at: DateTime(2026, 11, 20), subtotal: 900);
    // A sale of December, voided in January: not a void of December.
    final lateVoid = await sale(cashier, at: inside, subtotal: 50);
    await voidInvoice(owner, voided, inside);
    await voidInvoice(owner, old, inside);
    await voidInvoice(cashier, lateVoid, DateTime(2027, 1, 2));
    expect(kept, isPositive);

    final report = await december();
    final sami = of(report, cashier);
    // Only the invoice that still counts; a voided one carries no discount.
    expect(sami.invoiceCount, 1);
    expect(sami.salesBaseMinor, 1000);
    expect(sami.discountCount, 0);
    expect(sami.discountBaseMinor, 0);
    expect(sami.voidCount, 0);

    final tarek = of(report, owner);
    expect(tarek.invoiceCount, 0);
    expect(tarek.salesBaseMinor, 0);
    expect(tarek.voidCount, 2);
    expect(tarek.voidsBaseMinor, 3600 + 900);
    // The owner sold nothing and is still listed: a void is somebody's.
    expect(report.rows.map((r) => r.userName), ['Sami', 'Tarek']);

    // January: the late void is Sami's.
    final january = await reports.report(
      from: to,
      to: DateTime(2027, 2),
      baseDecimals: 0,
    );
    expect(of(january, cashier).voidCount, 1);
    expect(of(january, cashier).voidsBaseMinor, 50);
    expect(of(january, cashier).invoiceCount, 0);
  });

  test('a return is whose made it, on the day of the return', () async {
    await makeUsers();
    final soldByOwner = await sale(owner, at: inside, subtotal: 8000);
    final soldInNovember =
        await sale(owner, at: DateTime(2026, 11, 3), subtotal: 2000);
    await giveBack(cashier, soldByOwner, at: inside, refund: 3000);
    await giveBack(cashier, soldInNovember, at: lastMoment, refund: 500);
    await giveBack(owner, soldByOwner, at: after, refund: 100);
    // A return nobody signed.
    await giveBack(null, soldByOwner, at: inside, refund: 40);

    final report = await december();
    final sami = of(report, cashier);
    expect(sami.returnCount, 2);
    expect(sami.returnsBaseMinor, 3500);
    expect(sami.invoiceCount, 0);

    final tarek = of(report, owner);
    // The sale stays the seller's, in full: returns are their own figure.
    expect(tarek.invoiceCount, 1);
    expect(tarek.salesBaseMinor, 8000);
    expect(tarek.returnCount, 0);

    expect(of(report, null).returnCount, 1);
    expect(of(report, null).returnsBaseMinor, 40);
    expect(report.rows.map((r) => r.userName), ['Tarek', 'Sami', null]);
  });

  test('a removed user keeps what they did, under their name', () async {
    await makeUsers();
    await sale(cashier, at: inside, subtotal: 1500);
    await sync.setCurrentUser(owner.id);
    await UserRepository(db).remove(cashier.id!);
    expect(await reports.shopHasUsers(), isTrue);
    final sami = of(await december(), cashier);
    expect(sami.userName, 'Sami');
    expect(sami.salesBaseMinor, 1500);
  });

  test('over / short: the shifts closed in the period, per user — only when '
      'asked for', () async {
    await makeUsers();
    var now = inside;
    final shifts = ShiftRepository(db, clock: () => now);

    // Sami: opens with 5,000, sells 1,000, counts 5,900 — 100 short.
    await sync.setCurrentUser(cashier.id);
    final first = await shifts.open(openingMinor: {'SYP': 5000});
    await sale(cashier, at: inside, subtotal: 1000);
    await shifts.close(
      first.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 5900)],
    );
    // Sami again: 300 over.
    final second = await shifts.open(openingMinor: {'SYP': 1000});
    await shifts.close(
      second.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 1300)],
    );
    // Tarek: to the last note.
    await sync.setCurrentUser(owner.id);
    final exact = await shifts.open(openingMinor: {'SYP': 2000});
    await shifts.close(
      exact.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 2000)],
    );
    // Tarek, closed in January: not December's.
    final later = await shifts.open(openingMinor: {'SYP': 2000});
    now = DateTime(2027, 1, 2, 9);
    await shifts.close(
      later.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 1000)],
    );

    final without = await december();
    expect(without.withShifts, isFalse);
    expect(of(without, cashier).shiftCount, 0);
    expect(of(without, cashier).shortBaseMinor, 0);
    // Tarek sold nothing in December: without the shifts he has no line.
    expect(without.rows.where((r) => r.userId == owner.id), isEmpty);

    final report = await december(withShifts: true);
    expect(report.withShifts, isTrue);
    final sami = of(report, cashier);
    expect(sami.shiftCount, 2);
    expect(sami.shortBaseMinor, -100);
    expect(sami.overBaseMinor, 300);
    expect(sami.overShortBaseMinor, 200);
    expect(sami.invoiceCount, 1);

    final tarek = of(report, owner);
    expect(tarek.shiftCount, 1);
    expect(tarek.overBaseMinor, 0);
    expect(tarek.shortBaseMinor, 0);
    expect(tarek.isEmpty, isFalse);

    final january = await reports.report(
      from: to,
      to: DateTime(2027, 2),
      baseDecimals: 0,
      withShifts: true,
    );
    expect(of(january, owner).shiftCount, 1);
    expect(of(january, owner).shortBaseMinor, -1000);
  });

  test('the audit log says who: each line carries the user who was signed '
      'in, and can be narrowed to one', () async {
    final audit = AuditRepository(db);
    // Before users: nobody.
    await audit.log(AuditAction.backupCreate, at: inside);
    await makeUsers();
    await sync.setCurrentUser(owner.id);
    await audit.log(AuditAction.invoiceVoid,
        details: {'invoice_no': 7}, at: inside);
    await sync.setCurrentUser(cashier.id);
    await audit.log(AuditAction.codeReveal, at: inside);
    await audit.log(AuditAction.invoiceReprint, at: after);

    final all = await audit.list();
    // Newest first. (The lines the two users were made with are nobody's:
    // nobody was signed in yet.)
    expect(all.first.action, AuditAction.invoiceReprint.db);
    expect(all.first.userId, cashier.id);
    expect(all.first.userName, 'Sami');
    final voided =
        all.singleWhere((e) => e.action == AuditAction.invoiceVoid.db);
    expect(voided.userName, 'Tarek');
    expect(voided.details['invoice_no'], 7);
    final backup =
        all.singleWhere((e) => e.action == AuditAction.backupCreate.db);
    expect(backup.userId, isNull);
    expect(backup.userName, isNull);

    final samis = await audit.list(userId: cashier.id);
    expect(samis.map((e) => e.action),
        [AuditAction.invoiceReprint.db, AuditAction.codeReveal.db]);
    expect(samis.every((e) => e.userName == 'Sami'), isTrue);

    // With the period, and continued below the last line shown.
    final inDecember =
        await audit.list(from: from, to: to, userId: cashier.id);
    expect(inDecember.map((e) => e.action), [AuditAction.codeReveal.db]);
    final below = await audit.list(
      userId: cashier.id,
      beforeId: samis.first.id,
    );
    expect(below.map((e) => e.action), [AuditAction.codeReveal.db]);
    expect(await audit.list(userId: 999999), isEmpty);
  });
}
