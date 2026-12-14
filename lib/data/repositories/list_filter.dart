import 'package:sqflite/sqflite.dart';

import 'device_scope.dart';

/// WHOSE ROWS A LIST SHOWS (app 1.4.5): the rows one DEVICE recorded, the
/// rows one USER recorded, both, or — [none] — everybody's.
///
/// It is the ONE filter model of the lists that say who and where (the
/// invoices, the voided ones, the returns, a customer's ledger, the
/// expenses): what the filter bar of a list edits
/// (lib/features/reports/list_filter_bar.dart), what the scope of whoever
/// is signed in becomes (`UserSession.listScope`), and what every list
/// query takes. The DATES of a list stay with the list's own period
/// control: each had one before this existed.
///
/// WHERE A ROW COMES FROM is `DeviceScope` (the number block of a document,
/// the stamp of an expense) — nothing new is stored. WHO RECORDED IT is the
/// row's `created_by_user_id`, stamped by the database on every row
/// (`SyncSchema`).
///
/// NOTHING NARROWED = THE QUERY RUNS AS IT DID, CHARACTER FOR CHARACTER:
/// every piece of SQL here is the empty string for [none], so a shop with
/// one device and no users reads its lists exactly as before. Both numbers
/// are numbers of ours, never a person's text: they are written INTO the
/// statement, so the `?` arguments of a query are the same with and
/// without them.
class ListFilter {
  const ListFilter({this.deviceNo, this.userId});

  /// Every device's and every user's rows.
  static const ListFilter none = ListFilter();

  /// Only the rows of this device (0 = the main device); null = every
  /// device's.
  final int? deviceNo;

  /// Only the rows this user recorded; null = whoever recorded them.
  final int? userId;

  bool get isNone => deviceNo == null && userId == null;

  /// With another device (null = every device).
  ListFilter withDevice(int? deviceNo) =>
      ListFilter(deviceNo: deviceNo, userId: userId);

  /// With another user (null = everybody).
  ListFilter withUser(int? userId) =>
      ListFilter(deviceNo: deviceNo, userId: userId);

  String _user(String column) => userId == null ? '' : ' AND $column = $userId';

  /// ` AND the invoice [i] is this device's and this user's`, or nothing.
  /// A VOID counts with its invoice: whoever sold it, wherever.
  String invoices(String i) => '${DeviceScope.number('$i.invoice_no', deviceNo)}'
      '${_user('$i.created_by_user_id')}';

  /// ` AND the return document [r] is…`, or nothing.
  String returns(String r) => '${DeviceScope.number('$r.return_no', deviceNo)}'
      '${_user('$r.created_by_user_id')}';

  /// ` AND the ledger entry [t] is…`, or nothing.
  String ledger(String t) =>
      '${DeviceScope.ledger(t, deviceNo)}${_user('$t.created_by_user_id')}';

  /// ` AND the expense [e] is…`, or nothing. ([e] may be empty: the bare
  /// column names of a query without an alias.)
  String expenses([String e = '']) {
    final dot = e.isEmpty ? '' : '$e.';
    return '${DeviceScope.stamp('${dot}device_id', deviceNo)}'
        '${_user('${dot}created_by_user_id')}';
  }

  /// One of the pieces above as a condition of its own (no leading AND) for
  /// a query that joins its conditions itself; null when it is empty.
  static String? condition(String piece) =>
      piece.isEmpty ? null : piece.substring(' AND '.length);

  @override
  bool operator ==(Object other) =>
      other is ListFilter &&
      other.deviceNo == deviceNo &&
      other.userId == userId;

  @override
  int get hashCode => Object.hash(deviceNo, userId);

  @override
  String toString() => 'ListFilter(device: $deviceNo, user: $userId)';
}

/// THE NAME OF WHOEVER RECORDED A ROW, joined into a list's own query (one
/// query for the page, never one per row): `users.name` by the row's
/// `created_by_user_id` — today's name of that user, the same one the
/// filter bar offers; a removed user keeps the row and the name.
abstract final class RowAuthor {
  /// The column a model reads the name from.
  static const String column = 'created_by_name';

  /// `(the name of the user in [idColumn]) AS [as]` — one column of a
  /// SELECT list.
  static String expression(String idColumn, {String as = column}) =>
      '(SELECT ru.name FROM users ru WHERE ru.id = $idColumn) AS $as';

  /// `, ` and [expression] — a piece to append to a SELECT list.
  static String select(String idColumn, {String as = column}) =>
      ', ${expression(idColumn, as: as)}';
}

/// A user as a list's filter offers them.
class ListUser {
  const ListUser({required this.id, required this.name, this.removed = false});

  final int id;
  final String name;

  /// Removed from the shop's users: still offered, because rows carry
  /// their name.
  final bool removed;
}

/// THE USERS A LIST'S FILTER OFFERS: every user of the shop, and a REMOVED
/// one only while rows of [table] are theirs (`created_by_user_id`) — the
/// owner first, then by name.
Future<List<ListUser>> listUsersOf(DatabaseExecutor db, String table) async {
  final rows = await db.rawQuery(
    'SELECT u.id, u.name, u.removed_at FROM users u '
    'WHERE u.removed_at IS NULL OR EXISTS '
    '(SELECT 1 FROM $table x WHERE x.created_by_user_id = u.id) '
    'ORDER BY u.is_primary DESC, u.name COLLATE NOCASE ASC, u.id ASC',
  );
  return [
    for (final row in rows)
      ListUser(
        id: row['id']! as int,
        name: row['name']! as String,
        removed: row['removed_at'] != null,
      ),
  ];
}

/// User [id] as a filter names them, removed or not — for a user who is
/// CHOSEN in a filter but not among [listUsersOf] of the list on screen (a
/// removed user with invoices and no returns, when the archive goes from
/// its invoices to its returns). Null when there is no such user.
Future<ListUser?> listUserById(DatabaseExecutor db, int id) async {
  final rows = await db.rawQuery(
    'SELECT u.id, u.name, u.removed_at FROM users u WHERE u.id = ?',
    [id],
  );
  if (rows.isEmpty) return null;
  final row = rows.first;
  return ListUser(
    id: row['id']! as int,
    name: row['name']! as String,
    removed: row['removed_at'] != null,
  );
}
