import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/features/debts/payment_form_screen.dart';
import 'package:souqi/features/debts/receipt_screen.dart';
import 'package:souqi/features/sync/sync_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'sync_test_kit.dart';

/// TAKING A PAYMENT ON A COUNTER (app 1.4.6): the main device is asked what
/// the customer owes NOW before anything is saved. (Two counters at once,
/// over real sockets: test/sync/sync_146_test.dart.)
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late int ahmad;
  late String uuid;
  final en = syncTexts('en');

  setUp(() async {
    database = await openTestDb();
    ahmad = await CustomerRepository(database.db)
        .insert(const Customer(name: 'Ahmad Hasan'));
    await DebtRepository(database.db).addManualDebt(
      customerId: ahmad,
      amountBaseMinor: 10000,
      at: DateTime.now().subtract(const Duration(minutes: 1)),
    );
    uuid = SyncSchema.uuidText(
      (await database.db.query('customers')).single['uuid'],
    );
    await database.db.delete('change_log');
    await makeClient(database);
    DeviceGate.apply(await SyncRepository(database.db).identity());
  });

  tearDown(() async {
    DeviceGate.reset();
    await database.close();
  });

  Future<void> pay(WidgetTester tester, FakeClient client) async {
    await pumpSync(
      tester,
      database,
      RecordPaymentScreen(customerId: ahmad),
      overrides: [clientRuntimeProvider.overrideWithValue(client)],
    );
    await tester.tap(syncKey('payment-full-balance'));
    await settle(tester, 4);
    await tester.tap(syncKey('payment-save'));
    await animated(tester);
  }

  Future<int> balance(WidgetTester tester) => onDb(
        tester,
        () => DebtRepository(database.db).balanceOf(ahmad),
      );

  syncTest('it is what the customer owes: saved in one tap, and sent at once',
      (tester) async {
    final client = FakeClient()
      ..database = database
      ..owes = 10000;
    await pay(tester, client);
    expect(client.paymentsAsked, ['$uuid:10000']);
    expect(syncKey('payment-over-dialog'), findsNothing);
    expect(find.byType(ReceiptScreen), findsOneWidget);
    expect(await balance(tester), 0);
    expect(client.pushes, 1);
  });

  syncTest('another device has just taken it all: "the customer owes '
      'nothing" — cancelled, nothing is saved; confirmed, it is a credit',
      (tester) async {
    final client = FakeClient()
      ..database = database
      ..owes = 0;
    await pay(tester, client);
    expect(syncKey('payment-over-dialog'), findsOneWidget);
    expect(find.text(en.fixPayOwesNothing), findsOneWidget);
    await tester.tap(syncKey('payment-over-cancel'));
    await animated(tester);
    expect(await balance(tester), 10000);
    expect(client.pushes, 0);

    await tester.tap(syncKey('payment-save'));
    await animated(tester);
    await tester.tap(syncKey('payment-over-save'));
    await animated(tester);
    expect(find.byType(ReceiptScreen), findsOneWidget);
    expect(client.paymentsAsked.last, '$uuid:10000!');
    expect(client.pushes, 1);
    // The receipt was made against what the MAIN DEVICE said.
    final row = (await onDb(
      tester,
      () => database.db.query('debt_transactions', where: "type = 'PAYMENT'"),
    ))
        .single;
    expect(row['balance_before_base_minor'], 0);
  });

  syncTest('the main device is out of reach: saved against this device\'s own '
      'books, nothing waits', (tester) async {
    final client = FakeClient()
      ..database = database
      ..connected = false;
    await pay(tester, client);
    expect(client.paymentsAsked, isEmpty);
    expect(find.byType(ReceiptScreen), findsOneWidget);
    expect(await balance(tester), 0);
  });
}
