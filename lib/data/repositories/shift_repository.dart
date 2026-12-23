import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/money/exchange.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/shift.dart';
import '../../domain/models/shift_z_report.dart';
import '../../domain/models/voucher.dart';
import 'audit_repository.dart';
import 'counter_repository.dart';
import 'device_scope.dart';
import 'settings_repository.dart';

/// The signed-in user already has an open shift on this device.
class ShiftAlreadyOpenException implements Exception {
  const ShiftAlreadyOpenException(this.shiftId);

  final int shiftId;

  @override
  String toString() => 'ShiftAlreadyOpenException($shiftId)';
}

/// The shift is closed: nothing of it changes any more (only adjustments
/// are added).
class ShiftClosedException implements Exception {
  const ShiftClosedException(this.shiftId);

  final int shiftId;

  @override
  String toString() => 'ShiftClosedException($shiftId)';
}

/// An adjustment corrects a CLOSED shift; this one is still open.
class ShiftStillOpenException implements Exception {
  const ShiftStillOpenException(this.shiftId);

  final int shiftId;

  @override
  String toString() => 'ShiftStillOpenException($shiftId)';
}

/// A currency that moved in the shift was not counted at closing.
class CurrencyNotCountedException implements Exception {
  const CurrencyNotCountedException(this.currencyCode);

  final String currencyCode;

  @override
  String toString() => 'CurrencyNotCountedException($currencyCode)';
}

/// One user's over/short over a period.
class UserOverShort {
  const UserOverShort({
    required this.userId,
    required this.userName,
    required this.shiftCount,
    required this.overBaseMinor,
    required this.shortBaseMinor,
  });

  /// Null = the shop's shifts from before it had users.
  final int? userId;
  final String? userName;
  final int shiftCount;

  /// The shifts that ended over, added up (>= 0), and the ones that ended
  /// short (<= 0) — adjustments included.
  final int overBaseMinor;
  final int shortBaseMinor;

  int get netBaseMinor => overBaseMinor + shortBaseMinor;
}

class _Currency {
  const _Currency(this.decimals, this.rate);

  final int decimals;
  final RateFraction rate;
}

class _Local {
  const _Local(this.deviceId, this.prefix, this.userId);

  final String deviceId;
  final String? prefix;
  final int? userId;
}

/// SHIFTS & THE CASH DRAWER (app 1.3.0). The arithmetic and what each figure
/// means are written on `CashFlow` (lib/domain/models/shift.dart).
///
/// HOW A ROW GETS INTO A SHIFT: nobody attaches it. The insert trigger of
/// invoices, returns, ledger entries and expenses stamps `shift_id` with the
/// open shift of whoever is signed in on this device (`SyncSchema
/// .openShiftSql`), and voiding stamps `void_shift_id` — so a sale saved by
/// any screen, today's or tomorrow's, lands in the right drawer.
///
/// WHILE A SHIFT IS OPEN its figures are READ from those rows, every time.
/// CLOSING writes them down once — `shift_cash` (per currency: what moved,
/// expected, counted, difference, the day's rate) and `shifts.summary` — and
/// from then on the database itself refuses any change (triggers of schema
/// version 13). A mistake found later is an ADJUSTMENT entry.
class ShiftRepository {
  ShiftRepository(this._db, {DateTime Function()? clock})
      : _now = clock ?? ShopClock.now;

  final Database _db;

  /// Shop time (`ShopClock`): when a shift opened and closed and when cash
  /// moved are the shop's books, the same on every device.
  final DateTime Function() _now;

  /// Shifts a list loads at once.
  static const int pageSize = 100;

  // ---- Reading the surroundings -------------------------------------------

  static Future<_Local> _local(DatabaseExecutor db) async {
    final rows = await db.query('local_state', where: 'id = 1', limit: 1);
    if (rows.isEmpty) {
      throw StateError('not a device database: no shifts here');
    }
    final prefix = (rows.first['number_prefix'] as String?) ?? '';
    return _Local(
      // A device's number, as a row holds it (text).
      '${(rows.first['device_no'] as int?) ?? 0}',
      prefix.isEmpty ? null : prefix,
      rows.first['user_id'] as int?,
    );
  }

  static Future<String?> _userName(DatabaseExecutor db, int? userId) async {
    if (userId == null) return null;
    final rows = await db.query(
      'users',
      columns: ['name'],
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['name'] as String?;
  }

  static Future<Map<String, _Currency>> _currencies(
    DatabaseExecutor db,
  ) async {
    final rows = await db.query(
      'currencies',
      columns: ['code', 'decimal_places', 'rate_num', 'rate_den'],
    );
    return {
      for (final row in rows)
        row['code'] as String: _Currency(
          (row['decimal_places'] as int?) ?? 0,
          RateFraction(row['rate_num'] as int, row['rate_den'] as int),
        ),
    };
  }

  /// [amountMinor] (signed) of a currency in base minor units.
  static int _toBase(
    int amountMinor, {
    required int decimals,
    required RateFraction rate,
    required int baseDecimals,
  }) {
    if (amountMinor == 0) return 0;
    final value = toBaseMinor(
      amountMinor: amountMinor.abs(),
      fromDecimals: decimals,
      fromRate: rate,
      baseDecimals: baseDecimals,
    );
    return amountMinor < 0 ? -value : value;
  }

  // ---- What moved ---------------------------------------------------------

  /// The MONEY a sale took, in its own currency: its total less the part
  /// charged to the customer's account.
  static const String _cashOfSale =
      'CASE WHEN i.paid_minor IS NULL OR i.paid_minor >= i.total_minor '
      'THEN i.total_minor ELSE i.paid_minor END';

  /// A sale that took nothing in the end: voided in its own shift, or voided
  /// with no shift open while its own was.
  static const String _voidedInOwnShift =
      '(i.voided_at IS NOT NULL '
      'AND (i.void_shift_id IS NULL OR i.void_shift_id = i.shift_id))';

  /// A payment taken back in its own shift (or with no shift open while its
  /// own was): a slip of the hand, counted nowhere.
  static const String _reversedInOwnShift =
      'EXISTS (SELECT 1 FROM debt_transactions rv '
      'WHERE rv.reverses_id = t.id '
      'AND (rv.shift_id IS NULL OR rv.shift_id = t.shift_id))';

  static const String _cashPayment = "t.type = 'PAYMENT' "
      "AND (t.payment_method IS NULL OR t.payment_method = 'CASH')";

  /// An entry of a supplier's account that took money out of the drawer
  /// (app 2.0.1): a payment, or money the supplier gave back — and the
  /// reversal of either, which puts it back INTO THE SHIFT IT IS MADE IN, as
  /// the void of a sale of another shift does. In its own shift the two add
  /// up to nothing. One that was cancelled with no shift open while its own
  /// was never happened.
  static const String _supplierCash = 't.from_drawer = 1 '
      'AND NOT EXISTS (SELECT 1 FROM supplier_transactions rv '
      'WHERE rv.reverses_id = t.id AND rv.shift_id IS NULL)';

  /// What moved in [shiftId]'s drawer, per currency, read from the rows —
  /// without the opening floats.
  static Future<Map<String, CashFlow>> _moved(
    DatabaseExecutor db,
    int shiftId,
    String baseCode,
  ) async {
    final sales = <String, int>{};
    final refunds = <String, int>{};
    final payments = <String, int>{};
    final expenses = <String, int>{};
    final cashIn = <String, int>{};
    final cashOut = <String, int>{};
    final suppliers = <String, int>{};

    void add(Map<String, int> into, List<Map<String, Object?>> rows) {
      for (final row in rows) {
        final code = row['code'] as String?;
        final amount = (row['amount'] as int?) ?? 0;
        if (code == null || amount == 0) continue;
        into[code] = (into[code] ?? 0) + amount;
      }
    }

    add(
      sales,
      await db.rawQuery(
        'SELECT i.currency_code AS code, SUM($_cashOfSale) AS amount '
        'FROM invoices i WHERE i.shift_id = ? AND NOT $_voidedInOwnShift '
        'GROUP BY i.currency_code',
        [shiftId],
      ),
    );
    add(
      refunds,
      await db.rawQuery(
        'SELECT r.currency_code AS code, SUM(r.cash_minor) AS amount '
        'FROM invoice_returns r WHERE r.shift_id = ? '
        'GROUP BY r.currency_code',
        [shiftId],
      ),
    );
    // The money of a sale of another shift (or of none) voided in this one.
    add(
      refunds,
      await db.rawQuery(
        'SELECT i.currency_code AS code, SUM($_cashOfSale) AS amount '
        'FROM invoices i WHERE i.void_shift_id = ? '
        'AND i.shift_id IS NOT i.void_shift_id '
        'GROUP BY i.currency_code',
        [shiftId],
      ),
    );
    add(
      payments,
      await db.rawQuery(
        'SELECT CASE WHEN t.orig_currency_code IS NULL '
        '  OR t.orig_amount_minor IS NULL THEN ? '
        '  ELSE t.orig_currency_code END AS code, '
        'SUM(CASE WHEN t.orig_currency_code IS NULL '
        '  OR t.orig_amount_minor IS NULL THEN t.amount_base_minor '
        '  ELSE t.orig_amount_minor END) AS amount '
        'FROM debt_transactions t WHERE t.shift_id = ? AND $_cashPayment '
        'AND NOT $_reversedInOwnShift GROUP BY 1',
        [baseCode, shiftId],
      ),
    );
    add(
      expenses,
      await db.rawQuery(
        'SELECT currency_code AS code, SUM(amount_minor) AS amount '
        'FROM expenses WHERE shift_id = ? AND from_drawer = 1 '
        'GROUP BY currency_code',
        [shiftId],
      ),
    );
    add(
      cashIn,
      await db.rawQuery(
        'SELECT currency_code AS code, SUM(amount_minor) AS amount '
        "FROM cash_movements WHERE shift_id = ? AND kind = 'IN' "
        'GROUP BY currency_code',
        [shiftId],
      ),
    );
    add(
      cashOut,
      await db.rawQuery(
        'SELECT currency_code AS code, SUM(amount_minor) AS amount '
        "FROM cash_movements WHERE shift_id = ? AND kind = 'OUT' "
        'GROUP BY currency_code',
        [shiftId],
      ),
    );

    // What was handed over is in its own currency, when the debt it paid is
    // in another.
    add(
      suppliers,
      await db.rawQuery(
        'SELECT COALESCE(t.paid_currency_code, t.currency_code) AS code, '
        'SUM(-t.direction * COALESCE(t.paid_minor, t.amount_minor)) AS amount '
        'FROM supplier_transactions t WHERE t.shift_id = ? AND $_supplierCash '
        'GROUP BY 1',
        [shiftId],
      ),
    );

    final codes = {
      ...suppliers.keys,
      ...sales.keys,
      ...refunds.keys,
      ...payments.keys,
      ...expenses.keys,
      ...cashIn.keys,
      ...cashOut.keys,
    };
    return {
      for (final code in codes)
        code: CashFlow(
          currencyCode: code,
          salesMinor: sales[code] ?? 0,
          refundsMinor: refunds[code] ?? 0,
          paymentsMinor: payments[code] ?? 0,
          expensesMinor: expenses[code] ?? 0,
          cashInMinor: cashIn[code] ?? 0,
          cashOutMinor: cashOut[code] ?? 0,
          suppliersMinor: suppliers[code] ?? 0,
        ),
    };
  }

  /// The report figures of [shiftId], in base, read from the rows.
  static Future<ShiftSummary> _summary(
    DatabaseExecutor db,
    int shiftId, {
    required Map<String, _Currency> currencies,
    required int baseDecimals,
  }) async {
    var invoiceCount = 0;
    var sales = 0;
    var credit = 0;
    var discount = 0;
    final invoices = await db.rawQuery(
      'SELECT i.currency_code, i.rate_num, i.rate_den, i.total_minor, '
      'i.paid_minor, i.discount_minor, i.total_base_minor '
      'FROM invoices i WHERE i.shift_id = ? AND i.voided_at IS NULL',
      [shiftId],
    );
    for (final row in invoices) {
      invoiceCount++;
      sales += (row['total_base_minor'] as int?) ?? 0;
      final decimals =
          currencies[row['currency_code'] as String]?.decimals ?? 0;
      final rate =
          RateFraction(row['rate_num'] as int, row['rate_den'] as int);
      final total = (row['total_minor'] as int?) ?? 0;
      final paid = row['paid_minor'] as int?;
      if (paid != null && paid < total) {
        credit += _toBase(
          total - paid,
          decimals: decimals,
          rate: rate,
          baseDecimals: baseDecimals,
        );
      }
      discount += _toBase(
        (row['discount_minor'] as int?) ?? 0,
        decimals: decimals,
        rate: rate,
        baseDecimals: baseDecimals,
      );
    }

    int n(List<Map<String, Object?>> rows, String key) =>
        (rows.first[key] as int?) ?? 0;

    final returns = await db.rawQuery(
      'SELECT COUNT(*) AS n, COALESCE(SUM(refund_base_minor), 0) AS total '
      'FROM invoice_returns WHERE shift_id = ?',
      [shiftId],
    );
    final voids = await db.rawQuery(
      'SELECT COUNT(*) AS n, COALESCE(SUM(total_base_minor), 0) AS total '
      'FROM invoices WHERE void_shift_id = ?',
      [shiftId],
    );
    final payments = await db.rawQuery(
      'SELECT COUNT(*) AS n, COALESCE(SUM(t.amount_base_minor), 0) AS total '
      "FROM debt_transactions t WHERE t.shift_id = ? AND t.type = 'PAYMENT' "
      'AND NOT $_reversedInOwnShift',
      [shiftId],
    );
    final expenses = await db.rawQuery(
      'SELECT COUNT(*) AS n, COALESCE(SUM(amount_base_minor), 0) AS total '
      'FROM expenses WHERE shift_id = ?',
      [shiftId],
    );
    return ShiftSummary(
      invoiceCount: invoiceCount,
      salesBaseMinor: sales,
      creditSalesBaseMinor: credit,
      discountBaseMinor: discount,
      returnCount: n(returns, 'n'),
      returnsBaseMinor: n(returns, 'total'),
      voidCount: n(voids, 'n'),
      voidsBaseMinor: n(voids, 'total'),
      paymentCount: n(payments, 'n'),
      paymentsBaseMinor: n(payments, 'total'),
      expenseCount: n(expenses, 'n'),
      expensesBaseMinor: n(expenses, 'total'),
    );
  }

  // ---- Loading ------------------------------------------------------------

  static List<String> _ordered(Iterable<String> codes, String baseCode) {
    final list = codes.toSet().toList()..sort();
    if (list.remove(baseCode)) list.insert(0, baseCode);
    return list;
  }

  static ShiftCash _storedCash(Map<String, Object?> row, {required bool open}) {
    int v(String key) => (row[key] as int?) ?? 0;
    final rateNum = row['rate_num'] as int?;
    final rateDen = row['rate_den'] as int?;
    return ShiftCash(
      flow: CashFlow(
        currencyCode: row['currency_code'] as String,
        openingMinor: v('opening_minor'),
        salesMinor: v('sales_minor'),
        refundsMinor: v('refunds_minor'),
        paymentsMinor: v('payments_minor'),
        expensesMinor: v('expenses_minor'),
        cashInMinor: v('cash_in_minor'),
        cashOutMinor: v('cash_out_minor'),
        suppliersMinor: v('suppliers_minor'),
      ),
      countedMinor: open ? null : row['counted_minor'] as int?,
      denominations: decodeCount(row['denominations'] as String?),
      rate: rateNum == null || rateDen == null
          ? null
          : RateFraction(rateNum, rateDen),
      differenceBaseMinor: row['difference_base_minor'] as int?,
    );
  }

  /// Builds the shifts of [rows] with their currency lines and movements.
  /// [live]: an open shift's lines carry what moved so far (read from the
  /// rows); without it only its opening floats.
  Future<List<Shift>> _build(
    DatabaseExecutor db,
    List<Map<String, Object?>> rows, {
    required bool live,
  }) async {
    if (rows.isEmpty) return const [];
    final ids = [for (final row in rows) row['id'] as int];
    final cashRows = <Map<String, Object?>>[];
    final moveRows = <Map<String, Object?>>[];
    // In pieces: sqlite takes 999 parameters at most.
    for (var start = 0; start < ids.length; start += 500) {
      final piece = ids.sublist(
        start,
        start + 500 > ids.length ? ids.length : start + 500,
      );
      final marks = List.filled(piece.length, '?').join(', ');
      cashRows.addAll(
        await db.rawQuery(
          'SELECT * FROM shift_cash WHERE shift_id IN ($marks) ORDER BY id',
          piece,
        ),
      );
      moveRows.addAll(
        await db.rawQuery(
          'SELECT * FROM cash_movements WHERE shift_id IN ($marks) '
          'ORDER BY created_at, id',
          piece,
        ),
      );
    }
    final currencies = await _currencies(db);
    // Sorted out by shift ONCE: a Z report of a year reads thousands of
    // shifts at a time (app 1.4.5), and looking through every line for
    // every shift would take seconds there.
    final cashOf = <int, List<Map<String, Object?>>>{};
    for (final cash in cashRows) {
      (cashOf[cash['shift_id'] as int] ??= []).add(cash);
    }
    final movesOf = <int, List<Map<String, Object?>>>{};
    for (final move in moveRows) {
      (movesOf[move['shift_id'] as int] ??= []).add(move);
    }

    final out = <Shift>[];
    for (final row in rows) {
      final id = row['id'] as int;
      final open = row['closed_at'] == null;
      final baseCode = row['base_currency_code'] as String;
      final baseDecimals = currencies[baseCode]?.decimals ?? 0;
      final stored = {
        for (final cash in cashOf[id] ?? const <Map<String, Object?>>[])
          cash['currency_code'] as String: _storedCash(cash, open: open),
      };
      final movements = [
        for (final move in movesOf[id] ?? const <Map<String, Object?>>[])
          CashMovement.fromMap(move),
      ];

      var lines = stored;
      if (open && live) {
        final moved = await _moved(db, id, baseCode);
        lines = {
          for (final code in {...stored.keys, ...moved.keys})
            code: ShiftCash(
              flow: (moved[code] ?? CashFlow(currencyCode: code))
                  .withOpening(stored[code]?.flow.openingMinor ?? 0),
            ),
        };
      }

      var adjustments = 0;
      for (final move in movements) {
        if (move.kind != CashMovementKind.adjustment) continue;
        adjustments += _toBase(
          move.amountMinor,
          decimals: currencies[move.currencyCode]?.decimals ?? 0,
          rate: stored[move.currencyCode]?.rate ??
              currencies[move.currencyCode]?.rate ??
              RateFraction.one,
          baseDecimals: baseDecimals,
        );
      }

      out.add(
        Shift.fromMap(
          row,
          adjustmentsBaseMinor: adjustments,
          cash: [
            for (final code in _ordered(lines.keys, baseCode)) lines[code]!,
          ],
          movements: movements,
        ),
      );
    }
    return out;
  }

  /// The shift [id] with everything about it: an open one with what moved
  /// so far, a closed one as it was written down.
  ///
  /// WHO MAY SEE IT (app 1.4.5, the role's scope for shifts): with [userId]
  /// only when it is that user's shift, with [deviceNo] only when it was
  /// opened on that device — otherwise null, exactly as for a shift that
  /// does not exist. Asked in the query, so that no screen can show a shift
  /// its user may not see by knowing its number. Both null: the query is
  /// what it always was.
  Future<Shift?> byId(int id, {int? userId, int? deviceNo}) async {
    final device = DeviceScope.stampWhere('opened_device_id', deviceNo);
    final rows = await _db.query(
      'shifts',
      where: [
        'id = ?',
        if (userId != null) 'owner_key = ?',
        ?device,
      ].join(' AND '),
      whereArgs: [id, ?userId],
      limit: 1,
    );
    final built = await _build(_db, rows, live: true);
    return built.isEmpty ? null : built.first;
  }

  /// The open shift of whoever is signed in on this device (in a shop
  /// without users: the shop's), or null.
  Future<Shift?> current() async {
    final id = await currentId();
    return id == null ? null : byId(id);
  }

  /// [current]'s id alone — one small query, for the sale screen.
  Future<int?> currentId() async {
    final rows = await _db.rawQuery(
      'SELECT s.id FROM shifts s, local_state l '
      'WHERE l.id = 1 AND s.closed_at IS NULL '
      'AND s.owner_key = COALESCE(l.user_id, 0) '
      'AND s.opened_device_id = CAST(l.device_no AS TEXT) LIMIT 1',
    );
    return rows.isEmpty ? null : rows.first['id'] as int;
  }

  /// Shifts, newest first. [from] / [to] (inclusive / exclusive) are about
  /// when a shift was OPENED — or CLOSED with [byClosing]. [userId] 0 = the
  /// shifts without a user. [open]: true = only open ones, false = only
  /// closed ones. An open shift comes with its floats only (see [byId] for
  /// what moved).
  ///
  /// [deviceNo] (app 1.4.1): only the shifts OPENED on that device (0 = the
  /// main device); null = every device's — on the main device the whole
  /// shop's, as they arrived from the others.
  ///
  /// "Newest first" is by the moment a shift was OPENED, then by id: the
  /// shifts of another device reach this database when that device is next
  /// in reach, hours or days after they were opened, and still belong where
  /// their time puts them. (On one device the two orders are the same.)
  /// [beforeId] continues below that shift in the same order. [limit] null
  /// = all of them (a report that adds them up).
  ///
  /// THE ROLE'S SCOPE (app 1.4.5) is asked with the same two parameters: a
  /// user who sees only their own shifts is [userId], one who sees only
  /// this device's is [deviceNo] — a scope never needs a second condition
  /// beside the filter it replaces.
  Future<List<Shift>> list({
    DateTime? from,
    DateTime? to,
    int? userId,
    bool? open,
    bool byClosing = false,
    int? beforeId,
    int? limit = pageSize,
    int? deviceNo,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    final column = byClosing ? 'closed_at' : 'opened_at';
    if (from != null) {
      where.add('$column >= ?');
      args.add(from.toUtc().millisecondsSinceEpoch);
    }
    if (to != null) {
      where.add('$column < ?');
      args.add(to.toUtc().millisecondsSinceEpoch);
    }
    if (userId != null) {
      where.add('owner_key = ?');
      args.add(userId);
    }
    if (open != null) {
      where.add(open ? 'closed_at IS NULL' : 'closed_at IS NOT NULL');
    }
    final device = DeviceScope.stampWhere('opened_device_id', deviceNo);
    if (device != null) where.add(device);
    if (beforeId != null) {
      const openedBefore = '(SELECT b.opened_at FROM shifts b WHERE b.id = ?)';
      where.add(
        '(opened_at < $openedBefore '
        'OR (opened_at = $openedBefore AND id < ?))',
      );
      args
        ..add(beforeId)
        ..add(beforeId)
        ..add(beforeId);
    }
    final rows = await _db.query(
      'shifts',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args,
      orderBy: 'opened_at DESC, id DESC',
      limit: limit,
    );
    return _build(_db, rows, live: false);
  }

  /// Every shift that is open on this device, whoever's it is.
  Future<List<Shift>> openShifts() async {
    final rows = await _db.rawQuery(
      'SELECT s.* FROM shifts s, local_state l '
      'WHERE l.id = 1 AND s.closed_at IS NULL '
      'AND s.opened_device_id = CAST(l.device_no AS TEXT) '
      'ORDER BY s.id DESC',
    );
    return _build(_db, rows, live: false);
  }

  /// THE OTHER OPEN SHIFTS (app 1.4.5): every shift that is open and is NOT
  /// the one in front of whoever is signed in here ([current]) — on the
  /// main device that is every other device's open drawer, as it arrived,
  /// and the other users' on this one. Newest first, floats only.
  ///
  /// This is what the main device's home screen was missing: its own user
  /// had no shift, so it said "no shift open" while a counter was selling
  /// into one.
  ///
  /// [userId] / [deviceNo]: the role's scope, as in [list] — only that
  /// user's (their shift on ANOTHER device), only that device's.
  Future<List<Shift>> otherOpenShifts({int? userId, int? deviceNo}) async {
    final rows = await _db.rawQuery(
      'SELECT s.* FROM shifts s, local_state l '
      'WHERE l.id = 1 AND s.closed_at IS NULL '
      'AND NOT (s.owner_key = COALESCE(l.user_id, 0) '
      'AND s.opened_device_id = CAST(l.device_no AS TEXT))'
      '${userId == null ? '' : ' AND s.owner_key = ?'}'
      '${DeviceScope.stamp('s.opened_device_id', deviceNo)} '
      'ORDER BY s.opened_at DESC, s.id DESC',
      [?userId],
    );
    return _build(_db, rows, live: false);
  }

  // ---- Opening ------------------------------------------------------------

  /// Opens a shift for whoever is signed in, with the float in each
  /// currency ([openingMinor]: currency code → minor units, >= 0). ONE OPEN
  /// SHIFT PER USER PER DEVICE: [ShiftAlreadyOpenException] otherwise.
  Future<Shift> open({Map<String, int> openingMinor = const {}}) async {
    final id = await _db.transaction((txn) async {
      final local = await _local(txn);
      final ownerKey = local.userId ?? 0;
      final existing = await txn.query(
        'shifts',
        columns: ['id'],
        where: 'closed_at IS NULL AND owner_key = ? AND opened_device_id = ?',
        whereArgs: [ownerKey, local.deviceId],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        throw ShiftAlreadyOpenException(existing.first['id'] as int);
      }
      for (final amount in openingMinor.values) {
        if (amount < 0) {
          throw ArgumentError.value(amount, 'openingMinor', 'must be >= 0');
        }
      }
      final baseCode = await SettingsRepository(txn)
          .getString(SettingsKeys.baseCurrencyCode);
      final userName = await _userName(txn, local.userId);
      final shiftNo =
          await const CounterRepository().next(txn, CounterRepository.shiftNo);
      final at = _now().toUtc().millisecondsSinceEpoch;
      final id = await txn.insert('shifts', {
        'shift_no': shiftNo,
        'series_prefix': local.prefix,
        'user_id': local.userId,
        'owner_key': ownerKey,
        'user_name': userName,
        'opened_device_id': local.deviceId,
        'opened_at': at,
        'base_currency_code': baseCode,
      });
      // The base currency always has a line; another one only with a float.
      final floats = {
        baseCode: openingMinor[baseCode] ?? 0,
        for (final entry in openingMinor.entries)
          if (entry.value > 0) entry.key: entry.value,
      };
      for (final entry in floats.entries) {
        await txn.insert('shift_cash', {
          'shift_id': id,
          'currency_code': entry.key,
          'opening_minor': entry.value,
        });
      }
      await AuditRepository(txn).log(
        AuditAction.shiftOpen,
        entityType: 'shift',
        entityId: id,
        at: _now(),
        details: {
          'shift_no': shiftNo,
          'user': userName,
          'opening': {
            for (final entry in floats.entries)
              if (entry.value > 0) entry.key: entry.value,
          },
        },
      );
      return id;
    });
    return (await byId(id))!;
  }

  // ---- Cash in / cash out / adjustments -----------------------------------

  Future<CashMovement> _move(
    CashMovementKind kind, {
    required int shiftId,
    required int amountMinor,
    required String currencyCode,
    required String reason,
    int? approvedByUserId,
  }) async {
    final why = reason.trim();
    if (why.isEmpty) {
      throw ArgumentError.value(reason, 'reason', 'a reason is required');
    }
    if (amountMinor == 0 ||
        (kind != CashMovementKind.adjustment && amountMinor < 0)) {
      throw ArgumentError.value(amountMinor, 'amountMinor', 'not an amount');
    }
    final id = await _db.transaction((txn) async {
      final rows = await txn.query(
        'shifts',
        where: 'id = ?',
        whereArgs: [shiftId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('no shift $shiftId');
      final closed = rows.first['closed_at'] != null;
      if (kind == CashMovementKind.adjustment) {
        if (!closed) throw ShiftStillOpenException(shiftId);
        // Only a currency the shift was counted in can be corrected.
        final line = await txn.query(
          'shift_cash',
          columns: ['id'],
          where: 'shift_id = ? AND currency_code = ?',
          whereArgs: [shiftId, currencyCode],
          limit: 1,
        );
        if (line.isEmpty) {
          throw ArgumentError.value(
            currencyCode,
            'currencyCode',
            'the shift has no such currency',
          );
        }
      } else if (closed) {
        throw ShiftClosedException(shiftId);
      }
      final id = await txn.insert('cash_movements', {
        'shift_id': shiftId,
        'kind': kind.db,
        'amount_minor': amountMinor,
        'currency_code': currencyCode,
        'reason': why,
        'approved_by_user_id': approvedByUserId,
        'created_at': _now().toUtc().millisecondsSinceEpoch,
      });
      await AuditRepository(txn).log(
        switch (kind) {
          CashMovementKind.cashIn => AuditAction.cashIn,
          CashMovementKind.cashOut => AuditAction.cashOut,
          CashMovementKind.adjustment => AuditAction.shiftAdjustment,
        },
        entityType: 'shift',
        entityId: shiftId,
        at: _now(),
        details: {
          'shift_no': rows.first['shift_no'],
          'user': rows.first['user_name'],
          // Not "amount": that key is an amount of the BASE currency.
          'cash_amount': amountMinor,
          'currency': currencyCode,
          'reason': why,
          'approved_by': await _userName(txn, approvedByUserId),
        },
      );
      return id;
    });
    final row = await _db.query(
      'cash_movements',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return CashMovement.fromMap(row.first);
  }

  /// Money put into the drawer of the OPEN shift [shiftId], with a reason.
  /// [approvedByUserId]: the manager who allowed it ("Ask a manager").
  Future<CashMovement> cashIn({
    required int shiftId,
    required int amountMinor,
    required String currencyCode,
    required String reason,
    int? approvedByUserId,
  }) =>
      _move(
        CashMovementKind.cashIn,
        shiftId: shiftId,
        amountMinor: amountMinor,
        currencyCode: currencyCode,
        reason: reason,
        approvedByUserId: approvedByUserId,
      );

  /// Money taken out of the drawer of the OPEN shift [shiftId].
  Future<CashMovement> cashOut({
    required int shiftId,
    required int amountMinor,
    required String currencyCode,
    required String reason,
    int? approvedByUserId,
  }) =>
      _move(
        CashMovementKind.cashOut,
        shiftId: shiftId,
        amountMinor: amountMinor,
        currencyCode: currencyCode,
        reason: reason,
        approvedByUserId: approvedByUserId,
      );

  /// Corrects the CLOSED shift [shiftId]: [amountMinor] is signed (+ = there
  /// was more money than was counted). The shift's own rows do not change;
  /// the entry stands next to them and is added to its over/short.
  Future<CashMovement> adjust({
    required int shiftId,
    required int amountMinor,
    required String currencyCode,
    required String reason,
    int? approvedByUserId,
  }) =>
      _move(
        CashMovementKind.adjustment,
        shiftId: shiftId,
        amountMinor: amountMinor,
        currencyCode: currencyCode,
        reason: reason,
        approvedByUserId: approvedByUserId,
      );

  // ---- Closing ------------------------------------------------------------

  /// Closes [shiftId] with what was counted. Every currency that has
  /// anything expected must be counted ([CurrencyNotCountedException]); one
  /// that has nothing and was not counted counts 0. [blind]: the expected
  /// amounts were not on screen. From here on the shift is never edited.
  Future<Shift> close(
    int shiftId, {
    required List<ShiftCount> counts,
    String? note,
    bool blind = false,
  }) async {
    await _db.transaction((txn) async {
      final rows = await txn.query(
        'shifts',
        where: 'id = ?',
        whereArgs: [shiftId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('no shift $shiftId');
      final shift = rows.first;
      if (shift['closed_at'] != null) throw ShiftClosedException(shiftId);
      final local = await _local(txn);
      final baseCode = shift['base_currency_code'] as String;
      final currencies = await _currencies(txn);
      final baseDecimals = currencies[baseCode]?.decimals ?? 0;

      final counted = <String, ShiftCount>{};
      for (final count in counts) {
        if (count.countedMinor < 0) {
          throw ArgumentError.value(count.countedMinor, 'counted', '>= 0');
        }
        counted[count.currencyCode] = count;
      }

      final lines = await txn.query(
        'shift_cash',
        where: 'shift_id = ?',
        whereArgs: [shiftId],
      );
      final lineIds = {
        for (final line in lines)
          line['currency_code'] as String: line['id'] as int,
      };
      final openings = {
        for (final line in lines)
          line['currency_code'] as String:
              (line['opening_minor'] as int?) ?? 0,
      };
      final moved = await _moved(txn, shiftId, baseCode);

      var differenceBase = 0;
      final differences = <String, int>{};
      final countedMoney = <String, int>{};
      for (final code in _ordered(
        {...openings.keys, ...moved.keys, ...counted.keys},
        baseCode,
      )) {
        final flow = (moved[code] ?? CashFlow(currencyCode: code))
            .withOpening(openings[code] ?? 0);
        final count = counted[code];
        if (count == null && flow.expectedMinor != 0) {
          throw CurrencyNotCountedException(code);
        }
        final countedMinor = count?.countedMinor ?? 0;
        final difference = overShortMinor(
          countedMinor: countedMinor,
          expectedMinor: flow.expectedMinor,
        );
        final currency = currencies[code];
        final rate = code == baseCode
            ? RateFraction.one
            : currency?.rate ?? RateFraction.one;
        final inBase = _toBase(
          difference,
          decimals: currency?.decimals ?? 0,
          rate: rate,
          baseDecimals: baseDecimals,
        );
        differenceBase += inBase;
        if (difference != 0) differences[code] = difference;
        if (countedMinor != 0) countedMoney[code] = countedMinor;
        final values = <String, Object?>{
          'sales_minor': flow.salesMinor,
          'refunds_minor': flow.refundsMinor,
          'payments_minor': flow.paymentsMinor,
          'expenses_minor': flow.expensesMinor,
          'cash_in_minor': flow.cashInMinor,
          'cash_out_minor': flow.cashOutMinor,
          // (Left empty where nothing was paid: a shop without purchases
          // writes the row it always wrote.)
          if (flow.suppliersMinor != 0) 'suppliers_minor': flow.suppliersMinor,
          'expected_minor': flow.expectedMinor,
          'counted_minor': countedMinor,
          'difference_minor': difference,
          'denominations': encodeCount(count?.denominations),
          'rate_num': rate.numerator,
          'rate_den': rate.denominator,
          'difference_base_minor': inBase,
        };
        final lineId = lineIds[code];
        if (lineId == null) {
          await txn.insert('shift_cash', {
            'shift_id': shiftId,
            'currency_code': code,
            'opening_minor': 0,
            ...values,
          });
        } else {
          await txn.update(
            'shift_cash',
            values,
            where: 'id = ?',
            whereArgs: [lineId],
          );
        }
      }

      final summary = await _summary(
        txn,
        shiftId,
        currencies: currencies,
        baseDecimals: baseDecimals,
      );
      final openedAt = shift['opened_at'] as int;
      final now = _now().toUtc().millisecondsSinceEpoch;
      final closerName = await _userName(txn, local.userId);
      final cleanNote = note?.trim() ?? '';
      // LAST: this is what freezes the shift and its lines.
      await txn.update(
        'shifts',
        {
          'closed_at': now < openedAt ? openedAt : now,
          'closed_by_user_id': local.userId,
          'closed_by_name': closerName,
          'blind_close': blind ? 1 : 0,
          'note': cleanNote.isEmpty ? null : cleanNote,
          'summary': summary.encode(),
          'difference_base_minor': differenceBase,
        },
        where: 'id = ?',
        whereArgs: [shiftId],
      );
      await AuditRepository(txn).log(
        AuditAction.shiftClose,
        entityType: 'shift',
        entityId: shiftId,
        at: _now(),
        details: {
          'shift_no': shift['shift_no'],
          'user': shift['user_name'],
          'closed_by': closerName,
          'blind': blind ? true : null,
          'counted': countedMoney.isEmpty ? null : countedMoney,
          'difference': differences.isEmpty ? null : differences,
          'difference_base': differenceBase,
        },
      );
    });
    return (await byId(shiftId))!;
  }

  // ---- Reports ------------------------------------------------------------

  /// THE Z REPORT OF A PERIOD (app 1.4.5): every shift OPENED in [from, to)
  /// — the day a shift belongs to is the day it was opened, as in the list
  /// — with its sums (`ZReport`: closed shifts are added up, an open one is
  /// listed and left out; one line per device).
  ///
  /// [deviceNo]: one device's report (0 = the main device); null = every
  /// device's, the whole shop on the main device. [userId]: one user's
  /// shifts (0 = the shifts without a user). The role's scope uses the same
  /// two, as in [list].
  ///
  /// All the shifts of the period are read — a sum of a page would be a
  /// wrong sum.
  Future<ZReport> zReport({
    required DateTime from,
    required DateTime to,
    int? userId,
    int? deviceNo,
  }) async =>
      ZReport(
        from: from,
        to: to,
        deviceNo: deviceNo,
        userId: userId,
        shifts: await list(
          from: from,
          to: to,
          userId: userId,
          deviceNo: deviceNo,
          limit: null,
        ),
      );

  /// Over/short per user of the shifts CLOSED in [from, to), adjustments
  /// included, largest shortage first.
  ///
  /// [deviceNo] (app 1.4.1): only the shifts of that device; null = all.
  Future<List<UserOverShort>> overShortByUser({
    required DateTime from,
    required DateTime to,
    int? deviceNo,
  }) async {
    final shifts = await list(
      from: from,
      to: to,
      open: false,
      byClosing: true,
      limit: 100000,
      deviceNo: deviceNo,
    );
    final names = <int, String?>{};
    final counts = <int, int>{};
    final over = <int, int>{};
    final short = <int, int>{};
    for (final shift in shifts) {
      final key = shift.userId ?? 0;
      names.putIfAbsent(key, () => shift.userName);
      counts[key] = (counts[key] ?? 0) + 1;
      final difference = shift.adjustedDifferenceBaseMinor ?? 0;
      if (difference > 0) over[key] = (over[key] ?? 0) + difference;
      if (difference < 0) short[key] = (short[key] ?? 0) + difference;
    }
    final out = [
      for (final key in counts.keys)
        UserOverShort(
          userId: key == 0 ? null : key,
          userName: names[key],
          shiftCount: counts[key]!,
          overBaseMinor: over[key] ?? 0,
          shortBaseMinor: short[key] ?? 0,
        ),
    ]..sort((a, b) => a.shortBaseMinor.compareTo(b.shortBaseMinor));
    return out;
  }
}
