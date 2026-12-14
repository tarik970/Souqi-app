import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/hub_absence.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/debts/payment_form_screen.dart';
import 'package:souqi/features/hub_absence/device_rules_settings.dart';
import 'package:souqi/features/hub_absence/hub_absence_gate.dart';
import 'package:souqi/features/license/license_gate.dart';
import 'package:souqi/core/licensing/license_status.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/correction_test_kit.dart';
import 'hub_only_test_kit.dart';
import 'turkish_test_kit.dart' show loadAppFonts;
import 'users/users_test_kit.dart' show seedOwner, seedUser;

/// What the rule says, handed to the screens by the test (no database).
class _Absence extends Notifier<HubAbsence> {
  @override
  HubAbsence build() => HubAbsence.none;

  void set(HubAbsence value) => state = value;
}

final _absence = NotifierProvider<_Absence, HubAbsence>(_Absence.new);

/// "STOP SELLING IF THE MAIN DEVICE HAS NOT BEEN SEEN" ON SCREEN (app
/// 1.4.1): the countdown line, the page of a device that has stopped, the
/// Owner's way on — and the two settings of the rules.
///
/// The rule itself is in `test/data/hub_absence_test.dart`.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
  });

  late TestShop shop;

  setUp(() async => shop = await TestShop.open());

  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    await shop.close();
  });

  Database db() => shop.db;

  /// The rule [left] days (by the calendar) before selling stops.
  HubAbsence countdown(int left) {
    final today = DateTime.now();
    final end = DateTime(today.year, today.month, today.day + left, 23, 59);
    return HubAbsence(
      now: today.toUtc(),
      limitDays: 30,
      lastSeen: end.toUtc().subtract(const Duration(days: 30)),
    );
  }

  /// The rule of a device that stopped a day ago (31 days without the
  /// main device, limit 30).
  HubAbsence stopped() {
    final now = DateTime.now().toUtc();
    return HubAbsence(
      now: now,
      limitDays: 30,
      lastSeen: now.subtract(const Duration(days: 31)),
    );
  }

  final fixedRule = [
    hubAbsenceProvider.overrideWith((ref) async => ref.watch(_absence)),
  ];

  /// What the DATABASE says: this device is a client that last met the
  /// main device [ago] ago.
  Future<void> joinedSeen(WidgetTester tester, Duration ago) =>
      onDb(tester, () async {
        await db().update(
          'local_state',
          {
            'role': 'C',
            'device_no': 1,
            'ro_mask': SyncSchema.clientReadOnlyMask,
          },
          where: 'id = 1',
        );
        for (final name in const ['invoice_no', 'return_no', 'receipt_no']) {
          final rows = await db()
              .query('counters', where: 'name = ?', whereArgs: [name]);
          if (rows.isEmpty) {
            await db().insert(
              'counters',
              {'name': name, 'value': SyncSchema.numberSpan},
            );
          } else {
            await db().update(
              'counters',
              {'value': SyncSchema.numberSpan},
              where: 'name = ?',
              whereArgs: [name],
            );
          }
        }
        final at = DateTime.now().toUtc().subtract(ago).millisecondsSinceEpoch;
        final store = SyncStore(db());
        await store.write(SyncStore.lastSeenAt, at);
        await store.write(SyncStore.lastSyncAt, at);
        return true;
      });

  Future<List<Map<String, Object?>>> extensions(WidgetTester tester) => onDb(
        tester,
        () async => [
          for (final row in await db().query(
            'audit_log',
            where: 'action = ?',
            whereArgs: ['HUB_ABSENCE_EXTEND'],
            orderBy: 'id',
          ))
            (jsonDecode(row['details']! as String) as Map)
                .cast<String, Object?>(),
        ],
      );

  /// Pumps until [condition] holds (database work takes real time).
  Future<void> until(
    WidgetTester tester,
    bool Function() condition, {
    required String what,
  }) async {
    for (var i = 0; i < 80 && !condition(); i++) {
      await settle(tester, 4);
    }
    expect(condition(), isTrue, reason: what);
  }

  bool shown(String name) => key(name).evaluate().isNotEmpty;

  String lineText(WidgetTester tester, {int at = 0}) =>
      tester.widgetList<Text>(key('hub-absence-banner-text')).elementAt(at).data!;

  /// A page that sells — or shows the stopped page in its place, the way
  /// the sale and the debt forms do.
  Widget sellingPage() => Consumer(
        builder: (context, ref, _) =>
            hubAbsentScreen(ref, 'Sale') ??
            Scaffold(
              appBar: AppBar(title: const Text('Sale')),
              body: Column(
                children: [
                  const HubAbsenceBanner(),
                  const Text('selling'),
                  TextButton(
                    onPressed: () =>
                        licenseAllows(context, LicensedAction.sell),
                    child: const Text('return something'),
                  ),
                ],
              ),
            ),
      );

  const small = Size(360, 640);

  group('the countdown', () {
    const words = {
      'en': ['Last day', '1 day left', '2 days left', '3 days left'],
      'tr': ['Son gün', '1 gün kaldı', '2 gün kaldı', '3 gün kaldı'],
      'ar': ['اليوم الأخير', 'بقي يوم واحد', 'بقي يومان', 'بقيت'],
    };

    for (final locale in const ['ar', 'en', 'tr']) {
      hubOnlyTest('[$locale] 3, 2, 1, today — as a card and as the sale '
          'screen\'s strip, on a small phone at a large font; closed for '
          'the day and back the next', (tester) async {
        final l10n = textsOf(locale);
        final container = await pumpAs(
          tester,
          shop.database,
          As.client,
          const Scaffold(
            body: Column(
              children: [
                HubAbsenceBanner(),
                HubAbsenceBanner(flat: true),
                Expanded(child: SizedBox.shrink()),
              ],
            ),
          ),
          locale: locale,
          size: small,
          textScale: 1.3,
          realTheme: true,
          overrides: fixedRule,
        );
        Future<void> rule(HubAbsence value) async {
          container.read(_absence.notifier).set(value);
          await settle(tester, 4);
        }

        // Four days before: nothing yet.
        await rule(countdown(4));
        expect(key('hub-absence-countdown'), findsNothing);

        for (final left in const [3, 2, 1, 0]) {
          await rule(countdown(left));
          expect(key('hub-absence-countdown'), findsNWidgets(2),
              reason: '$left left');
          expect(tester.takeException(), isNull, reason: '$left left');
          for (final at in const [0, 1]) {
            expect(lineText(tester, at: at), contains(words[locale]![left]));
            expect(
              lineText(tester, at: at),
              hubAbsenceCountdownText(l10n, countdown(left)),
            );
          }
          // The strip never takes more than two lines of the sale screen.
          expect(
            tester.getSize(key('hub-absence-countdown').last).height,
            lessThan(84),
          );
        }
        // Never the words of a device that has stopped.
        expect(key('hub-absent-banner'), findsNothing);

        // Closed: gone, on both — for that day.
        await rule(countdown(2));
        await tester.tap(key('hub-absence-dismiss').first);
        await settle(tester, 4);
        expect(key('hub-absence-countdown'), findsNothing);
        // The next day it is back, with the new number.
        await rule(countdown(1));
        expect(key('hub-absence-countdown'), findsNWidgets(2));
        expect(lineText(tester), contains(words[locale]![1]));
      });
    }

    hubOnlyTest('"Hide for today" is remembered by the device (app 1.4.2): '
        'the app is closed and opened again — still hidden that day, back '
        'the next; never once the device has stopped', (tester) async {
      Future<ProviderContainer> open(HubAbsence rule) async {
        final container = await pumpAs(
          tester,
          shop.database,
          As.client,
          const Scaffold(body: Column(children: [HubAbsenceBanner()])),
          overrides: fixedRule,
        );
        container.read(_absence.notifier).set(rule);
        await settle(tester, 8);
        return container;
      }

      await open(countdown(2));
      await until(tester, () => shown('hub-absence-countdown'),
          what: 'the line is there');
      await tester.tap(key('hub-absence-dismiss'));
      await settle(tester, 8);
      expect(shown('hub-absence-countdown'), isFalse);
      expect(
        await onDb(
          tester,
          () async => await SyncStore(db()).readString('absence_hidden') ?? '',
        ),
        isNotEmpty,
        reason: 'written down on the device',
      );

      // The app is closed and opened again, the same day: nothing of the
      // first run is left but what the device wrote down.
      await open(countdown(2));
      expect(shown('hub-absence-countdown'), isFalse);

      // The next day one day fewer is left: the line is back.
      await open(countdown(1));
      await until(tester, () => shown('hub-absence-countdown'),
          what: 'back the next day');

      // Hidden on the last day, then the device stops: that is never hidden.
      await tester.tap(key('hub-absence-dismiss'));
      await settle(tester, 8);
      final container = await open(countdown(1));
      expect(shown('hub-absence-countdown'), isFalse);
      container.read(_absence.notifier).set(stopped());
      await until(tester, () => shown('hub-absent-banner'),
          what: 'a stopped device says so');
    });

    hubOnlyTest('no line at all on the main device and on a device on its '
        'own — whatever the rule would say', (tester) async {
      for (final device in const [As.hub, As.standalone]) {
        final container = await pumpAs(
          tester,
          shop.database,
          device,
          sellingPage(),
          overrides: fixedRule,
        );
        container.read(_absence.notifier).set(stopped());
        await settle(tester, 4);
        expect(find.text('selling'), findsOneWidget, reason: '$device');
        expect(key('hub-absent-banner'), findsNothing, reason: '$device');
        expect(key('hub-absence-countdown'), findsNothing, reason: '$device');
        // …and no button is stopped.
        await tester.tap(find.text('return something'));
        await settle(tester, 4);
        expect(key('hub-absent-dialog'), findsNothing, reason: '$device');
      }
    });
  });

  group('a device that has stopped', () {
    const words = {
      'en': ['Selling is stopped on this device', '31 days', 'Owner: allow'],
      'tr': ['Bu cihazda satış durduruldu', '31 gündür', 'Sahip:'],
      'ar': ['البيع متوقف على هذا الجهاز', 'يوماً', 'المالك:'],
    };

    for (final locale in const ['ar', 'en', 'tr']) {
      hubOnlyTest('[$locale] the page in place of a form: why, what to do, '
          'the Owner\'s way on — it fits a small phone at a large font',
          (tester) async {
        final l10n = textsOf(locale);
        final container = await pumpAs(
          tester,
          shop.database,
          As.client,
          sellingPage(),
          locale: locale,
          size: small,
          textScale: 1.5,
          realTheme: true,
          overrides: fixedRule,
        );
        container.read(_absence.notifier).set(stopped());
        await settle(tester, 4);
        expect(tester.takeException(), isNull);
        expect(find.text('selling'), findsNothing);
        expect(key('hub-absent'), findsOneWidget);
        expect(find.text(words[locale]![0]), findsOneWidget);
        final message = tester.widget<Text>(key('hub-absent-text')).data!;
        expect(message, hubAbsentText(l10n, stopped()));
        expect(message, contains(words[locale]![1]));
        expect(find.text(l10n.hubAbsenceBlockedDetail), findsOneWidget);

        final extend = key('hub-absent-extend');
        await tester.ensureVisible(extend);
        await settle(tester, 4);
        expect(
          find.descendant(
            of: extend,
            matching: find.textContaining(words[locale]![2]),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: extend,
            matching: find.text(hubAbsenceExtendLabel(l10n, stopped())),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }

    hubOnlyTest('the home line says so, cannot be closed, and opens the '
        'message; a button that would start a return says the same',
        (tester) async {
      final l10n = textsOf('en');
      final container = await pumpAs(
        tester,
        shop.database,
        As.client,
        Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                const HubAbsenceBanner(),
                TextButton(
                  onPressed: () => licenseAllows(context, LicensedAction.sell),
                  child: const Text('return something'),
                ),
                TextButton(
                  onPressed: () => licenseAllows(context, LicensedAction.print),
                  child: const Text('print something'),
                ),
              ],
            ),
          ),
        ),
        size: small,
        realTheme: true,
        overrides: fixedRule,
      );
      container.read(_absence.notifier).set(stopped());
      await settle(tester, 4);
      expect(key('hub-absent-banner'), findsOneWidget);
      expect(key('hub-absence-dismiss'), findsNothing);
      expect(lineText(tester), hubAbsentText(l10n, stopped()));

      await tester.tap(key('hub-absent-banner'));
      await animated(tester);
      expect(key('hub-absent-dialog'), findsOneWidget);
      expect(find.textContaining('31 days'), findsWidgets);
      expect(find.text('Owner: allow 30 more days'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(key('hub-absent-close'));
      await animated(tester);
      expect(key('hub-absent-dialog'), findsNothing);

      // A return, a void, a payment: the same message, nothing starts.
      await tester.tap(find.text('return something'));
      await animated(tester);
      expect(key('hub-absent-dialog'), findsOneWidget);
      await tester.tap(key('hub-absent-close'));
      await animated(tester);
      // Printing what was sold is not selling.
      await tester.tap(find.text('print something'));
      await animated(tester);
      expect(key('hub-absent-dialog'), findsNothing);
    });
  });

  group('from the database', () {
    hubOnlyTest('a client past the limit: the sale screen is the stopped '
        'page. A shop with no PIN at all: the Owner confirms, the device '
        'sells again, and the audit log has the line', (tester) async {
      await joinedSeen(tester, const Duration(days: 31));
      await pumpAs(
        tester,
        shop.database,
        As.client,
        const SaleScreen(),
        size: const Size(400, 800),
      );
      await until(tester, () => shown('hub-absent'), what: 'stopped');
      expect(key('sale-search-field'), findsNothing);
      expect(find.textContaining('31 days'), findsOneWidget);

      await tester.ensureVisible(key('hub-absent-extend'));
      await tester.tap(key('hub-absent-extend'));
      await until(tester, () => shown('hub-absent-confirm'), what: 'asked');
      expect(find.textContaining('30 more days'), findsWidgets);
      // "Cancel" changes nothing.
      await tester.tap(find.text(textsOf('en').cancel));
      await animated(tester);
      expect(shown('hub-absent'), isTrue);
      expect(await extensions(tester), isEmpty);

      await tester.tap(key('hub-absent-extend'));
      await until(tester, () => shown('hub-absent-confirm'), what: 'asked');
      await tester.tap(key('hub-absent-confirm-yes'));
      await until(
        tester,
        () => shown('sale-search-field'),
        what: 'the sale screen is back',
      );
      expect(shown('hub-absent'), isFalse);

      final lines = await extensions(tester);
      expect(lines, hasLength(1));
      expect(lines.single['days'], 30);
      expect(lines.single['absent_days'], 31);
      expect(lines.single['no_pin'], 1);
      expect(lines.single['until'], isA<int>());
      // Thirty days from now: no countdown yet.
      expect(key('hub-absence-countdown'), findsNothing);
    });

    hubOnlyTest('a shop with a PIN: the PIN is asked — a wrong one allows '
        'nothing, the right one does; also on a debt form', (tester) async {
      await onDb(tester, () => PinRepository(SettingsRepository(db())).set('1234'));
      await joinedSeen(tester, const Duration(days: 40));
      await pumpAs(
        tester,
        shop.database,
        As.client,
        RecordPaymentScreen(customerId: shop.ahmad),
        size: const Size(400, 800),
      );
      await until(tester, () => shown('hub-absent'), what: 'stopped');
      expect(find.textContaining('40 days'), findsOneWidget);

      await tester.tap(key('hub-absent-extend'));
      await until(tester, () => shown('pin-entry-dialog'), what: 'PIN asked');
      expect(find.text(textsOf('en').hubAbsenceExtendReason), findsOneWidget);
      await tester.enterText(key('pin-entry-field'), '0000');
      await tester.tap(key('pin-entry-ok'));
      // (Checking a PIN is slow on purpose.)
      final wrong =
          find.text(textsOf('en').pinWrong(PinRepository.freeAttempts - 1));
      await until(
        tester,
        () => wrong.evaluate().isNotEmpty,
        what: 'the wrong PIN is said to be wrong',
      );
      expect(shown('pin-entry-dialog'), isTrue, reason: 'wrong PIN');
      expect(await extensions(tester), isEmpty);
      expect(shown('hub-absent'), isTrue);

      await tester.enterText(key('pin-entry-field'), '1234');
      await tester.tap(key('pin-entry-ok'));
      await until(tester, () => !shown('hub-absent'), what: 'allowed');
      // No second question once the PIN was typed.
      expect(shown('hub-absent-confirm'), isFalse);
      final lines = await extensions(tester);
      expect(lines, hasLength(1));
      expect(lines.single.containsKey('no_pin'), isFalse);
      expect(lines.single['absent_days'], 40);
    });

    hubOnlyTest('a shop with users: a cashier is told it is the Owner\'s — '
        'the Owner\'s PIN, typed on this device, allows it and the log '
        'names them; the signed-in Owner only confirms', (tester) async {
      final owner = await onDb(tester, () => seedOwner(shop.database, name: 'Rami'));
      final mona = await onDb(
        tester,
        () => seedUser(shop.database, 'Mona',
            presetKey: RolePreset.manager, pin: '2222'),
      );
      final sami = await onDb(
        tester,
        () => seedUser(shop.database, 'Sami', pin: '3333'),
      );
      await joinedSeen(tester, const Duration(days: 31));

      await pumpAs(tester, shop.database, As.client, sellingPage(),
          userId: sami.id, size: const Size(400, 800));
      await until(tester, () => shown('hub-absent'), what: 'stopped');
      await tester.tap(key('hub-absent-extend'));
      await until(
        tester,
        () => shown('manager-override-dialog'),
        what: 'the cashier is told',
      );
      expect(find.text(textsOf('en').overrideOwnerOnly), findsOneWidget);
      expect(
        tester.widget<Text>(key('manager-override-detail')).data,
        'Owner: allow 30 more days',
      );
      // A manager is not an Owner: only Rami is offered.
      expect(find.textContaining('Mona'), findsNothing);
      expect(mona.id, isNotNull);
      await tester.enterText(key('manager-override-pin'), '1234');
      await tester.tap(key('manager-override-allow'));
      await until(tester, () => !shown('hub-absent'), what: 'allowed');
      expect(shown('hub-absent-confirm'), isFalse);
      expect(find.text('selling'), findsOneWidget);
      var lines = await extensions(tester);
      expect(lines.single['approved_by'], 'Rami');
      expect(lines.single.containsKey('no_pin'), isFalse);
      // Stamped with who was signed in, like every line.
      final stamped = await onDb(
        tester,
        () => db().query(
          'audit_log',
          columns: ['created_by_user_id'],
          where: 'action = ?',
          whereArgs: ['HUB_ABSENCE_EXTEND'],
        ),
      );
      expect(stamped.single['created_by_user_id'], sami.id);

      // The device runs out again; this time the Owner is signed in.
      await onDb(tester, () async {
        final store = SyncStore(db());
        await store.write(SyncStore.absenceExtendedUntil, null);
        return true;
      });
      await pumpAs(tester, shop.database, As.client, sellingPage(),
          userId: owner.id, size: const Size(400, 800));
      await until(tester, () => shown('hub-absent'), what: 'stopped again');
      await tester.tap(key('hub-absent-extend'));
      await until(tester, () => shown('hub-absent-confirm'), what: 'asked');
      expect(shown('manager-override-dialog'), isFalse);
      await tester.tap(key('hub-absent-confirm-yes'));
      await until(tester, () => !shown('hub-absent'), what: 'allowed');
      lines = await extensions(tester);
      expect(lines, hasLength(2));
      expect(lines.last.containsKey('approved_by'), isFalse);
      expect(lines.last.containsKey('no_pin'), isFalse);
    });

    hubOnlyTest('three days before, a client is told on the sale screen — '
        'and sells', (tester) async {
      await joinedSeen(tester, const Duration(days: 28, hours: 1));
      await pumpAs(
        tester,
        shop.database,
        As.client,
        const SaleScreen(),
        size: const Size(400, 800),
      );
      await until(
        tester,
        () => shown('hub-absence-countdown'),
        what: 'the countdown',
      );
      expect(shown('hub-absent'), isFalse);
      expect(key('sale-search-field'), findsOneWidget);
      expect(lineText(tester), anyOf(contains('1 day left'), contains('2 days left')));
      expect(tester.takeException(), isNull);
    });
  });

  group('the settings of the rules', () {
    Widget page() => Scaffold(
          body: ListView(children: const [DeviceRulesSettingsSection()]),
        );

    Future<String> stored(WidgetTester tester, String settingKey) => onDb(
          tester,
          () => SettingsRepository(db()).getString(settingKey),
        );

    hubOnlyTest('nothing on a device that never paired', (tester) async {
      await pumpAs(tester, shop.database, As.standalone, page());
      expect(key('setting-device-rules-section'), findsNothing);
      expect(key('setting-hub-absence-days'), findsNothing);
      expect(key('setting-credit-offline-rule'), findsNothing);
    });

    for (final locale in const ['ar', 'en', 'tr']) {
      hubOnlyTest('[$locale] the main device chooses both — 30 days and '
          '"warn only" until it does; they fit a small phone',
          (tester) async {
        final l10n = textsOf(locale);
        await pumpAs(
          tester,
          shop.database,
          As.hub,
          page(),
          locale: locale,
          size: small,
          textScale: 1.3,
          realTheme: true,
        );
        await until(
          tester,
          () => find.text(l10n.daysCount(30)).evaluate().isNotEmpty,
          what: 'the default limit',
        );
        expect(tester.takeException(), isNull);
        expect(find.text(l10n.hubAbsenceSettingsSection), findsOneWidget);
        expect(find.text(l10n.hubAbsenceSettingTitle), findsOneWidget);
        expect(find.text(l10n.creditOfflineRuleTitle), findsOneWidget);
        expect(find.text(l10n.creditOfflineRuleWarn), findsOneWidget);
        expect(isLocked(tester, key('setting-hub-absence-days')), isFalse);

        await tester.tap(key('setting-hub-absence-days-dropdown'));
        await animated(tester);
        // 7 to 60 days, nothing outside.
        for (final days in HubAbsenceDaysTile.presets) {
          expect(days, inInclusiveRange(7, 60));
          expect(find.text(l10n.daysCount(days)), findsWidgets);
        }
        await tester.tap(find.text(l10n.daysCount(7)).last);
        await animated(tester);
        await until(
          tester,
          () => find.text(l10n.daysCount(7)).evaluate().isNotEmpty,
          what: '7 days chosen',
        );
        expect(await stored(tester, SettingsKeys.syncHubAbsenceDays), '7');

        await tester.ensureVisible(key('setting-credit-offline-rule-dropdown'));
        await tester.tap(key('setting-credit-offline-rule-dropdown'));
        await animated(tester);
        await tester.tap(find.text(l10n.creditOfflineRuleStrict).last);
        await animated(tester);
        await until(
          tester,
          () => find.text(l10n.creditOfflineRuleStrict).evaluate().isNotEmpty,
          what: 'strict chosen',
        );
        expect(await stored(tester, SettingsKeys.creditOfflineRule), 'STRICT');
        expect(tester.takeException(), isNull);
      });
    }

    hubOnlyTest('a client sees them greyed: changed on the main device only',
        (tester) async {
      await joinedSeen(tester, Duration.zero);
      await pumpAs(tester, shop.database, As.client, page());
      await settle(tester, 8);
      expect(key('setting-device-rules-section'), findsOneWidget);
      expect(isLocked(tester, key('setting-hub-absence-days')), isTrue);
      expect(isLocked(tester, key('setting-credit-offline-rule')), isTrue);
      await tester.tap(key('setting-hub-absence-days'), warnIfMissed: false);
      await settle(tester, 6);
      expect(find.text(textsOf('en').hubOnlyBanner), findsOneWidget);
    });

    hubOnlyTest('without the debt ledger there is no credit rule to choose',
        (tester) async {
      FeatureGate.applyWithout([Feature.debt]);
      await pumpAs(tester, shop.database, As.hub, page());
      await settle(tester, 6);
      expect(key('setting-hub-absence-days'), findsOneWidget);
      expect(key('setting-credit-offline-rule'), findsNothing);
    });

    // ---- "Other devices can add products and change prices" (1.4.5) -------

    SwitchListTile catalog(WidgetTester tester) => tester
        .widget<SwitchListTile>(key('setting-counters-catalog'));

    for (final locale in const ['ar', 'en', 'tr']) {
      hubOnlyTest('[$locale] the main device of a shop without users: on '
          'until switched off, stored for the whole shop, and the session '
          'knows at once; it fits a small phone', (tester) async {
        final l10n = textsOf(locale);
        final container = await pumpAs(
          tester,
          shop.database,
          As.hub,
          page(),
          locale: locale,
          size: small,
          textScale: 1.3,
          realTheme: true,
        );
        await settle(tester, 8);
        await tester.ensureVisible(key('setting-counters-catalog'));
        await settle(tester, 4);
        expect(tester.takeException(), isNull);
        expect(find.text(l10n.prmCountersCatalogTitle), findsOneWidget);
        expect(find.text(l10n.prmCountersCatalogSubtitle), findsOneWidget);
        expect(isLocked(tester, key('setting-counters-catalog')), isFalse);
        expect(catalog(tester).value, isTrue);
        expect(container.read(userSessionProvider).countersCatalog, isTrue);

        await tester.tap(key('setting-counters-catalog'));
        await until(
          tester,
          () => !container.read(userSessionProvider).countersCatalog,
          what: 'switched off',
        );
        await settle(tester, 4);
        expect(catalog(tester).value, isFalse);
        expect(await stored(tester, SettingsKeys.countersCatalog), '0');
        // The main device's own products stay its own.
        expect(
          container.read(userSessionProvider).allows(Permission.addProducts),
          isTrue,
        );

        await tester.tap(key('setting-counters-catalog'));
        await until(
          tester,
          () => container.read(userSessionProvider).countersCatalog,
          what: 'switched on again',
        );
        expect(await stored(tester, SettingsKeys.countersCatalog), '1');
        expect(tester.takeException(), isNull);
      });
    }

    hubOnlyTest('a counter sees the switch greyed: changed on the main '
        'device only', (tester) async {
      await joinedSeen(tester, Duration.zero);
      await pumpAs(tester, shop.database, As.client, page());
      await settle(tester, 8);
      expect(isLocked(tester, key('setting-counters-catalog')), isTrue);
    });

    hubOnlyTest('in a shop with users the roles decide: the switch is '
        'greyed and says so', (tester) async {
      final owner = await onDb(tester, () => seedOwner(shop.database));
      await onDb(tester, () => seedUser(shop.database, 'Sami'));
      await pumpAs(
        tester,
        shop.database,
        As.hub,
        page(),
        userId: owner.id,
      );
      await settle(tester, 8);
      expect(catalog(tester).onChanged, isNull);
      expect(
        find.text(textsOf('en').prmCountersCatalogUsers),
        findsOneWidget,
      );
    });
  });
}
