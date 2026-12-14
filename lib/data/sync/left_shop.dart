import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/voucher.dart';
import '../repositories/audit_repository.dart';
import '../repositories/pin_repository.dart';
import '../repositories/settings_repository.dart';
import '../repositories/sync_repository.dart';

/// "Reset users and PIN" was asked of a phone that is in a shop: its users
/// and its PIN are the shop's, and nothing is reset.
class NotOnItsOwnException implements Exception {
  const NotOnItsOwnException(this.role);

  final DeviceRole role;

  @override
  String toString() => 'NotOnItsOwnException(${role.name})';
}

/// What the notice of a phone that left its shop has to say
/// ([LeftShop.notice]).
class LeftShopNotice {
  const LeftShopNotice({this.state = '', this.pinSet = false, this.users = 0});

  /// Nothing to say: the phone never left a shop, is in one again, the
  /// notice was dismissed, or nothing of the shop's users and PIN is left.
  static const LeftShopNotice none = LeftShopNotice();

  /// [SettingsKeys.leftShopNotice] as it is stored; '' = no notice.
  final String state;

  /// The shop's PIN is still on this phone.
  final bool pinSet;

  /// The shop's users other than the Owner who are still on the lists.
  final int users;

  bool get isOn => state.isNotEmpty;

  /// The dialog after the start-over is still owed.
  bool get isNew => state == SettingsKeys.leftShopNew;

  /// The card stands on the home screen (it always stands on Devices &
  /// sync while [isOn]).
  bool get onHome => isOn && state != SettingsKeys.leftShopQuiet;
}

/// What "Reset users and PIN" did.
class UsersPinReset {
  const UsersPinReset({required this.users, required this.pinCleared});

  /// The names of the users taken off the lists.
  final List<String> users;

  /// There was a PIN, and it is gone.
  final bool pinCleared;
}

/// A PHONE THAT LEFT ITS SHOP, AND WHAT IT STILL HOLDS OF IT (app 1.4.5).
///
/// Leaving keeps everything (`DeviceRepository.leaveShop`): the copy of the
/// shop, the phone's own sales — and the shop's USERS and its PIN. So the
/// phone goes on asking who is selling, and for a PIN that whoever holds it
/// now may never have known. This is what the phone remembers about that
/// and the one step that ends it:
///
/// - [noteLeft], inside the leave: the device setting
///   [SettingsKeys.leftShopNotice] is set when there is anything to say.
/// - [notice]: what the screens show — only on a phone ON ITS OWN, and only
///   while users or a PIN of the shop are still there.
/// - [reset], "Reset users and PIN": ONE transaction that takes every user
///   but the primary owner off the lists the way `UserRepository.remove`
///   does (no row is deleted: what they sold keeps their name), removes the
///   shop's PIN with its recovery code, forgets every lock-out, ends the
///   notice and writes one line in the audit log. The sales and everything
///   else stay as they are.
///
/// WHO MAY RESET is not decided here: the screen asks for the shop's PIN
/// and makes a full backup first (`left_shop_notice.dart`).
abstract final class LeftShop {
  static const String _otherUsers = 'is_primary = 0 AND removed_at IS NULL';

  static Future<({bool pinSet, int users})> _held(DatabaseExecutor db) async {
    final count = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM users WHERE $_otherUsers',
    );
    return (
      pinSet: await PinRepository(SettingsRepository(db)).isSet(),
      users: (count.first['n'] as int?) ?? 0,
    );
  }

  static Future<String> _state(DatabaseExecutor db) async =>
      await SettingsRepository(db)
          .getStringOrNull(SettingsKeys.leftShopNotice) ??
      '';

  /// Writes the notice's state; a phone that never had one gets no row for
  /// "none".
  static Future<void> _write(DatabaseExecutor db, String state) async {
    if (await _state(db) == state) return;
    await SettingsRepository(db)
        .setString(SettingsKeys.leftShopNotice, state);
  }

  /// THIS PHONE HAS JUST LEFT ITS SHOP (inside the leave's transaction,
  /// once it is on its own): the notice is owed when the shop's PIN or any
  /// of its users came along — otherwise there is nothing to say.
  static Future<void> noteLeft(DatabaseExecutor txn) async {
    final held = await _held(txn);
    await _write(
      txn,
      held.pinSet || held.users > 0 ? SettingsKeys.leftShopNew : '',
    );
  }

  /// What the screens say now. A notice whose reason is gone — the users
  /// and the PIN were removed by hand, the phone became a main device — is
  /// ended here, so that a PIN chosen later is never taken for the old
  /// shop's.
  static Future<LeftShopNotice> notice(DatabaseExecutor db) async {
    final state = await _state(db);
    if (state.isEmpty) return LeftShopNotice.none;
    final role =
        (await SyncRepository(db).identity())?.role ?? DeviceRole.standalone;
    // A counter does not carry the note into its new shop
    // (`SettingsKeys.notCarriedIntoAShop`); should one be there all the
    // same, it says nothing.
    if (role == DeviceRole.client) return LeftShopNotice.none;
    final held = await _held(db);
    if (role != DeviceRole.standalone || (!held.pinSet && held.users == 0)) {
      await _write(db, '');
      return LeftShopNotice.none;
    }
    return LeftShopNotice(state: state, pinSet: held.pinSet, users: held.users);
  }

  /// The dialog was shown: from now on the card says it.
  static Future<void> markShown(DatabaseExecutor db) async {
    if (await _state(db) == SettingsKeys.leftShopNew) {
      await _write(db, SettingsKeys.leftShopShown);
    }
  }

  /// "Hide" on the home screen: the card stays on Devices & sync.
  static Future<void> hide(DatabaseExecutor db) async {
    if ((await _state(db)).isNotEmpty) {
      await _write(db, SettingsKeys.leftShopQuiet);
    }
  }

  /// Dismissed on Devices & sync: the phone keeps the users and the PIN,
  /// and says no more about it.
  static Future<void> dismiss(DatabaseExecutor db) => _write(db, '');

  /// "RESET USERS AND PIN" — see the class. [backupFile]: the name of the
  /// backup that was made first, for the audit log.
  ///
  /// Throws [NotOnItsOwnException] on a phone that is in a shop: there the
  /// users and the PIN are the shop's.
  static Future<UsersPinReset> reset(
    Database db, {
    String? backupFile,
    DateTime Function()? clock,
  }) =>
      db.transaction((txn) async {
        final role = (await SyncRepository(txn).identity())?.role ??
            DeviceRole.standalone;
        if (role != DeviceRole.standalone) throw NotOnItsOwnException(role);
        final settings = SettingsRepository(txn);
        final pins = PinRepository(settings);
        final pinSet = await pins.isSet();
        final rows = await txn.query(
          'users',
          columns: ['name'],
          where: _otherUsers,
          orderBy: 'name COLLATE NOCASE ASC, id ASC',
        );
        final names = [for (final row in rows) (row['name'] as String?) ?? ''];
        if (rows.isNotEmpty) {
          await txn.update(
            'users',
            {
              'is_active': 0,
              'removed_at':
                  (clock ?? ShopClock.now)().toUtc().millisecondsSinceEpoch,
              // Nobody signs in as them again.
              'pin_hash': null,
              'pin_salt': null,
            },
            where: _otherUsers,
          );
        }
        // Every user's wrong attempts and lock: the rows and the timers.
        await txn.delete('user_pin_guards');
        if ((await settings.getStringOrNull(SettingsKeys.pinUserLockTimers) ??
                '')
            .isNotEmpty) {
          await settings.setString(SettingsKeys.pinUserLockTimers, '');
        }
        // The shop's PIN, its recovery code and their lock-outs.
        await pins.clear();
        await _write(txn, '');
        await AuditRepository(txn).log(
          AuditAction.usersPinReset,
          entityType: 'user',
          details: {
            'users_removed': names.length,
            if (names.isNotEmpty) 'names': names.join(', '),
            if (pinSet) 'pin_cleared': 1,
            'file': backupFile,
          },
        );
        return UsersPinReset(users: names, pinCleared: pinSet);
      });
}
