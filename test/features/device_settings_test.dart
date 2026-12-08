import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/invoice/invoice_settings_screen.dart';
import 'package:souqi/features/security/audit_user_facts.dart';
import 'package:souqi/features/settings/device_settings.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'turkish_test_kit.dart' show loadAppFonts;
import 'users/users_test_kit.dart';

/// SETTINGS → "THIS DEVICE" (app 1.3.0): who sees it, what it changes, and
/// that it fits the smallest phone — 360×640 at font scale 1.3 with the
/// real fonts and the app's theme, in Arabic, English and Turkish.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  late AppDatabase database;

  setUp(() async => database = await openTestDb());

  tearDown(() async {
    FeatureGate.reset();
    RegionFormats.reset();
    await database.close();
  });

  Finder key(String value) => find.byKey(ValueKey(value));
  SyncRepository sync() => SyncRepository(database.db);

  Future<DeviceIdentity> identity(WidgetTester tester) =>
      onDb(tester, () async => (await sync().identity())!);

  /// What the app copied, and the handler that catches it.
  String? copied;
  void catchClipboard(WidgetTester tester) {
    copied = null;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
  }

  /// Scrolls the settings list to its end, so that a lazily built tile at
  /// the bottom exists if it is there at all.
  Future<void> toBottom(WidgetTester tester) async {
    final list = find.byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    );
    for (var i = 0; i < 60; i++) {
      final position = tester.state<ScrollableState>(list.first).position;
      if (position.pixels >= position.maxScrollExtent) break;
      position.jumpTo(
        (position.pixels + 600).clamp(0, position.maxScrollExtent).toDouble(),
      );
      await settle(tester, 4);
    }
  }

  group('who sees it', () {
    usersTest('a license without users and without shifts: nothing new in '
        'the settings', (tester) async {
      FeatureGate.applyWithout([Feature.users, Feature.shifts]);
      await pumpUsersApp(tester, database, const SettingsScreen());
      await toBottom(tester);
      expect(find.text('About Souqi'), findsOneWidget);
      expect(key('setting-device'), findsNothing);
      expect(find.text('This device'), findsNothing);
      expect(deviceSettingsOffered, isFalse);
    });

    for (final (name, off) in [
      ('users', Feature.shifts),
      ('shifts', Feature.users),
    ]) {
      usersTest('a license with $name: the tile is there, last before '
          '"About"', (tester) async {
        FeatureGate.applyWithout([off]);
        await pumpUsersApp(tester, database, const SettingsScreen());
        await toBottom(tester);
        expect(key('setting-device'), findsOneWidget);
        expect(
          tester.getTopLeft(key('setting-device')).dy,
          lessThan(tester.getTopLeft(find.text('About Souqi')).dy),
        );
        // Nothing set yet: the tile says what it is for.
        expect(find.text('Its name and the prefix of its numbers'),
            findsOneWidget);
      });
    }

    usersTest('not in demo mode: the demo is a device of its own',
        (tester) async {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(1200, 2600);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(database),
            demoModeProvider.overrideWithValue(true),
          ],
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: DeviceSettingsTile()),
          ),
        ),
      );
      await settle(tester);
      expect(deviceSettingsOffered, isTrue);
      expect(key('setting-device'), findsNothing);
    });

    usersTest('the tile says the name and the prefix once they are set',
        (tester) async {
      await onDb(tester, () async {
        await sync().setDeviceName('Counter 2');
        await sync().setNumberPrefix('k2');
        return true;
      });
      await pumpUsersApp(
        tester,
        database,
        const Scaffold(body: DeviceSettingsTile()),
      );
      expect(find.text('Counter 2 · Number prefix: K2'), findsOneWidget);
    });
  });

  group('the page', () {
    usersTest('shows the name, the prefix and the short id; a fresh device '
        'has no name and no prefix', (tester) async {
      final own = await identity(tester);
      await pumpUsersApp(tester, database, const DeviceScreen());
      expect(find.text('No name'), findsOneWidget);
      expect(find.text('None'), findsOneWidget);
      expect(own.shortId, hasLength(8));
      expect(find.text(own.shortId), findsOneWidget);
      // The whole id is never on the screen.
      expect(find.textContaining(own.deviceId), findsNothing);
    });

    usersTest('the name is typed, trimmed, stored — and can be taken away',
        (tester) async {
      await pumpUsersApp(tester, database, const DeviceScreen());
      await tester.tap(key('device-name'));
      await animated(tester);
      await tester.enterText(key('device-name-field'), '  Counter 1  ');
      await tester.tap(key('device-name-save'));
      await animated(tester);
      expect((await identity(tester)).deviceName, 'Counter 1');
      expect(find.text('Counter 1'), findsOneWidget);

      // Cancel changes nothing.
      await tester.tap(key('device-name'));
      await animated(tester);
      await tester.enterText(key('device-name-field'), 'Other');
      await tester.tap(key('device-name-cancel'));
      await animated(tester);
      expect((await identity(tester)).deviceName, 'Counter 1');

      await tester.tap(key('device-name'));
      await animated(tester);
      // The dialog opens with the name it has.
      expect(
        tester.widget<TextField>(key('device-name-field')).controller!.text,
        'Counter 1',
      );
      await tester.enterText(key('device-name-field'), '');
      await tester.tap(key('device-name-save'));
      await animated(tester);
      expect((await identity(tester)).deviceName, '');
      expect(find.text('No name'), findsOneWidget);
    });

    usersTest('the prefix: what cannot be one is refused and nothing is '
        'stored; a good one is stored upper case and shown as "B2-123"',
        (tester) async {
      final lri = String.fromCharCode(0x2066);
      final pdi = String.fromCharCode(0x2069);
      await pumpUsersApp(tester, database, const DeviceScreen());
      await tester.tap(key('device-prefix'));
      await animated(tester);

      for (final bad in ['TOOLONG', 'ب', 'A-1', 'a b', 'ç1']) {
        await tester.enterText(key('device-prefix-field'), bad);
        await settle(tester, 2);
        await tester.tap(key('device-prefix-save'));
        await settle(tester, 6);
        expect(key('device-prefix-dialog'), findsOneWidget, reason: bad);
        expect(find.text('Latin letters and digits only, 4 at most'),
            findsOneWidget, reason: bad);
        expect((await identity(tester)).numberPrefix, '', reason: bad);
      }

      // Typing again takes the error away; the preview follows the field.
      await tester.enterText(key('device-prefix-field'), ' b2 ');
      await settle(tester, 2);
      expect(find.text('Latin letters and digits only, 4 at most'),
          findsNothing);
      expect(
        tester.widget<Text>(key('device-prefix-preview')).data,
        'New numbers: ${lri}B2-123$pdi',
      );
      await tester.tap(key('device-prefix-save'));
      await animated(tester);
      expect(key('device-prefix-dialog'), findsNothing);
      expect((await identity(tester)).numberPrefix, 'B2');
      expect(find.text('New numbers: ${lri}B2-123$pdi'), findsOneWidget);

      // The next invoice carries it; the one before does not.
      final rows = await onDb(tester, () async {
        await insertInvoice(database.db, invoiceNo: 77);
        return database.db.query('invoices', orderBy: 'id ASC');
      });
      expect(rows.last['series_prefix'], 'B2');

      // Emptied: numbers are plain again.
      await tester.tap(key('device-prefix'));
      await animated(tester);
      await tester.enterText(key('device-prefix-field'), '');
      await settle(tester, 2);
      expect(tester.widget<Text>(key('device-prefix-preview')).data, 'None');
      await tester.tap(key('device-prefix-save'));
      await animated(tester);
      expect((await identity(tester)).numberPrefix, '');
      expect(find.text('None'), findsOneWidget);
    });

    usersTest('the prefix of another device of the shop cannot be this '
        'device\'s — typed in any case, also a removed device\'s; a free '
        'one is taken', (tester) async {
      final lri = String.fromCharCode(0x2066);
      final pdi = String.fromCharCode(0x2069);
      // The shop's list of devices as this device knows it: this one, the
      // counter that numbers with C and a phone that was removed (its
      // papers still say K).
      await onDb(tester, () async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        for (final (no, prefix, revoked) in [
          (0, '', null),
          (2, 'C', null),
          (3, 'K', now),
        ]) {
          await database.db.insert('devices', {
            'device_no': no,
            'install_id': 'install-$no',
            'prefix': prefix,
            'is_hub': no == 0 ? 1 : 0,
            'paired_at': now,
            'revoked_at': revoked,
          });
        }
        return true;
      });
      expect(await onDb(tester, sync().prefixesOfOthers), {'C', 'K'});

      await pumpUsersApp(tester, database, const DeviceScreen());
      await tester.tap(key('device-prefix'));
      await animated(tester);
      for (final taken in ['c', ' K ']) {
        await tester.enterText(key('device-prefix-field'), taken);
        await settle(tester, 2);
        await tester.tap(key('device-prefix-save'));
        await settle(tester, 6);
        final shown = taken.trim().toUpperCase();
        expect(key('device-prefix-dialog'), findsOneWidget, reason: taken);
        expect(
          find.text('A device of the shop uses or has used $lri$shown$pdi. '
              'Choose a different one.'),
          findsOneWidget,
          reason: taken,
        );
        expect((await identity(tester)).numberPrefix, '', reason: taken);
      }

      // Typing again takes the sentence away; a free prefix is stored.
      await tester.enterText(key('device-prefix-field'), 'E');
      await settle(tester, 2);
      expect(find.textContaining('uses or has used'), findsNothing);
      await tester.tap(key('device-prefix-save'));
      await animated(tester);
      expect(key('device-prefix-dialog'), findsNothing);
      expect((await identity(tester)).numberPrefix, 'E');
    });

    usersTest('the id is copied whole, by the tile and by its button',
        (tester) async {
      catchClipboard(tester);
      final own = await identity(tester);
      await pumpUsersApp(tester, database, const DeviceScreen());
      await tester.tap(key('device-id-copy'));
      await settle(tester, 8);
      expect(copied, own.deviceId);
      expect(find.text('Device ID copied'), findsOneWidget);

      copied = null;
      await tester.tap(key('device-id'));
      await settle(tester, 8);
      expect(copied, own.deviceId);
    });

    usersTest('nothing on the page changes the id', (tester) async {
      final before = await identity(tester);
      await pumpUsersApp(tester, database, const DeviceScreen());
      await tester.tap(key('device-name'));
      await animated(tester);
      await tester.enterText(key('device-name-field'), 'Front');
      await tester.tap(key('device-name-save'));
      await animated(tester);
      await tester.tap(key('device-prefix'));
      await animated(tester);
      await tester.enterText(key('device-prefix-field'), 'F');
      await tester.tap(key('device-prefix-save'));
      await animated(tester);
      final after = await identity(tester);
      expect(after.deviceId, before.deviceId);
      expect(after.deviceName, 'Front');
      expect(after.numberPrefix, 'F');
    });

    usersTest('each change is written to the audit log: what it is now and '
        'what it was — and a change that changes nothing is not',
        (tester) async {
      Future<List<Map<String, Object?>>> lines() => onDb(
            tester,
            () => database.db.query(
              'audit_log',
              where: 'action = ?',
              whereArgs: [AuditAction.deviceIdentity.db],
              orderBy: 'id ASC',
            ),
          );
      Map<String, Object?> detailsOf(Map<String, Object?> line) =>
          jsonDecode(line['details'] as String) as Map<String, Object?>;

      await pumpUsersApp(tester, database, const DeviceScreen());
      expect(await lines(), isEmpty);

      await tester.tap(key('device-name'));
      await animated(tester);
      await tester.enterText(key('device-name-field'), 'Front');
      await tester.tap(key('device-name-save'));
      await animated(tester);
      await tester.tap(key('device-prefix'));
      await animated(tester);
      await tester.enterText(key('device-prefix-field'), 'f');
      await tester.tap(key('device-prefix-save'));
      await animated(tester);

      var written = await lines();
      expect(written, hasLength(2));
      expect(written.first['entity_type'], 'device');
      expect(detailsOf(written[0]),
          {'device_name': 'Front', 'device_name_before': ''});
      expect(detailsOf(written[1]),
          {'number_prefix': 'F', 'number_prefix_before': ''});

      // Saved again as it is, and cancelled: nothing more.
      await tester.tap(key('device-name'));
      await animated(tester);
      await tester.tap(key('device-name-save'));
      await animated(tester);
      await tester.tap(key('device-prefix'));
      await animated(tester);
      await tester.enterText(key('device-prefix-field'), 'ZZ');
      await tester.tap(key('device-prefix-cancel'));
      await animated(tester);
      await tester.tap(key('device-prefix'));
      await animated(tester);
      await tester.enterText(key('device-prefix-field'), ' f ');
      await tester.tap(key('device-prefix-save'));
      await animated(tester);
      expect(await lines(), hasLength(2));

      // Changed again, and taken away: old → new each time.
      await tester.tap(key('device-name'));
      await animated(tester);
      await tester.enterText(key('device-name-field'), 'Back');
      await tester.tap(key('device-name-save'));
      await animated(tester);
      await tester.tap(key('device-prefix'));
      await animated(tester);
      await tester.enterText(key('device-prefix-field'), '');
      await tester.tap(key('device-prefix-save'));
      await animated(tester);
      written = await lines();
      expect(written, hasLength(4));
      expect(detailsOf(written[2]),
          {'device_name': 'Back', 'device_name_before': 'Front'});
      expect(detailsOf(written[3]),
          {'number_prefix': '', 'number_prefix_before': 'F'});
    });
  });

  group('the audit line of a device change', () {
    test('the name or the prefix and its audit line land together — in the '
        'caller\'s transaction too — or not at all', () async {
      Future<int> count() async => (await database.db.rawQuery(
            'SELECT COUNT(*) AS n FROM audit_log WHERE action = ?',
            [AuditAction.deviceIdentity.db],
          ))
              .first['n'] as int;

      // Refused: nothing stored, nothing logged.
      await expectLater(
        sync().setNumberPrefix('TOOLONG'),
        throwsA(isA<InvalidNumberPrefixException>()),
      );
      expect(await count(), 0);
      expect((await sync().identity())!.numberPrefix, '');

      // A transaction that fails takes the name AND its line back.
      await expectLater(
        database.db.transaction((txn) async {
          await SyncRepository(txn).setDeviceName('Lost');
          await SyncRepository(txn).setNumberPrefix('L');
          throw StateError('rolled back');
        }),
        throwsStateError,
      );
      expect(await count(), 0);
      final after = (await sync().identity())!;
      expect(after.deviceName, '');
      expect(after.numberPrefix, '');

      // One that succeeds keeps both.
      await database.db.transaction((txn) async {
        await SyncRepository(txn).setDeviceName('Kept');
        await SyncRepository(txn).setNumberPrefix('K');
      });
      expect(await count(), 2);
      expect((await sync().identity())!.deviceName, 'Kept');
    });

    test('with users, the line says who did it', () async {
      final owner = await seedOwner(database);
      await sync().setCurrentUser(owner.id);
      await sync().setNumberPrefix('B2');
      final line = (await database.db.query(
        'audit_log',
        where: 'action = ?',
        whereArgs: [AuditAction.deviceIdentity.db],
      ))
          .single;
      expect(line['created_by_user_id'], owner.id);
    });

    test('what the audit screen says of it: the value now, then what it was',
        () {
      AuditEntry line(Map<String, Object?> details) => AuditEntry(
            id: 1,
            createdAt: DateTime(2026, 12, 5),
            action: AuditAction.deviceIdentity.db,
            details: details,
          );
      List<String> facts(String locale, Map<String, Object?> details) =>
          auditUserFacts(
            textsOf(locale),
            line(details),
            locale: locale,
            currencies: const [],
          );

      expect(
        facts('en', {'device_name': 'Front', 'device_name_before': ''}),
        ['Device name: Front', 'was No name'],
      );
      expect(
        facts('en', {'device_name': '', 'device_name_before': 'Front'}),
        ['Device name: No name', 'was Front'],
      );
      expect(
        facts('en', {'number_prefix': 'B2', 'number_prefix_before': 'K'}),
        ['Number prefix: B2', 'was K'],
      );
      expect(
        facts('en', {'number_prefix': '', 'number_prefix_before': 'B2'}),
        ['Number prefix: None', 'was B2'],
      );
      expect(
        facts('ar', {'number_prefix': 'B2', 'number_prefix_before': ''}),
        ['بادئة الأرقام: B2', 'كان بدون'],
      );
      expect(
        facts('tr', {'device_name': 'Kasa 1', 'device_name_before': ''}),
        ['Cihaz adı: Kasa 1', 'önceki: Adsız'],
      );
      // A line of another action says nothing about a device.
      expect(facts('en', {'invoice_no': 7}), isEmpty);
    });
  });

  group('"Cashier name" in the invoice settings', () {
    /// Tall: the whole settings list is on screen, so a finder that finds
    /// nothing means "not there", not "not scrolled to".
    Future<void> pumpSettings(WidgetTester tester, {int? keepUserId}) async {
      await pumpUsersApp(
        tester,
        database,
        const InvoiceSettingsScreen(),
        size: const Size(600, 9000),
        keepUserId: keepUserId,
      );
      await settle(tester, 16);
      expect(tester.takeException(), isNull);
    }

    usersTest('a shop without users has no such switch', (tester) async {
      await pumpSettings(tester);
      expect(key('toggle-item-code'), findsOneWidget);
      expect(key('toggle-cashier-name'), findsNothing);
    });

    usersTest('a shop with users has it, off; switching it on is stored',
        (tester) async {
      final owner = await onDb(tester, () => seedOwner(database));
      await pumpSettings(tester, keepUserId: owner.id);
      final toggle = key('toggle-cashier-name');
      expect(find.text('Cashier name'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      // The preview at the top: no cashier line while it is off…
      expect(find.text('Tarek'), findsNothing);
      await tester.tap(toggle);
      await settle(tester, 12);
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      // …and whoever is signed in once it is on (the invoice language is
      // Arabic by default).
      expect(find.text('Tarek'), findsOneWidget);
      expect(find.text('الكاشير:'), findsOneWidget);
      final stored = await onDb(
        tester,
        () => database.db.query(
          'settings',
          where: 'key = ?',
          whereArgs: ['show_cashier_name'],
        ),
      );
      expect(stored.single['value'], '1');
    });

    usersTest('with users but a license without the feature: no switch',
        (tester) async {
      final owner = await onDb(tester, () => seedOwner(database));
      FeatureGate.applyWithout([Feature.users]);
      await pumpSettings(tester, keepUserId: owner.id);
      expect(key('toggle-item-code'), findsOneWidget);
      expect(key('toggle-cashier-name'), findsNothing);
    });
  });

  group('on the smallest phone (360×640, text 1.3×, the real fonts)', () {
    const phone = Size(360, 640);
    const longName = 'الكاشير عند الباب الخلفي — Arka kapı';

    Future<void> pumpPhone(
      WidgetTester tester,
      Widget screen,
      String locale,
    ) async {
      await pumpUsersApp(
        tester,
        database,
        screen,
        locale: locale,
        size: phone,
        textScale: 1.3,
        realTheme: true,
      );
      await settle(tester, 12);
      expect(tester.takeException(), isNull, reason: 'first frame, $locale');
    }

    Future<void> keyboard(WidgetTester tester, {required bool up}) async {
      tester.view.viewInsets = up
          ? FakeViewPadding(bottom: 280 * tester.view.devicePixelRatio)
          : FakeViewPadding.zero;
      await settle(tester);
      expect(tester.takeException(), isNull, reason: 'keyboard up: $up');
    }

    for (final locale in ['ar', 'en', 'tr']) {
      group(locale, () {
        usersTest('the tile, with a long name and a prefix', (tester) async {
          await onDb(tester, () async {
            await sync().setDeviceName(longName);
            await sync().setNumberPrefix('WX99');
            return true;
          });
          await pumpPhone(
            tester,
            const Scaffold(body: DeviceSettingsTile()),
            locale,
          );
          expect(key('setting-device'), findsOneWidget);
        });

        usersTest('the page: empty, and with a long name and a prefix',
            (tester) async {
          await pumpPhone(tester, const DeviceScreen(), locale);
          expect(key('device-id'), findsOneWidget);
          await onDb(tester, () async {
            await sync().setDeviceName(longName);
            await sync().setNumberPrefix('WX99');
            return true;
          });
          await pumpPhone(tester, const DeviceScreen(), locale);
          expect(find.text(longName), findsOneWidget);
          // To the end of the page: the id tile is reachable.
          await tester.drag(find.byType(ListView), const Offset(0, -600));
          await settle(tester, 6);
          expect(tester.takeException(), isNull);
          expect(key('device-id-copy').hitTestable(), findsOneWidget);
        });

        usersTest('the name dialog, the keyboard up, a name at its longest',
            (tester) async {
          await pumpPhone(tester, const DeviceScreen(), locale);
          await tester.tap(key('device-name'));
          await animated(tester);
          expect(tester.takeException(), isNull);
          await keyboard(tester, up: true);
          await tester.enterText(
            key('device-name-field'),
            'W' * DeviceNameDialog.maxLength,
          );
          await settle(tester, 4);
          expect(tester.takeException(), isNull);
          await keyboard(tester, up: false);
          await tester.ensureVisible(key('device-name-save'));
          await settle(tester, 4);
          expect(key('device-name-save').hitTestable(), findsOneWidget);
          expect(key('device-name-cancel').hitTestable(), findsOneWidget);
        });

        usersTest('the prefix dialog: its help, the error, the keyboard up',
            (tester) async {
          await pumpPhone(tester, const DeviceScreen(), locale);
          await tester.tap(key('device-prefix'));
          await animated(tester);
          expect(tester.takeException(), isNull);
          await keyboard(tester, up: true);
          await tester.enterText(key('device-prefix-field'), 'WWWW');
          await settle(tester, 4);
          expect(tester.takeException(), isNull);
          await tester.enterText(key('device-prefix-field'), 'WWWWWWWWWW');
          await keyboard(tester, up: false);
          await tester.ensureVisible(key('device-prefix-save'));
          await settle(tester, 4);
          await tester.tap(key('device-prefix-save'));
          await settle(tester, 8);
          expect(tester.takeException(), isNull);
          expect(
            find.text(textsOf(locale).devicePrefixInvalid),
            findsOneWidget,
          );
          await keyboard(tester, up: true);
          await keyboard(tester, up: false);
          await tester.ensureVisible(key('device-prefix-cancel'));
          await settle(tester, 4);
          expect(key('device-prefix-cancel').hitTestable(), findsOneWidget);
        });
      });
    }
  });
}
