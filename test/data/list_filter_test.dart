import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/document_prefix_repository.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/data/repositories/list_filter.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';
import 'profit_test_kit.dart' show returnOfLine;
import 'who_where_kit.dart';

/// LISTS THAT SAY WHO AND WHERE (app 1.4.5): the device filter, the user
/// filter, both, with dates; the totals that follow them; the names joined
/// in the query; a removed user still named; the single-document checks;
/// and — for a shop with one device and no users — the SQL of every list,
/// character for character what it was.
///
/// The day these run against is written out in who_where_kit.dart
/// (`WhoWhereShop`): invoices A–G of three devices and three users, two
/// returns, Ahmad's ledger, three expenses. Here MONA IS REMOVED from the
/// users after the day: her rows stay hers.
void main() {
  sqfliteFfiInit();

  late WhoWhereShop world;
  late TestShop shop;
  late Database db;
  late AppUser tarek;
  late AppUser sami;
  late AppUser mona;

  late Invoice a, b, c, d, e, f, g;
  late InvoiceReturn r1, r2;
  late DebtEntry payment;
  late DebtEntry manual;
  late int x1, x2, x3;

  final day = WhoWhereShop.day;
  final nextDay = WhoWhereShop.nextDay;
  DateTime at(int hour, [int minute = 0]) => WhoWhereShop.at(hour, minute);

  /// Runs [work] on device [device] with [user] signed in.
  Future<T> by<T>(AppUser user, int device, Future<T> Function() work) =>
      world.by(user, device, work);

  setUp(() async {
    world = await WhoWhereShop.seed();
    shop = world.shop;
    db = world.db;
    tarek = world.tarek;
    sami = world.sami;
    mona = world.mona;
    a = world.a;
    b = world.b;
    c = world.c;
    d = world.d;
    e = world.e;
    f = world.f;
    g = world.g;
    r1 = world.r1;
    r2 = world.r2;
    payment = world.payment;
    manual = world.manual;
    x1 = world.x1;
    x2 = world.x2;
    x3 = world.x3;

    // Mona leaves the shop: her rows stay, and keep her name.
    await world.removeMona();
  });

  tearDown(() => shop.close());

  ListFilter device(int no) => ListFilter(deviceNo: no);
  ListFilter user(AppUser who) => ListFilter(userId: who.id);
  ListFilter both(int no, AppUser who) =>
      ListFilter(deviceNo: no, userId: who.id);

  group('the filter model', () {
    test('nothing chosen is no SQL at all', () {
      const none = ListFilter.none;
      expect(none.isNone, isTrue);
      expect(none.invoices('i'), isEmpty);
      expect(none.returns('r'), isEmpty);
      expect(none.ledger('t'), isEmpty);
      expect(none.expenses('e'), isEmpty);
      expect(none.expenses(), isEmpty);
      expect(ListFilter.condition(none.invoices('i')), isNull);
    });

    test('a device and a user are numbers written into the statement', () {
      const who = ListFilter(deviceNo: 1, userId: 7);
      expect(who.isNone, isFalse);
      expect(
        who.invoices('i'),
        ' AND +i.invoice_no >= 1000000000 AND +i.invoice_no < 2000000000'
        ' AND i.created_by_user_id = 7',
      );
      expect(
        who.expenses(),
        " AND device_id = '1' AND created_by_user_id = 7",
      );
      expect(
        ListFilter.condition(const ListFilter(userId: 7).returns('r')),
        'r.created_by_user_id = 7',
      );
      expect(who.withDevice(null), const ListFilter(userId: 7));
      expect(who.withUser(null), const ListFilter(deviceNo: 1));
      expect(who.withUser(null).withDevice(null), ListFilter.none);
    });
  });

  group('invoices', () {
    late ArchiveRepository archive;
    setUp(() => archive = ArchiveRepository(db));

    Future<List<int>> ids(
      ListFilter who, {
      ArchiveFilter filter = const ArchiveFilter(),
    }) async =>
        [for (final row in await archive.page(filter: filter, who: who)) row.id];

    Future<(int, int)> sums(
      ListFilter who, {
      ArchiveFilter filter = const ArchiveFilter(),
    }) async {
      final summary = await archive.summary(filter, who: who);
      return (summary.count, summary.totalBaseMinor);
    }

    test('nothing chosen lists every device and every user', () async {
      expect(
        await ids(ListFilter.none),
        [g.id, e.id, d.id, b.id, c.id, a.id, f.id],
      );
      // The voided D counts as an invoice and sold nothing.
      expect(await sums(ListFilter.none), (7, 59000));
    });

    test('by device: the device is in the number', () async {
      expect(await ids(device(1)), [e.id, d.id, c.id, f.id]);
      expect(await sums(device(1)), (4, 32000));
      expect(await ids(device(0)), [b.id, a.id]);
      expect(await sums(device(0)), (2, 19000));
      expect(await ids(device(2)), [g.id]);
      expect(await sums(device(2)), (1, 8000));
      // A device that never sold.
      expect(await ids(device(3)), isEmpty);
      expect(await sums(device(3)), (0, 0));
    });

    test('by user: whoever RECORDED the sale, on whichever device', () async {
      expect(await ids(user(sami)), [b.id, c.id]);
      expect(await sums(user(sami)), (2, 11000));
      expect(await ids(user(tarek)), [g.id, a.id]);
      expect(await sums(user(tarek)), (2, 24000));
      // A removed user's invoices are still hers. The void by Tarek did
      // not make D his.
      expect(await ids(user(mona)), [e.id, d.id, f.id]);
      expect(await sums(user(mona)), (3, 24000));
    });

    test('by device and user, and with the dates and the status', () async {
      expect(await ids(both(1, mona)), [e.id, d.id, f.id]);
      expect(await ids(both(1, sami)), [c.id]);
      expect(await ids(both(0, mona)), isEmpty);
      expect(await sums(both(0, mona)), (0, 0));

      final theDay = ArchiveFilter(from: day, to: nextDay);
      expect(await ids(both(1, mona), filter: theDay), [e.id, d.id]);
      expect(await sums(both(1, mona), filter: theDay), (2, 16000));
      expect(await ids(device(1), filter: theDay), [e.id, d.id, c.id]);

      const voided = ArchiveFilter(status: ArchiveStatus.voided);
      expect(await ids(user(mona), filter: voided), [d.id]);
      expect(await ids(user(tarek), filter: voided), isEmpty);
      expect(await ids(device(1), filter: voided), [d.id]);
      expect(await ids(device(0), filter: voided), isEmpty);

      // With the search: Ahmad's invoices, of one user.
      const ahmads = ArchiveFilter(customerQuery: 'Ahmad');
      expect(await ids(ListFilter.none, filter: ahmads), [g.id, b.id]);
      expect(await ids(user(sami), filter: ahmads), [b.id]);
      expect(await ids(device(2), filter: ahmads), [g.id]);
    });

    test('paging keeps the filter', () async {
      final first = await archive.page(who: device(1), limit: 2);
      expect([for (final row in first) row.id], [e.id, d.id]);
      final second =
          await archive.page(who: device(1), limit: 2, after: first.last.cursor);
      expect([for (final row in second) row.id], [c.id, f.id]);
    });

    test('each row says its device and — when asked — who recorded it and '
        'who voided it; a removed user keeps her name', () async {
      final rows = {
        for (final row in await archive.page(names: true)) row.id: row,
      };
      expect(rows[a.id]!.deviceNo, 0);
      expect(rows[c.id]!.deviceNo, 1);
      expect(rows[g.id]!.deviceNo, 2);
      expect(rows[a.id]!.userName, 'Tarek');
      expect(rows[b.id]!.userName, 'Sami');
      expect(rows[e.id]!.userName, 'Mona', reason: 'removed, still named');
      expect(rows[e.id]!.voidedByName, isNull);
      expect(rows[d.id]!.userName, 'Mona');
      expect(rows[d.id]!.voidedByName, 'Tarek');

      // Not asked for: nothing is read.
      final plain = await archive.page();
      expect(plain.map((row) => row.userName), everyElement(isNull));
      expect(plain.map((row) => row.voidedByName), everyElement(isNull));
      expect(plain.firstWhere((row) => row.id == c.id).deviceNo, 1);

      expect(
        await archive.authorsOf(d.id!),
        (recordedBy: 'Mona', voidedBy: 'Tarek'),
      );
      expect(
        await archive.authorsOf(a.id!),
        (recordedBy: 'Tarek', voidedBy: null),
      );
      expect(
        await archive.authorsOf(987654),
        (recordedBy: null, voidedBy: null),
      );
    });

    test('an invoice nobody was signed in for has no name and is nobody\'s',
        () async {
      // (A sale made before the shop had users.)
      final old = await shop.sell([shop.tea()], at: at(9));
      final rows = await archive.page(names: true);
      expect(rows.firstWhere((row) => row.id == old.id).userName, isNull);
      expect(await ids(user(tarek)), isNot(contains(old.id)));
      expect(await ids(device(0)), contains(old.id));
    });

    test('opening ONE invoice: covered or not', () async {
      expect(await archive.covers(a.id!, ListFilter.none), isTrue);
      expect(await archive.covers(a.id!, user(tarek)), isTrue);
      expect(await archive.covers(a.id!, user(sami)), isFalse);
      expect(await archive.covers(a.id!, device(0)), isTrue);
      expect(await archive.covers(a.id!, device(1)), isFalse);
      expect(await archive.covers(c.id!, both(1, sami)), isTrue);
      expect(await archive.covers(c.id!, both(0, sami)), isFalse);
      // Voided by Tarek, still Mona's.
      expect(await archive.covers(d.id!, user(tarek)), isFalse);
      // An invoice that is not there is not "somebody else's": the screen
      // says it is gone.
      expect(await archive.covers(987654, user(sami)), isTrue);
    });
  });

  group('returns', () {
    late InvoiceCorrectionRepository returns;
    setUp(() => returns = shop.corrections);

    Future<List<int>> ids(
      ListFilter who, {
      ArchiveFilter filter = const ArchiveFilter(),
    }) async =>
        [for (final row in await returns.returnsPage(filter, who: who)) row.id];

    Future<(int, int)> sums(
      ListFilter who, {
      ArchiveFilter filter = const ArchiveFilter(),
    }) async {
      final summary = await returns.returnsSummary(filter, who: who);
      return (summary.count, summary.totalBaseMinor);
    }

    test('by device, by user, both, with the dates', () async {
      expect(await ids(ListFilter.none), [r2.id, r1.id]);
      expect(await sums(ListFilter.none), (2, 16000));

      // The device of a RETURN is where it was recorded; its user is who
      // recorded IT — not who sold the invoice (E is Mona's).
      expect(await ids(device(1)), [r1.id]);
      expect(await sums(device(1)), (1, 8000));
      expect(await ids(device(0)), [r2.id]);
      expect(await ids(device(2)), isEmpty);
      expect(await ids(user(sami)), [r1.id]);
      expect(await ids(user(tarek)), [r2.id]);
      expect(await ids(user(mona)), isEmpty);
      expect(await sums(user(mona)), (0, 0));
      expect(await ids(both(1, sami)), [r1.id]);
      expect(await ids(both(0, sami)), isEmpty);

      final theDay = ArchiveFilter(from: day, to: nextDay);
      expect(await ids(user(sami), filter: theDay), [r1.id]);
      final dayBefore = ArchiveFilter(from: DateTime(2026, 11, 24), to: day);
      expect(await ids(user(sami), filter: dayBefore), isEmpty);
    });

    test('each return says its device and — when asked — who recorded it',
        () async {
      final rows = {
        for (final row in await returns.returnsPage(
          const ArchiveFilter(),
          names: true,
        ))
          row.id: row,
      };
      expect(rows[r1.id]!.deviceNo, 1);
      expect(rows[r1.id]!.userName, 'Sami');
      expect(rows[r2.id]!.deviceNo, 0);
      expect(rows[r2.id]!.userName, 'Tarek');
      expect(
        (await returns.returnsPage(const ArchiveFilter()))
            .map((row) => row.userName),
        everyElement(isNull),
      );

      // Under its invoice, and on its own page.
      expect((await returns.returnsOf(e.id!, names: true)).single.userName,
          'Sami');
      expect((await returns.returnsOf(e.id!)).single.userName, isNull);
      final one = await returns.returnById(r2.id, names: true);
      expect(one!.userName, 'Tarek');
      expect(one.items, isNotEmpty);
      expect((await returns.returnById(r2.id))!.userName, isNull);
    });

    test('opening ONE return: covered or not', () async {
      expect(await returns.returnCovered(r1.id, ListFilter.none), isTrue);
      expect(await returns.returnCovered(r1.id, user(sami)), isTrue);
      expect(await returns.returnCovered(r1.id, user(mona)), isFalse);
      expect(await returns.returnCovered(r1.id, device(1)), isTrue);
      expect(await returns.returnCovered(r1.id, device(0)), isFalse);
      expect(await returns.returnCovered(987654, user(sami)), isTrue);
    });
  });

  group('a customer\'s ledger', () {
    late DebtRepository debts;
    late List<LedgerLine> whole;
    setUp(() async {
      debts = shop.debts;
      whole = await debts.ledger(shop.ahmad);
    });

    int balanceAfter(int id) =>
        whole.firstWhere((line) => line.entry.id == id).balanceAfterBaseMinor;

    test('the account as it is: four entries, 9,500 owed', () {
      expect(whole, hasLength(4));
      expect(whole.first.entry.id, manual.id);
      expect(whole.first.balanceAfterBaseMinor, 9500);
      expect(
        [for (final line in whole) line.entry.signedBaseMinor],
        [1500, 7000, -2000, 3000],
      );
    });

    test('by device and by user the LIST is narrowed', () async {
      Future<List<int>> ids(ListFilter who) async => [
            for (final line in await debts.ledger(shop.ahmad, who: who))
              line.entry.id,
          ];
      final debtOfB = whole[3].entry.id;
      final debtOfG = whole[1].entry.id;

      // A payment's device is its receipt's; a credit sale's its
      // invoice's; a manual debt's its stamp.
      expect(await ids(device(1)), [payment.id]);
      expect(await ids(device(2)), [debtOfG]);
      expect(await ids(device(0)), [manual.id, debtOfB]);
      expect(await ids(user(mona)), [payment.id]);
      expect(await ids(user(sami)), [debtOfB]);
      expect(await ids(user(tarek)), [manual.id, debtOfG]);
      expect(await ids(both(0, tarek)), [manual.id]);
      expect(await ids(both(1, tarek)), isEmpty);
    });

    test('THE BALANCE BESIDE EACH ENTRY STAYS THE ACCOUNT\'S TRUE BALANCE',
        () async {
      for (final who in [
        device(0),
        device(1),
        device(2),
        user(tarek),
        user(sami),
        user(mona),
        both(0, tarek),
      ]) {
        final lines = await debts.ledger(shop.ahmad, who: who);
        expect(lines, isNotEmpty, reason: '$who');
        for (final line in lines) {
          expect(
            line.balanceAfterBaseMinor,
            balanceAfter(line.entry.id),
            reason: '$who, entry ${line.entry.id}',
          );
        }
      }
      // By hand: after Mona's payment the account stood at 3,000 − 2,000.
      final monas = await debts.ledger(shop.ahmad, who: user(mona));
      expect(monas.single.balanceAfterBaseMinor, 1000);
      // After Tarek's two debts: 8,000 and then 9,500.
      final tareks = await debts.ledger(shop.ahmad, who: user(tarek));
      expect(
        [for (final line in tareks) line.balanceAfterBaseMinor],
        [9500, 8000],
      );
    });

    test('…also with a date range and with a limit', () async {
      // Up to 15:00: the debt of B and the payment. Sami's part of it.
      final early = await debts.ledger(
        shop.ahmad,
        to: at(15),
        who: user(sami),
      );
      expect(early.single.balanceAfterBaseMinor, 3000);
      final earlyPayment = await debts.ledger(
        shop.ahmad,
        from: at(12),
        to: at(15),
        who: device(1),
      );
      expect(earlyPayment.single.entry.id, payment.id);
      expect(earlyPayment.single.balanceAfterBaseMinor, 1000);
      // Outside the range: nothing.
      expect(
        await debts.ledger(shop.ahmad, from: at(15), who: device(1)),
        isEmpty,
      );

      // Only the newest of Tarek's two.
      final newest = await debts.ledger(shop.ahmad, limit: 1, who: user(tarek));
      expect(newest.single.entry.id, manual.id);
      expect(newest.single.balanceAfterBaseMinor, 9500);
      // …and with the limit the whole account still reads as it did.
      final top = await debts.ledger(shop.ahmad, limit: 2);
      expect(
        [for (final line in top) line.balanceAfterBaseMinor],
        [9500, 8000],
      );
    });

    test('the account\'s balance and its statement are never narrowed',
        () async {
      final summary =
          await debts.accountSummary(shop.ahmad, now: DateTime(2026, 11, 26));
      expect(summary.balanceBaseMinor, 9500);
      final statement = await debts.statement(shop.ahmad);
      expect(statement.lines, hasLength(4));
      expect(statement.lines.last.balanceAfterBaseMinor, 9500);
    });

    test('each entry says its device and — when asked — who recorded it',
        () async {
      final rows = {
        for (final line in await debts.ledger(shop.ahmad, names: true))
          line.entry.id: line.entry,
      };
      expect(rows[payment.id]!.deviceNo, 1);
      expect(rows[payment.id]!.userName, 'Mona', reason: 'removed, named');
      expect(rows[manual.id]!.deviceNo, 0);
      expect(rows[manual.id]!.userName, 'Tarek');
      expect(rows[whole[1].entry.id]!.deviceNo, 2);
      expect(rows[whole[3].entry.id]!.userName, 'Sami');
      expect(whole.map((line) => line.entry.userName), everyElement(isNull));

      expect((await debts.entryById(payment.id, names: true))!.userName,
          'Mona');
      expect((await debts.entryById(payment.id))!.userName, isNull);
      final line = await debts.lineById(payment.id, names: true);
      expect(line!.entry.userName, 'Mona');
      expect(line.balanceAfterBaseMinor, 1000);
    });

    test('opening ONE receipt: covered or not', () async {
      expect(await debts.entryCovered(payment.id, ListFilter.none), isTrue);
      expect(await debts.entryCovered(payment.id, user(mona)), isTrue);
      expect(await debts.entryCovered(payment.id, user(sami)), isFalse);
      expect(await debts.entryCovered(payment.id, device(1)), isTrue);
      expect(await debts.entryCovered(payment.id, device(0)), isFalse);
      expect(await debts.entryCovered(987654, user(sami)), isTrue);
    });
  });

  group('expenses', () {
    late ExpenseRepository expenses;
    setUp(() => expenses = ExpenseRepository(db));

    Future<List<int>> ids(ListFilter who) async => [
          for (final row
              in await expenses.list(from: day, to: nextDay, who: who))
            row.id,
        ];

    Future<(int, int, int)> sums(ListFilter who) async {
      final totals = await expenses.totals(from: day, to: nextDay, who: who);
      return (totals.count, totals.totalBaseMinor, totals.drawerBaseMinor);
    }

    test('by device, by user, both — the list and its totals', () async {
      expect(await ids(ListFilter.none), [x3, x2, x1]);
      expect(await sums(ListFilter.none), (3, 2200, 1000));

      expect(await ids(device(1)), [x3, x2]);
      expect(await sums(device(1)), (2, 1200, 0));
      expect(await ids(device(0)), [x1]);
      expect(await sums(device(0)), (1, 1000, 1000));
      expect(await ids(user(sami)), [x2]);
      expect(await sums(user(sami)), (1, 500, 0));
      expect(await ids(user(mona)), [x3]);
      expect(await ids(both(1, mona)), [x3]);
      expect(await sums(both(1, mona)), (1, 700, 0));
      expect(await ids(both(0, sami)), isEmpty);
      expect(await sums(both(0, sami)), (0, 0, 0));
    });

    test('the totals per category follow the same filter', () async {
      Future<int> total(ListFilter who) async => [
            for (final row
                in await expenses.byCategory(from: day, to: nextDay, who: who))
              row.totalBaseMinor,
          ].fold<int>(0, (sum, value) => sum + value);
      expect(await total(ListFilter.none), 2200);
      expect(await total(device(1)), 1200);
      expect(await total(user(tarek)), 1000);
      expect(await total(both(1, sami)), 500);
      expect(
        await expenses.byCategory(from: day, to: nextDay, who: both(0, sami)),
        isEmpty,
      );
    });

    test('with the dates: another day has none of them', () async {
      expect(
        await expenses.list(from: nextDay, to: DateTime(2026, 11, 27),
            who: device(1)),
        isEmpty,
      );
      final afternoon =
          await expenses.list(from: at(15, 15), to: nextDay, who: device(1));
      expect([for (final row in afternoon) row.id], [x3]);
    });

    test('each expense says its device and — when asked — who recorded it',
        () async {
      final rows = {
        for (final row
            in await expenses.list(from: day, to: nextDay, names: true))
          row.id: row,
      };
      expect(rows[x1]!.deviceNo, 0);
      expect(rows[x1]!.userName, 'Tarek');
      expect(rows[x2]!.deviceNo, 1);
      expect(rows[x2]!.userName, 'Sami');
      expect(rows[x3]!.userName, 'Mona', reason: 'removed, still named');
      expect(
        (await expenses.list(from: day, to: nextDay)).map((r) => r.userName),
        everyElement(isNull),
      );
    });
  });

  group('a customer\'s invoices', () {
    late CustomerRepository customers;
    setUp(() => customers = shop.customers);

    test('the list and the figures above it, by user and by device',
        () async {
      Future<List<int>> ids(ListFilter who) async => [
            for (final row in await customers.history(shop.ahmad, who: who))
              row.id,
          ];
      Future<(int, int)> sums(ListFilter who) async {
        final totals = await customers.totals(shop.ahmad, who: who);
        return (totals.invoiceCount, totals.totalBaseMinor);
      }

      expect(await ids(ListFilter.none), [g.id, b.id]);
      expect(await sums(ListFilter.none), (2, 11000));
      expect(await ids(user(sami)), [b.id]);
      expect(await sums(user(sami)), (1, 3000));
      expect(await ids(device(2)), [g.id]);
      expect(await sums(device(2)), (1, 8000));
      expect(await ids(both(2, sami)), isEmpty);
      expect(await sums(both(2, sami)), (0, 0));
    });

    test('a return is taken off the figures of whoever\'s invoice it was',
        () async {
      // Half of G comes back (recorded by Sami): G is Tarek's invoice.
      await by(
        sami,
        2,
        () => shop.corrections
            .saveReturn(returnOfLine(g, 0, 500), now: at(19)),
      );
      expect(
        (await customers.totals(shop.ahmad, who: user(tarek))).totalBaseMinor,
        4000,
      );
      expect(
        (await customers.totals(shop.ahmad, who: user(sami))).totalBaseMinor,
        3000,
      );
      expect((await customers.totals(shop.ahmad)).totalBaseMinor, 7000);
    });

    test('each invoice says its device and — when asked — who recorded it',
        () async {
      final rows = {
        for (final row in await customers.history(shop.ahmad, names: true))
          row.id: row,
      };
      expect(rows[b.id]!.deviceNo, 0);
      expect(rows[b.id]!.userName, 'Sami');
      expect(rows[g.id]!.deviceNo, 2);
      expect(rows[g.id]!.userName, 'Tarek');
      expect(
        (await customers.history(shop.ahmad)).map((row) => row.userName),
        everyElement(isNull),
      );
    });
  });

  group('the users a filter offers', () {
    test('the shop\'s users, and a removed one only while rows are hers',
        () async {
      List<String> names(List<ListUser> users) => [
            for (final user in users)
              user.removed ? '${user.name} (removed)' : user.name,
          ];
      // The owner first, then by name. Mona sold, spent and took a
      // payment — and recorded no return.
      expect(
        names(await listUsersOf(db, 'invoices')),
        ['Tarek', 'Mona (removed)', 'Sami'],
      );
      expect(
        names(await listUsersOf(db, 'expenses')),
        ['Tarek', 'Mona (removed)', 'Sami'],
      );
      expect(
        names(await listUsersOf(db, 'debt_transactions')),
        ['Tarek', 'Mona (removed)', 'Sami'],
      );
      expect(names(await listUsersOf(db, 'invoice_returns')), ['Tarek', 'Sami']);

      // A removed user who never recorded anything is offered nowhere.
      final users = UserRepository(db);
      final cashier = (await users.roles())
          .firstWhere((r) => r.presetKey == RolePreset.cashier);
      final zed =
          await users.createUser(name: 'Zed', roleId: cashier.id!, pin: '9999');
      expect(names(await listUsersOf(db, 'invoices')), contains('Zed'));
      await users.remove(zed.id!);
      expect(
        names(await listUsersOf(db, 'invoices')),
        ['Tarek', 'Mona (removed)', 'Sami'],
      );
    });

    test('one user by id — for a chosen user the list on screen does not '
        'offer', () async {
      final removed = await listUserById(db, mona.id!);
      expect(removed!.name, 'Mona');
      expect(removed.removed, isTrue);
      final there = await listUserById(db, sami.id!);
      expect(there!.name, 'Sami');
      expect(there.removed, isFalse);
      expect(await listUserById(db, 987654), isNull);
    });
  });

  group('one device, no users: every list reads as it always did', () {
    late _Recorded recorded;
    setUp(() => recorded = _Recorded(db));

    test('the archive', () async {
      final archive = ArchiveRepository(recorded);
      await archive.page();
      expect(recorded.sql.single, _archivePage(''));
      recorded.sql.clear();
      await archive.page(filter: ArchiveFilter(from: day, to: nextDay));
      expect(
        recorded.sql.single,
        _archivePage('WHERE i.created_at >= ? AND i.created_at < ? '),
      );
      expect(
        archive.summaryQuery(ArchiveFilter(from: day, to: nextDay)).$1,
        'SELECT COUNT(*) AS n, COALESCE(SUM(CASE WHEN i.voided_at IS NULL '
        'THEN i.total_base_minor ELSE 0 END), 0) AS total '
        'FROM invoices i '
        'WHERE i.created_at >= ? AND i.created_at < ?',
      );
      expect(
        archive.summaryQuery(const ArchiveFilter()).$1,
        'SELECT COUNT(*) AS n, COALESCE(SUM(CASE WHEN i.voided_at IS NULL '
        'THEN i.total_base_minor ELSE 0 END), 0) AS total '
        'FROM invoices i ',
      );
    });

    test('the returns', () async {
      final returns = InvoiceCorrectionRepository(recorded);
      final columns = 'r.*, '
          '${DocumentPrefixRepository.sql(DocumentKind.invoice, 'r.invoice_no')} '
          'AS invoice_series_prefix';
      await returns.returnsPage(const ArchiveFilter());
      expect(
        recorded.sql.single,
        'SELECT $columns FROM invoice_returns r '
        'ORDER BY r.created_at DESC, r.id DESC LIMIT ?',
      );
      recorded.sql.clear();
      await returns.returnsSummary(ArchiveFilter(from: day, to: nextDay));
      expect(
        recorded.sql.single,
        'SELECT COUNT(*) AS n, COALESCE(SUM(r.refund_base_minor), 0) AS total '
        'FROM invoice_returns r '
        'WHERE r.created_at >= ? AND r.created_at < ?',
      );
      recorded.sql.clear();
      // The return documents of one invoice, and one document: the same
      // columns as ever.
      await returns.returnsOf(e.id!);
      await returns.returnById(r1.id);
      expect(
        recorded.columns,
        everyElement([
          'invoice_returns.*, '
              '${DocumentPrefixRepository.sql(DocumentKind.invoice, 'invoice_returns.invoice_no')} '
              'AS invoice_series_prefix',
        ]),
      );
      expect(recorded.columns, hasLength(2));
    });

    test('a customer\'s ledger', () async {
      final debts = DebtRepository(recorded);
      await debts.ledger(shop.ahmad, from: day, to: nextDay, limit: 201);
      expect(
        recorded.sql.first,
        'SELECT t.*, r.id AS reversed_by_id, o.type AS rv_type, '
        'o.receipt_no AS rv_receipt_no, o.invoice_no AS rv_invoice_no '
        'FROM debt_transactions t '
        'LEFT JOIN debt_transactions r ON r.reverses_id = t.id '
        'LEFT JOIN debt_transactions o ON o.id = t.reverses_id '
        'WHERE t.customer_id = ? AND t.created_at >= ? AND t.created_at < ? '
        'ORDER BY t.created_at DESC, t.id DESC LIMIT ?',
      );
      // One read of the entries and one of the balance — no third pass.
      expect(recorded.sql, hasLength(2));
    });

    test('the expenses', () async {
      final expenses = ExpenseRepository(recorded);
      await expenses.list(from: day, to: nextDay);
      await expenses.totals(from: day, to: nextDay);
      await expenses.byCategory(from: day, to: nextDay);
      expect(recorded.sql, [
        'SELECT e.*, c.preset_key AS category_preset_key, '
            'c.name AS category_name '
            'FROM expenses e JOIN expense_categories c ON c.id = e.category_id '
            'WHERE e.spent_at >= ? AND e.spent_at < ? '
            'ORDER BY e.spent_at DESC, e.id DESC LIMIT ?',
        'SELECT COUNT(*) AS n, COALESCE(SUM(amount_base_minor), 0) AS total, '
            'COALESCE(SUM(CASE WHEN from_drawer = 1 THEN amount_base_minor '
            'ELSE 0 END), 0) AS drawer '
            'FROM expenses WHERE spent_at >= ? AND spent_at < ?',
        'SELECT c.id AS id, c.preset_key AS preset_key, c.name AS name, '
            'COUNT(*) AS n, COALESCE(SUM(e.amount_base_minor), 0) AS total '
            'FROM expenses e JOIN expense_categories c ON c.id = e.category_id '
            'WHERE e.spent_at >= ? AND e.spent_at < ? '
            'GROUP BY c.id ORDER BY total DESC, c.sort_order ASC',
      ]);
    });

    test('a customer\'s invoices', () async {
      final customers = CustomerRepository(recorded);
      await customers.history(shop.ahmad);
      await customers.totals(shop.ahmad);
      expect(recorded.sql, [
        'SELECT i.id, i.invoice_no, i.created_at, i.currency_code, '
            'i.total_minor, i.account_number, i.voided_at, i.series_prefix, '
            '(SELECT COUNT(*) FROM invoice_items it WHERE it.invoice_id = i.id) '
            'AS item_count, '
            '(SELECT it.product_name FROM invoice_items it '
            ' WHERE it.invoice_id = i.id ORDER BY it.sort_order ASC, it.id ASC '
            ' LIMIT 1) AS first_item '
            'FROM invoices i WHERE i.customer_id = ? '
            'ORDER BY i.created_at DESC, i.id DESC LIMIT ?',
        'SELECT COUNT(*) AS n, COALESCE(SUM(i.total_base_minor), 0) '
            '- COALESCE((SELECT SUM(r.refund_base_minor) FROM invoice_returns r '
            '  JOIN invoices ri ON ri.id = r.invoice_id '
            '  WHERE ri.customer_id = ? AND ri.voided_at IS NULL), 0) AS total, '
            'MAX(i.created_at) AS last_at '
            'FROM invoices i WHERE i.customer_id = ? AND i.voided_at IS NULL',
      ]);
    });
  });

  group('the indexes stay in charge', () {
    late _Recorded recorded;
    setUp(() => recorded = _Recorded(db));

    Future<String> plan() async {
      final sql = recorded.sql.first;
      final args = recorded.args.first;
      recorded
        ..sql.clear()
        ..args.clear();
      return [
        for (final row in await db.rawQuery('EXPLAIN QUERY PLAN $sql', args))
          row['detail'],
      ].join(' | ');
    }

    test('a device and a user never take a list off its date index',
        () async {
      final who = both(1, mona);
      final theDay = ArchiveFilter(from: day, to: nextDay);

      final archive = ArchiveRepository(recorded);
      await archive.page(filter: theDay, who: who, names: true);
      expect(await plan(), contains('idx_invoices_created'));
      // Without dates the list still walks the date index, newest first,
      // and stops at a page: never a sort of the whole table.
      await archive.page(who: who);
      final undated = await plan();
      expect(undated, contains('idx_invoices_created'));
      expect(undated, isNot(contains('TEMP B-TREE')));
      await archive.summary(theDay, who: who);
      expect(await plan(), contains('idx_invoices_created'));

      final returns = InvoiceCorrectionRepository(recorded);
      await returns.returnsPage(theDay, who: who, names: true);
      expect(await plan(), contains('idx_returns_created'));
      await returns.returnsSummary(theDay, who: who);
      expect(await plan(), contains('idx_returns_created'));

      final debts = DebtRepository(recorded);
      await debts.ledger(shop.ahmad, who: who, names: true, limit: 201);
      final ledger = await plan();
      expect(ledger, contains('idx_debt_customer'));
      expect(ledger, isNot(contains('TEMP B-TREE')));

      final expenses = ExpenseRepository(recorded);
      await expenses.list(from: day, to: nextDay, who: who, names: true);
      expect(await plan(), contains('idx_expenses_spent'));
      await expenses.totals(from: day, to: nextDay, who: who);
      expect(await plan(), contains('idx_expenses_spent'));

      final customers = CustomerRepository(recorded);
      await customers.history(shop.ahmad, who: who, names: true);
      expect(await plan(), contains('idx_invoices_customer'));
    });

    test('a narrowed ledger costs one light pass more, never one per row',
        () async {
      final debts = DebtRepository(recorded);
      await debts.ledger(shop.ahmad, who: user(tarek), names: true);
      // The entries, the pass over ids and amounts, the balance.
      expect(recorded.sql, hasLength(3));
      expect(recorded.sql[1], startsWith('SELECT id, amount_base_minor'));
    });
  });
}

/// The archive's page query as it was before lists said who and where.
String _archivePage(String where) =>
    'SELECT i.id, i.invoice_no, i.created_at, i.currency_code, '
    'i.total_minor, i.total_base_minor, i.customer_name, i.voided_at, '
    'i.series_prefix, '
    '(SELECT COUNT(*) FROM invoice_items it WHERE it.invoice_id = i.id) '
    'AS item_count, '
    '(SELECT COUNT(*) FROM invoice_returns rt WHERE rt.invoice_id = i.id) '
    'AS return_count '
    'FROM invoices i '
    '${where}ORDER BY i.created_at DESC, i.id DESC LIMIT ?';

/// A database that remembers the statements it is asked to read with.
class _Recorded implements Database {
  _Recorded(this._db);

  final Database _db;
  final List<String> sql = [];
  final List<List<Object?>> args = [];

  /// The `columns` of every `query()`.
  final List<List<String>?> columns = [];

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) {
    this.sql.add(sql);
    args.add(arguments ?? const []);
    return _db.rawQuery(sql, arguments);
  }

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) {
    if (table == 'invoice_returns') this.columns.add(columns);
    return _db.query(
      table,
      distinct: distinct,
      columns: columns,
      where: where,
      whereArgs: whereArgs,
      groupBy: groupBy,
      having: having,
      orderBy: orderBy,
      limit: limit,
      offset: offset,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('not read through: ${invocation.memberName}');
}
