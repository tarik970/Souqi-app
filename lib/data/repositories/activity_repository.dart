import 'package:sqflite/sqflite.dart';

import '../../core/utils/normalize.dart';
import '../../domain/models/activity.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import 'activity_index.dart';
import 'audit_repository.dart';
import 'device_scope.dart';

/// Whose lines a reader may see at all (`ActivityScope`), as this database
/// knows them.
typedef ActivityReach = ({int? userId, int? deviceNo});

/// READING THE ACTIVITY LOG (app 2.0.4): newest first, page by page, filtered
/// — also with half a million lines, and WITHOUT EVER HOLDING UP A SALE: the
/// log is walked down in short steps ([_indexStep], [_rowStep] lines each), so
/// that whatever the till wants from the database comes in between two of
/// them.
class ActivityRepository {
  ActivityRepository(this._db);

  final DatabaseExecutor _db;

  static const int pageSize = 60;

  /// Lines looked at in one step where the index alone decides…
  static const int _indexStep = 20000;

  /// …and where the line itself has to be read (a text, a product).
  static const int _rowStep = 3000;

  /// A product with more lines of sales than this is found by walking down
  /// the log: a page is full soon.
  static const int _manyLines = 3000;

  static int _ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

  // ---- Whose ------------------------------------------------------------------

  /// [scope] of the role of user [reader] in ids of this database. A user it
  /// names who is not here: nobody's lines (-1), never everybody's.
  Future<ActivityReach> reach(ActivityScope? scope, {int? reader}) async {
    if (scope == ActivityScope.all) return (userId: null, deviceNo: null);
    if (scope?.deviceNo case final device?) {
      return (userId: null, deviceNo: device);
    }
    if (scope?.userUuid case final uuid?) {
      final bytes = SyncSchema.uuidFromText(uuid);
      final rows = bytes == null
          ? const <Map<String, Object?>>[]
          : await _db.query(
              'users',
              columns: ['id'],
              where: 'uuid = ?',
              whereArgs: [bytes],
              limit: 1,
            );
      return (
        userId: rows.isEmpty ? -1 : rows.first['id']! as int,
        deviceNo: null,
      );
    }
    return (userId: scope == null ? -1 : reader ?? -1, deviceNo: null);
  }

  /// The scope "only this user" of the user with [id]; null = no such user.
  Future<ActivityScope?> scopeOfUser(int id) async {
    final rows = await _db.query(
      'users',
      columns: ['uuid'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    final uuid = rows.isEmpty ? null : rows.first['uuid'];
    final text = uuid == null ? null : SyncSchema.uuidText(uuid);
    return text == null ? null : ActivityScope.user(text);
  }

  // ---- The conditions -----------------------------------------------------------

  static String _names(Iterable<String> actions) =>
      actions.map((a) => "'$a'").join(', ');

  /// What user [id] did — and the wrong PINs that were tried for them (there
  /// nobody is signed in).
  static String _byUser(int id) => "(a.created_by_user_id = $id OR (a.action = "
      "'${AuditAction.pinFailed.db}' AND a.entity_type = 'user' "
      'AND a.entity_id = $id))';

  /// Documents whose lines name a product.
  static const Map<String, (String, String)> _linesOf = {
    'invoice': ('invoice_items', 'invoice_id'),
    'return': ('invoice_return_items', 'return_id'),
    'purchase': ('purchase_items', 'purchase_id'),
    'order': ('purchase_order_items', 'order_id'),
    'transfer': ('stock_transfer_items', 'transfer_id'),
  };

  /// The conditions of [filter] but the text, the product and the dates; the
  /// numbers are ours and written into the statement.
  static List<String> _plain(ActivityFilter filter, ActivityReach reach) => [
        if (reach.userId case final id?) _byUser(id),
        if (reach.deviceNo case final no?) ?_device(no),
        if (filter.userId case final id?) _byUser(id),
        if (filter.deviceNo case final no?) ?_device(no),
        if (filter.wanted case final actions?) 'a.action IN (${_names(actions)})',
        if (filter.customerId case final id?) 'a.customer_id = $id',
        if (filter.minAmount case final min?) 'abs(a.amount_minor) >= $min',
        if (filter.maxAmount case final max?) 'abs(a.amount_minor) <= $max',
      ];

  static String? _device(int no) =>
      // (A device that never shared stamps nothing: it is the main device.)
      no == 0
          ? "(a.device_id = '0' OR a.device_id IS NULL)"
          : DeviceScope.stampWhere('a.device_id', no);

  static String _like(String text) =>
      "'%${text.replaceAll('!', '!!').replaceAll('%', '!%').replaceAll('_', '!_').replaceAll("'", "''")}%' "
      "ESCAPE '!'";

  /// EVERY WORD MUST BE FOUND: in what the line is looked up by, as the number
  /// of its document, in the name of whoever did it, of the device, or in the
  /// words of the action ([labels]: how the app calls it, by its stored name).
  Future<List<String>> _text(String typed, Map<String, String> labels) async {
    final words = ActivityIndex.words(typed);
    if (words.isEmpty) return const [];
    final users = await _db.query('users', columns: ['id', 'name']);
    final devices =
        await _db.query('devices', columns: ['device_no', 'name', 'prefix']);
    final said = {
      for (final MapEntry(:key, :value) in labels.entries)
        key: normalizeName(value),
    };
    return [
      for (final word in words)
        () {
          final number = ActivityIndex.documentOf(word);
          final digits = RegExp(r'^\d+$').hasMatch(word);
          final actions = [
            for (final MapEntry(:key, :value) in said.entries)
              if (value.contains(word)) key,
          ];
          final people = [
            for (final user in users)
              if (normalizeName(user['name']! as String).contains(word))
                user['id'],
          ];
          final counters = [
            for (final device in devices)
              if (normalizeName('${device['name']}').contains(word) ||
                  normalizeName('${device['prefix']}') == word)
                "'${device['device_no']}'",
          ];
          final any = [
            if (number != null) 'a.search LIKE ${_like('#$number ')}',
            // (A short number only as a word of its own, "Sami 2": in the
            // middle of others 7 is in half the lines.)
            if (!digits || word.length >= 3)
              'a.search LIKE ${_like(word)}'
            else
              "' ' || a.search LIKE ${_like(' $word ')}",
            if (actions.isNotEmpty) 'a.action IN (${_names(actions)})',
            if (people.isNotEmpty)
              'a.created_by_user_id IN (${people.join(', ')})',
            if (counters.isNotEmpty)
              'a.device_id IN (${counters.join(', ')})',
          ];
          return any.isEmpty ? '0' : '(${any.join(' OR ')})';
        }(),
    ];
  }

  // ---- A page ------------------------------------------------------------------------

  /// The page of [filter] under [after] (null = the newest). [cancelled] is
  /// asked between two steps: another filter was chosen.
  Future<ActivityPage> page(
    ActivityFilter filter, {
    ActivityReach reach = (userId: null, deviceNo: null),
    ActivityCursor? after,
    int limit = pageSize,
    Map<String, String> labels = const {},
    bool Function()? cancelled,
  }) async {
    final conditions = [
      ..._plain(filter, reach),
      ...await _text(filter.text, labels),
      if (filter.from case final from?) 'a.created_at >= ${_ms(from)}',
    ];
    var below = after ??
        (at: filter.to == null ? 1 << 62 : _ms(filter.to!) - 1, id: 1 << 62);
    // Everything about one customer or one product is together in an index of
    // its own.
    final product = filter.productId;
    final direct = product != null
        ? !await _isMany(product)
        : filter.customerId != null;
    final wanted = limit + 1;
    final found = <ActivityCursor>[];
    if (direct) {
      found.addAll(await _direct(product, conditions, below, wanted));
    } else {
      if (product != null) {
        conditions.add(
          '(a.product_id = $product OR '
          '${[
            for (final MapEntry(key: type, value: (table, parent))
                in _linesOf.entries)
              "(a.entity_type = '$type' AND EXISTS (SELECT 1 FROM $table t "
                  'WHERE t.$parent = a.entity_id AND t.product_id = $product))',
          ].join(' OR ')})',
        );
      }
      final step = filter.text.isNotEmpty || product != null
          ? _rowStep
          : _indexStep;
      while (found.length < wanted) {
        if (cancelled?.call() ?? false) return ActivityPage.empty;
        final end = await _stepEnd(below, step, filter.from);
        found.addAll(
          await _ids(conditions, below, end, wanted - found.length),
        );
        if (end == null) break;
        below = end;
      }
    }
    final more = found.length > limit;
    final shown = more ? found.sublist(0, limit) : found;
    return ActivityPage(
      entries: await _read([for (final line in shown) line.id]),
      next: more ? shown.last : null,
    );
  }

  static String _under(ActivityCursor below) =>
      'a.created_at <= ${below.at} AND (a.created_at < ${below.at} '
      'OR a.id < ${below.id})';

  static List<ActivityCursor> _cursors(List<Map<String, Object?>> rows) => [
        for (final row in rows)
          (at: row['created_at']! as int, id: row['id']! as int),
      ];

  /// The line [step] lines below [below]; null when there are fewer.
  Future<ActivityCursor?> _stepEnd(
    ActivityCursor below,
    int step,
    DateTime? from,
  ) async {
    final rows = await _db.rawQuery(
      'SELECT a.created_at, a.id FROM audit_log a INDEXED BY idx_audit_time '
      'WHERE ${_under(below)}'
      '${from == null ? '' : ' AND a.created_at >= ${_ms(from)}'} '
      'ORDER BY a.created_at DESC, a.id DESC LIMIT 1 OFFSET ${step - 1}',
    );
    return rows.isEmpty ? null : _cursors(rows).first;
  }

  /// The lines between [below] and [end] (inclusive) that hold.
  Future<List<ActivityCursor>> _ids(
    List<String> conditions,
    ActivityCursor below,
    ActivityCursor? end,
    int limit,
  ) async =>
      _cursors(
        await _db.rawQuery(
          'SELECT a.id, a.created_at FROM audit_log a '
          'INDEXED BY idx_audit_time WHERE ${_under(below)}'
          '${end == null ? '' : ' AND a.created_at >= ${end.at} '
              'AND (a.created_at > ${end.at} OR a.id >= ${end.id})'}'
          '${conditions.map((c) => ' AND $c').join()} '
          'ORDER BY a.created_at DESC, a.id DESC LIMIT $limit',
        ),
      );

  /// Everything about [product] — or, null, about the customer the
  /// conditions name.
  Future<List<ActivityCursor>> _direct(
    int? product,
    List<String> conditions,
    ActivityCursor below,
    int limit,
  ) async {
    final where = '${_under(below)}${conditions.map((c) => ' AND $c').join()}';
    if (product == null) {
      return _cursors(
        await _db.rawQuery(
          'SELECT a.id, a.created_at FROM audit_log a '
          'INDEXED BY idx_audit_customer WHERE $where '
          'ORDER BY a.created_at DESC, a.id DESC LIMIT $limit',
        ),
      );
    }
    return _cursors(
      await _db.rawQuery(
        'SELECT id, created_at FROM ('
        'SELECT a.id AS id, a.created_at AS created_at FROM audit_log a '
        'WHERE a.product_id = $product AND $where '
        '${[
          for (final MapEntry(key: type, value: (table, parent))
              in _linesOf.entries)
            'UNION SELECT a.id, a.created_at FROM $table t '
                "JOIN audit_log a ON a.entity_id = t.$parent "
                "AND a.entity_type = '$type' "
                'WHERE t.product_id = $product AND $where ',
        ].join()}'
        ') ORDER BY created_at DESC, id DESC LIMIT $limit',
      ),
    );
  }

  Future<bool> _isMany(int product) async {
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) AS n FROM (SELECT 1 FROM invoice_items '
      'WHERE product_id = ? LIMIT ${_manyLines + 1})',
      [product],
    );
    return (rows.first['n']! as int) > _manyLines;
  }

  Future<List<AuditEntry>> _read(List<int> ids) async {
    if (ids.isEmpty) return const [];
    final audit = AuditRepository(_db);
    final byId = <int, AuditEntry>{};
    for (final entry in await audit.byIds(ids)) {
      byId[entry.id] = entry;
    }
    return [for (final id in ids) ?byId[id]];
  }

  // ---- All of it -----------------------------------------------------------------------

  /// How many lines an export reads at once.
  static const int _exportPage = 500;

  /// Every line of [filter], newest first, in pages, at most [max] — for a
  /// file. True: there were more.
  Future<({List<AuditEntry> entries, bool more})> all(
    ActivityFilter filter, {
    required int max,
    ActivityReach reach = (userId: null, deviceNo: null),
    Map<String, String> labels = const {},
  }) async {
    final out = <AuditEntry>[];
    ActivityCursor? after;
    while (true) {
      final left = max - out.length;
      final page = await this.page(
        filter,
        reach: reach,
        after: after,
        labels: labels,
        limit: left < _exportPage ? left : _exportPage,
      );
      out.addAll(page.entries);
      after = page.next;
      if (after == null) return (entries: out, more: false);
      if (out.length >= max) return (entries: out, more: true);
    }
  }

  /// Since when sales are in the log; null = none is yet.
  Future<DateTime?> completeSince() async {
    final rows = await _db.rawQuery(
      'SELECT MIN(created_at) AS at FROM audit_log WHERE action = ?',
      [AuditAction.sale.db],
    );
    final at = rows.first['at'] as int?;
    return at == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(at, isUtc: true);
  }
}
