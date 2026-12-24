import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../db/sync_schema.dart';
import '../repositories/sync_repository.dart';
import 'field_copy.dart';
import 'sync_spec.dart';

/// A piece of a device's change log, as rows.
class SyncBatch {
  const SyncBatch({
    required this.from,
    required this.upTo,
    required this.head,
    required this.rows,
  });

  factory SyncBatch.fromJson(Map<String, Object?> json) => SyncBatch(
        from: json['from']! as int,
        upTo: json['upTo']! as int,
        head: json['head']! as int,
        rows: [
          for (final row in (json['rows'] as List?) ?? const [])
            WireRow.fromJson((row as Map).cast<String, Object?>()),
        ],
      );

  /// The reader's position this batch continues from…
  final int from;

  /// …and where it is after it: every change up to this line is in the
  /// rows of this batch or of an earlier one.
  final int upTo;

  /// The last line of the sender's log when the batch was read. `upTo ==
  /// head` = the reader has everything.
  final int head;
  final List<WireRow> rows;

  bool get reachesHead => upTo >= head;

  Map<String, Object?> toJson() => {
        'from': from,
        'upTo': upTo,
        'head': head,
        'rows': [for (final row in rows) row.toJson()],
      };
}

/// The reader asked for lines the log no longer has (`SyncRepository.floor`):
/// it must take a whole copy of the shop again.
class SyncLogCutException implements Exception {
  const SyncLogCutException(this.after, this.floor);

  final int after;
  final int floor;

  @override
  String toString() => 'SyncLogCutException(after: $after, floor: $floor)';
}

/// The lines of the log about one row, as [SyncLines.of] found them.
class RowLines {
  /// Whether one of them says the row was MADE.
  bool made = false;

  /// The columns the lines say changed (`WireRow.allColumns` when one of
  /// them does not say which).
  int cols = 0;

  /// The same for the lines NOT written for [SyncLines.of]'s `device`.
  int others = 0;

  /// [others] without the lines that MADE the row (app 1.4.3): what the
  /// others CHANGED, for a device that holds the row and so has seen its
  /// making (`SyncReceiver`'s merge).
  int othersChanged = 0;

  /// Every line was written for that device.
  bool allOwn = true;
}

/// Reads the lines of a change log about given rows.
abstract final class SyncLines {
  static String key(Object? tbl, Object? uuid) =>
      '$tbl:${SyncSchema.uuidText(uuid)}';

  /// For each row of [lines] (rows of `change_log` with `tbl` and
  /// `row_uuid`): what ALL its lines after [after] say together. [device]:
  /// whose lines are "its own".
  static Future<Map<String, RowLines>> of(
    DatabaseExecutor db,
    List<Map<String, Object?>> lines, {
    required int after,
    int? device,
  }) async {
    final out = <String, RowLines>{};
    for (var i = 0; i < lines.length; i += 100) {
      final part =
          lines.sublist(i, i + 100 > lines.length ? lines.length : i + 100);
      final rows = await db.rawQuery(
        'SELECT tbl, row_uuid, op, cols, device_no FROM change_log '
        'WHERE seq > ? AND '
        '(${List.filled(part.length, '(tbl = ? AND row_uuid = ?)').join(' OR ')})',
        [
          after,
          for (final line in part) ...[line['tbl'], line['row_uuid']],
        ],
      );
      for (final row in rows) {
        final entry = out[key(row['tbl'], row['row_uuid'])] ??= RowLines();
        final op = row['op'];
        final cols = row['cols'] as int?;
        final mask = op == SyncSchema.opUpdate && cols != null
            ? cols
            : WireRow.allColumns;
        if (op == SyncSchema.opInsert) entry.made = true;
        entry.cols |= mask;
        if (device == null || row['device_no'] != device) {
          entry.allOwn = false;
          entry.others |= mask;
          if (op != SyncSchema.opInsert) entry.othersChanged |= mask;
        }
      }
    }
    return out;
  }
}

/// READS THE CHANGE LOG AS ROWS FOR ANOTHER DEVICE (the Hub's side of a
/// pull).
///
/// STATE, NOT OPERATIONS: a line of the log only says THAT a row changed.
/// What travels is the row as it is now.
///
/// A ROW TRAVELS AT ITS NEWEST LINE, AND ONLY THERE. The lines of the log,
/// read in order, are a history every step of which the database accepted.
/// A row sent at an OLDER line of its own would arrive in a state from the
/// future of that line — a shift already closed arriving before the cash
/// rows that were counted while it was open — and the receiver's own rules
/// would refuse what follows. Sent at its newest line, in the order of the
/// log, every row arrives in a state the rows before it allow. (A row that
/// changes again later has a new newest line and travels again.)
///
/// WHAT A DEVICE SENT ITSELF IS NOT SENT BACK TO IT (app 1.4b). A line of
/// the Hub's log carries the number of the device the change came from; a
/// row all of whose lines since the reader's position are the reader's own
/// is, on the Hub, exactly what that device sent — the Hub writes such a
/// line under the device's number only then (`SyncReceiver`). A row with a
/// line of anybody else's travels, and says which columns the others
/// changed ([WireRow.others]).
///
/// One batch is read in ONE transaction: the lines and the rows are of the
/// same moment.
class SyncReader {
  SyncReader(this._db);

  final Database _db;

  /// How many rows one batch holds at most: small enough that neither side
  /// holds its database for long.
  static const int defaultLimit = 400;

  final Map<String, SyncRowSql> _sql = {};

  /// The rows changed after line [after], oldest first, at most [limit].
  /// [forDevice]: the device that asks. Throws [SyncLogCutException] when
  /// lines after [after] were cut.
  ///
  /// [view]: the device is a field phone (app 2.0.7, `FieldCopy`): rows it
  /// does not hold are passed over without a word, and what is withheld of
  /// the others is not in them.
  Future<SyncBatch> read({
    required int after,
    int limit = defaultLimit,
    int? forDevice,
    FieldView? view,
  }) =>
      _db.transaction((txn) async {
        final floorRows = await txn.query(
          'counters',
          columns: ['value'],
          where: 'name = ?',
          whereArgs: const [SyncRepository.floorCounter],
          limit: 1,
        );
        final floor =
            floorRows.isEmpty ? 0 : (floorRows.first['value'] as int?) ?? 0;
        if (after < floor) throw SyncLogCutException(after, floor);
        final headRows = await txn.rawQuery(
          "SELECT seq FROM sqlite_sequence WHERE name = 'change_log'",
        );
        final head =
            headRows.isEmpty ? 0 : (headRows.first['seq'] as int?) ?? 0;
        final lines = await txn.rawQuery(
          'SELECT c.seq, c.tbl, c.row_uuid, c.op FROM change_log c '
          'WHERE c.seq > ? AND NOT EXISTS (SELECT 1 FROM change_log n '
          'WHERE n.tbl = c.tbl AND n.row_uuid = c.row_uuid AND n.seq > c.seq) '
          'ORDER BY c.seq LIMIT ?',
          [after, limit],
        );
        final upTo = lines.length < limit ? head : lines.last['seq']! as int;
        final about = forDevice == null
            ? const <String, RowLines>{}
            : await SyncLines.of(txn, lines, after: after, device: forDevice);
        final wanted = [
          for (final line in lines)
            if (!(about[SyncLines.key(line['tbl'], line['row_uuid'])]
                    ?.allOwn ??
                false))
              line,
        ];
        final found = await rowsOf(txn, wanted, _sql, view: view);

        final out = <WireRow>[];
        for (final line in wanted) {
          final table = SyncSchema.tableOf(line['tbl']! as int);
          if (table == null) continue;
          final uuid = line['row_uuid']! as Uint8List;
          final seq = line['seq']! as int;
          if (view?.withholds(table) ?? false) continue;
          if (line['op'] == SyncSchema.opDelete) {
            out.add(WireRow(table: table, uuid: uuid, seq: seq, deleted: true));
            continue;
          }
          // No row: it went with its parent (no tombstone of its own — the
          // parent's says it all) or while the triggers stood still.
          final row = found['$table:${SyncSchema.uuidText(uuid)}'];
          if (row == null) {
            // Changed, and no longer the field phone's to hold.
            if (view != null &&
                line['op'] == SyncSchema.opUpdate &&
                FieldCopy.leavingTables.contains(table)) {
              out.add(
                WireRow(table: table, uuid: uuid, seq: seq, deleted: true),
              );
            }
            continue;
          }
          out.add(
            row.copy(
              seq: seq,
              others: about[SyncLines.key(line['tbl'], uuid)]?.others ?? 0,
            ),
          );
        }
        return SyncBatch(from: after, upTo: upTo, head: head, rows: out);
      });

  /// The rows the [lines] of a change log are about, as they are now: by
  /// `table:uuid`. A line that says "deleted", or whose row is gone, has
  /// none — nor one the field phone of [view] does not hold. [omitCosts]:
  /// this device IS a field phone and leaves out what it never had.
  static Future<Map<String, WireRow>> rowsOf(
    DatabaseExecutor db,
    List<Map<String, Object?>> lines,
    Map<String, SyncRowSql> cache, {
    FieldView? view,
    bool omitCosts = false,
  }) async {
    final kind = view?.signature ?? (omitCosts ? 'field' : '');
    // Table by table (one query per table and 200 rows).
    final wanted = <String, List<Uint8List>>{};
    for (final line in lines) {
      if (line['op'] == SyncSchema.opDelete) continue;
      final table = SyncSchema.tableOf(line['tbl']! as int);
      if (table == null) continue;
      (wanted[table] ??= []).add(line['row_uuid']! as Uint8List);
    }
    final found = <String, WireRow>{};
    for (final MapEntry(key: table, value: uuids) in wanted.entries) {
      final sql = cache['$kind/$table'] ??= await SyncRowSql.of(
        db,
        table,
        view: view,
        omit: omitCosts ? FieldCopy.columnsOf(table) : const {},
      );
      for (var i = 0; i < uuids.length; i += 200) {
        final part = uuids.sublist(
          i,
          i + 200 > uuids.length ? uuids.length : i + 200,
        );
        final rows = await db.rawQuery(
          '${sql.select} WHERE t.uuid IN '
          '(${List.filled(part.length, '?').join(', ')})${sql.andVisible}',
          part,
        );
        for (final row in rows) {
          final wire = sql.toWire(row);
          found['$table:${wire.uuidHex}'] = wire;
        }
      }
    }
    return found;
  }
}

/// How the rows of one table are read for the wire.
class SyncRowSql {
  SyncRowSql(this.table, this.select, this.plain, this.links, [this._where]);

  final String table;

  /// `SELECT … FROM "table" t` — every plain column by its name, every link
  /// as `@column` holding the uuid (hex, lower case) of the row it points
  /// at.
  final String select;
  final List<String> plain;
  final List<String> links;
  final String? _where;

  /// ` AND …` — the rows of [select] the field phone holds; '' = all.
  String get andVisible => _where == null ? '' : ' AND $_where';

  /// [view]: as the field phone holds the rows — without the columns that are
  /// withheld, a link to a row it does not hold empty. [omit]: columns that
  /// are left out in any case.
  static Future<SyncRowSql> of(
    DatabaseExecutor db,
    String table, {
    FieldView? view,
    Set<String> omit = const {},
  }) async {
    final without = {...omit, ...?view?.columnsOf(table)};
    String seen(String parent) {
      final where = view?.where(parent, 'p');
      return where == null ? '' : ' AND $where';
    }

    final columns = [
      for (final row in await db.rawQuery('PRAGMA table_info("$table")'))
        row['name']! as String,
    ];
    final references = SyncSpec.referencesOf(table);
    final plain = <String>[];
    final links = <String>[];
    final terms = <String>[];
    for (final column in columns) {
      if (column == 'uuid' || without.contains(column)) continue;
      if (column == 'id' && !SyncSpec.sharedIdTables.contains(table)) continue;
      final parent = references[column];
      if (parent != null) {
        links.add(column);
        terms.add('(SELECT lower(hex(p.uuid)) FROM "$parent" p '
            'WHERE p.id = t."$column"${seen(parent)}) AS "@$column"');
      } else if (table == 'audit_log' && column == SyncSpec.auditEntityColumn) {
        links.add(column);
        final cases = [
          for (final MapEntry(key: type, value: parent)
              in SyncSpec.auditEntityTables.entries)
            "WHEN '$type' THEN (SELECT lower(hex(p.uuid)) FROM \"$parent\" p "
                'WHERE p.id = t."$column"${seen(parent)})',
        ].join(' ');
        terms.add('CASE t.entity_type $cases END AS "@$column"');
      } else {
        plain.add(column);
        terms.add('t."$column"');
      }
    }
    return SyncRowSql(
      table,
      'SELECT t.uuid AS "@uuid", ${terms.join(', ')} FROM "$table" t',
      plain,
      links,
      view?.where(table),
    );
  }

  WireRow toWire(Map<String, Object?> row) => WireRow(
        table: table,
        uuid: row['@uuid']! as Uint8List,
        seq: 0,
        values: {for (final column in plain) column: row[column]},
        parents: {for (final column in links) column: row['@$column'] as String?},
      );
}
