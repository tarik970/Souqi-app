import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/security/admin_lock.dart';
import 'package:souqi/features/sync/sync_refresh.dart';
import 'package:souqi/features/users/user_lock.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import '../features/hub_only_test_kit.dart' show As, become;
import '../features/users/users_test_kit.dart';

/// WHAT THE MAIN DEVICE CHANGES APPLIES ON A RUNNING COUNTER (app 1.4.5).
///
/// What real phones showed on 1.4.4: shifts switched on at the main device
/// reached a counter only after the app was closed and opened there; a
/// user or a role made on the main device the same.
///
/// Here: rows of `settings`, `users` and `roles` are written into a
/// counter's database the way the sync leaves them, the sync's refresher is
/// told (`SyncRefresher`) — and the running app follows, WITHOUT starting
/// over: the cart, what is typed, and whoever is signed in stay.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    UserBackBlock.install();
  });

  // ---- The list is complete ------------------------------------------------

  group('every provider that reads the shop\'s settings is refreshed', () {
    final files = <String, String>{
      for (final file in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart')))
        if (!file.path.replaceAll('\\', '/').contains('/generated/'))
          file.path.replaceAll('\\', '/'):
              file.readAsStringSync().replaceAll('\r\n', '\n'),
    };

    final declared = RegExp(r'^final\s+(\w+Provider)\s*=', multiLine: true);
    final topLevel = RegExp(
      r'^(final|class|const|void|Future|abstract|enum|typedef|bool|int|'
      r'String|sealed|extension|mixin)\b',
    );

    /// The source of the function [name] of [file].
    String functionOf(String file, String name) {
      final source = files[file]!;
      final start = source.indexOf(RegExp('^\\w[\\w<>?]* $name\\(', multiLine: true));
      // (Not `expect`: this runs while the tests are being declared.)
      if (start < 0) throw StateError('$name is not in $file');
      return source.substring(start, source.indexOf('\n}\n', start));
    }

    /// name → the text of every top-level provider of lib: its declaration
    /// and, for a notifier, the notifier's class.
    final providers = <String, String>{};
    for (final MapEntry(key: path, value: source) in files.entries) {
      final lines = source.split('\n');
      for (var i = 0; i < lines.length; i++) {
        final match = declared.firstMatch(lines[i]);
        if (match == null) continue;
        final body = StringBuffer();
        for (var j = i; j < lines.length; j++) {
          if (j > i && topLevel.hasMatch(lines[j])) break;
          body.writeln(lines[j]);
          if (j > i && RegExp(r'^}?\)+;\s*$').hasMatch(lines[j])) break;
        }
        var text = body.toString();
        final notifier =
            RegExp(r'[(,]\s*(\w+)\.new').firstMatch(text)?.group(1) ??
                RegExp(r'\(\s*\(\)\s*=>\s*(\w+)\(')
                    .firstMatch(text)
                    ?.group(1);
        if (notifier != null) {
          final at = source.indexOf(RegExp('class $notifier\\b'));
          if (at >= 0) {
            final end = source.indexOf('\n}\n', at);
            text += source.substring(at, end < 0 ? source.length : end);
          }
        }
        providers['${match.group(1)}'] = '$path\n$text';
      }
    }

    final readsSettings = RegExp(r'settingsRepositoryProvider|SettingsRepository\(');

    final refreshed = <String>{
      for (final source in [
        functionOf('lib/features/sync/live_apply.dart',
            'refreshSettingsProviders'),
        functionOf('lib/features/settings/wholesale_settings.dart',
            'refreshWholesaleState'),
        functionOf('lib/features/security/pin_dialogs.dart', 'refreshPinState'),
      ])
        for (final name in RegExp(r'\b\w+Provider\b').allMatches(source))
          name.group(0)!,
    };

    // Read from the settings, and RIGHT not to be refreshed when the main
    // device's settings arrive — each with its reason.
    const notTheShops = <String, String>{
      // The plumbing itself.
      'settingsRepositoryProvider': 'the repository',
      'pinRepositoryProvider': 'a repository; pinIsSetProvider is refreshed',
      'currencyRepositoryProvider': 'a repository',
      // Put in force by applyShopChangesLive itself.
      'appLocaleProvider': 'the language is each device\'s own; the formats '
          'are announced through formatsChanged',
      'regionFormatProvider': 'invalidated when the format changed',
      // This device's own jobs and habits (SettingsKeys.deviceKeys).
      'autoBackupSettingsProvider': 'the automatic backup of one device',
      'lastBackupAtProvider': 'this device\'s last backup',
      'debtReportSettingsProvider': 'the daily report of one device',
      'priceCheckEnabledProvider': 'the price checker of one device',
      'newItemUnitProvider': 'the unit this device used last',
      'orderCoverDaysProvider': 'how many days an order should last: what '
          'was chosen last on this device',
      'askPinOnOpenProvider': 'asked on this device only',
      'askWhoEveryTimeProvider': 'asked on this device only',
      'alertNotifyProvider': 'the notifications of one device',
      'dailySummarySettingsProvider': 'the daily summary of one device: its '
          'switch and its hour are device keys',
      // Read once for what they do.
      'syncRuntimeProvider': 'never invalidated (that would restart the '
          'connection); it asks for the shop\'s name each time a device is '
          'added',
      'housekeepingProvider': 'reads its settings on each run',
      '_shopNameProvider': 'read again every time its dialog opens',
    };

    test('the scan finds the providers (it is not blind)', () {
      expect(providers.length, greaterThan(150));
      expect(providers['saleSettingsProvider'], contains('settingsRepository'));
      expect(readsSettings.hasMatch(providers['shiftSettingsProvider']!),
          isTrue);
      expect(readsSettings.hasMatch(providers['adminRequirePinProvider']!),
          isTrue);
      expect(refreshed, contains('saleSettingsProvider'));
      expect(refreshed, contains('wholesaleSwitchesProvider'));
      expect(refreshed, contains('pinIsSetProvider'));
    });

    test('none is forgotten', () {
      final forgotten = [
        for (final MapEntry(key: name, value: text) in providers.entries)
          if (readsSettings.hasMatch(text) &&
              !refreshed.contains(name) &&
              !notTheShops.containsKey(name))
            '$name (${text.split('\n').first})',
      ];
      expect(
        forgotten,
        isEmpty,
        reason: 'A provider reads the settings. If what it reads is the '
            'SHOP\'s, add it to refreshSettingsProviders '
            '(lib/features/sync/live_apply.dart); if it is this device\'s '
            'own, to the list in this test — with the reason.',
      );
    });

    test('the list of exceptions holds nothing stale, and nothing the shop '
        'sends', () {
      for (final name in notTheShops.keys) {
        expect(providers.containsKey(name), isTrue, reason: name);
        expect(readsSettings.hasMatch(providers[name]!), isTrue, reason: name);
        expect(refreshed.contains(name), isFalse, reason: name);
      }
      // The settings the two 1.4.5 switches are stored under.
      expect(refreshed, contains('countersCatalogProvider'));
      expect(refreshed, contains('adminRequirePinProvider'));
      expect(refreshed, contains('debtRequirePinProvider'));
      expect(refreshed, contains('pinAutoLockMinutesProvider'));
      expect(refreshed, contains('invoiceSettingsProvider'));
    });

    test('the sync tells the refresher about settings, users and roles — '
        'and the refresher applies them live', () {
      final refresher = files['lib/features/sync/sync_refresh.dart']!;
      expect(refresher, contains('applyShopChangesLive('));
      expect(refresher, contains("tables.contains('settings')"));
      expect(refresher, contains("'users'"));
      expect(refresher, contains("'roles'"));
    });
  });

  // ---- On a running counter ------------------------------------------------

  late AppDatabase database;
  const ownerPin = '1234';

  Finder key(String value) => find.byKey(ValueKey(value));
  final login = key('user-login');

  Future<void> asClient(Database db) => db.update(
        'local_state',
        {
          'role': 'C',
          'device_no': 1,
          'ro_mask': SyncSchema.clientReadOnlyMask,
        },
        where: 'id = 1',
      );

  /// Rows of the main device arrive: written with this database's guards
  /// off — as the sync's own writes are — and then the refresher is told
  /// which tables changed.
  Future<void> fromMainDevice(
    UsersApp app,
    Set<String> tables,
    Future<void> Function(Database db) write,
  ) async {
    await onDb(app.tester, () async {
      final db = database.db;
      await db.update(
        'local_state',
        {'role': 'H', 'device_no': 0, 'ro_mask': 0},
        where: 'id = 1',
      );
      try {
        await write(db);
      } finally {
        await asClient(db);
      }
      return true;
    });
    SyncRefresher.now(app.container, tables);
  }

  Future<void> setting(Database db, String key, String value) =>
      SettingsRepository(db).setString(key, value);

  group('a running counter', () {
    setUp(() async {
      database = await openTestDb();
      await UserRepository(database.db).upgradeRoles();
    });

    tearDown(() async {
      DeviceGate.reset();
      FeatureGate.reset();
      RegionFormats.reset();
      await database.close();
    });

    usersTest('shifts are switched on at the main device: on at the counter '
        'without a restart — the cart and what is typed stay', (tester) async {
      await onDb(tester, () async {
        await asClient(database.db);
        return true;
      });
      become(As.client);
      final app = await pumpUsersApp(tester, database, const _Probe());
      final container = app.container;
      expect(featureOn(Feature.shifts), isFalse);
      expect(find.text('shifts: off'), findsOneWidget);

      // In the middle of a sale.
      container.read(cartProvider.notifier).add(
            const CartLine(
              name: 'Sugar',
              unitPriceMinor: 12500,
              priceCurrencyCode: 'SYP',
              qtyThousandths: 2000,
            ),
          );
      await tester.enterText(key('probe-field'), 'half typed');
      await tester.tap(key('probe-count'));
      await tester.pump();
      expect(find.text('taps: 1'), findsOneWidget);
      final stateBefore = tester.state(find.byType(_Counter));

      await fromMainDevice(app, {'settings'}, (db) async {
        await setting(db, SettingsKeys.shiftsEnabled, '1');
      });
      await app.until(() => featureOn(Feature.shifts), what: 'shifts on');
      await settle(tester, 6);

      // The screen says so although nothing told that widget to rebuild.
      expect(find.text('shifts: on'), findsOneWidget);
      // Nothing was started over.
      expect(identical(app.container, container), isTrue);
      expect(identical(tester.state(find.byType(_Counter)), stateBefore),
          isTrue);
      expect(find.text('taps: 1'), findsOneWidget);
      expect(find.text('half typed'), findsOneWidget);
      final cart = container.read(cartProvider);
      expect(cart.lines, hasLength(1));
      expect(cart.lines.single.name, 'Sugar');
      expect(cart.lines.single.qtyThousandths, 2000);

      // …and off again the same way.
      await fromMainDevice(app, {'settings'}, (db) async {
        await setting(db, SettingsKeys.shiftsEnabled, '0');
      });
      await app.until(() => !featureOn(Feature.shifts), what: 'shifts off');
      await settle(tester, 6);
      expect(find.text('shifts: off'), findsOneWidget);
      expect(container.read(cartProvider).lines, hasLength(1));
    });

    usersTest('a setting the session and the gates carry: "other devices can '
        'add products", "PIN to open settings…" — in force at once',
        (tester) async {
      await onDb(tester, () async {
        await PinRepository(SettingsRepository(database.db)).set(ownerPin);
        await asClient(database.db);
        return true;
      });
      become(As.client);
      final app = await pumpUsersApp(tester, database, const _Probe());
      expect(app.session.openCounter, isTrue);
      expect(app.session.allows(Permission.addProducts), isTrue);
      expect(
        await onDb(
          tester,
          () => app.container
              .read(adminGateProvider(Permission.viewArchive).future),
        ),
        isFalse,
      );

      await fromMainDevice(app, {'settings'}, (db) async {
        await setting(db, SettingsKeys.countersCatalog, '0');
        await setting(db, SettingsKeys.adminRequirePin, '1');
      });
      await app.until(
        () => !app.session.allows(Permission.addProducts),
        what: 'the catalogue closed',
      );
      expect(app.session.allows(Permission.sell), isTrue);
      expect(
        await onDb(
          tester,
          () => app.container
              .read(adminGateProvider(Permission.viewArchive).future),
        ),
        isTrue,
      );
    });

    usersTest('the number format changes at the main device: every screen '
        'is told', (tester) async {
      await onDb(tester, () async {
        await asClient(database.db);
        return true;
      });
      become(As.client);
      final app = await pumpUsersApp(tester, database, const _Probe());
      final before = RegionFormats.current.toMap();
      final other = NumberStyle.values
          .firstWhere((s) => s.db != before[SettingsKeys.numberFormat]);

      await fromMainDevice(app, {'settings'}, (db) async {
        await setting(db, SettingsKeys.numberFormat, other.db);
      });
      await app.until(
        () =>
            RegionFormats.current.toMap()[SettingsKeys.numberFormat] ==
            other.db,
        what: 'the format in force',
      );
    });

    usersTest('the main device makes users: the counter asks "Who is '
        'selling?" — then a role changes and a user is removed, live',
        (tester) async {
      await onDb(tester, () async {
        await PinRepository(SettingsRepository(database.db)).set(ownerPin);
        await asClient(database.db);
        return true;
      });
      become(As.client);
      final app = await pumpUsersApp(tester, database, const _Probe());
      expect(login, findsNothing);
      expect(app.session.multiUser, isFalse);

      // In the middle of a sale when it happens.
      app.container.read(cartProvider.notifier).add(
            const CartLine(
              name: 'Tea',
              unitPriceMinor: 900,
              priceCurrencyCode: 'SYP',
              qtyThousandths: 1000,
            ),
          );

      late AppUser cashier;
      await fromMainDevice(app, {'users', 'roles'}, (db) async {
        final users = UserRepository(db);
        await users.createPrimaryOwner(name: 'Tarek');
        final role = (await users.roles())
            .firstWhere((r) => r.presetKey == RolePreset.cashier);
        cashier =
            await users.createUser(name: 'Sami', roleId: role.id!, pin: '5678');
      });
      await app.until(() => app.session.multiUser, what: 'a shop with users');
      await settle(tester, 6);
      expect(login, findsOneWidget);
      expect(find.text(textsOf('en').userLoginTitle), findsOneWidget);

      // The cashier signs in with their own PIN — and finds the sale.
      await app.signIn(cashier.id!, '5678');
      expect(login, findsNothing);
      expect(app.container.read(cartProvider).lines.single.name, 'Tea');
      expect(app.session.allows(Permission.sell), isTrue);
      expect(app.session.allows(Permission.returns), isFalse);
      expect(app.session.listScope(ScopeArea.invoices).userId, cashier.id);

      // The owner gives cashiers returns and every invoice of the shop.
      await fromMainDevice(app, {'roles'}, (db) async {
        final users = UserRepository(db);
        final role = (await users.roles())
            .firstWhere((r) => r.presetKey == RolePreset.cashier);
        await users.saveRole(role.copyWith(
          permissions: {...role.permissions, Permission.returns},
          scopes: {...role.scopes, ScopeArea.invoices: DataScope.all},
        ));
      });
      await app.until(
        () => app.session.allows(Permission.returns),
        what: 'the role in force',
      );
      // Still signed in, still the same sale.
      expect(app.session.currentId, cashier.id);
      expect(login, findsNothing);
      expect(app.session.listScope(ScopeArea.invoices).isAll, isTrue);
      expect(app.container.read(cartProvider).lines, hasLength(1));

      // The owner removes the cashier: signed out where they stand.
      await fromMainDevice(app, {'users'}, (db) async {
        await UserRepository(db).remove(cashier.id!);
      });
      await app.until(() => app.session.currentId != cashier.id,
          what: 'signed out');
      await settle(tester, 6);
      // One user is left: a shop without users again — but whoever was shut
      // out does not find an open till (app 1.4.6): the counter is behind
      // the shop's PIN until it was entered once.
      expect(app.session.multiUser, isFalse);
      expect(app.session.locked, isTrue);
      await onDb(tester, () => app.notifier.unlockApp(ownerPin));
      await settle(tester, 6);
      expect(app.session.locked, isFalse);
      expect(app.session.openCounter, isTrue);
      expect(login, findsNothing);
    });

    usersTest('the shop had the Owner\'s row alone and gets its second user '
        'while the counter runs: whoever stands at the counter is NOT the '
        'Owner — "Who is selling?"', (tester) async {
      late AppUser owner;
      await onDb(tester, () async {
        await PinRepository(SettingsRepository(database.db)).set(ownerPin);
        owner =
            await UserRepository(database.db).createPrimaryOwner(name: 'Tarek');
        await asClient(database.db);
        return true;
      });
      become(As.client);
      final app = await pumpUsersApp(tester, database, const _Probe());
      // One user: nobody is asked, the rows carry that name — and the
      // counter is the open till of a shop without users.
      expect(app.session.multiUser, isFalse);
      expect(app.session.openCounter, isTrue);
      expect(app.session.currentId, owner.id);
      expect(login, findsNothing);

      late AppUser cashier;
      await fromMainDevice(app, {'users'}, (db) async {
        final users = UserRepository(db);
        final role = (await users.roles())
            .firstWhere((r) => r.presetKey == RolePreset.cashier);
        cashier =
            await users.createUser(name: 'Sami', roleId: role.id!, pin: '5678');
      });
      await app.until(() => app.session.multiUser, what: 'a shop with users');
      await settle(tester, 6);
      expect(app.session.currentId, isNull);
      expect(app.session.locked, isTrue);
      expect(app.session.allows(Permission.settings), isFalse);
      expect(login, findsOneWidget);
      // The database stamps nobody's name until somebody signs in.
      expect(
        await onDb(
          tester,
          () async =>
              (await database.db.query('local_state', columns: ['user_id']))
                  .single['user_id'] ??
              'nobody',
        ),
        'nobody',
      );

      await app.signIn(cashier.id!, '5678');
      expect(app.session.allows(Permission.sell), isTrue);
      expect(app.session.allows(Permission.settings), isFalse);
    });
  });

}

/// A screen that asks `featureOn` in its build and listens to nothing — as
/// most of the app does — beside something typed and something counted.
class _Probe extends StatelessWidget {
  const _Probe();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(
          children: [
            const _ShiftsLine(),
            const _Counter(),
            TextField(key: const ValueKey('probe-field')),
          ],
        ),
      );
}

class _ShiftsLine extends StatelessWidget {
  const _ShiftsLine();

  @override
  Widget build(BuildContext context) =>
      Text('shifts: ${featureOn(Feature.shifts) ? 'on' : 'off'}');
}

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) => TextButton(
        key: const ValueKey('probe-count'),
        onPressed: () => setState(() => _taps++),
        child: Text('taps: $_taps'),
      );
}
