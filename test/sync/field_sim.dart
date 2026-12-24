import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/schema14_followup.dart';
import 'package:souqi/data/sync/field_copy.dart';
import 'package:souqi/data/sync/sync_spec.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'simulator.dart';

/// THE FIELD COPY IN THE SIMULATOR (app 2.0.7, docs/inventory-design.md
/// §16.3): what a distributor's phone must never get is looked for WHERE IT
/// WOULD TRAVEL — in every single message the main device sends it, in the
/// copy it starts from — and where it would lie: in the phone's database
/// file, byte by byte.
///
/// Three nets, and none of them asks the app which rows are visible: the
/// tables and columns are written down here once more; [secrets] are words
/// and numbers no other row holds; and at rest the phone holds exactly the
/// rows of the main device it should ([expectSame]).
class FieldSim {
  FieldSim(this.sim) {
    sim.onHubSends = _read;
  }

  final Sim sim;

  /// The phones (by name) that are field phones now.
  final Set<String> phones = {};

  /// Words (supplier names, notes of other devices) and numbers (costs) a
  /// field phone must never be told.
  final Set<String> secrets = {};

  /// How many messages were read.
  int read = 0;

  /// What a message said that it must not: checked at every rest (a test
  /// failure thrown inside a session would only end the connection).
  final List<String> leaks = [];

  static const Set<String> noTable = {
    'suppliers',
    'purchases',
    'purchase_items',
    'purchase_returns',
    'purchase_return_items',
    'supplier_transactions',
    'purchase_orders',
    'purchase_order_items',
    'recurring_expenses',
    'archived_costs',
  };

  /// Names of columns that say what something cost, or who sold it to the
  /// shop — in whatever table.
  static final RegExp noColumn = RegExp(
    'cost|cogs|supplier|purchase|recurring|value_base|covered_net|'
    'returned_net',
  );

  /// What the phone itself paid a supplier from its own drawer before it was
  /// a field phone: its shift does not add up without it.
  static bool _tells(String column) =>
      column != 'suppliers_minor' && noColumn.hasMatch(column);

  void _read(String to, SyncMessage message) {
    if (!phones.contains(to) || message.type == SyncMessageType.snapshotChunk) {
      return;
    }
    read++;
    final text = utf8.decode(message.payload);
    for (final secret in secrets) {
      final at = text.indexOf(secret);
      if (at < 0) continue;
      leaks.add('a message of type ${message.type} to $to says "$secret": '
          '…${text.substring(at < 500 ? 0 : at - 500, at)}');
    }
    if (text.isEmpty) return;
    _look(to, jsonDecode(text), '');
  }

  /// Every object of a message, however deep.
  void _look(String to, Object? json, String path) {
    if (json is List) {
      for (final item in json) {
        _look(to, item, path);
      }
      return;
    }
    if (json is! Map) return;
    // A row: `t` its table, `u` its uuid.
    if (json['t'] is int && json['u'] != null) {
      final table = SyncSchema.tableOf(json['t']! as int);
      if (noTable.contains(table)) leaks.add('to $to: $json');
      for (final part in [json['r'], json['p']]) {
        if (part is! Map) continue;
        for (final column in part.keys) {
          if (_tells('$column')) leaks.add('to $to: $table.$column');
        }
      }
    }
    for (final MapEntry(:key, :value) in json.entries) {
      _look(to, value, '$path/$key');
    }
  }

  /// THE PHONE'S DATABASE FILE, byte by byte — what was deleted too.
  static void expectClean(
    Uint8List bytes,
    Iterable<String> secrets,
    String when,
  ) {
    for (final secret in secrets) {
      expect(_holds(bytes, utf8.encode(secret)), isFalse,
          reason: '$when: the file holds the text "$secret"');
      final number = int.tryParse(secret);
      if (number == null || number < 0x1000000) continue;
      // As SQLite writes a number of this size: four bytes, or six.
      final wide = ByteData(8)..setUint64(0, number);
      expect(
        _holds(
          bytes,
          wide.buffer.asUint8List(number < 0x80000000 ? 4 : 2),
        ),
        isFalse,
        reason: '$when: the file holds the number $secret',
      );
    }
  }

  static bool _holds(Uint8List bytes, List<int> what) {
    final first = what.first;
    outer:
    for (var i = bytes.indexOf(first); i >= 0; i = bytes.indexOf(first, i + 1)) {
      if (i + what.length > bytes.length) return false;
      for (var k = 1; k < what.length; k++) {
        if (bytes[i + k] != what[k]) continue outer;
      }
      return true;
    }
    return false;
  }

  /// [device] holds nothing it should not: no row of a withheld table, no
  /// withheld value, no secret anywhere in its file.
  Future<void> expectHoldsNothing(SimDevice device, {String when = ''}) async {
    final at = '$when — ${device.name}';
    expect(leaks, isEmpty, reason: at);
    final db = device.db;
    for (final table in noTable) {
      expect(
        (await db.rawQuery('SELECT COUNT(*) AS n FROM $table')).single['n'],
        0,
        reason: '$at: $table',
      );
    }
    for (final table in SyncSchema.tables) {
      if (noTable.contains(table)) continue;
      for (final info in await db.rawQuery('PRAGMA table_info("$table")')) {
        final column = info['name']! as String;
        if (!_tells(column) || column == 'cost_basis') continue;
        final said = await db.rawQuery(
          'SELECT COUNT(*) AS n FROM "$table" '
          "WHERE \"$column\" IS NOT NULL AND \"$column\" NOT IN (0, '')",
        );
        expect(said.single['n'], 0, reason: '$at: $table.$column');
      }
    }
    for (final table in const ['stock_costs', 'cost_change_items']) {
      final said = await db.rawQuery('SELECT * FROM $table');
      expect(
        said.where((r) => r['average_e6'] != null || r.containsKey('old_cost')),
        isEmpty,
        reason: '$at: $table',
      );
    }
    // The first start after it forgot rewrites the file (once: what is
    // deleted later must go without that).
    await Schema14Followup(db).vacuumOnce(
      databaseBytes: () async => 1,
      freeBytes: () async => 2,
      vacuum: () async {
        await db.execute('VACUUM');
        return true;
      },
    );
    await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
    for (final suffix in const ['', '-wal', '-journal']) {
      final file = File('${device.path}$suffix');
      if (await file.exists()) {
        expectClean(await file.readAsBytes(), secrets, '$at (file$suffix)');
      }
    }
  }

  /// THE PHONE HOLDS WHAT IT SHOULD, no more and no less: of every table the
  /// rows of the main device it may see ([FieldView]), each without the
  /// withheld columns, the same in everything else. ([wanted], [mine]: what
  /// the two hold, when it was read already.)
  static Future<void> expectSame(
    SimDevice main,
    SimDevice device, {
    String when = '',
    Map<String, Map<String, Map<String, Object?>>>? wanted,
    Map<String, Map<String, Map<String, Object?>>>? mine,
  }) async {
    final no = (await device.identity()).deviceNo;
    final view = (await FieldView.of(main.db, no))!;
    wanted ??= await shopRows(main);
    mine ??= await shopRows(device);
    final seen = <String, Set<String>>{
      for (final table in SyncSchema.tables)
        table: {
          for (final row in await main.db.rawQuery(
            'SELECT uuid FROM "$table" t WHERE ${view.where(table) ?? '1'}',
          ))
            SyncSchema.uuidText(row['uuid']),
        },
    };
    final hidden = {
      for (final table in SyncSchema.tables)
        for (final uuid in wanted[table]!.keys)
          if (!seen[table]!.contains(uuid)) uuid,
    };
    for (final table in SyncSchema.tables) {
      final without = view.columnsOf(table);
      Map<String, Object?> plain(Map<String, Object?> row) => {
            for (final MapEntry(:key, :value) in row.entries)
              if (!without.contains(key))
                // A link to a row it does not hold is empty there.
                key: hidden.contains(value) ? null : value,
          };
      final here = {
        for (final MapEntry(:key, :value) in mine[table]!.entries)
          key: plain(value),
      };
      final there = {
        for (final MapEntry(:key, :value) in wanted[table]!.entries)
          if (seen[table]!.contains(key)) key: plain(value),
      };
      final reason = '$when — ${device.name}: $table '
          '(${SyncSpec.referencesOf(table).keys})';
      expect(
        {
          for (final MapEntry(:key, :value) in here.entries)
            if (!there.containsKey(key)) key: value,
        },
        isEmpty,
        reason: '$reason: more than it should',
      );
      expect(
        {
          for (final MapEntry(:key, :value) in there.entries)
            if (!here.containsKey(key)) key: value,
        },
        isEmpty,
        reason: '$reason: less than it should',
      );
      for (final MapEntry(:key, :value) in there.entries) {
        expect(here[key], value, reason: '$reason: $key');
      }
    }
    expect(
      (await device.db.rawQuery(
        'SELECT COUNT(*) AS n FROM local_state '
        'WHERE field_copy = 1 AND ro_mask = ${FieldCopy.readOnlyMask}',
      ))
          .single['n'],
      1,
      reason: '$when — ${device.name} knows what it is',
    );
  }
}

/// Whether the number [n] is told anywhere in [db] (for the tests that check
/// the net itself).
Future<bool> tellsNumber(Database db, String table, String column, int n) async =>
    (await db.rawQuery('SELECT 1 FROM "$table" WHERE "$column" = ?', [n]))
        .isNotEmpty;
