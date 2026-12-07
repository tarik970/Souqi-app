import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'simulator.dart';

/// USERS, ROLES AND PINS ON A CLIENT (app 1.4.1; design §10), against the
/// simulator — the app's own sessions between real database files.
///
/// They come from the main device: a client signs in with them, checks a
/// PIN against its own copy (offline too) and asks its own copy of a role
/// what a user may do. Nothing about them is changed on a client; wrong
/// attempts and lock-outs are each device's own.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimDevice client;
  late AppUser owner;
  late AppUser mona;
  late AppUser sami;

  Database hub() => sim.hub.db;
  UserRepository hubUsers() => UserRepository(hub());
  UserRepository clientUsers() => UserRepository(client.db);

  Future<Role> preset(Database db, String key) async =>
      (await UserRepository(db).roles()).firstWhere((r) => r.presetKey == key);

  /// The user called [name] as the client holds them (its row ids are its
  /// own; the row is the same row).
  Future<AppUser> onClient(String name) async =>
      (await clientUsers().users()).firstWhere((u) => u.name == name);

  /// The client's session with [name] signed in.
  Future<UserSession> sessionOf(String name) async =>
      UserSession.load(client.db, keepUserId: (await onClient(name)).id);

  setUp(() async {
    sim = await Sim.open();
    // The phone joins a shop that has no users yet…
    client = await sim.join('Till 2');
    // …and then the owner sets them up on the main device.
    await PinRepository(SettingsRepository(hub())).set('1234');
    owner = await hubUsers().createPrimaryOwner(name: 'Rami');
    mona = await hubUsers().createUser(
      name: 'Mona',
      roleId: (await preset(hub(), RolePreset.manager)).id!,
      pin: '2222',
    );
    sami = await hubUsers().createUser(
      name: 'Sami',
      roleId: (await preset(hub(), RolePreset.cashier)).id!,
      pin: '3333',
    );
    await sim.sync(client);
  });

  tearDown(() => sim.close());

  test('the sign-in list of a client is the main device\'s: the same users, '
      'the Owner first, each with their role', () async {
    final onHub = await UserSession.load(hub());
    final here = await UserSession.load(client.db);
    expect([for (final u in here.users) u.name], ['Rami', 'Mona', 'Sami']);
    expect(
      [for (final u in here.users) u.name],
      [for (final u in onHub.users) u.name],
    );
    expect(here.multiUser, isTrue);
    expect(here.locked, isTrue, reason: 'nobody is signed in yet');
    expect(here.users.first.isPrimary, isTrue);
    expect(
      [for (final u in here.users) here.roleOf(u)?.presetKey],
      [RolePreset.owner, RolePreset.manager, RolePreset.cashier],
    );
    // What a role may do is the same set on both devices.
    for (final key in const [RolePreset.manager, RolePreset.cashier]) {
      expect(
        (await preset(client.db, key)).permissions,
        (await preset(hub(), key)).permissions,
        reason: key,
      );
    }
  });

  test('a PIN chosen on the main device opens the client — the user\'s own '
      'and the Owner\'s, which is the shop\'s PIN', () async {
    final samiHere = await onClient('Sami');
    expect(await clientUsers().verifyPin(samiHere.id!, '3333'),
        isA<PinCorrect>());
    expect(await clientUsers().verifyPin(samiHere.id!, '9999'),
        isA<PinWrong>());
    expect(
      await clientUsers().verifyPin((await onClient('Mona')).id!, '2222'),
      isA<PinCorrect>(),
    );
    expect(
      await clientUsers().verifyPin((await onClient('Rami')).id!, '1234'),
      isA<PinCorrect>(),
    );
    expect(
      await PinRepository(SettingsRepository(client.db)).verify('1234'),
      isA<PinCorrect>(),
    );
  });

  test('a PIN changed on the main device is the new one on the client after '
      'the next sync, and the old one is wrong', () async {
    await hubUsers().setPin(sami.id!, '4444');
    await PinRepository(SettingsRepository(hub())).set('5678');

    // Until the two meet, the client checks against what it has.
    final samiHere = await onClient('Sami');
    expect(await clientUsers().verifyPin(samiHere.id!, '3333'),
        isA<PinCorrect>());

    await sim.sync(client);
    expect(await clientUsers().verifyPin(samiHere.id!, '4444'),
        isA<PinCorrect>());
    expect(await clientUsers().verifyPin(samiHere.id!, '3333'),
        isA<PinWrong>());
    final ownerHere = await onClient('Rami');
    expect(await clientUsers().verifyPin(ownerHere.id!, '5678'),
        isA<PinCorrect>());
    expect(await clientUsers().verifyPin(ownerHere.id!, '1234'),
        isNot(isA<PinCorrect>()));
  });

  test('wrong attempts and lock-outs are each device\'s own: nothing of '
      'them reaches the main device', () async {
    final samiHere = await onClient('Sami');
    for (var i = 0; i < PinRepository.freeAttempts; i++) {
      await clientUsers().verifyPin(samiHere.id!, '0000');
    }
    expect(await clientUsers().lockedUntil(samiHere.id!), isNotNull);
    expect(await client.db.query('user_pin_guards'), hasLength(1));

    final result = await sim.sync(client);
    expect(result.caughtUp, isTrue);
    expect(await hub().query('user_pin_guards'), isEmpty);
    expect(await hubUsers().lockedUntil(sami.id!), isNull);
    expect(await hubUsers().verifyPin(sami.id!, '3333'), isA<PinCorrect>());
    // Still locked here: the lock is this device's.
    expect(await clientUsers().verifyPin(samiHere.id!, '3333'),
        isA<PinLocked>());
  });

  test('a permission given and taken on the main device is given and gone '
      'on the client after the next sync', () async {
    final cashier = await preset(hub(), RolePreset.cashier);
    final without = {...cashier.permissions}
      ..remove(Permission.manageProducts);
    final withIt = {...without, Permission.manageProducts};

    await hubUsers().saveRole(cashier.copyWith(permissions: withIt));
    await sim.sync(client);
    expect((await sessionOf('Sami')).allows(Permission.manageProducts), isTrue);

    await hubUsers().saveRole(cashier.copyWith(permissions: without));
    // Not yet met: the client still goes by its copy.
    expect((await sessionOf('Sami')).allows(Permission.manageProducts), isTrue);
    await sim.sync(client);
    final session = await sessionOf('Sami');
    expect(session.allows(Permission.manageProducts), isFalse);
    // Who can allow it in Sami's place, with their own PIN, on this device.
    expect(
      {for (final u in session.approversFor(Permission.manageProducts)) u.name},
      {'Rami', 'Mona'},
    );
    // The Owner may do everything; an Owner-only action is the Owner's.
    expect((await sessionOf('Rami')).isOwner, isTrue);
    expect((await sessionOf('Mona')).isOwner, isFalse);
    expect(
      [for (final u in session.approversFor(null)) u.name],
      ['Rami'],
    );
  });

  test('a user removed or switched off on the main device cannot sign in '
      'on the client after the next sync', () async {
    await hubUsers().setActive(sami.id!, false);
    await sim.sync(client);
    final here = await UserSession.load(client.db);
    expect([for (final u in here.users) u.name], ['Rami', 'Mona']);
    final samiHere = await onClient('Sami');
    expect(await clientUsers().verifyPin(samiHere.id!, '3333'),
        isA<PinWrong>());
    expect(owner.isPrimary && mona.id != null, isTrue);
  });

  test('users, roles and PINs are changed on the main device only: a client '
      'is refused — also a user\'s own PIN — and nothing changes', () async {
    Future<String> state(Database db) async => [
          for (final table in const ['users', 'roles'])
            for (final row in await db.query(table, orderBy: 'uuid'))
              {...row}
                ..remove('id')
                ..remove('role_id'),
        ].toString();
    final before = await state(client.db);
    final samiHere = await onClient('Sami');
    final cashier = await preset(client.db, RolePreset.cashier);

    final refused = throwsA(predicate(isHubOnlyError, 'only the main device'));
    await expectLater(clientUsers().setPin(samiHere.id!, '7777'), refused);
    await expectLater(
      clientUsers().createUser(name: 'Nour', roleId: cashier.id!, pin: '8888'),
      refused,
    );
    await expectLater(
      clientUsers().saveRole(
        cashier.copyWith(
          permissions: {...cashier.permissions, Permission.manageUsers},
        ),
      ),
      refused,
    );
    await expectLater(clientUsers().setActive(samiHere.id!, false), refused);
    await expectLater(
      PinRepository(SettingsRepository(client.db)).set('9999'),
      refused,
    );

    expect(await state(client.db), before);
    expect(await clientUsers().verifyPin(samiHere.id!, '3333'),
        isA<PinCorrect>());
    // …and nothing of the attempts travels.
    final hubBefore = await state(hub());
    await sim.sync(client);
    expect(await state(hub()), hubBefore);
  });
}
