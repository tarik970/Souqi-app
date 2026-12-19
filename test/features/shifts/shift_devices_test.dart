import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/features/a4/a4_output.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/reports/report_device.dart';
import 'package:souqi/features/shifts/home_shift_card.dart';
import 'package:souqi/features/shifts/shift_detail_screen.dart';
import 'package:souqi/features/shifts/shift_list_screen.dart';
import 'package:souqi/features/shifts/shift_providers.dart';
import 'package:souqi/features/shifts/shift_z_report_screen.dart';
import 'package:souqi/features/sync/sync_refresh.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/device_reports_kit.dart';
import '../../data/quick_database.dart';
import '../permissions/permissions_test_kit.dart' show PermShop;
import '../sync_test_kit.dart';
import '../turkish_test_kit.dart' show loadAppFonts;

/// SHIFTS ACROSS DEVICES, ON THE SCREENS (app 1.4.5): the home card's
/// "other open shifts", the list of shifts and its filters, a shift opened
/// by its number and the Z report — on the MAIN DEVICE, on a COUNTER and on
/// a device ON ITS OWN, for each scope a role can have for shifts (the whole
/// shop, this device, one's own).
///
/// THE SHOP: Tarek (the Owner), Mona (a Manager: sees every shift) and Sami
/// (a Cashier: sees his own). Two devices: the main device and "Counter 2"
/// (device 1, prefix B). SATURDAY 5 DECEMBER 2026, 10:30:
///
/// | shift     | device | user  | opened | closed            | float |
/// |-----------|--------|-------|--------|-------------------|-------|
/// | tarekMain | main   | Tarek | 07:00  | 09:00, exact      | 1,000 |
/// | samiB     | B      | Sami  | 08:00  | 10:00, 100 short  | 1,000 |
/// | monaB     | B      | Mona  | 08:30  | 09:30, 50 over    |   500 |
/// | monaMain  | main   | Mona  | 09:10  | open              | 2,000 |
/// | samiB2    | B      | Sami  | 10:05  | open              |     0 |
///
/// CLOSED: expected 1,000 + 1,000 + 500 = 2,500; counted 1,000 + 900 + 550 =
/// 2,450; 50 short. On B alone: 1,500 expected, 1,450 counted, 50 short.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  final now = DateTime(2026, 12, 5, 10, 30);

  late PermShop shop;
  late DeviceStage stage;
  late FakeSyncState state;
  late int tarekMain;
  late int samiB;
  late int monaB;
  late int monaMain;
  late int samiB2;

  AppDatabase database() => shop.database;
  SyncRepository local() => SyncRepository(shop.database.db);

  ShiftRepository at(int hour, [int minute = 0]) => ShiftRepository(
        shop.database.db,
        clock: () => DateTime(2026, 12, 5, hour, minute),
      );

  /// [user] opens a shift at [hour]:[minute] on whatever device the database
  /// is at that moment.
  Future<int> open(
    AppUser? user,
    int hour,
    int minute, {
    int float = 0,
  }) async {
    await local().setCurrentUser(user?.id);
    return (await at(hour, minute).open(openingMinor: {'SYP': float})).id;
  }

  /// Whoever is signed in counts the drawer of shift [id] at
  /// [hour]:[minute].
  Future<void> close(int id, int hour, int minute, int counted) =>
      at(hour, minute).close(
        id,
        counts: [ShiftCount(currencyCode: 'SYP', countedMinor: counted)],
      );

  setUp(() async {
    shop = await PermShop.open();
    stage = DeviceStage(shop.database.db);
    state = FakeSyncState(const SyncStatus());
    FeatureGate.switchOn([Feature.shifts]);

    tarekMain = await open(shop.owner, 7, 0, float: 1000);
    await close(tarekMain, 9, 0, 1000);
    await stage.as(1, () async {
      samiB = await open(shop.cashier, 8, 0, float: 1000);
      monaB = await open(shop.manager, 8, 30, float: 500);
      await close(monaB, 9, 30, 550);
      await local().setCurrentUser(shop.cashier.id);
      await close(samiB, 10, 0, 900);
      samiB2 = await open(shop.cashier, 10, 5);
    });
    monaMain = await open(shop.manager, 9, 10, float: 2000);
  });

  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    RegionFormats.reset();
    await state.close();
    await shop.close();
  });

  /// This database becomes the main device of the shop, "Counter 2" its
  /// device 1.
  Future<void> asHub(WidgetTester tester) => onDb(tester, () async {
        await makeHub(database());
        await admit(
          database(),
          pairRequest(installId: 'install-b', name: 'Counter 2'),
        );
        DeviceGate.apply(await local().identity());
        state.set(const SyncStatus(role: DeviceRole.hub));
        return true;
      });

  /// This database becomes Counter 2 (it still holds the main device's
  /// shifts: what it shows of them is the test).
  Future<void> asCounter(WidgetTester tester) => onDb(tester, () async {
        await makeClient(database(), deviceNo: 1);
        DeviceGate.apply(await local().identity());
        state.set(const SyncStatus(role: DeviceRole.client));
        return true;
      });

  /// The role [preset] sees the shifts of [scope].
  Future<void> scopeOf(
    WidgetTester tester,
    String preset,
    DataScope scope,
  ) =>
      onDb(tester, () async {
        final users = UserRepository(shop.database.db);
        final role =
            (await users.roles()).firstWhere((r) => r.presetKey == preset);
        await users.saveRole(
          role.copyWith(scopes: {...role.scopes, ScopeArea.shifts: scope}),
        );
        return true;
      });

  /// Pumps [home] with [user] signed in on this device.
  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget home, {
    required AppUser user,
    String locale = 'en',
    Size size = const Size(600, 1300),
    double textScale = 1.0,
    bool realTheme = false,
    A4Output Function(Ref ref)? a4Output,
  }) async {
    final session = await onDb(tester, () async {
      await local().setCurrentUser(user.id);
      return UserSession.load(shop.database.db, keepUserId: user.id);
    });
    return pumpSync(
      tester,
      database(),
      home,
      locale: locale,
      size: size,
      textScale: textScale,
      realTheme: realTheme,
      clock: () => now,
      overrides: [
        state.override,
        userSessionProvider.overrideWith(() => UserSessionNotifier(session)),
        if (a4Output != null) a4OutputProvider.overrideWith(a4Output),
      ],
    );
  }

  Widget card() => Scaffold(body: ListView(children: const [HomeShiftCard()]));

  bool there(String name) => syncShown(name);

  String textOf(WidgetTester tester, String name) {
    final found = syncKey(name);
    expect(found, findsOneWidget, reason: name);
    final widget = tester.widget(found);
    if (widget is Text) return widget.data!;
    return tester
        .widgetList<Text>(
          find.descendant(of: found, matching: find.byType(Text)),
        )
        .map((text) => text.data ?? '')
        .join(' | ');
  }

  /// The shifts on screen under keys `<prefix><id>`, top first.
  List<int> rows(WidgetTester tester, [String prefix = 'shift-row-']) {
    final ids = [
      for (final id in [tarekMain, samiB, monaB, monaMain, samiB2])
        if (there('$prefix$id')) id,
    ];
    double top(int id) => tester.getTopLeft(syncKey('$prefix$id')).dy;
    return ids..sort((a, z) => top(a).compareTo(top(z)));
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(syncKey(name));
    await settle(tester, 3);
    await tester.tap(syncKey(name));
    await settle(tester, 16);
  }

  /// Whether [text] has the amount [amount] in it — the whole number: not
  /// "500" inside "1,500".
  bool reads(String text, String amount) =>
      RegExp('(^|[^0-9,.])${RegExp.escape(amount)}(\$|[^0-9,.])')
          .hasMatch(text);

  /// The widget keyed [name] reads the amount [amount].
  void expectReads(WidgetTester tester, String name, String amount) => expect(
        reads(textOf(tester, name), amount),
        isTrue,
        reason: '$name should read $amount, it reads ${textOf(tester, name)}',
      );

  /// …and says over, short or exact ([word]) by [amount].
  void expectDifference(
    WidgetTester tester,
    String name,
    String word, [
    String? amount,
  ]) {
    final text = textOf(tester, name);
    expect(text, contains(word), reason: name);
    if (amount != null) {
      expect(reads(text, amount), isTrue, reason: '$name reads $text');
    }
  }

  Finder vertical() => find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );

  /// Back to the top of the page's list (a lazy list drops what is far
  /// above).
  Future<void> toTop(WidgetTester tester) async {
    await tester.drag(vertical().first, const Offset(0, 20000));
    await settle(tester, 6);
  }

  Future<void> listLoaded(WidgetTester tester) => until(
        tester,
        () => there('shift-list') || there('shift-list-empty'),
        what: 'the list of shifts',
      );

  Future<void> zLoaded(WidgetTester tester) => until(
        tester,
        () => there('z-header'),
        what: 'the Z report',
      );

  /// Waits until the home card has asked for the other open shifts and says
  /// [count] of them (0 = the section is not there).
  Future<void> others(WidgetTester tester, int count) async {
    await until(
      tester,
      () => count == 0
          ? !there('home-shift-others')
          : there('home-shift-others-count') &&
              textOf(tester, 'home-shift-others-count').endsWith(': $count'),
      what: '$count other open shifts',
    );
  }

  // ---- The home card --------------------------------------------------------

  group('the home card on the MAIN DEVICE', () {
    syncTest('the owner has no shift of his own: "No shift open" — and the '
        'two that ARE open, each with its device, its user and since when; '
        'a tap opens the list on them', (tester) async {
      await asHub(tester);
      final container = await pump(tester, card(), user: shop.owner);
      await others(tester, 2);

      // His own drawer first, as always.
      expect(textOf(tester, 'home-shift-state'), 'No shift open');
      expect(textOf(tester, 'home-shift-others-count'), 'Other open shifts: 2');
      // Newest first.
      expect(rows(tester, 'home-shift-other-'), [samiB2, monaMain]);
      expect(
        textOf(tester, 'home-shift-other-$samiB2'),
        'B · Counter 2 · Sami · 10:05',
      );
      expect(
        textOf(tester, 'home-shift-other-$monaMain'),
        'Main device · Mona · 09:10',
      );
      expect(there('home-shift-others-more'), isFalse);

      // Somebody narrowed the list of shifts to the main device earlier
      // (the choice lives as long as the app runs): the card still opens
      // the list on what it counted — every device's open shifts.
      container
          .read(reportDeviceChoiceProvider(ReportArea.shifts).notifier)
          .choose(0);
      await tester.tap(syncKey('home-shift-others'));
      await animated(tester);
      await listLoaded(tester);
      expect(find.byType(ShiftListScreen), findsOneWidget);
      expect(
        tester.widget<ChoiceChip>(syncKey('shift-status-open')).selected,
        isTrue,
      );
      expect(
        tester.widget<ChoiceChip>(syncKey('report-device-all')).selected,
        isTrue,
      );
      expect(rows(tester), [samiB2, monaMain]);
      expect(tester.takeException(), isNull);
    });

    syncTest('a manager with her own shift open: it stays the first line; '
        'the other one is the counter\'s', (tester) async {
      await asHub(tester);
      await pump(tester, card(), user: shop.manager);
      await others(tester, 1);

      expect(textOf(tester, 'home-shift-state'), 'Open since 09:10');
      expect(rows(tester, 'home-shift-other-'), [samiB2]);
      expect(
        textOf(tester, 'home-shift-other-$samiB2'),
        'B · Counter 2 · Sami · 10:05',
      );
    });

    syncTest('a cashier (scope: his own) sees his own shift open on the '
        'counter, and nobody else\'s', (tester) async {
      await asHub(tester);
      await pump(tester, card(), user: shop.cashier);
      await others(tester, 1);

      expect(textOf(tester, 'home-shift-state'), 'No shift open');
      expect(rows(tester, 'home-shift-other-'), [samiB2]);
      expect(there('home-shift-other-$monaMain'), isFalse);
    });

    syncTest('scope "this device": only what is open on the main device',
        (tester) async {
      await asHub(tester);
      await scopeOf(tester, RolePreset.manager, DataScope.device);
      // Mona's own shift on the main device is her first line; the
      // counter's is outside her scope: nothing else to say.
      await pump(tester, card(), user: shop.manager);
      await settle(tester, 30);
      expect(textOf(tester, 'home-shift-state'), 'Open since 09:10');
      expect(there('home-shift-others'), isFalse);

      // The cashier gets the same scope: he sees Mona's, not his own on B.
      await scopeOf(tester, RolePreset.cashier, DataScope.device);
      await pump(tester, card(), user: shop.cashier);
      await others(tester, 1);
      expect(rows(tester, 'home-shift-other-'), [monaMain]);
    });

    syncTest('LIVE: a counter opens a shift — the card says so without '
        'leaving the screen; it closes it — the line is gone',
        (tester) async {
      await asHub(tester);
      final container = await pump(tester, card(), user: shop.owner);
      await others(tester, 2);

      // The counter's rows arrive (what the sync writes, then tells the
      // screens: the tables that changed).
      late final int arrived;
      await onDb(tester, () async {
        await stage.as(1, () async {
          arrived = await open(shop.manager, 10, 20, float: 300);
        });
        await local().setCurrentUser(shop.owner.id);
        return true;
      });
      SyncRefresher.now(container, {'shifts', 'shift_cash'});
      await others(tester, 3);
      expect(
        textOf(tester, 'home-shift-other-$arrived'),
        'B · Counter 2 · Mona · 10:20',
      );
      expect(textOf(tester, 'home-shift-state'), 'No shift open');

      await onDb(tester, () async {
        await stage.as(1, () => close(arrived, 10, 28, 300));
        await local().setCurrentUser(shop.owner.id);
        return true;
      });
      SyncRefresher.now(container, {'shifts', 'shift_cash'});
      await others(tester, 2);
      expect(there('home-shift-other-$arrived'), isFalse);
      expect(tester.takeException(), isNull);
    });

    syncTest('more than three: three are named, the rest are counted',
        (tester) async {
      await asHub(tester);
      await onDb(tester, () async {
        // Tarek opens one on the main device and one on the counter, and so
        // do two devices more.
        await open(shop.owner, 10, 10);
        await stage.as(1, () => open(shop.owner, 10, 11));
        await stage.as(2, () => open(shop.manager, 10, 12));
        await stage.as(3, () => open(shop.cashier, 10, 13));
        return true;
      });
      await pump(tester, card(), user: shop.cashier);
      // Sami sees his own only: B's and device 3's.
      await others(tester, 2);

      await pump(tester, card(), user: shop.manager);
      // Mona: everything but her own on the main device — Sami's two,
      // Tarek's two, her own on device 2.
      await others(tester, 5);
      expect(textOf(tester, 'home-shift-others-more'), 'More: 2');
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget.key is ValueKey<String> &&
              (widget.key! as ValueKey<String>)
                  .value
                  .startsWith('home-shift-other-'),
        ),
        findsNWidgets(3),
      );
      // A device the list does not know is still told.
      expect(find.textContaining('Device 3 · Sami · 10:13'), findsOneWidget);
    });

    syncTest('shifts switched off: nothing at all', (tester) async {
      await asHub(tester);
      FeatureGate.reset();
      await pump(tester, card(), user: shop.owner);
      await settle(tester, 30);
      expect(there('home-shift'), isFalse);
      expect(there('home-shift-others'), isFalse);
    });
  });

  group('the home card on a COUNTER', () {
    syncTest('the other users\' open shifts on THIS counter, without a '
        'device; never another device\'s', (tester) async {
      await asCounter(tester);
      // Sami at the counter: his shift is the first line, nothing else is
      // open here (Mona's open shift is on the main device).
      await pump(tester, card(), user: shop.cashier);
      await settle(tester, 30);
      expect(textOf(tester, 'home-shift-state'), 'Open since 10:05');
      expect(there('home-shift-others'), isFalse);

      // The owner at the same counter: Sami's is open here.
      await pump(tester, card(), user: shop.owner);
      await others(tester, 1);
      expect(textOf(tester, 'home-shift-state'), 'No shift open');
      expect(textOf(tester, 'home-shift-other-$samiB2'), 'Sami · 10:05');
      expect(there('home-shift-other-$monaMain'), isFalse);

      // Mona opens one here too: Sami (scope: his own) is told nothing.
      late final int monaHere;
      await onDb(tester, () async {
        monaHere = await open(shop.manager, 10, 15);
        return true;
      });
      await pump(tester, card(), user: shop.cashier);
      await settle(tester, 30);
      expect(there('home-shift-others'), isFalse);
      await pump(tester, card(), user: shop.owner);
      await others(tester, 2);
      expect(rows(tester, 'home-shift-other-'), [samiB2]);
      expect(textOf(tester, 'home-shift-other-$monaHere'), 'Mona · 10:15');
    });
  });

  group('the home card on a device ON ITS OWN', () {
    syncTest('exactly as it was: the signed-in user\'s shift and nothing '
        'about anybody else\'s', (tester) async {
      // Never paired: every shift in this database counts as this device's
      // for the list, and the card says nothing new.
      await pump(tester, card(), user: shop.owner);
      await settle(tester, 40);
      expect(textOf(tester, 'home-shift-state'), 'No shift open');
      expect(there('home-shift-others'), isFalse);

      await pump(tester, card(), user: shop.manager);
      await settle(tester, 40);
      expect(textOf(tester, 'home-shift-state'), 'Open since 09:10');
      expect(there('home-shift-others'), isFalse);
      // The whole card is one target, as before.
      await tester.tap(syncKey('home-shift'));
      await animated(tester);
      expect(tester.takeException(), isNull);
    });
  });

  // ---- The list -------------------------------------------------------------

  group('the list on the MAIN DEVICE', () {
    syncTest('the owner: every device\'s shifts, open and closed, each row '
        'with its device and its user; the filters by device, user, state '
        'and day', (tester) async {
      await asHub(tester);
      await pump(tester, const ShiftListScreen(), user: shop.owner);
      await listLoaded(tester);

      // Newest first, by when they were opened.
      expect(rows(tester), [samiB2, monaMain, monaB, samiB, tarekMain]);
      for (final (id, device, user) in [
        (samiB2, 'B · Counter 2', 'Sami'),
        (monaMain, 'Main device', 'Mona'),
        (monaB, 'B · Counter 2', 'Mona'),
        (samiB, 'B · Counter 2', 'Sami'),
        (tarekMain, 'Main device', 'Tarek'),
      ]) {
        expect(textOf(tester, 'shift-row-device-$id'), device);
        expect(
          find.descendant(
            of: syncKey('shift-row-$id'),
            matching: find.textContaining('· $user'),
          ),
          findsOneWidget,
          reason: 'the user of shift $id',
        );
      }
      expect(textOf(tester, 'shift-row-state-$samiB2'), 'Open');
      expect(textOf(tester, 'shift-row-state-$samiB'), startsWith('Short'));
      expect(textOf(tester, 'shift-row-state-$monaB'), startsWith('Over'));
      expect(textOf(tester, 'shift-row-state-$tarekMain'), 'Exact');
      // Nothing narrows what he sees.
      expect(there('shift-scope-note'), isFalse);
      expect(there('report-own-device-note'), isFalse);

      // By device.
      await tap(tester, 'report-device-1');
      await until(tester, () => rows(tester).length == 3, what: 'B alone');
      expect(rows(tester), [samiB2, monaB, samiB]);
      await tap(tester, 'report-device-0');
      await until(tester, () => rows(tester).length == 2, what: 'main alone');
      expect(rows(tester), [monaMain, tarekMain]);
      await tap(tester, 'report-device-all');
      await until(tester, () => rows(tester).length == 5, what: 'all');

      // By user.
      await tester.tap(syncKey('shift-filter-user'));
      await animated(tester);
      await tester.tap(find.text('Mona').last);
      await animated(tester);
      await until(tester, () => rows(tester).length == 2, what: 'Mona\'s');
      expect(rows(tester), [monaMain, monaB]);
      // …and device together.
      await tap(tester, 'report-device-1');
      await until(tester, () => rows(tester).length == 1, what: 'Mona on B');
      expect(rows(tester), [monaB]);
      await tap(tester, 'report-device-all');
      await until(tester, () => rows(tester).length == 2, what: 'Mona\'s');

      // By state.
      await tap(tester, 'shift-status-open');
      await until(tester, () => rows(tester).length == 1, what: 'open');
      expect(rows(tester), [monaMain]);
      await tap(tester, 'shift-status-closed');
      await until(
        tester,
        () => rows(tester).length == 1 && rows(tester).first == monaB,
        what: 'closed',
      );
      await tap(tester, 'shift-status-all');
      await until(tester, () => rows(tester).length == 2, what: 'both');

      // By day: today has them; a row opens the shift, which says where.
      await tap(tester, 'shift-period-today');
      await until(tester, () => rows(tester).length == 2, what: 'today');
      await tester.tap(syncKey('shift-row-$monaB'));
      await animated(tester);
      await until(tester, () => there('shift-detail'), what: 'the shift');
      expect(textOf(tester, 'shift-detail-device'), 'Device: B · Counter 2');
      expect(textOf(tester, 'shift-detail-title'), endsWith('· Mona'));
      expect(tester.takeException(), isNull);
    });

    syncTest('a day without shifts: nothing, and it says so', (tester) async {
      await asHub(tester);
      await onDb(tester, () async {
        // Every shift was a month ago.
        await shop.database.db.rawUpdate(
          'UPDATE shifts SET opened_at = opened_at - ? WHERE closed_at IS NULL',
          [const Duration(days: 30).inMilliseconds],
        );
        return true;
      });
      await pump(tester, const ShiftListScreen(), user: shop.owner);
      await listLoaded(tester);
      expect(rows(tester).length, 5);
      await tap(tester, 'shift-status-open');
      await tap(tester, 'shift-period-today');
      await until(tester, () => there('shift-list-empty'), what: 'no shifts');
      expect(rows(tester), isEmpty);
    });

    syncTest('a cashier (scope: his own): his shifts wherever he worked — '
        'no device to choose, nobody to pick, and one line says why',
        (tester) async {
      await asHub(tester);
      final container =
          await pump(tester, const ShiftListScreen(), user: shop.cashier);
      await listLoaded(tester);
      expect(rows(tester), [samiB2, samiB]);
      expect(there('shift-filter-user'), isFalse);
      expect(there('report-device-bar-shifts'), isFalse);
      expect(
        textOf(tester, 'shift-scope-note'),
        'You see only what you recorded yourself.',
      );
      // His rows still say where he worked.
      expect(textOf(tester, 'shift-row-device-$samiB'), 'B · Counter 2');

      // The device somebody chose before him (the choice lives as long as
      // the app runs) does not narrow HIS list to a device he never
      // worked on.
      container
          .read(reportDeviceChoiceProvider(ReportArea.shifts).notifier)
          .choose(0);
      await settle(tester, 30);
      expect(container.read(shiftDeviceProvider), isNull);
      expect(rows(tester), [samiB2, samiB]);
    });

    syncTest('scope "this device": the main device\'s shifts, whoever\'s — '
        'the user filter stays, the device chips go', (tester) async {
      await asHub(tester);
      await scopeOf(tester, RolePreset.manager, DataScope.device);
      await pump(tester, const ShiftListScreen(), user: shop.manager);
      await listLoaded(tester);

      expect(rows(tester), [monaMain, tarekMain]);
      expect(there('shift-filter-user'), isTrue);
      expect(there('report-device-bar-shifts'), isFalse);
      expect(
        textOf(tester, 'shift-scope-note'),
        'You see only what was recorded on this device.',
      );
    });

    syncTest('LIVE: a shift that arrives from the counter is in the open '
        'list at once, and closed with its difference when it closes',
        (tester) async {
      await asHub(tester);
      final container =
          await pump(tester, const ShiftListScreen(), user: shop.owner);
      await listLoaded(tester);
      expect(rows(tester).length, 5);

      late final int arrived;
      await onDb(tester, () async {
        await stage.as(1, () async {
          arrived = await open(shop.manager, 10, 20, float: 300);
        });
        await local().setCurrentUser(shop.owner.id);
        return true;
      });
      SyncRefresher.now(container, {'shifts', 'shift_cash'});
      // What was on screen stays while the list is read again: whoever is
      // reading it sees no empty list and loses no place.
      await tester.pump();
      expect(rows(tester).length, 5);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await until(
        tester,
        () => there('shift-row-$arrived'),
        what: 'the counter\'s new shift',
      );
      expect(textOf(tester, 'shift-row-state-$arrived'), 'Open');
      expect(textOf(tester, 'shift-row-device-$arrived'), 'B · Counter 2');
      expect(rows(tester).length, 5, reason: 'the five from before');

      await onDb(tester, () async {
        await stage.as(1, () => close(arrived, 10, 28, 250));
        await local().setCurrentUser(shop.owner.id);
        return true;
      });
      SyncRefresher.now(container, {'shifts', 'shift_cash'});
      await tester.pump();
      expect(there('shift-row-$arrived'), isTrue, reason: 'never emptied');
      await until(
        tester,
        () =>
            there('shift-row-state-$arrived') &&
            textOf(tester, 'shift-row-state-$arrived') != 'Open',
        what: 'the shift closed',
      );
      expect(textOf(tester, 'shift-row-state-$arrived'), startsWith('Short'));
    });
  });

  group('the list on a COUNTER', () {
    syncTest('its own device\'s shifts and the line that says where the '
        'others are; a cashier among them only his own', (tester) async {
      await asCounter(tester);
      await pump(tester, const ShiftListScreen(), user: shop.owner);
      await listLoaded(tester);
      expect(rows(tester), [samiB2, monaB, samiB]);
      expect(there('report-own-device-note'), isTrue);
      expect(there('report-device-bar-shifts'), isFalse);
      // The counter's line is enough: no second one for the scope.
      expect(there('shift-scope-note'), isFalse);
      expect(there('shift-filter-user'), isTrue);
      // Its own device: no device on a row.
      expect(there('shift-row-device-$samiB'), isFalse);

      await pump(tester, const ShiftListScreen(), user: shop.cashier);
      await listLoaded(tester);
      expect(rows(tester), [samiB2, samiB]);
      expect(there('report-own-device-note'), isTrue);
      expect(
        textOf(tester, 'shift-scope-note'),
        'You see only what you recorded yourself.',
      );
      expect(there('shift-filter-user'), isFalse);
    });
  });

  group('the list on a device ON ITS OWN', () {
    syncTest('a manager sees every shift, a cashier his own — no device '
        'anywhere', (tester) async {
      await pump(tester, const ShiftListScreen(), user: shop.manager);
      await listLoaded(tester);
      expect(rows(tester).length, 5);
      expect(there('report-device-bar-shifts'), isFalse);
      expect(there('report-own-device-note'), isFalse);
      expect(there('shift-scope-note'), isFalse);
      expect(there('shift-row-device-$samiB'), isFalse);
      expect(there('shift-filter-user'), isTrue);

      await pump(tester, const ShiftListScreen(), user: shop.cashier);
      await listLoaded(tester);
      expect(rows(tester), [samiB2, samiB]);
      expect(there('shift-scope-note'), isTrue);
      expect(there('shift-filter-user'), isFalse);

      // "This device" on a device that never paired narrows nothing.
      await scopeOf(tester, RolePreset.cashier, DataScope.device);
      await pump(tester, const ShiftListScreen(), user: shop.cashier);
      await listLoaded(tester);
      expect(rows(tester).length, 5);
      expect(there('shift-scope-note'), isFalse);
    });
  });

  // ---- One shift by its number ----------------------------------------------

  group('a shift opened by its number', () {
    Future<void> opened(WidgetTester tester) => until(
          tester,
          () => there('shift-detail') || there('shift-detail-none'),
          what: 'the shift',
        );

    syncTest('outside the scope it is not shown — on the main device and on '
        'a counter', (tester) async {
      await asHub(tester);
      // The cashier, somebody else's shift.
      await pump(
        tester,
        ShiftDetailScreen(shiftId: tarekMain),
        user: shop.cashier,
      );
      await opened(tester);
      expect(there('shift-detail'), isFalse);
      expect(
        textOf(tester, 'shift-detail-none'),
        'This shift is not among the shifts you can see.',
      );
      // His own, on the counter: shown, on the main device too.
      await pump(tester, ShiftDetailScreen(shiftId: samiB), user: shop.cashier);
      await opened(tester);
      expect(there('shift-detail'), isTrue);
      expect(textOf(tester, 'shift-detail-device'), 'Device: B · Counter 2');

      // Scope "this device": the counter's shift is not the main device's.
      await scopeOf(tester, RolePreset.manager, DataScope.device);
      await pump(tester, ShiftDetailScreen(shiftId: samiB), user: shop.manager);
      await opened(tester);
      expect(there('shift-detail'), isFalse);
      expect(there('shift-detail-none'), isTrue);
      await pump(
        tester,
        ShiftDetailScreen(shiftId: tarekMain),
        user: shop.manager,
      );
      await opened(tester);
      expect(there('shift-detail'), isTrue);

      // The owner sees any.
      await pump(tester, ShiftDetailScreen(shiftId: samiB), user: shop.owner);
      await opened(tester);
      expect(there('shift-detail'), isTrue);
    });

    syncTest('a shift that does not exist, for a user who sees everything: '
        'the old words', (tester) async {
      await pump(
        tester,
        const ShiftDetailScreen(shiftId: 987654),
        user: shop.owner,
      );
      await opened(tester);
      expect(textOf(tester, 'shift-detail-none'), 'No shifts here');
    });

    syncTest('on a counter a cashier does not open a colleague\'s shift',
        (tester) async {
      await asCounter(tester);
      await pump(tester, ShiftDetailScreen(shiftId: monaB), user: shop.cashier);
      await opened(tester);
      expect(there('shift-detail'), isFalse);
      expect(there('shift-detail-none'), isTrue);
      await pump(tester, ShiftDetailScreen(shiftId: monaB), user: shop.owner);
      await opened(tester);
      expect(there('shift-detail'), isTrue);
      // Its own device: nothing to tell.
      expect(there('shift-detail-device'), isFalse);
    });
  });

  // ---- The Z report ---------------------------------------------------------

  group('the Z report', () {
    syncTest('the main device, the owner: from the list with its filters — '
        'the whole shop with each device\'s part, then one device, then one '
        'user', (tester) async {
      await asHub(tester);
      await pump(tester, const ShiftListScreen(), user: shop.owner);
      await listLoaded(tester);
      await tester.tap(syncKey('shift-list-z'));
      await animated(tester);
      await zLoaded(tester);
      expect(find.byType(ShiftZReportScreen), findsOneWidget);

      // The whole list was shown: the report is of today.
      expect(
        tester.widget<ChoiceChip>(syncKey('z-period-today')).selected,
        isTrue,
      );
      expect(textOf(tester, 'z-header'), contains('2026/12/05'));
      expect(textOf(tester, 'z-device'), 'All devices');
      expect(there('z-user'), isFalse);
      expect(textOf(tester, 'z-closed-count'), endsWith('| 3'));
      expect(textOf(tester, 'z-open-count'), endsWith('| 2'));
      expect(
        textOf(tester, 'z-open-note'),
        'Open shifts are listed, but they are not in the totals.',
      );

      // Each device's part: its shifts, what its drawers should have held,
      // what was counted, the difference…
      final main = textOf(tester, 'z-device-0');
      expect(main, startsWith('Main device'));
      expect(main, contains('Closed shifts | 1'));
      expect(main, contains('Still open | 1'));
      expect(reads(main, '1,000'), isTrue, reason: main);
      expect(main, contains('Exact'));
      // (Mona's open float is not in it.)
      expect(reads(main, '2,000'), isFalse, reason: main);
      expect(reads(main, '3,000'), isFalse, reason: main);
      final b = textOf(tester, 'z-device-1');
      expect(b, startsWith('B · Counter 2'));
      expect(b, contains('Closed shifts | 2'));
      expect(reads(b, '1,500'), isTrue, reason: b);
      expect(reads(b, '1,450'), isTrue, reason: b);
      expect(b, contains('Short'));
      expect(reads(b, '50'), isTrue, reason: b);
      // …and the shop's total: the closed shifts only.
      expectReads(tester, 'z-expected-SYP', '2,500');
      expectReads(tester, 'z-counted-SYP', '2,450');
      expectDifference(tester, 'z-difference-SYP', 'Short', '50');
      expectDifference(tester, 'z-total-difference-SYP', 'Short', '50');

      // The shifts of the report, the open ones said to be open.
      await reach(tester, syncKey('z-shift-$tarekMain'));
      expect(
        rows(tester, 'z-shift-'),
        [samiB2, monaMain, monaB, samiB, tarekMain],
      );
      expect(textOf(tester, 'z-shift-state-$samiB2'), 'Open');
      expect(textOf(tester, 'z-shift-state-$samiB'), startsWith('Short'));
      // Print and share are there.
      expect(there('paper-more'), isTrue);

      // One device.
      await toTop(tester);
      await tap(tester, 'report-device-1');
      await until(
        tester,
        () => textOf(tester, 'z-device') == 'Device: B · Counter 2',
        what: 'the counter\'s report',
      );
      expect(textOf(tester, 'z-closed-count'), endsWith('| 2'));
      expect(textOf(tester, 'z-open-count'), endsWith('| 1'));
      expectReads(tester, 'z-expected-SYP', '1,500');
      expectReads(tester, 'z-counted-SYP', '1,450');
      expectDifference(tester, 'z-difference-SYP', 'Short', '50');
      // One device: no parts.
      expect(there('z-device-0'), isFalse);
      expect(there('z-device-1'), isFalse);

      // One user on it.
      await toTop(tester);
      await tester.tap(syncKey('z-filter-user'));
      await animated(tester);
      await tester.tap(find.text('Mona').last);
      await animated(tester);
      await until(tester, () => there('z-user'), what: 'Mona\'s report');
      expect(textOf(tester, 'z-user'), endsWith('| Mona'));
      expect(textOf(tester, 'z-closed-count'), endsWith('| 1'));
      expect(there('z-open-count'), isFalse);
      expectReads(tester, 'z-expected-SYP', '500');
      expectReads(tester, 'z-counted-SYP', '550');
      expectDifference(tester, 'z-difference-SYP', 'Over', '50');
      expect(there('z-open-note'), isFalse);
      expect(tester.takeException(), isNull);
    });

    syncTest('the main device: "Z report per device" and "Z report for the '
        'whole shop" stand above the list (app 1.4.6)', (tester) async {
      await asHub(tester);
      await pump(tester, const ShiftListScreen(), user: shop.owner);
      await listLoaded(tester);
      await tester.tap(syncKey('shift-z-shop'));
      await animated(tester);
      await zLoaded(tester);
      expect(textOf(tester, 'z-device'), 'All devices');
      expect(there('z-device-0'), isTrue);
      expect(there('z-device-1'), isTrue);
      await tester.pageBack();
      await animated(tester);

      await tester.tap(syncKey('shift-z-per-device'));
      await animated(tester);
      await zLoaded(tester);
      expect(textOf(tester, 'z-device'), 'Device: Main device');
      await toTop(tester);
      await tap(tester, 'report-device-1');
      await until(
        tester,
        () => textOf(tester, 'z-device') == 'Device: B · Counter 2',
        what: 'the counter\'s report, one tap away',
      );
      await tester.pageBack();
      await animated(tester);
      // The list shows what it showed before: every device.
      expect(
        tester.widget<ChoiceChip>(syncKey('report-device-all')).selected,
        isTrue,
      );
    });

    syncTest('the list\'s user filter goes with it; yesterday has no shifts',
        (tester) async {
      await asHub(tester);
      await pump(tester, const ShiftListScreen(), user: shop.owner);
      await listLoaded(tester);
      await tester.tap(syncKey('shift-filter-user'));
      await animated(tester);
      await tester.tap(find.text('Sami').last);
      await animated(tester);
      await until(tester, () => rows(tester).length == 2, what: 'Sami\'s');
      await tap(tester, 'shift-period-thisMonth');

      await tester.tap(syncKey('shift-list-z'));
      await animated(tester);
      await zLoaded(tester);
      expect(
        tester.widget<ChoiceChip>(syncKey('z-period-thisMonth')).selected,
        isTrue,
      );
      // "This month": the first of the month to today.
      expect(textOf(tester, 'z-header'), contains('2026/12/01 — 2026/12/05'));
      expect(textOf(tester, 'z-user'), endsWith('| Sami'));
      expect(textOf(tester, 'z-closed-count'), endsWith('| 1'));
      expect(textOf(tester, 'z-open-count'), endsWith('| 1'));
      expectDifference(tester, 'z-difference-SYP', 'Short', '100');

      await tap(tester, 'z-period-yesterday');
      await until(tester, () => there('z-empty'), what: 'an empty report');
      expect(textOf(tester, 'z-empty'), 'No shifts in this period');
      expect(textOf(tester, 'z-closed-count'), endsWith('| 0'));
      // Nothing to print.
      expect(there('paper-more'), isFalse);
      expect(there('z-shifts'), isFalse);
    });

    syncTest('a cashier (scope: his own) on the main device: the report of '
        'HIS shifts — no device, nobody to choose', (tester) async {
      await asHub(tester);
      await pump(tester, const ShiftZReportScreen(), user: shop.cashier);
      await zLoaded(tester);
      expect(there('z-filter-user'), isFalse);
      expect(there('report-device-bar-shifts'), isFalse);
      expect(there('shift-scope-note'), isTrue);
      expect(textOf(tester, 'z-user'), endsWith('| Sami'));
      expect(textOf(tester, 'z-closed-count'), endsWith('| 1'));
      expect(textOf(tester, 'z-open-count'), endsWith('| 1'));
      expectReads(tester, 'z-expected-SYP', '1,000');
      expectReads(tester, 'z-counted-SYP', '900');
      // Whatever the list handed over, the scope's user wins.
      await pump(
        tester,
        ShiftZReportScreen(userId: shop.manager.id),
        user: shop.cashier,
      );
      await zLoaded(tester);
      expect(textOf(tester, 'z-user'), endsWith('| Sami'));
      expectReads(tester, 'z-counted-SYP', '900');
    });

    syncTest('scope "this device" on the main device: the main device\'s '
        'report', (tester) async {
      await asHub(tester);
      await scopeOf(tester, RolePreset.manager, DataScope.device);
      await pump(tester, const ShiftZReportScreen(), user: shop.manager);
      await zLoaded(tester);
      expect(textOf(tester, 'z-device'), 'Device: Main device');
      expect(there('report-device-bar-shifts'), isFalse);
      expect(textOf(tester, 'z-closed-count'), endsWith('| 1'));
      expect(textOf(tester, 'z-open-count'), endsWith('| 1'));
      expectReads(tester, 'z-expected-SYP', '1,000');
    });

    syncTest('a counter: its own device\'s report, and it says whose',
        (tester) async {
      await asCounter(tester);
      await pump(tester, const ShiftZReportScreen(), user: shop.owner);
      await zLoaded(tester);
      expect(textOf(tester, 'z-device'), startsWith('Device: '));
      expect(there('report-own-device-note'), isTrue);
      expect(there('report-device-bar-shifts'), isFalse);
      expect(textOf(tester, 'z-closed-count'), endsWith('| 2'));
      expect(textOf(tester, 'z-open-count'), endsWith('| 1'));
      expectReads(tester, 'z-expected-SYP', '1,500');
      expectReads(tester, 'z-counted-SYP', '1,450');
      // One device: no parts.
      expect(there('z-device-1'), isFalse);

      // A cashier on it: his own shifts of this counter.
      await pump(tester, const ShiftZReportScreen(), user: shop.cashier);
      await zLoaded(tester);
      expect(textOf(tester, 'z-closed-count'), endsWith('| 1'));
      expectReads(tester, 'z-counted-SYP', '900');
    });

    syncTest('a device on its own: every shift in one report, nothing about '
        'devices', (tester) async {
      await pump(tester, const ShiftZReportScreen(), user: shop.owner);
      await zLoaded(tester);
      expect(there('z-device'), isFalse);
      expect(there('z-device-0'), isFalse);
      expect(textOf(tester, 'z-closed-count'), endsWith('| 3'));
      expectReads(tester, 'z-expected-SYP', '2,500');
      expectDifference(tester, 'z-difference-SYP', 'Short', '50');
    });

    syncTest('on A4: only in a shop that has the A4 forms — its buttons hand '
        'over the report that is on screen', (tester) async {
      await asHub(tester);
      await pump(tester, const ShiftZReportScreen(), user: shop.owner);
      await zLoaded(tester);
      expect(there('shift-a4-actions'), isFalse,
          reason: 'the A4 forms are not part of this shop\'s plan');

      FeatureGate.switchOn([Feature.shifts, Feature.a4]);
      late _HandedOver output;
      await pump(
        tester,
        const ShiftZReportScreen(),
        user: shop.owner,
        a4Output: (ref) => output = _HandedOver(ref),
      );
      await zLoaded(tester);
      await tap(tester, 'shift-a4-print');
      expect(output.printed, hasLength(1));
      await tap(tester, 'shift-a4-share');
      expect(output.shared, hasLength(1));

      // One device chosen: that one's report is another paper.
      await tester.drag(vertical().first, const Offset(0, 20000));
      await settle(tester, 4);
      await tap(tester, 'report-device-1');
      await zLoaded(tester);
      await tap(tester, 'shift-a4-share');
      expect(output.shared, hasLength(2));
      expect(output.shared.last.fileName, isNotEmpty);
    });

    syncTest('LIVE: a shift closed on the counter moves the totals without '
        'leaving the screen', (tester) async {
      await asHub(tester);
      final container =
          await pump(tester, const ShiftZReportScreen(), user: shop.owner);
      await zLoaded(tester);
      expect(textOf(tester, 'z-closed-count'), endsWith('| 3'));

      await onDb(tester, () async {
        await stage.as(1, () => close(samiB2, 10, 28, 70));
        await local().setCurrentUser(shop.owner.id);
        return true;
      });
      SyncRefresher.now(container, {'shifts', 'shift_cash'});
      await until(
        tester,
        () => textOf(tester, 'z-closed-count').endsWith('| 4'),
        what: 'four closed shifts',
      );
      expect(textOf(tester, 'z-open-count'), endsWith('| 1'));
      // 70 found in a drawer that should have been empty.
      expectReads(tester, 'z-counted-SYP', '2,520');
      expectDifference(tester, 'z-difference-SYP', 'Over', '20');

      // A correction of a closed shift arrives alone (no shift row with
      // it): the report still follows.
      await onDb(tester, () async {
        await at(10, 25).adjust(
          shiftId: samiB,
          amountMinor: 100,
          currencyCode: 'SYP',
          reason: 'found under the tray',
        );
        return true;
      });
      SyncRefresher.now(container, {'cash_movements'});
      await until(
        tester,
        () => find
            .descendant(
              of: syncKey('z-cash-SYP'),
              matching: find.text('Adjustments'),
            )
            .evaluate()
            .isNotEmpty,
        what: 'the adjustment',
      );
      // What was counted stays; the difference after it is 20 + 100.
      expectDifference(tester, 'z-difference-SYP', 'Over', '20');
      final cash = textOf(tester, 'z-cash-SYP');
      expect(cash, contains('Over / short after adjustments'));
      expect(reads(cash, '120'), isTrue, reason: cash);
    });
  });

  // ---- The smallest phone ---------------------------------------------------

  group('360×640 at font 1.3, the real fonts', () {
    const phone = Size(360, 640);
    const longNames = {
      'ar': 'عبد الرحمن عبد اللطيف الحلبي',
      'en': 'Abdulrahman Abdullatif Al-Halabi',
      'tr': 'Şükrü Abdürrahman Özgürlüoğlu',
    };
    const counterNames = {
      'ar': 'كاشير الطابق الثاني عند الباب',
      'en': 'Second floor counter by the door',
      'tr': 'İkinci kat kapı yanındaki kasa',
    };

    Future<void> scrollThrough(WidgetTester tester) async {
      if (vertical().evaluate().isEmpty) return;
      final target = vertical().first;
      for (var i = 0; i < 80; i++) {
        final position = tester.state<ScrollableState>(target).position;
        if (position.pixels >= position.maxScrollExtent) break;
        await tester.drag(target, const Offset(0, -160));
        await settle(tester, 4);
        expect(tester.takeException(), isNull, reason: 'after $i drags');
      }
    }

    /// The shop as above, with names as long as real ones get, amounts in
    /// the hundreds of millions and five shifts open elsewhere.
    Future<void> heavy(WidgetTester tester, String locale) =>
        onDb(tester, () async {
          final db = shop.database.db;
          for (final user in [shop.owner, shop.manager, shop.cashier]) {
            final name = '${longNames[locale]} ${user.id}';
            await db.update(
              'users',
              {'name': name},
              where: 'id = ?',
              whereArgs: [user.id],
            );
          }
          await makeHub(database());
          await admit(
            database(),
            pairRequest(installId: 'install-b', name: counterNames[locale]!),
          );
          await admit(
            database(),
            pairRequest(
              installId: 'install-c',
              name: '${counterNames[locale]} 3',
            ),
          );
          DeviceGate.apply(await local().identity());
          state.set(const SyncStatus(role: DeviceRole.hub));
          // Big drawers, closed: one on each device.
          for (final device in [1, 2]) {
            await stage.as(device, () async {
              final id = await open(shop.owner, 6, device, float: 987654321);
              await at(6, 30).close(
                id,
                counts: const [
                  ShiftCount(currencyCode: 'SYP', countedMinor: 987654000),
                ],
              );
              // …and open ones, for the home card.
              await open(shop.owner, 10, device, float: 987654321);
            });
          }
          await stage.as(2, () => open(shop.manager, 10, 9));
          return true;
        });

    for (final locale in ['ar', 'en', 'tr']) {
      syncTest('the home screen with five shifts open elsewhere fits '
          '($locale), upright and on its side', (tester) async {
        await heavy(tester, locale);
        for (final size in [phone, Size(phone.height, phone.width)]) {
          await pump(
            tester,
            const HomeScreen(),
            user: shop.owner,
            locale: locale,
            size: size,
            textScale: 1.3,
            realTheme: true,
          );
          // Five of them: three named, "More: 2".
          await until(
            tester,
            () => there('home-shift-others-more'),
            what: 'the other open shifts',
          );
          expect(tester.takeException(), isNull, reason: '$locale at $size');
          final card = tester.getRect(syncKey('home-shift'));
          expect(card.left, greaterThanOrEqualTo(0));
          expect(card.right, lessThanOrEqualTo(size.width));
          // Every line of it stays inside the card, cut rather than run out.
          for (final element in find
              .descendant(
                of: syncKey('home-shift-others'),
                matching: find.byType(Text),
              )
              .evaluate()) {
            final box = element.renderObject! as RenderBox;
            final left = box.localToGlobal(Offset.zero).dx;
            expect(left, greaterThanOrEqualTo(card.left - 0.5));
            expect(left + box.size.width, lessThanOrEqualTo(card.right + 0.5));
          }
          await scrollThrough(tester);
        }
      });

      syncTest('the list with the "Z report" action, the device chips and '
          'the scope line fits ($locale)', (tester) async {
        await heavy(tester, locale);
        await pump(
          tester,
          const ShiftListScreen(),
          user: shop.owner,
          locale: locale,
          size: phone,
          textScale: 1.3,
          realTheme: true,
        );
        await listLoaded(tester);
        expect(tester.takeException(), isNull, reason: 'the list, $locale');
        final action = tester.getRect(syncKey('shift-list-z'));
        expect(action.left, greaterThanOrEqualTo(0));
        expect(action.right, lessThanOrEqualTo(phone.width));
        await tester.drag(
          syncKey('report-device-bar-shifts'),
          const Offset(-900, 0),
        );
        await settle(tester, 4);
        expect(tester.takeException(), isNull, reason: 'the chips');
        await scrollThrough(tester);

        // The cashier: the scope line instead of the chips.
        await pump(
          tester,
          const ShiftListScreen(),
          user: shop.cashier,
          locale: locale,
          size: phone,
          textScale: 1.3,
          realTheme: true,
        );
        await listLoaded(tester);
        expect(there('shift-scope-note'), isTrue);
        expect(tester.takeException(), isNull, reason: 'the scope line');
        final note = tester.getRect(syncKey('shift-scope-note'));
        expect(note.left, greaterThanOrEqualTo(0));
        expect(note.right, lessThanOrEqualTo(phone.width));

        // A shift he may not see.
        await pump(
          tester,
          ShiftDetailScreen(shiftId: tarekMain),
          user: shop.cashier,
          locale: locale,
          size: phone,
          textScale: 1.3,
          realTheme: true,
        );
        await until(
          tester,
          () => there('shift-detail-none'),
          what: 'the refusal',
        );
        expect(tester.takeException(), isNull, reason: 'the refusal');
        final none = tester.getRect(syncKey('shift-detail-none'));
        expect(none.left, greaterThanOrEqualTo(0));
        expect(none.right, lessThanOrEqualTo(phone.width));
      });

      syncTest('the Z report of the whole shop fits ($locale), upright and '
          'on its side', (tester) async {
        FeatureGate.switchOn([Feature.shifts, Feature.a4]);
        await heavy(tester, locale);
        for (final size in [phone, Size(phone.height, phone.width)]) {
          await pump(
            tester,
            const ShiftZReportScreen(),
            user: shop.owner,
            locale: locale,
            size: size,
            textScale: 1.3,
            realTheme: true,
          );
          await zLoaded(tester);
          expect(tester.takeException(), isNull, reason: '$locale at $size');
          expect(there('z-device-1'), isTrue);
          await scrollThrough(tester);
          // The period chips can be dragged to their end.
          await tester.drag(vertical().first, const Offset(0, 20000));
          await settle(tester, 4);
          await tester.drag(
            syncKey('z-filter-period'),
            const Offset(-900, 0),
          );
          await settle(tester, 4);
          expect(tester.takeException(), isNull, reason: 'the period chips');
          await tester.tap(syncKey('z-filter-user'));
          await animated(tester);
          expect(tester.takeException(), isNull, reason: 'the user menu');
        }
      });
    }
  });

  // ---- A shop without users -------------------------------------------------

  group('a shop without users', () {
    late AppDatabase plain;
    late FakeSyncState plainState;
    late Directory folder;

    setUp(() async {
      // A database FILE of its own: the in-memory database is one per
      // process, and the shop above (with its users) lives in it.
      folder = await Directory.systemTemp.createTemp('souqi-shifts-plain-');
      plain = await AppDatabase.open(
        factory: quickDatabaseFactory,
        path: p.join(folder.path, AppDatabase.fileName),
      );
      plainState = FakeSyncState(const SyncStatus());
    });
    tearDown(() async {
      await plainState.close();
      await plain.close();
      try {
        await folder.delete(recursive: true);
      } on FileSystemException {
        // Windows may still hold a handle for a moment.
      }
    });

    syncTest('the main device: its own shift, and the counter\'s — with its '
        'device and since when (nobody to name)', (tester) async {
      late final int theirs;
      await onDb(tester, () async {
        final db = plain.db;
        await ShiftRepository(
          db,
          clock: () => DateTime(2026, 12, 5, 9),
        ).open();
        await DeviceStage(db).as(1, () async {
          theirs = (await ShiftRepository(
            db,
            clock: () => DateTime(2026, 12, 5, 9, 30),
          ).open())
              .id;
        });
        await makeHub(plain);
        await admit(
          plain,
          pairRequest(installId: 'install-b', name: 'Counter 2'),
        );
        DeviceGate.apply(await SyncRepository(db).identity());
        plainState.set(const SyncStatus(role: DeviceRole.hub));
        return true;
      });
      await pumpSync(
        tester,
        plain,
        card(),
        clock: () => now,
        overrides: [plainState.override],
      );
      await until(
        tester,
        () => there('home-shift-others-count'),
        what: 'the counter\'s shift',
      );
      expect(textOf(tester, 'home-shift-state'), 'Open since 09:00');
      expect(textOf(tester, 'home-shift-others-count'), 'Other open shifts: 1');
      expect(
        textOf(tester, 'home-shift-other-$theirs'),
        'B · Counter 2 · 09:30',
      );
    });
  });
}

/// What the A4 buttons hand over, instead of Android's print dialog.
class _HandedOver extends A4Output {
  _HandedOver(super.ref);

  final printed = <A4Paper>[];
  final shared = <A4Paper>[];

  @override
  Future<bool> printDocument(A4Paper paper, {bool copy = false}) async {
    printed.add(paper);
    return true;
  }

  @override
  Future<void> sharePdf(A4Paper paper, {bool copy = false}) async =>
      shared.add(paper);
}
