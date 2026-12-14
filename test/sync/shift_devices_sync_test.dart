import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/domain/models/shift_z_report.dart';
import 'package:souqi/features/shifts/shift_providers.dart';
import 'package:souqi/features/sync/sync_refresh.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'ops_14d.dart' show SimShop;
import 'simulator.dart';

/// SHIFTS ACROSS DEVICES (app 1.4.5), against the simulator — the app's own
/// sessions between real database files.
///
/// What real phones showed on 1.4.4: the main device said "no shift open"
/// while a counter was selling into one. Here a counter opens a shift, sells
/// and closes; what it made arrives at the main device the way a message of
/// its own does — and the main device's "other open shifts", its list and
/// its Z reports say what the counter's own books say.
///
///   Counter 2, Sami: float 5,000 + a cash sale of 3,000 + 500 put in
///                    = 8,500 expected; 8,300 counted: 200 short.
///   Main device, Tarek: float 2,000 + a cash sale of 2,000
///                    = 4,000 expected; 4,000 counted: exact.
///   The shop: 12,500 expected, 12,300 counted, 200 short, 5,000 sold.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimShop shop;
  late SimDevice c2;
  late AppUser tarek;
  late AppUser mona;
  late AppUser sami;
  late String sugar;

  Database hub() => sim.hub.db;
  ShiftRepository hubShifts() => ShiftRepository(hub());
  ShiftRepository counterShifts() => ShiftRepository(c2.db);

  /// The user called [name] as [device] holds them (a device's row ids are
  /// its own; the row is the same row).
  Future<AppUser> on(SimDevice device, String name) async =>
      (await UserRepository(device.db).users())
          .firstWhere((u) => u.name == name);

  Future<void> signIn(SimDevice device, String? name) async =>
      SyncRepository(device.db)
          .setCurrentUser(name == null ? null : (await on(device, name)).id);

  /// Everything Counter 2 has made and not sent ARRIVES at the main device,
  /// as one message of its own would. The tables the main device wrote —
  /// what its screens are told to read again (`SyncRuntime`'s `onReceived`
  /// → `SyncRefresher.tablesChanged`). Then the counter learns it was taken.
  Future<Set<String>> arrive() async {
    final batch = await sim.nextBatch(c2);
    expect(batch.rows, isNotEmpty, reason: 'the counter made something');
    final result = await sim.deliver(c2, batch);
    expect(result.applied, isTrue);
    expect(result.waiting, 0);
    final done = await sim.sync(c2);
    expect(done.caughtUp, isTrue);
    expect(done.waiting, 0);
    return result.tables;
  }

  /// A period that holds today, whatever the hour the test runs at.
  (DateTime, DateTime) around() {
    final now = DateTime.now();
    return (
      now.subtract(const Duration(days: 1)),
      now.add(const Duration(days: 1)),
    );
  }

  setUp(() async {
    sim = await Sim.open();
    shop = SimShop(sim);
    await PinRepository(SettingsRepository(hub())).set('1234');
    final users = UserRepository(hub());
    Future<Role> preset(String key) async =>
        (await users.roles()).firstWhere((r) => r.presetKey == key);
    tarek = await users.createPrimaryOwner(name: 'Tarek');
    mona = await users.createUser(
      name: 'Mona',
      roleId: (await preset(RolePreset.manager)).id!,
      pin: '2222',
    );
    sami = await users.createUser(
      name: 'Sami',
      roleId: (await preset(RolePreset.cashier)).id!,
      pin: '3333',
    );
    sugar = await shop.product(sim.hub, 'Sugar', price: 1000);
    c2 = await sim.join('Counter 2');
    // Everything it makes in a test goes up in one message.
    c2.pushLimit = 200;
    expect((await sim.sync(c2)).caughtUp, isTrue);
    // Tarek stands at the main device, Sami at the counter.
    await signIn(sim.hub, 'Tarek');
    await signIn(c2, 'Sami');
  });

  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    await sim.close();
  });

  test('a counter opens a shift: nothing on the main device until it '
      'arrives — then "open elsewhere" says who, where and since when',
      () async {
    final own = await hubShifts().open(openingMinor: const {'SYP': 2000});
    final opened = await counterShifts().open(
      openingMinor: const {'SYP': 5000},
    );

    // Not sent yet: the main device knows its own shift only.
    expect(await hubShifts().otherOpenShifts(), isEmpty);
    expect((await hubShifts().current())!.id, own.id);

    final tables = await arrive();
    expect(tables, containsAll(<String>['shifts', 'shift_cash']),
        reason: 'what makes the main device\'s shift screens read again');

    final others = await hubShifts().otherOpenShifts();
    expect(others, hasLength(1));
    final there = others.single;
    expect(there.isOpen, isTrue);
    expect(there.userName, 'Sami');
    expect(there.userId, sami.id, reason: 'the main device\'s own id of him');
    expect(ZReport.deviceOf(there), 1, reason: 'Counter 2 is device 1');
    expect(there.openedAt, opened.openedAt);
    expect(there.cash.single.flow.openingMinor, 5000);
    // Tarek's own shift is not "another" one.
    expect((await hubShifts().current())!.id, own.id);

    // The list of the main device: both, each with its device and user.
    final listed = await hubShifts().list();
    expect(
      {
        for (final shift in listed)
          '${ZReport.deviceOf(shift)} ${shift.userName} '
              '${shift.isOpen ? 'open' : 'closed'}',
      },
      {'0 Tarek open', '1 Sami open'},
    );
    expect((await hubShifts().list(deviceNo: 1)).single.id, there.id);
    expect((await hubShifts().list(deviceNo: 0)).single.id, own.id);

    // The counter itself has no "other" shift: Sami's is his own.
    expect(await counterShifts().otherOpenShifts(deviceNo: 1), isEmpty);
  });

  test('the counter sells, puts cash in and closes: gone from "open '
      'elsewhere", listed as closed with device, user and the counter\'s '
      'own figures — and the Z reports add up', () async {
    final hubOwn = await hubShifts().open(openingMinor: const {'SYP': 2000});
    final counterOwn = await counterShifts().open(
      openingMinor: const {'SYP': 5000},
    );
    await arrive();
    final there = (await hubShifts().otherOpenShifts()).single;

    // The counter's sale and cash arrive WHILE the shift is open: the main
    // device reads the open drawer as the counter does.
    await shop.sell(c2, {sugar: 3});
    await counterShifts().cashIn(
      shiftId: counterOwn.id,
      amountMinor: 500,
      currencyCode: 'SYP',
      reason: 'change',
    );
    final moved = await arrive();
    expect(moved, contains('cash_movements'));
    expect(moved, contains('invoices'));
    final live = (await hubShifts().byId(there.id))!;
    expect(live.isOpen, isTrue);
    expect(live.cash.single.flow.salesMinor, 3000);
    expect(live.cash.single.flow.cashInMinor, 500);
    expect(live.cash.single.expectedMinor, 8500);
    expect(
      live.cash.single.expectedMinor,
      (await counterShifts().byId(counterOwn.id))!.cash.single.expectedMinor,
    );

    // Tarek sells at the main device and closes; Sami closes 200 short.
    await shop.sell(sim.hub, {sugar: 2});
    await hubShifts().close(
      hubOwn.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 4000)],
    );
    await counterShifts().close(
      counterOwn.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 8300)],
    );
    // Closed on the counter, not yet sent: still "open" on the main device.
    expect((await hubShifts().otherOpenShifts()).single.id, there.id);

    final closing = await arrive();
    expect(closing, containsAll(<String>['shifts', 'shift_cash']));
    expect(await hubShifts().otherOpenShifts(), isEmpty);

    // The closed shift as the main device holds it = as the counter wrote it.
    final onCounter = (await counterShifts().byId(counterOwn.id))!;
    final onHub = (await hubShifts().byId(there.id))!;
    expect(onHub.isOpen, isFalse);
    expect(onHub.userName, 'Sami');
    expect(onHub.closedByName, 'Sami');
    expect(ZReport.deviceOf(onHub), 1);
    expect(onHub.openedAt, onCounter.openedAt);
    expect(onHub.closedAt, onCounter.closedAt);
    final line = onHub.cash.single;
    expect(line.currencyCode, 'SYP');
    expect(line.flow.openingMinor, 5000);
    expect(line.flow.salesMinor, 3000);
    expect(line.flow.cashInMinor, 500);
    expect(line.expectedMinor, 8500);
    expect(line.countedMinor, 8300);
    expect(onHub.differenceBaseMinor, -200);
    expect(onHub.differenceBaseMinor, onCounter.differenceBaseMinor);
    expect(onHub.summary!.invoiceCount, 1);
    expect(onHub.summary!.salesBaseMinor, 3000);
    expect(onHub.summary!.salesBaseMinor, onCounter.summary!.salesBaseMinor);

    // The list: closed ones, with device and user.
    final closed = await hubShifts().list(open: false);
    expect(
      [
        for (final shift in closed)
          '${ZReport.deviceOf(shift)} ${shift.userName} '
              '${shift.differenceBaseMinor}',
      ],
      unorderedEquals(['0 Tarek 0', '1 Sami -200']),
    );
    expect(await hubShifts().list(open: true), isEmpty);

    // ---- Z reports on the main device ---------------------------------------
    final (from, to) = around();
    final counter =
        await hubShifts().zReport(from: from, to: to, deviceNo: 1);
    expect(counter.shifts.single.id, there.id);
    expect(counter.total.closedCount, 1);
    expect(counter.total.openCount, 0);
    expect(counter.total.cashOf('SYP')!.expectedMinor, 8500);
    expect(counter.total.cashOf('SYP')!.countedMinor, 8300);
    expect(counter.total.cashOf('SYP')!.differenceMinor, -200);
    expect(counter.total.baseOf('SYP')!.summary.salesBaseMinor, 3000);

    final whole = await hubShifts().zReport(from: from, to: to);
    expect([for (final part in whole.devices) part.deviceNo], [0, 1]);
    expect(whole.total.closedCount, 2);
    expect(whole.total.cashOf('SYP')!.flow.openingMinor, 7000);
    expect(whole.total.cashOf('SYP')!.expectedMinor, 12500);
    expect(whole.total.cashOf('SYP')!.countedMinor, 12300);
    expect(whole.total.cashOf('SYP')!.differenceMinor, -200);
    expect(whole.total.baseOf('SYP')!.summary.invoiceCount, 2);
    expect(whole.total.baseOf('SYP')!.summary.salesBaseMinor, 5000);
    expect(whole.total.baseOf('SYP')!.differenceBaseMinor, -200);
    // The shop's total is the devices' lines added up — and each device's
    // line is its shifts' own reports.
    expect(
      whole.total.cashOf('SYP')!.expectedMinor,
      whole.devices
          .map((part) => part.totals.cashOf('SYP')!.expectedMinor)
          .reduce((a, b) => a + b),
    );
    expect(
      whole.devices.last.totals.cashOf('SYP')!.expectedMinor,
      onHub.cash.single.expectedMinor,
    );
    expect(
      whole.devices.first.totals.cashOf('SYP')!.expectedMinor,
      (await hubShifts().byId(hubOwn.id))!.cash.single.expectedMinor,
    );

    // The counter's own Z report of its own device says the same.
    final own = await counterShifts().zReport(from: from, to: to, deviceNo: 1);
    expect(own.total.cashOf('SYP')!.expectedMinor, 8500);
    expect(own.total.cashOf('SYP')!.countedMinor, 8300);
    expect(own.total.baseOf('SYP')!.summary.salesBaseMinor, 3000);
  });

  test('whose shifts: on the main device a cashier who sees only their own '
      'finds their shift of the counter and nobody else\'s', () async {
    await hubShifts().open(openingMinor: const {'SYP': 2000});
    await counterShifts().open(openingMinor: const {'SYP': 5000});
    // Mona opens one on the counter too.
    await signIn(c2, 'Mona');
    await counterShifts().open(openingMinor: const {'SYP': 700});
    await arrive();

    // Tarek (Owner, everything): both shifts of the counter.
    expect(
      [for (final s in await hubShifts().otherOpenShifts()) s.userName],
      unorderedEquals(['Sami', 'Mona']),
    );
    // Sami comes to the main device: his role's scope is "own".
    await signIn(sim.hub, 'Sami');
    final session = await UserSession.load(hub(), keepUserId: sami.id);
    final scope = session.listScope(ScopeArea.shifts);
    expect(scope.userId, sami.id);
    final his = await hubShifts().otherOpenShifts(userId: scope.userId);
    expect(his.single.userName, 'Sami');
    expect(ZReport.deviceOf(his.single), 1);
    expect(
      [
        for (final s in await hubShifts().list(userId: scope.userId))
          s.userName,
      ],
      ['Sami'],
    );
    // Mona's shift by its number: not his to open.
    final monas = (await hubShifts().list(userId: mona.id)).single;
    expect(await hubShifts().byId(monas.id, userId: scope.userId), isNull);
    expect(await hubShifts().byId(his.single.id, userId: scope.userId),
        isNotNull);
    // Tarek's own open shift is not Sami's either.
    final (from, to) = around();
    final report =
        await hubShifts().zReport(from: from, to: to, userId: scope.userId);
    expect([for (final s in report.shifts) s.userName], ['Sami']);
    expect(report.total.openCount, 1);
    expect(report.total.closedCount, 0);
    expect(report.total.cash, isEmpty, reason: 'an open shift is in no total');
  });

  test('LIVE: what the main device\'s home card and Z report read follows '
      'the refresher the arriving message tells', () async {
    DeviceGate.apply(await SyncRepository(hub()).identity());
    expect(DeviceGate.isHub, isTrue);
    FeatureGate.switchOn([Feature.shifts]);
    final session = await UserSession.load(hub(), keepUserId: tarek.id);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(sim.hub.database),
        userSessionProvider.overrideWith(() => UserSessionNotifier(session)),
      ],
    );
    addTearDown(container.dispose);
    final (from, to) = around();
    final query = ZQuery(from: from, to: to);
    // A screen is looking at both.
    container
      ..listen(otherOpenShiftsProvider, (_, _) {})
      ..listen(shiftZReportProvider(query), (_, _) {});

    expect(await container.read(otherOpenShiftsProvider.future), isEmpty);
    expect((await container.read(shiftZReportProvider(query).future)).isEmpty,
        isTrue);

    // The counter opens: the message arrives, the refresher is told.
    final counterOwn = await counterShifts().open(
      openingMinor: const {'SYP': 5000},
    );
    SyncRefresher.now(container, await arrive());
    final others = await container.read(otherOpenShiftsProvider.future);
    expect(others.single.userName, 'Sami');
    expect(ZReport.deviceOf(others.single), 1);
    var report = await container.read(shiftZReportProvider(query).future);
    expect(report.total.openCount, 1);
    expect(report.total.closedCount, 0);

    // …sells and closes: gone from the card, in the report's totals.
    await shop.sell(c2, {sugar: 3});
    await counterShifts().close(
      counterOwn.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 8000)],
    );
    SyncRefresher.now(container, await arrive());
    expect(await container.read(otherOpenShiftsProvider.future), isEmpty);
    report = await container.read(shiftZReportProvider(query).future);
    expect(report.total.openCount, 0);
    expect(report.total.closedCount, 1);
    expect(report.total.cashOf('SYP')!.expectedMinor, 8000);
    expect(report.total.cashOf('SYP')!.countedMinor, 8000);
    expect(report.shifts.single.userName, 'Sami');
  });
}
