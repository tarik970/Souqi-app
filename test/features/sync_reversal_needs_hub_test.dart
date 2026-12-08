import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/features/debts/debt_actions.dart';
import 'package:souqi/features/sync/sync_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'sync_test_kit.dart';

/// A page with one button that starts the reversal of [entry], as the
/// ledger's entry sheet does.
class _Host extends StatelessWidget {
  const _Host(this.entry);

  final DebtEntry entry;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => TextButton(
              key: const ValueKey('reverse'),
              onPressed: () => reverseEntryFlow(context, entry),
              child: const Text('reverse'),
            ),
          ),
        ),
      );
}

/// REVERSING A LEDGER ENTRY ON A CLIENT (app 1.4b): an entry the main
/// device already has is taken back only while the main device is at the
/// other end of the connection — and the screen says so BEFORE it asks for
/// a reason and the PIN, in the ledger's own words.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late DebtEntry entry;
  final en = syncTexts('en');

  setUp(() async {
    database = await openTestDb();
    final customer = await CustomerRepository(database.db)
        .insert(const Customer(name: 'Ahmad Hasan'));
    entry = await DebtRepository(database.db).addManualDebt(
      customerId: customer,
      amountBaseMinor: 5000,
      at: DateTime.now().subtract(const Duration(minutes: 1)),
    );
    // The phone is a client of a shop that holds this entry already: no
    // line of its change log says "made here, not sent yet".
    await database.db.delete('change_log');
    await makeClient(database);
  });

  tearDown(() async {
    DeviceGate.reset();
    await database.close();
  });

  Future<void> reverse(WidgetTester tester) async {
    await tester.tap(syncKey('reverse'));
    await animated(tester);
  }

  syncTest('an entry the main device has, with the main device out of '
      'reach: said at once — no reason, no PIN — and asked as ever once the '
      'main device is there', (tester) async {
    // (1.4.2) The connection the counter asks the main device over: "may I
    // cancel this entry?" — asked only once the main device is there.
    final client = FakeClient()..database = database;
    await pumpSync(
      tester,
      database,
      _Host(entry),
      overrides: [clientRuntimeProvider.overrideWithValue(client)],
    );

    await reverse(tester);
    expect(find.text(en.syncUpEntryNeedsHub), findsOneWidget);
    expect(client.claimed, isEmpty);
    expect(
      en.syncUpEntryNeedsHub,
      'This entry is already on the main device. To reverse it, this device '
      'must be connected to the main device right now (same Wi-Fi).',
    );
    // Not the sentence about a sale.
    expect(find.text(en.hubOnlyNeedsHub), findsNothing);
    expect(syncKey('reverse-entry-dialog'), findsNothing);
    expect(syncKey('pin-entry-dialog'), findsNothing);

    // The main device is at the other end of the connection right now.
    await onDb(tester, () async {
      await SyncStore(database.db).write(
        SyncStore.hubLiveAt,
        DateTime.now().toUtc().millisecondsSinceEpoch,
      );
      return true;
    });
    await reverse(tester);
    await settle(tester, 8);
    expect(client.claimed, hasLength(1));
    expect(syncKey('reverse-entry-dialog'), findsOneWidget);
  });

  syncTest('an entry made here that the main device has not got is taken '
      'back without it', (tester) async {
    await onDb(tester, () async {
      final uuid = (await database.db.query(
        'debt_transactions',
        columns: ['uuid'],
        where: 'id = ?',
        whereArgs: [entry.id],
      ))
          .single['uuid'];
      await database.db.insert('change_log', {
        'tbl': SyncSchema.tableNo['debt_transactions'],
        'row_uuid': uuid,
        'op': SyncSchema.opInsert,
        'at': DateTime.now().toUtc().millisecondsSinceEpoch,
        'device_no': 2,
      });
      return true;
    });
    await pumpSync(tester, database, _Host(entry));

    await reverse(tester);
    expect(find.text(en.syncUpEntryNeedsHub), findsNothing);
    expect(syncKey('reverse-entry-dialog'), findsOneWidget);
  });

  test('the sentence is there in Arabic and Turkish too', () {
    expect(
      syncTexts('ar').syncUpEntryNeedsHub,
      allOf(contains('الجهاز الرئيسي'), contains('الحركة')),
    );
    expect(syncTexts('tr').syncUpEntryNeedsHub, contains('ana cihaz'));
  });
}
