import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../db/sync_schema.dart';
import '../repositories/sync_repository.dart';
import 'sync_spec.dart';

/// A piece of the Hub's change log, as rows.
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
/// One batch is read in ONE transaction: the lines and the rows are of the
/// same moment.
class SyncReader {
  SyncReader(this._db);

  final Database _db;

  /// How many rows one batch holds at most: small enough that neither side
  /// holds its database for long.
  static const int defaultLimit = 400;

  final Map<String, _TableSql> _sql = {};

  /// The rows changed after line [after], oldest first, at most [limit].
  /// Throws [SyncLogCutException] when lines after [after] were cut.
  Future<SyncBatch> read({required int after, int limit = defaultLimit}) =>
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

        // The rows, table by table (one query per table of the batch).
        final wanted = <String, List<Uint8List>>{};
        for (final line in lines) {
          if (line['op'] == SyncSchema.opDelete) continue;
          final table = SyncSchema.tableOf(line['tbl']! as int);
          if (table == null) continue;
          (wanted[table] ??= []).add(line['row_uuid']! as Uint8List);
        }
        final found = <String, WireRow>{};
        for (final MapEntry(key: table, value: uuids) in wanted.entries) {
          final sql = _sql[table] ??= await _TableSql.of(txn, table);
          for (var i = 0; i < uuids.length; i += 200) {
            final part = uuids.sublist(
              i,
              i + 200 > uuids.length ? uuids.length : i + 200,
            );
            final rows = await txn.rawQuery(
              '${sql.select} WHERE t.uuid IN '
              '(${List.filled(part.length, '?').join(', ')})',
              part,
            );
            for (final row in rows) {
              final wire = sql.toWire(row);
              found['$table:${wire.uuidHex}'] = wire;
            }
          }
        }

        final out = <WireRow>[];
        for (final line in lines) {
          final table = SyncSchema.tableOf(line['tbl']! as int);
          if (table == null) continue;
          final uuid = line['row_uuid']! as Uint8List;
          final seq = line['seq']! as int;
          if (line['op'] == SyncSchema.opDelete) {
            out.add(WireRow(table: table, uuid: uuid, seq: seq, deleted: true));
            continue;
          }
          // No row: it went with its parent (no tombstone of its own — the
          // parent's says it all) or while the triggers stood still.
          final row = found['$table:${SyncSchema.uuidText(uuid)}'];
          if (row != null) out.add(row.at(seq));
        }
        return SyncBatch(from: after, upTo: upTo, head: head, rows: out);
      });
}

extension on WireRow {
  WireRow at(int seq) => WireRow(
        table: table,
        uuid: uuid,
        seq: seq,
        values: values,
        parents: parents,
      );
}

/// How the rows of one table are read for the wire.
class _TableSql {
  _TableSql(this.table, this.select, this.plain, this.links);

  final String table;

  /// `SELECT … FROM "table" t` — every plain column by its name, every link
  /// as `@column` holding the uuid (hex, lower case) of the row it points
  /// at.
  final String select;
  final List<String> plain;
  final List<String> links;

  static Future<_TableSql> of(DatabaseExecutor db, String table) async {
    final columns = [
      for (final row in await db.rawQuery('PRAGMA table_info("$table")'))
        row['name']! as String,
    ];
    final references = SyncSpec.referencesOf(table);
    final plain = <String>[];
    final links = <String>[];
    final terms = <String>[];
    for (final column in columns) {
      if (column == 'uuid') continue;
      if (column == 'id' && !SyncSpec.sharedIdTables.contains(table)) continue;
      final parent = references[column];
      if (parent != null) {
        links.add(column);
        terms.add('(SELECT lower(hex(p.uuid)) FROM "$parent" p '
            'WHERE p.id = t."$column") AS "@$column"');
      } else if (table == 'audit_log' && column == SyncSpec.auditEntityColumn) {
        links.add(column);
        final cases = [
          for (final MapEntry(key: type, value: parent)
              in SyncSpec.auditEntityTables.entries)
            "WHEN '$type' THEN (SELECT lower(hex(p.uuid)) FROM \"$parent\" p "
                'WHERE p.id = t."$column")',
        ].join(' ');
        terms.add('CASE t.entity_type $cases END AS "@$column"');
      } else {
        plain.add(column);
        terms.add('t."$column"');
      }
    }
    return _TableSql(
      table,
      'SELECT t.uuid AS "@uuid", ${terms.join(', ')} FROM "$table" t',
      plain,
      links,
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
