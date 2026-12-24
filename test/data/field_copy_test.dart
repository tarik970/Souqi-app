import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/field_copy.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// THE LIST OF WHAT A DISTRIBUTOR'S PHONE NEVER GETS (app 2.0.7), held
/// against the database itself: a table or a column added later that tells a
/// cost or a supplier fails here until somebody decides about it. (What
/// travels: test/sync/sync_field_copy_test.dart.)
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late Database db;
  setUp(() async {
    appDb = await openTestDb();
    db = appDb.db;
  });
  tearDown(() async => appDb.close());

  Future<List<String>> columns(String table) async => [
        for (final row in await db.rawQuery('PRAGMA table_info($table)'))
          row['name']! as String,
      ];

  test('every table and column on the list exists', () async {
    for (final table in FieldCopy.withheldTables) {
      expect(SyncSchema.tables, contains(table));
    }
    for (final MapEntry(key: table, value: names)
        in FieldCopy.withheldColumns.entries) {
      expect(SyncSchema.tables, contains(table));
      expect(FieldCopy.withheldTables, isNot(contains(table)));
      expect(await columns(table), containsAll(names), reason: table);
    }
    for (final table in FieldCopy.filteredTables) {
      expect(SyncSchema.tables, contains(table));
    }
  });

  test('every link into a withheld table is withheld', () async {
    for (final table in SyncSchema.tables) {
      if (FieldCopy.withheldTables.contains(table)) continue;
      for (final link in await db.rawQuery('PRAGMA foreign_key_list($table)')) {
        if (!FieldCopy.withheldTables.contains(link['table'])) continue;
        expect(
          FieldCopy.columnsOf(table),
          contains(link['from']),
          reason: '$table.${link['from']} → ${link['table']}',
        );
      }
    }
  });

  test('every column that names a cost, a value or a supplier is withheld — '
      'or was looked at', () async {
    // What these say is no cost: what the phone itself paid a supplier from
    // its own drawer, before it was a field phone (without it the drawer of
    // that shift would not add up).
    const harmless = {'shift_cash.suppliers_minor'};
    final open = <String>[];
    for (final table in SyncSchema.tables) {
      if (FieldCopy.withheldTables.contains(table)) continue;
      for (final column in await columns(table)) {
        if (!RegExp('cost|cogs|supplier|purchase|value_base|covered_net')
            .hasMatch(column)) {
          continue;
        }
        if (FieldCopy.columnsOf(table).contains(column) ||
            harmless.contains('$table.$column')) {
          continue;
        }
        open.add('$table.$column');
      }
    }
    expect(open, isEmpty);
  });

  test('which rows it sees is a question the database answers, for every '
      'table and under any name', () async {
    await db.insert('devices', {
      'device_no': 3,
      'install_id': 'x',
      'paired_at': 1,
      'field_copy': 1,
    });
    final view = (await FieldView.of(db, 3))!;
    for (final table in SyncSchema.tables) {
      for (final alias in ['t', 'x']) {
        final where = view.where(table, alias);
        if (where == null) {
          expect(FieldCopy.filteredTables, isNot(contains(table)));
          continue;
        }
        await db.rawQuery('SELECT COUNT(*) FROM $table $alias WHERE $where');
      }
      if (FieldCopy.withheldTables.contains(table)) {
        expect(view.where(table), '0');
      } else if (FieldCopy.filteredTables.contains(table)) {
        expect(view.where(table), isNotNull, reason: table);
      }
    }
    expect(await FieldView.of(db, 0), isNull);
    expect(await FieldView.of(db, 99), isNull);
  });

  test('a field phone writes none of what it does not hold', () async {
    for (final table in FieldCopy.withheldTables) {
      expect(FieldCopy.readOnlyMask & (1 << SyncSchema.tableNo[table]!),
          isNot(0),
          reason: table);
    }
    expect(
      FieldCopy.readOnlyMask & SyncSchema.clientReadOnlyMask,
      SyncSchema.clientReadOnlyMask,
    );
  });

  test('the features of the phone: no purchases, no costs — and back',
      () async {
    addTearDown(() {
      DeviceGate.reset();
      FeatureGate.reset();
    });
    FeatureGate.switchOn(
      [Feature.inventory, Feature.profit, Feature.purchases],
    );
    expect((costsOn, featureOn(Feature.purchases)), (true, true));
    await db.update('local_state', {'role': 'C', 'field_copy': 1});
    DeviceGate.apply(await SyncRepository(db).identity());
    expect(DeviceGate.isField, isTrue);
    expect((costsOn, featureOn(Feature.purchases)), (false, false));
    expect(featureOn(Feature.profit), isTrue, reason: 'expenses are its own');
    DeviceGate.applyKind(field: false);
    expect((costsOn, featureOn(Feature.purchases)), (true, true));
  });
}
