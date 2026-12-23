import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/platform/boot_clock.dart';
import '../../core/security/lock_clock.dart';
import '../../core/security/pin_hash.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/voucher.dart';
import 'audit_repository.dart';
import 'pin_repository.dart';
import 'settings_repository.dart';

/// The first user must be the Owner, and the shop's PIN must exist before
/// there is one: the Owner's PIN IS the shop's PIN.
class OwnerPinRequiredException implements Exception {
  const OwnerPinRequiredException();

  @override
  String toString() => 'OwnerPinRequiredException: set the shop PIN first';
}

/// The primary owner cannot be deactivated, removed or given another role.
class OwnerProtectedException implements Exception {
  const OwnerProtectedException();

  @override
  String toString() =>
      'OwnerProtectedException: the owner cannot be removed or demoted';
}

/// Another user (not removed) already has this name.
class DuplicateUserNameException implements Exception {
  const DuplicateUserNameException(this.name);

  final String name;

  @override
  String toString() => 'DuplicateUserNameException($name)';
}

/// A role that users still have cannot be deleted; a preset never can.
class RoleInUseException implements Exception {
  const RoleInUseException();

  @override
  String toString() => 'RoleInUseException';
}

/// USERS & ROLES (app 1.3.0).
///
/// THE RULES IT KEEPS
/// - THE FIRST USER IS THE PRIMARY OWNER, made by [createPrimaryOwner]. No
///   PIN is stored for them: their PIN is the shop's own (`PinRepository`,
///   with its recovery code and the developer's reset), so the PIN the shop
///   had keeps working, and a forgotten Owner PIN is recovered as before.
/// - Every other user has a PIN of their own: a salted hash in their row
///   (`pin_hash.dart`, the same construction), with THE SAME LOCK-OUT RULES
///   as the shop's PIN (`PinRepository.freeAttempts` / `lockFor`), counted
///   per user in `user_pin_guards`. A forgotten one is replaced by someone
///   who manages users ([setPin]).
/// - The primary owner is never deactivated, removed or demoted
///   ([OwnerProtectedException]; the database refuses as well), so there is
///   always at least one active Owner. No user row is ever deleted:
///   [remove] hides one, and what they did keeps their name.
/// - The Owner ROLE always allows everything: its permission list is not
///   editable. The three preset roles are never deleted.
/// - EVERY CHANGE IS LOGGED in the same transaction (`USER_*`,
///   `ROLE_CHANGE`).
class UserRepository {
  UserRepository(
    this._db, {
    DateTime Function()? clock,
    LockClock? lockClock,
  })  : _now = clock ?? DateTime.now,
        _shopNow = clock ?? ShopClock.now,
        _lockClock = lockClock ?? const PlatformLockClock();

  final Database _db;

  /// THIS DEVICE'S wall clock: a lock-out belongs to the device the wrong
  /// PINs were typed on, like the shop PIN's own (`PinRepository`). It only
  /// says when a lock would end if nobody touched the phone's date; how
  /// long a lock still lasts is counted by [_lockClock].
  final DateTime Function() _now;

  /// Shop time (`ShopClock`), for what is written into a row of the shop.
  final DateTime Function() _shopNow;

  /// The clocks a lock-out is counted by (app 1.4.5): time that really
  /// passed, never the phone's date — lib/core/security/lock_clock.dart.
  final LockClock _lockClock;

  PinRepository get _shopPin => PinRepository(
        SettingsRepository(_db),
        clock: _now,
        lockClock: _lockClock,
      );

  // ---- Roles -------------------------------------------------------------

  Future<List<Role>> roles({bool includeInactive = true}) async {
    final rows = await _db.query(
      'roles',
      where: includeInactive ? null : 'is_active = 1',
      orderBy: 'sort_order ASC, id ASC',
    );
    return rows.map(Role.fromMap).toList();
  }

  Future<Role?> roleById(int id) async {
    final rows =
        await _db.query('roles', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Role.fromMap(rows.first);
  }

  Future<Role> ownerRole() async {
    final rows = await _db.query(
      'roles',
      where: 'preset_key = ?',
      whereArgs: [RolePreset.owner],
      limit: 1,
    );
    return Role.fromMap(rows.first);
  }

  /// Adds a custom role ([Role.id] null) or saves the changes of an
  /// existing one, and returns its id. On the Owner role only the name can
  /// change. Logged with what was switched on and off.
  Future<int> saveRole(Role role) => _db.transaction((txn) async {
        final audit = AuditRepository(txn);
        final name = role.name?.trim();
        if (role.id == null) {
          if (name == null || name.isEmpty) {
            throw ArgumentError.value(role.name, 'name', 'a role needs a name');
          }
          final order = (await txn.rawQuery(
                'SELECT COALESCE(MAX(sort_order), 0) + 1 AS n FROM roles',
              ))
                  .first['n'] as int? ??
              0;
          final id = await txn.insert('roles', {
            ...role.copyWith(name: name, sortOrder: order).toRow(),
            'preset_key': null,
          });
          await audit.log(
            AuditAction.roleChange,
            entityType: 'role',
            entityId: id,
            details: {
              'role': name,
              'change': 'ADD',
              'on': [for (final p in role.permissions) p.wire],
              'discount_max_bp': role.discountMaxBp,
            },
          );
          return id;
        }
        final rows = await txn.query(
          'roles',
          where: 'id = ?',
          whereArgs: [role.id],
          limit: 1,
        );
        if (rows.isEmpty) throw StateError('no role ${role.id}');
        final before = Role.fromMap(rows.first);
        final permissions =
            before.isOwner ? before.permissions : role.permissions;
        final scopes = before.isOwner ? before.scopes : role.scopes;
        final maxBp = before.isOwner
            ? fullDiscountBp
            : role.discountMaxBp.clamp(0, fullDiscountBp);
        if (!before.isPreset && (name == null || name.isEmpty)) {
          throw ArgumentError.value(role.name, 'name', 'a role needs a name');
        }
        await txn.update(
          'roles',
          {
            'name': name == null || name.isEmpty ? null : name,
            'permissions': Role.encodePermissions(
              permissions,
              scopes,
              before.isOwner ? before.activity : role.activity,
            ),
            'discount_max_bp': maxBp,
            'is_active': before.isOwner || role.isActive ? 1 : 0,
          },
          where: 'id = ?',
          whereArgs: [role.id],
        );
        final scopeChanges = [
          if (!before.isOwner)
            for (final area in ScopeArea.values)
              if (role.scopeOf(area) != before.scopeOf(area))
                '${area.wire}=${role.scopeOf(area).wire}',
          if (!before.isOwner && role.activity != before.activity)
            'activity=${role.activity.wire}',
        ];
        await audit.log(
          AuditAction.roleChange,
          entityType: 'role',
          entityId: role.id,
          details: {
            'role': name ?? before.name ?? before.presetKey,
            'change': 'EDIT',
            'on': [
              for (final p in permissions)
                if (!before.permissions.contains(p)) p.wire,
            ],
            'off': [
              for (final p in before.permissions)
                if (!permissions.contains(p)) p.wire,
            ],
            if (maxBp != before.discountMaxBp) ...{
              'discount_max_bp': maxBp,
              'discount_max_bp_before': before.discountMaxBp,
            },
            // (the log drops what is null)
            'scopes': scopeChanges.isEmpty ? null : scopeChanges,
          },
        );
        return role.id!;
      });

  /// PERMISSIONS V2 (app 1.4.5): every role still stored the way app 1.3.0
  /// – 1.4.4 wrote it is written the new way, with what it MEANT
  /// (`RoleGrants.decode`) — so that a counter, which only ever reads the
  /// main device's rows, reads exactly what the main device decided. A
  /// preset nobody changed AND nobody has becomes today's default (a new
  /// shop's Cashier is the 1.4.5 Cashier); every role somebody has keeps
  /// everything it could do.
  ///
  /// Returns how many roles were rewritten: 0 from the second start on,
  /// and always 0 on a CLIENT (its roles are the main device's, and the
  /// database would refuse the write). One read on every start.
  Future<int> upgradeRoles() async {
    final rows = await _db.query('roles');
    final old = [
      for (final row in rows)
        if (row['preset_key'] != RolePreset.owner &&
            !((row['permissions'] as String?) ?? '')
                .contains('"${RoleGrants.v2Mark}"'))
          row,
    ];
    if (old.isEmpty) return 0;
    final device = await _db.query('local_state', columns: ['role'], limit: 1);
    if (device.isNotEmpty && device.first['role'] == 'C') return 0;
    return _db.transaction((txn) async {
      for (final row in old) {
        final id = row['id'] as int;
        final users = (await txn.rawQuery(
              'SELECT COUNT(*) AS n FROM users '
              'WHERE role_id = ? AND removed_at IS NULL',
              [id],
            ))
                .first['n'] as int? ??
            0;
        final role = Role.fromMap(row, inUse: users > 0);
        await txn.update(
          'roles',
          {
            'permissions': Role.encodePermissions(
              role.permissions,
              role.scopes,
              role.activity,
            ),
          },
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      return old.length;
    });
  }

  /// Deletes a custom role nobody has. Throws [RoleInUseException] for a
  /// preset or a role that users (removed ones included) still have.
  Future<void> deleteRole(int id) => _db.transaction((txn) async {
        final rows =
            await txn.query('roles', where: 'id = ?', whereArgs: [id], limit: 1);
        if (rows.isEmpty) return;
        final role = Role.fromMap(rows.first);
        final used = (await txn.rawQuery(
              'SELECT COUNT(*) AS n FROM users WHERE role_id = ?',
              [id],
            ))
                .first['n'] as int? ??
            0;
        if (role.isPreset || used > 0) throw const RoleInUseException();
        await txn.delete('roles', where: 'id = ?', whereArgs: [id]);
        await AuditRepository(txn).log(
          AuditAction.roleChange,
          entityType: 'role',
          entityId: id,
          details: {'role': role.name, 'change': 'DELETE'},
        );
      });

  // ---- Users -------------------------------------------------------------

  /// The users, the primary owner first, then by name. Removed ones only
  /// with [includeRemoved].
  Future<List<AppUser>> users({bool includeRemoved = false}) async {
    final rows = await _db.query(
      'users',
      where: includeRemoved ? null : 'removed_at IS NULL',
      orderBy: 'is_primary DESC, name COLLATE NOCASE ASC, id ASC',
    );
    return rows.map(AppUser.fromMap).toList();
  }

  Future<AppUser?> userById(int id) async {
    final rows =
        await _db.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : AppUser.fromMap(rows.first);
  }

  /// Users who can sign in.
  Future<int> activeCount() async =>
      ((await _db.rawQuery(
            'SELECT COUNT(*) AS n FROM users '
            'WHERE is_active = 1 AND removed_at IS NULL',
          ))
              .first['n'] as int?) ??
      0;

  Future<bool> hasUsers() async =>
      (await _db.rawQuery('SELECT 1 FROM users LIMIT 1')).isNotEmpty;

  static Future<void> _checkName(
    DatabaseExecutor db,
    String name, {
    int? exceptId,
  }) async {
    if (name.isEmpty) {
      throw ArgumentError.value(name, 'name', 'a user needs a name');
    }
    final rows = await db.rawQuery(
      'SELECT id FROM users WHERE removed_at IS NULL '
      'AND lower(name) = lower(?) AND id IS NOT ? LIMIT 1',
      [name, exceptId],
    );
    if (rows.isNotEmpty) throw DuplicateUserNameException(name);
  }

  /// THE FIRST USER: the Owner, whose PIN is the shop's own. Throws
  /// [OwnerPinRequiredException] while the shop has no PIN, and
  /// [StateError] when users already exist.
  Future<AppUser> createPrimaryOwner({
    required String name,
    int? color,
    String? initials,
  }) async {
    if (!await _shopPin.isSet()) throw const OwnerPinRequiredException();
    final id = await _db.transaction((txn) async {
      if ((await txn.rawQuery('SELECT 1 FROM users LIMIT 1')).isNotEmpty) {
        throw StateError('the owner already exists');
      }
      final clean = name.trim();
      await _checkName(txn, clean);
      final owner = await txn.query(
        'roles',
        columns: ['id'],
        where: 'preset_key = ?',
        whereArgs: [RolePreset.owner],
        limit: 1,
      );
      final id = await txn.insert('users', {
        'name': clean,
        'role_id': owner.first['id'],
        'is_primary': 1,
        'color': color ?? userTileColors.first,
        'initials': _cleanInitials(initials),
      });
      await AuditRepository(txn).log(
        AuditAction.userCreate,
        entityType: 'user',
        entityId: id,
        details: {'user': clean, 'role': RolePreset.owner, 'primary': true},
      );
      return id;
    });
    return (await userById(id))!;
  }

  static String? _cleanInitials(String? initials) {
    final text = initials?.trim() ?? '';
    if (text.isEmpty) return null;
    final runes = text.runes.take(2).toList();
    return String.fromCharCodes(runes);
  }

  static Future<String> _roleLabel(DatabaseExecutor db, int roleId) async {
    final rows = await db.query(
      'roles',
      columns: ['preset_key', 'name'],
      where: 'id = ?',
      whereArgs: [roleId],
      limit: 1,
    );
    if (rows.isEmpty) throw ArgumentError.value(roleId, 'roleId', 'no role');
    return (rows.first['name'] as String?) ??
        (rows.first['preset_key'] as String?) ??
        '$roleId';
  }

  /// Adds a user with a PIN of their own. The Owner must exist first.
  Future<AppUser> createUser({
    required String name,
    required int roleId,
    required String pin,
    int? color,
    String? initials,
  }) async {
    if (!isValidPin(pin)) {
      throw ArgumentError('a PIN is $pinMinLength to $pinMaxLength digits');
    }
    // The slow hash is made outside the transaction.
    final salt = newPinSalt();
    final hash = hashPin(pin, salt);
    final id = await _db.transaction((txn) async {
      final count = (await txn.rawQuery('SELECT COUNT(*) AS n FROM users'))
              .first['n'] as int? ??
          0;
      if (count == 0) throw StateError('the owner comes first');
      final clean = name.trim();
      await _checkName(txn, clean);
      final role = await _roleLabel(txn, roleId);
      final id = await txn.insert('users', {
        'name': clean,
        'role_id': roleId,
        'is_primary': 0,
        'pin_hash': hash,
        'pin_salt': base64Encode(salt),
        'color': color ?? userTileColors[count % userTileColors.length],
        'initials': _cleanInitials(initials),
      });
      await AuditRepository(txn).log(
        AuditAction.userCreate,
        entityType: 'user',
        entityId: id,
        details: {'user': clean, 'role': role},
      );
      return id;
    });
    return (await userById(id))!;
  }

  /// Saves a user's name, role, colour and initials. The primary owner
  /// keeps the Owner role ([OwnerProtectedException]).
  Future<void> updateUser(
    int id, {
    required String name,
    required int roleId,
    int? color,
    String? initials,
  }) =>
      _db.transaction((txn) async {
        final rows =
            await txn.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
        if (rows.isEmpty) throw StateError('no user $id');
        final before = AppUser.fromMap(rows.first);
        if (before.isPrimary && roleId != before.roleId) {
          throw const OwnerProtectedException();
        }
        final clean = name.trim();
        await _checkName(txn, clean, exceptId: id);
        final role = await _roleLabel(txn, roleId);
        await txn.update(
          'users',
          {
            'name': clean,
            'role_id': roleId,
            'color': color,
            'initials': _cleanInitials(initials),
          },
          where: 'id = ?',
          whereArgs: [id],
        );
        await AuditRepository(txn).log(
          AuditAction.userUpdate,
          entityType: 'user',
          entityId: id,
          details: {
            'user': clean,
            if (clean != before.name) 'name_before': before.name,
            if (roleId != before.roleId) ...{
              'role': role,
              'role_before': await _roleLabel(txn, before.roleId),
            },
          },
        );
      });

  /// Lets a user sign in again, or stops them. The primary owner is always
  /// active.
  Future<void> setActive(int id, bool active) => _db.transaction((txn) async {
        final rows =
            await txn.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
        if (rows.isEmpty) return;
        final user = AppUser.fromMap(rows.first);
        if (user.isPrimary && !active) throw const OwnerProtectedException();
        if (user.isActive == active) return;
        await txn.update(
          'users',
          {'is_active': active ? 1 : 0},
          where: 'id = ?',
          whereArgs: [id],
        );
        await AuditRepository(txn).log(
          active ? AuditAction.userActivate : AuditAction.userDeactivate,
          entityType: 'user',
          entityId: id,
          details: {'user': user.name},
        );
      });

  /// Takes a user off the lists for good. The row stays: everything they
  /// did keeps their name. Never the primary owner.
  Future<void> remove(int id) => _db.transaction((txn) async {
        final rows =
            await txn.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
        if (rows.isEmpty) return;
        final user = AppUser.fromMap(rows.first);
        if (user.isPrimary) throw const OwnerProtectedException();
        if (user.isRemoved) return;
        await txn.update(
          'users',
          {
            'is_active': 0,
            'removed_at': _shopNow().toUtc().millisecondsSinceEpoch,
            // Nobody signs in as them again.
            'pin_hash': null,
            'pin_salt': null,
          },
          where: 'id = ?',
          whereArgs: [id],
        );
        await _dropGuard(txn, id);
        await AuditRepository(txn).log(
          AuditAction.userRemove,
          entityType: 'user',
          entityId: id,
          details: {'user': user.name},
        );
      });

  // ---- PINs --------------------------------------------------------------

  /// Gives a user a new PIN (by someone who manages users, or the user
  /// themselves after entering the old one) and clears their lock-out. The
  /// primary owner's PIN is the shop's: it is changed in Settings →
  /// Security ([ArgumentError] here).
  Future<void> setPin(int id, String pin) async {
    if (!isValidPin(pin)) {
      throw ArgumentError('a PIN is $pinMinLength to $pinMaxLength digits');
    }
    final salt = newPinSalt();
    final hash = hashPin(pin, salt);
    await _db.transaction((txn) async {
      final rows =
          await txn.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) throw StateError('no user $id');
      final user = AppUser.fromMap(rows.first);
      if (user.isPrimary) {
        throw ArgumentError('the owner\'s PIN is the shop PIN');
      }
      await txn.update(
        'users',
        {'pin_hash': hash, 'pin_salt': base64Encode(salt)},
        where: 'id = ?',
        whereArgs: [id],
      );
      await _dropGuard(txn, id);
      await AuditRepository(txn).log(
        AuditAction.userPinSet,
        entityType: 'user',
        entityId: id,
        details: {'user': user.name},
      );
    });
  }

  /// How much of [id]'s lock-out is left — time that really has to pass —
  /// or null while attempts are allowed.
  Future<Duration?> lockRemaining(int id) async {
    final user = await userById(id);
    if (user == null) return null;
    if (user.isPrimary) return _shopPin.lockRemaining();
    return _userLockRemaining(id);
  }

  /// When [id]'s lock-out would end by this phone's wall clock as it stands
  /// now ([lockRemaining] from now), or null while attempts are allowed. An
  /// estimate to show; the lock itself is not judged by it.
  Future<DateTime?> lockedUntil(int id) async {
    final left = await lockRemaining(id);
    return left == null ? null : _now().add(left);
  }

  // The lock of a user's own PIN is two things kept together: the row of
  // `user_pin_guards` (the count of wrong attempts, and the moment on the
  // wall clock that versions before 1.4.5 went by) and the user's
  // `LockTimer` in the device setting `pin_user_lock_timers`, which
  // decides. No row = no lock, whatever a timer says; a row with a moment
  // and no timer is a lock from before 1.4.5 (or one whose timer did not
  // come along), judged by the wall clock once and by its timer after.

  static Future<({int failed, int until})?> _guardOf(
    DatabaseExecutor db,
    int id,
  ) async {
    final rows = await db.query(
      'user_pin_guards',
      where: 'user_id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return (
      failed: (rows.first['failed_attempts'] as int?) ?? 0,
      until: (rows.first['locked_until'] as int?) ?? 0,
    );
  }

  static Future<Map<String, Object?>> _timers(DatabaseExecutor db) async {
    final text = await SettingsRepository(db)
        .getStringOrNull(SettingsKeys.pinUserLockTimers);
    if (text == null || text.isEmpty) return {};
    try {
      final json = jsonDecode(text);
      return json is Map
          ? {for (final entry in json.entries) '${entry.key}': entry.value}
          : {};
    } on FormatException {
      return {};
    }
  }

  /// Writes [id]'s timer; one that is no longer locked takes the entry out.
  static Future<void> _putTimer(
    DatabaseExecutor db,
    int id,
    LockTimer timer,
  ) async {
    final timers = await _timers(db);
    if (timer.isLocked) {
      timers['$id'] = timer.toJson();
    } else if (!timers.containsKey('$id')) {
      return;
    } else {
      timers.remove('$id');
    }
    await SettingsRepository(db).setString(
      SettingsKeys.pinUserLockTimers,
      timers.isEmpty ? '' : jsonEncode(timers),
    );
  }

  /// Forgets [id]'s wrong attempts and lock: the row and the timer.
  static Future<void> _dropGuard(DatabaseExecutor db, int id) async {
    await db.delete('user_pin_guards', where: 'user_id = ?', whereArgs: [id]);
    await _putTimer(db, id, LockTimer.none);
  }

  /// ONE LOOK AT A USER'S LOCK, like `PinRepository`'s own: what is left
  /// after the time that passed since the look before, written down
  /// against the clocks of now. Null = not locked. The clocks are asked
  /// only when there is a lock to judge.
  Future<Duration?> _userLockRemaining(int id) async {
    final guard = await _guardOf(_db, id);
    if (guard == null) return null;
    final stored = LockTimer.fromJson((await _timers(_db))['$id']);
    if (stored == null ? guard.until <= 0 : !stored.isLocked) return null;

    final reading = await _lockClock.read();
    final wallNow = _now();
    return _db.transaction((txn) async {
      // Read again inside the transaction: the entry is one of several in
      // one row, and another check may have written meanwhile.
      final guard = await _guardOf(txn, id);
      if (guard == null) return null;
      final timer = LockTimer.fromJson((await _timers(txn))['$id']);
      final LockTimer after;
      if (timer != null) {
        after = observeLock(timer, reading);
      } else if (guard.until > 0) {
        after = lockFromWallClock(
          untilMs: guard.until,
          wallNow: wallNow,
          longest: PinRepository.lockFor(guard.failed),
          now: reading,
        );
      } else {
        after = LockTimer.none;
      }
      await _putTimer(txn, id, after);
      await txn.update(
        'user_pin_guards',
        {
          'locked_until': after.isLocked
              ? wallNow.add(after.left).millisecondsSinceEpoch
              : 0,
        },
        where: 'user_id = ?',
        whereArgs: [id],
      );
      return after.isLocked ? after.left : null;
    });
  }

  /// Checks one PIN attempt of user [id] and keeps their count of wrong
  /// ones — the shop PIN's rules: [PinRepository.freeAttempts] free
  /// attempts, then a lock that doubles ([PinRepository.lockFor]) and runs
  /// out only by time that really passed. A user who cannot sign in
  /// (inactive, removed) is always wrong.
  Future<PinCheck> verifyPin(int id, String pin) async {
    final user = await userById(id);
    if (user == null || !user.canSignIn) return const PinWrong(0);
    if (user.isPrimary) return _shopPin.verify(pin);

    final locked = await _userLockRemaining(id);
    if (locked != null) return PinLocked(_now().add(locked), left: locked);
    final rows = await _db.query(
      'users',
      columns: ['pin_hash', 'pin_salt'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    final stored = (rows.first['pin_hash'] as String?) ?? '';
    final saltText = (rows.first['pin_salt'] as String?) ?? '';
    var ok = false;
    if (stored.isNotEmpty && saltText.isNotEmpty) {
      try {
        ok = _matchesStoredPin(pin, base64Decode(saltText), stored);
      } on FormatException {
        ok = false;
      }
    }
    if (ok) {
      await _db.transaction((txn) => _dropGuard(txn, id));
      return const PinCorrect();
    }
    final before = await _guardOf(_db, id);
    final failed = (before?.failed ?? 0) + 1;
    final locks = failed >= PinRepository.freeAttempts;
    final length = PinRepository.lockFor(failed);
    // The clocks are asked only for the attempt that locks.
    final timer = locks
        ? LockTimer.starting(length, await _lockClock.read())
        : LockTimer.none;
    final until = locks ? _now().add(length) : null;
    await _db.transaction((txn) async {
      final row = {
        'failed_attempts': failed,
        'locked_until': until?.millisecondsSinceEpoch ?? 0,
      };
      final updated = await txn.update(
        'user_pin_guards',
        row,
        where: 'user_id = ?',
        whereArgs: [id],
      );
      if (updated == 0) {
        await txn.insert('user_pin_guards', {'user_id': id, ...row});
      }
      await _putTimer(txn, id, timer);
      await AuditRepository(txn).log(
        AuditAction.pinFailed,
        entityType: 'user',
        entityId: id,
        details: {
          'user': user.name,
          'attempts': failed,
          'locked_minutes': until == null ? null : (length.inSeconds + 59) ~/ 60,
        },
      );
    });
    return until == null
        ? PinWrong(PinRepository.freeAttempts - failed)
        : PinLocked(until, left: length);
  }
}

/// `verifyPin` of pin_hash.dart, under a name the method above does not hide.
bool _matchesStoredPin(String pin, List<int> salt, String stored) =>
    verifyPin(pin, salt, stored);
