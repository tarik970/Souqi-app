import 'package:sqflite/sqflite.dart';

import 'device_scope.dart';
import 'shift_repository.dart';
import 'stats_repository.dart';

/// What ONE user did in a period (app 1.3.0), every amount in the BASE
/// currency, from the figures the rows stored when they were written.
class UserFigures {
  const UserFigures({
    required this.userId,
    required this.userName,
    this.invoiceCount = 0,
    this.salesBaseMinor = 0,
    this.discountCount = 0,
    this.discountBaseMinor = 0,
    this.returnCount = 0,
    this.returnsBaseMinor = 0,
    this.voidCount = 0,
    this.voidsBaseMinor = 0,
    this.shiftCount = 0,
    this.overBaseMinor = 0,
    this.shortBaseMinor = 0,
  });

  /// Null = what was written before the shop had users (or while nobody was
  /// signed in): one line of its own, never somebody's.
  final int? userId;

  /// The user's name as it is today; null for the line without a user.
  final String? userName;

  /// The invoices this user made in the period that were not voided, and
  /// the sum of their stored base totals — the same sales the statistics
  /// above the table count. Returns are NOT taken off.
  final int invoiceCount;
  final int salesBaseMinor;

  /// How many of those invoices carry a discount, and the discounts in base
  /// currency (each with its invoice's own rate).
  final int discountCount;
  final int discountBaseMinor;

  /// The return documents this user made in the period — whoever sold the
  /// invoice, whenever — and what they gave back.
  final int returnCount;
  final int returnsBaseMinor;

  /// The invoices this user VOIDED in the period — whoever made them,
  /// whenever — and what they were worth.
  final int voidCount;
  final int voidsBaseMinor;

  /// The user's shifts that were CLOSED in the period: those that ended
  /// over, added up (>= 0), and those that ended short (<= 0), corrections
  /// included. All zero while shifts are not used.
  final int shiftCount;
  final int overBaseMinor;
  final int shortBaseMinor;

  int get overShortBaseMinor => overBaseMinor + shortBaseMinor;

  bool get isEmpty =>
      invoiceCount == 0 &&
      discountCount == 0 &&
      returnCount == 0 &&
      voidCount == 0 &&
      shiftCount == 0;

  UserFigures _with({
    int? invoiceCount,
    int? salesBaseMinor,
    int? discountCount,
    int? discountBaseMinor,
    int? returnCount,
    int? returnsBaseMinor,
    int? voidCount,
    int? voidsBaseMinor,
    int? shiftCount,
    int? overBaseMinor,
    int? shortBaseMinor,
  }) =>
      UserFigures(
        userId: userId,
        userName: userName,
        invoiceCount: invoiceCount ?? this.invoiceCount,
        salesBaseMinor: salesBaseMinor ?? this.salesBaseMinor,
        discountCount: discountCount ?? this.discountCount,
        discountBaseMinor: discountBaseMinor ?? this.discountBaseMinor,
        returnCount: returnCount ?? this.returnCount,
        returnsBaseMinor: returnsBaseMinor ?? this.returnsBaseMinor,
        voidCount: voidCount ?? this.voidCount,
        voidsBaseMinor: voidsBaseMinor ?? this.voidsBaseMinor,
        shiftCount: shiftCount ?? this.shiftCount,
        overBaseMinor: overBaseMinor ?? this.overBaseMinor,
        shortBaseMinor: shortBaseMinor ?? this.shortBaseMinor,
      );
}

/// The users' figures of one period.
class UserReport {
  const UserReport({
    required this.from,
    required this.to,
    required this.rows,
    required this.withShifts,
  });

  /// [from] inclusive, [to] exclusive.
  final DateTime from;
  final DateTime to;

  /// Whoever did anything in the period: the biggest sales first, the line
  /// without a user last. A user with nothing in the period is not listed.
  final List<UserFigures> rows;

  /// Over / short was asked for (shifts are licensed and switched on).
  final bool withShifts;

  bool get isEmpty => rows.isEmpty;
}

/// SALES, RETURNS, DISCOUNTS, VOIDS AND OVER/SHORT PER USER (app 1.3.0).
///
/// Who did it is what the database stamped on the row when it was written
/// (`created_by_user_id`, and `voided_by_user_id` for a void — see
/// `SyncSchema`), so nothing here depends on who is signed in today. Three
/// grouped range reads on the indexes the statistics already use
/// (`idx_invoices_created`, `idx_returns_created`, `idx_invoices_voided`),
/// in SQL that sqlite 3.9 knows.
///
/// What an ARCHIVED period removed is not in these figures: the archive
/// keeps the sums of a day, not who made them (like the tables of products
/// and customers on the statistics screen).
class UserReportRepository {
  UserReportRepository(this._db);

  final Database _db;

  /// Whether this shop has (or ever had) users: there is a row to tell
  /// them apart by. A removed user still counts — what they sold last
  /// month is theirs.
  Future<bool> shopHasUsers() async =>
      (await _db.rawQuery('SELECT 1 FROM users LIMIT 1')).isNotEmpty;

  /// [withShifts]: also the over / short of the shifts closed in the period
  /// (the caller asks only while shifts are licensed and switched on).
  ///
  /// [deviceNo] (app 1.4.1): only what was done ON that device — its
  /// invoices and returns by their numbers, its shifts; a VOID counts with
  /// the invoice it voids (`DeviceScope`). Null = every device.
  Future<UserReport> report({
    required DateTime from,
    required DateTime to,
    required int baseDecimals,
    bool withShifts = false,
    int? deviceNo,
  }) async {
    final ofDevice = DeviceScope.number('i.invoice_no', deviceNo);
    final range = [
      from.toUtc().millisecondsSinceEpoch,
      to.toUtc().millisecondsSinceEpoch,
    ];
    final sales = await _db.rawQuery(
      'SELECT i.created_by_user_id AS uid, COUNT(*) AS n, '
      'COALESCE(SUM(i.total_base_minor), 0) AS total, '
      'COALESCE(SUM(CASE WHEN i.discount_minor > 0 THEN 1 ELSE 0 END), 0) '
      'AS discount_n, '
      'COALESCE(SUM(${StatsRepository.discountBaseSql(baseDecimals)}), 0) '
      'AS discount '
      'FROM invoices i LEFT JOIN currencies c ON c.code = i.currency_code '
      'WHERE i.created_at >= ? AND i.created_at < ? AND i.voided_at IS NULL'
      '$ofDevice '
      'GROUP BY i.created_by_user_id',
      range,
    );
    final returns = await _db.rawQuery(
      'SELECT r.created_by_user_id AS uid, COUNT(*) AS n, '
      'COALESCE(SUM(r.refund_base_minor), 0) AS total '
      'FROM invoice_returns r '
      'WHERE r.created_at >= ? AND r.created_at < ?'
      '${DeviceScope.number('r.return_no', deviceNo)} '
      'GROUP BY r.created_by_user_id',
      range,
    );
    // `voided_at IS NOT NULL` is what lets sqlite 3.9 use the partial index
    // of the voided invoices.
    final voids = await _db.rawQuery(
      'SELECT i.voided_by_user_id AS uid, COUNT(*) AS n, '
      'COALESCE(SUM(i.total_base_minor), 0) AS total '
      'FROM invoices i '
      'WHERE i.voided_at IS NOT NULL AND i.voided_at >= ? AND i.voided_at < ?'
      '$ofDevice '
      'GROUP BY i.voided_by_user_id',
      range,
    );
    final overShort = withShifts
        ? await ShiftRepository(_db).overShortByUser(
            from: from,
            to: to,
            deviceNo: deviceNo,
          )
        : const <UserOverShort>[];

    // 0 stands for "no user" while the lines are put together.
    final lines = <int, UserFigures>{};
    final names = <int, String>{
      for (final row in await _db.query('users', columns: ['id', 'name']))
        row['id']! as int: row['name']! as String,
    };
    UserFigures line(int? userId, {String? fallbackName}) {
      final key = userId ?? 0;
      return lines[key] ??= UserFigures(
        userId: userId,
        userName: userId == null ? null : (names[userId] ?? fallbackName),
      );
    }

    int number(Object? value) => (value as int?) ?? 0;

    for (final row in sales) {
      final uid = row['uid'] as int?;
      lines[uid ?? 0] = line(uid)._with(
        invoiceCount: number(row['n']),
        salesBaseMinor: number(row['total']),
        discountCount: number(row['discount_n']),
        discountBaseMinor: number(row['discount']),
      );
    }
    for (final row in returns) {
      final uid = row['uid'] as int?;
      lines[uid ?? 0] = line(uid)._with(
        returnCount: number(row['n']),
        returnsBaseMinor: number(row['total']),
      );
    }
    for (final row in voids) {
      final uid = row['uid'] as int?;
      lines[uid ?? 0] = line(uid)._with(
        voidCount: number(row['n']),
        voidsBaseMinor: number(row['total']),
      );
    }
    for (final entry in overShort) {
      final uid = entry.userId;
      lines[uid ?? 0] = line(uid, fallbackName: entry.userName)._with(
        shiftCount: entry.shiftCount,
        overBaseMinor: entry.overBaseMinor,
        shortBaseMinor: entry.shortBaseMinor,
      );
    }

    final rows = [
      for (final figures in lines.values)
        if (!figures.isEmpty) figures,
    ]..sort((a, b) {
        // The line without a user is last, whatever it sold.
        if ((a.userId == null) != (b.userId == null)) {
          return a.userId == null ? 1 : -1;
        }
        final bySales = b.salesBaseMinor.compareTo(a.salesBaseMinor);
        if (bySales != 0) return bySales;
        final byName = (a.userName ?? '').compareTo(b.userName ?? '');
        if (byName != 0) return byName;
        return (a.userId ?? 0).compareTo(b.userId ?? 0);
      });
    return UserReport(from: from, to: to, rows: rows, withShifts: withShifts);
  }
}
