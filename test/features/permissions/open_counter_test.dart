import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/debts/debt_providers.dart';
import 'package:souqi/features/security/admin_lock.dart';
import 'package:souqi/features/security/pin_dialogs.dart';
import 'package:souqi/features/users/authorize.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import '../hub_only_test_kit.dart';

/// A COUNTER OF A SHOP WITHOUT USERS IS AN OPEN TILL (app 1.4.5).
///
/// What real phones showed on 1.4.4: the shop's PIN is the OWNER's, it
/// reaches every counter with the sync, and so a counter asked for the
/// owner's PIN for a return, a void, an expense, a shift's cash — a cashier
/// needed the owner to sell. Now, on a counter of a shop without users:
/// - everything of the daily work asks NOTHING;
/// - the owner's part of the app (settings, users, backup, devices — and
///   what rewrites the whole shop) asks for the shop's PIN when one is set;
/// - what only ever opened with a PIN typed there and then (a card code in
///   full, reversing a ledger entry) still does;
/// - products and prices follow the main device's switch.
/// The main device and a shop with one device are exactly as they were.
void main() {
  setUpAll(sqfliteFfiInit);

  const pin = '2580';
  late AppDatabase database;

  setUp(() async => database = await openTestDb());

  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    await database.close();
  });

  const home = Scaffold(key: ValueKey('host'), body: SizedBox.expand());
  BuildContext host(WidgetTester tester) => tester.element(key('host'));
  final pinDialog = key('pin-entry-dialog');
  final choosePin = key('pin-set-dialog');
  final catalogOff = key('counters-catalog-off');

  /// The shop's database on a device that is [device]: the PIN and the
  /// settings are written BEFORE it becomes a client (they reach a client
  /// from the main device; it cannot write them itself).
  Future<void> shop(
    WidgetTester tester,
    As device, {
    bool withPin = true,
    Map<String, String> settings = const {},
  }) =>
      onDb(tester, () async {
        final repository = SettingsRepository(database.db);
        if (withPin) await PinRepository(repository).set(pin);
        for (final MapEntry(:key, :value) in settings.entries) {
          await repository.setString(key, value);
        }
        await database.db.update(
          'local_state',
          {
            'role': switch (device) {
              As.client => 'C',
              As.hub => 'H',
              As.standalone => 'S',
            },
            'device_no': device.isClient ? 1 : 0,
            'ro_mask': device.isClient ? SyncSchema.clientReadOnlyMask : 0,
          },
          where: 'id = 1',
        );
        return true;
      });

  /// Calls [gate] and says what happened: its answer when it asked
  /// nothing, null while a dialog is up (then [future] has the answer).
  Future<({bool? answer, Future<bool> future})> ask(
    WidgetTester tester,
    Future<bool> Function(BuildContext context) gate,
  ) async {
    bool? answer;
    final future = gate(host(tester))..then((value) => answer = value);
    await settle(tester, 6);
    if (pinDialog.evaluate().isNotEmpty || choosePin.evaluate().isNotEmpty) {
      await animated(tester);
    }
    return (answer: answer, future: future);
  }

  Future<void> cancelPin(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: pinDialog,
        matching: find.widgetWithText(TextButton, textsOf('en').cancel),
      ),
    );
    await animated(tester);
  }

  Future<void> typePin(WidgetTester tester, [String value = pin]) async {
    await tester.enterText(key('pin-entry-field'), value);
    await tester.tap(key('pin-entry-ok'));
    for (var i = 0; i < 60 && pinDialog.evaluate().isNotEmpty; i++) {
      await settle(tester, 6);
    }
    await animated(tester);
  }

  /// What a counter does all day.
  final daily = [
    for (final permission in Permission.values)
      if (!ownerAreaPermissions.contains(permission)) permission,
  ];

  group('a counter of a shop without users, the shop has a PIN', () {
    testWidgets('the daily work asks nothing — not one PIN', (tester) async {
      await shop(tester, As.client);
      final container = await pumpAs(tester, database, As.client, home);
      expect(container.read(userSessionProvider).openCounter, isTrue);

      for (final permission in daily) {
        final asked = await ask(
          tester,
          (context) => requirePinIfSet(context, permission: permission),
        );
        expect(asked.answer, isTrue, reason: permission.wire);
        expect(pinDialog, findsNothing, reason: permission.wire);
        // `authorize` (a shop without users): the same answer.
        expect(
          await authorize(host(tester), permission),
          isTrue,
          reason: permission.wire,
        );
        expect(userMay(host(tester), permission), isTrue);
      }
      // What the request names, by name.
      for (final permission in const [
        Permission.sell,
        Permission.sellOnCredit,
        Permission.sellPartial,
        Permission.debtPayments,
        Permission.viewDebts,
        Permission.returns,
        Permission.voidInvoices,
        Permission.expenses,
        Permission.shifts,
        Permission.closeShift,
        Permission.cashInOut,
        Permission.viewCustomers,
        Permission.addCustomers,
        Permission.viewArchive,
        Permission.addProducts,
        Permission.editPrices,
      ]) {
        expect(daily.contains(permission), isTrue, reason: permission.wire);
      }
    });

    testWidgets('the owner\'s part asks for the shop\'s PIN: cancelled = no, '
        'the right PIN = yes', (tester) async {
      await shop(tester, As.client);
      await pumpAs(tester, database, As.client, home);

      for (final permission in ownerAreaPermissions) {
        final asked = await ask(
          tester,
          (context) => requirePinIfSet(context, permission: permission),
        );
        expect(asked.answer, isNull, reason: permission.wire);
        expect(pinDialog, findsOneWidget, reason: permission.wire);
        await cancelPin(tester);
        expect(await asked.future, isFalse, reason: permission.wire);
      }
      // An action that names nothing is the owner's too.
      final unnamed = await ask(tester, requirePinIfSet);
      expect(pinDialog, findsOneWidget);
      await cancelPin(tester);
      expect(await unnamed.future, isFalse);

      final settings = await ask(
        tester,
        (context) =>
            requirePinIfSet(context, permission: Permission.settings),
      );
      expect(pinDialog, findsOneWidget);
      await typePin(tester);
      expect(await settings.future, isTrue);
    });

    testWidgets('what only a PIN typed there and then opens still asks: a '
        'card code, a ledger reversal, a sale over the limit', (tester) async {
      await shop(tester, As.client);
      await pumpAs(tester, database, As.client, home);
      for (final permission in const [
        Permission.cardCodes,
        Permission.debtAdjust,
        Permission.manageCustomers,
      ]) {
        final asked = await ask(
          tester,
          (context) => requirePin(context, permission: permission),
        );
        expect(asked.answer, isNull, reason: permission.wire);
        expect(pinDialog, findsOneWidget, reason: permission.wire);
        await cancelPin(tester);
        expect(await asked.future, isFalse);
      }
    });

    testWidgets('the settings are behind the PIN whatever "PIN to open '
        'settings, archive and statistics" says; the invoices page and the '
        'statistics follow that switch', (tester) async {
      await shop(tester, As.client);
      final container = await pumpAs(tester, database, As.client, home);
      Future<bool> gate(Permission permission) => onDb(
            tester,
            () => container.read(adminGateProvider(permission).future),
          );
      // The switch is off (as a shop starts).
      for (final permission in ownerAreaPermissions) {
        expect(await gate(permission), isTrue, reason: permission.wire);
      }
      expect(await gate(Permission.viewArchive), isFalse);
      expect(await gate(Permission.viewStatistics), isFalse);
      expect(await gate(Permission.expenses), isFalse);

      // Opening the invoices page asks nothing…
      final archive = await ask(
        tester,
        (context) =>
            requireAdminAccess(context, permission: Permission.viewArchive),
      );
      expect(archive.answer, isTrue);
      expect(pinDialog, findsNothing);
      // …opening the settings asks for the PIN.
      final settings = await ask(
        tester,
        (context) =>
            requireAdminAccess(context, permission: Permission.settings),
      );
      expect(pinDialog, findsOneWidget);
      await cancelPin(tester);
      expect(await settings.future, isFalse);
    });

    testWidgets('the owner switched "PIN to open settings, archive and '
        'statistics" on: it holds on the counter too', (tester) async {
      await shop(
        tester,
        As.client,
        settings: {SettingsKeys.adminRequirePin: '1'},
      );
      final container = await pumpAs(tester, database, As.client, home);
      for (final permission in const [
        Permission.viewArchive,
        Permission.viewStatistics,
        Permission.settings,
      ]) {
        expect(
          await onDb(
            tester,
            () => container.read(adminGateProvider(permission).future),
          ),
          isTrue,
          reason: permission.wire,
        );
      }
    });

    testWidgets('"PIN to open debts" off (as a shop starts): the debts open '
        'without a PIN', (tester) async {
      await shop(tester, As.client);
      await pumpAs(tester, database, As.client, home);
      final asked = await ask(tester, requireDebtAccess);
      expect(asked.answer, isTrue);
      expect(pinDialog, findsNothing);
    });
  });

  group('a counter of a shop without users, products and prices', () {
    testWidgets('ON (as a shop starts): a product is added, edited and '
        'repriced without a word', (tester) async {
      await shop(tester, As.client);
      await pumpAs(tester, database, As.client, home);
      for (final permission in catalogPermissions) {
        expect(await authorize(host(tester), permission), isTrue);
        expect(userMay(host(tester), permission), isTrue);
      }
      expect(catalogOff, findsNothing);
    });

    testWidgets('OFF on the main device: refused in plain words — no PIN '
        'changes it — and selling goes on', (tester) async {
      await shop(
        tester,
        As.client,
        settings: {SettingsKeys.countersCatalog: '0'},
      );
      await pumpAs(tester, database, As.client, home);
      final l10n = textsOf('en');
      for (final permission in catalogPermissions) {
        expect(userMay(host(tester), permission), isFalse);
        expect(await authorize(host(tester), permission), isFalse,
            reason: permission.wire);
        await settle(tester, 4);
        expect(catalogOff, findsOneWidget, reason: permission.wire);
        expect(find.text(l10n.prmCountersCatalogOff), findsOneWidget);
        expect(pinDialog, findsNothing);
        // The PIN gate of the same thing: the same answer, no dialog.
        final asked = await ask(
          tester,
          (context) => requirePinIfSet(context, permission: permission),
        );
        expect(asked.answer, isFalse, reason: permission.wire);
        expect(pinDialog, findsNothing);
      }
      for (final permission in const [
        Permission.sell,
        Permission.sellOnCredit,
        Permission.changePrice,
        Permission.discount,
        Permission.returns,
      ]) {
        expect(await authorize(host(tester), permission), isTrue,
            reason: permission.wire);
      }
    });

    testWidgets('counting stock switched OFF on the main device (app 2.0.0): '
        'refused in its own words; selling goes on', (tester) async {
      await shop(
        tester,
        As.client,
        settings: {SettingsKeys.countersStock: '0'},
      );
      await pumpAs(tester, database, As.client, home);
      for (final permission in countersStockPermissions) {
        expect(userMay(host(tester), permission), isFalse);
        expect(await authorize(host(tester), permission), isFalse);
        await settle(tester, 4);
        expect(find.byKey(const ValueKey('counters-stock-off')),
            findsOneWidget);
        expect(find.text(textsOf('en').stkCountersOff), findsOneWidget);
      }
      for (final permission in const [
        Permission.sell,
        Permission.viewStock,
        Permission.addProducts,
      ]) {
        expect(await authorize(host(tester), permission), isTrue,
            reason: permission.wire);
      }
    });

    for (final device in [As.hub, As.standalone]) {
      testWidgets('OFF means nothing on ${device.name}: its own products are '
          'its own', (tester) async {
        await shop(
          tester,
          device,
          withPin: false,
          settings: {SettingsKeys.countersCatalog: '0'},
        );
        await pumpAs(tester, database, device, home);
        for (final permission in catalogPermissions) {
          expect(await authorize(host(tester), permission), isTrue);
          expect(userMay(host(tester), permission), isTrue);
        }
        expect(catalogOff, findsNothing);
      });
    }
  });

  testWidgets('a counter of a shop that has NO PIN: nothing is asked '
      'anywhere, and nobody is sent to choose one', (tester) async {
    await shop(tester, As.client, withPin: false);
    final container = await pumpAs(tester, database, As.client, home);
    for (final permission in Permission.values) {
      final asked = await ask(
        tester,
        (context) => requirePinIfSet(context, permission: permission),
      );
      expect(asked.answer, isTrue, reason: permission.wire);
      expect(pinDialog, findsNothing);
      expect(choosePin, findsNothing);
      expect(
        await onDb(
          tester,
          () => container.read(adminGateProvider(permission).future),
        ),
        isFalse,
        reason: permission.wire,
      );
    }
  });

  for (final device in [As.hub, As.standalone]) {
    testWidgets('${device.name}, no users: exactly as before — the PIN, when '
        'one is set, stands in front of a return as of a backup',
        (tester) async {
      await shop(tester, device);
      final container = await pumpAs(tester, database, device, home);
      expect(container.read(userSessionProvider).openCounter, isFalse);
      for (final permission in const [
        Permission.returns,
        Permission.voidInvoices,
        Permission.manageExpenses,
        Permission.backupRestore,
        Permission.settings,
      ]) {
        final asked = await ask(
          tester,
          (context) => requirePinIfSet(context, permission: permission),
        );
        expect(asked.answer, isNull, reason: permission.wire);
        expect(pinDialog, findsOneWidget, reason: permission.wire);
        await cancelPin(tester);
        expect(await asked.future, isFalse);
      }
      // The settings follow the owner's switch, as always (off here).
      expect(
        await onDb(
          tester,
          () => container.read(adminGateProvider(Permission.settings).future),
        ),
        isFalse,
      );
    });
  }
}
