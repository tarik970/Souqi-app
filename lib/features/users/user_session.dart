import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../config/features.dart';
import '../../core/providers.dart';
import '../../data/repositories/pin_repository.dart';
import '../../data/repositories/sync_repository.dart';
import '../../data/repositories/user_repository.dart';
import '../../domain/models/permission.dart';
import '../security/pin_session.dart';

/// WHO IS USING THE APP (app 1.3.0) — and the one place that says whether
/// this shop has users at all.
///
/// A SHOP WITHOUT A SECOND USER IS NOT A MULTI-USER SHOP: [multiUser] is
/// false, nobody signs in, [allows] is true for everything, and every gate
/// of the app behaves exactly as it did before users existed (the shop PIN,
/// "PIN to open debts", "PIN to open settings…"). Only with the license
/// feature AND two or more users who can sign in does the app ask who is
/// there — and from then on those gates are permission checks.
class UserSession {
  const UserSession({
    this.users = const [],
    this.roles = const {},
    this.currentId,
  });

  /// No users: a shop as it always was.
  static const UserSession none = UserSession();

  /// The users who can sign in, the primary owner first.
  final List<AppUser> users;

  /// Every role, by id.
  final Map<int, Role> roles;

  /// Who is signed in; null = nobody (no users, or the sign-in screen).
  final int? currentId;

  AppUser? get current {
    for (final user in users) {
      if (user.id == currentId) return user;
    }
    return null;
  }

  Role? roleOf(AppUser? user) => user == null ? null : roles[user.roleId];

  Role? get role => roleOf(current);

  /// Two or more users can sign in (and the license has the feature).
  bool get multiUser => featureOn(Feature.users) && users.length >= 2;

  /// Nobody is signed in although somebody must be.
  bool get locked => multiUser && current == null;

  /// THE question about the signed-in user. Without users: always yes.
  bool allows(Permission permission) =>
      !multiUser || (role?.allows(permission) ?? false);

  /// Whether the signed-in user is an Owner (without users: yes).
  bool get isOwner => !multiUser || (role?.isOwner ?? false);

  /// The largest discount the signed-in user may give, in basis points of
  /// the subtotal. Without users: no limit.
  int get maxDiscountBp =>
      !multiUser ? fullDiscountBp : (role?.maxDiscountBp ?? 0);

  /// The users who could allow [permission] in the signed-in user's place
  /// ("Ask a manager"): everyone else whose role has it — for an action
  /// without a permission of its own (null), the Owners.
  ///
  /// [discountBp]: the action is a discount of that many basis points of
  /// the subtotal — only someone whose own maximum covers it can allow it.
  List<AppUser> approversFor(Permission? permission, {int? discountBp}) => [
        for (final user in users)
          if (user.id != currentId)
            if (permission == null
                ? (roleOf(user)?.isOwner ?? false)
                : (roleOf(user)?.allows(permission) ?? false))
              if (discountBp == null ||
                  (roleOf(user)?.maxDiscountBp ?? 0) >= discountBp)
                user,
      ];

  UserSession withCurrent(int? userId) =>
      UserSession(users: users, roles: roles, currentId: userId);

  /// Reads the users and roles of [db] and decides who is signed in:
  /// - no user can sign in: nobody;
  /// - ONE user: that one — there is nobody to tell them apart from, so
  ///   nobody is asked, and what they write carries their name;
  /// - several: [keepUserId] when that user can still sign in, otherwise
  ///   nobody (the sign-in screen).
  ///
  /// The answer is written to `local_state.user_id`: it is what the
  /// database stamps on every row from now on (`SyncSchema`).
  static Future<UserSession> load(Database db, {int? keepUserId}) async {
    final repository = UserRepository(db);
    final users = [
      for (final user in await repository.users())
        if (user.canSignIn) user,
    ];
    final roles = {
      for (final role in await repository.roles()) role.id!: role,
    };
    int? current;
    if (users.length == 1) {
      current = users.first.id;
    } else if (users.length >= 2 && featureOn(Feature.users)) {
      current = users.any((u) => u.id == keepUserId) ? keepUserId : null;
    }
    final sync = SyncRepository(db);
    if (await sync.currentUserId() != current) {
      await sync.setCurrentUser(current);
    }
    return UserSession(users: users, roles: roles, currentId: current);
  }
}

/// THE CUSTOMER'S SCREEN IS ON TOP (the price checker a shop leaves on its
/// counter): true while it shows. In a shop with users the session is
/// LOCKED for as long — nobody is signed in on a phone handed to customers
/// — but the sign-in screen stays out of the way until the price checker
/// is left; leaving it is then signing in again (`UserLockGate`).
class CustomerScreenNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool showing) {
    if (ref.mounted && state != showing) state = showing;
  }
}

final customerScreenProvider =
    NotifierProvider<CustomerScreenNotifier, bool>(CustomerScreenNotifier.new);

/// The session of the running app. The real app starts it with what
/// `AppStart.load` read; a test that does not care gets [UserSession.none]
/// and never touches the database.
///
/// AUTO-LOCK: in a multi-user shop the session locks (back to the sign-in
/// screen) after the "lock again after" time without a touch — the same
/// setting as everything else the PIN opens. The time is also checked
/// against the clock when the app comes back to the front, so a phone left
/// with its screen off for longer than that is locked when it wakes. It
/// does NOT lock on every trip to the background: a cashier who lets the
/// screen sleep between two customers would be typing a PIN all day.
class UserSessionNotifier extends Notifier<UserSession> {
  UserSessionNotifier([this._initial = UserSession.none]);

  final UserSession _initial;
  Timer? _timer;
  PinStamp? _touchedAt;

  @override
  UserSession build() {
    _timer?.cancel();
    _touchedAt = null;
    ref
      ..onDispose(() => _timer?.cancel())
      // Back in front (however the app was left): timers may not have run.
      ..listen(pinResumeSignalProvider, (_, _) => _checkIdle())
      ..listen(pinLockSignalProvider, (_, _) => _checkIdle());
    if (_initial.multiUser && _initial.currentId != null) {
      Future.microtask(touch);
    }
    return _initial;
  }

  Duration get _timeout => Duration(
        minutes: ref.read(pinAutoLockMinutesProvider).value ??
            PinAutoLock.defaultMinutes,
      );

  void _checkIdle() {
    final touched = _touchedAt;
    if (touched != null &&
        state.multiUser &&
        state.currentId != null &&
        ref.read(pinClockProvider).passed(touched, _timeout)) {
      unawaited(lock());
    }
  }

  /// The user did something. Only means anything while somebody is signed
  /// in to a multi-user shop.
  void touch() {
    if (!ref.mounted) return;
    if (!state.multiUser || state.currentId == null) return;
    _timer?.cancel();
    _timer = Timer(_timeout, () => unawaited(lock()));
    _touchedAt = ref.read(pinClockProvider).stamp();
  }

  Future<void> _enter(int userId) async {
    await ref.read(syncRepositoryProvider).setCurrentUser(userId);
    if (!ref.mounted) return;
    state = state.withCurrent(userId);
    touch();
  }

  /// One PIN attempt of [userId] on the sign-in screen. Signed in when the
  /// answer is [PinCorrect].
  Future<PinCheck> signIn(int userId, String pin) async {
    final result = await ref.read(userRepositoryProvider).verifyPin(userId, pin);
    if (result is PinCorrect) await _enter(userId);
    return result;
  }

  /// Signs [userId] in without asking: for the primary owner who has just
  /// chosen a new PIN with the recovery code ("Forgot PIN?") — choosing it
  /// counts as entering it, as everywhere.
  Future<void> signInVerified(int userId) async {
    if (state.users.any((u) => u.id == userId)) await _enter(userId);
  }

  /// Back to the sign-in screen ("Switch user", or the auto-lock). Nothing
  /// happens in a shop that is not multi-user.
  Future<void> lock() async {
    _timer?.cancel();
    _timer = null;
    _touchedAt = null;
    if (!state.multiUser || state.currentId == null) return;
    state = state.withCurrent(null);
    // Whatever a PIN or a manager opened closes with the session.
    ref.read(pinLockSignalProvider.notifier).lockNow();
    await ref.read(syncRepositoryProvider).setCurrentUser(null);
  }

  /// Reads the users and roles again (after one was added, changed,
  /// removed). Whoever is signed in stays signed in while they still can.
  Future<void> reload() async {
    final next = await UserSession.load(
      ref.read(databaseProvider).db,
      keepUserId: state.currentId,
    );
    if (!ref.mounted) return;
    state = next;
    if (next.multiUser && next.currentId != null) {
      touch();
    } else {
      _timer?.cancel();
      _timer = null;
      _touchedAt = null;
    }
  }
}

final userSessionProvider =
    NotifierProvider<UserSessionNotifier, UserSession>(UserSessionNotifier.new);

/// Whether this shop asks who is using the app. False = everything is as it
/// was before users existed.
final multiUserProvider = Provider<bool>(
  (ref) => ref.watch(userSessionProvider.select((s) => s.multiUser)),
);

/// Whether the signed-in user may do [permission] (always, without users).
final allowsProvider = Provider.family<bool, Permission>(
  (ref, permission) =>
      ref.watch(userSessionProvider.select((s) => s.allows(permission))),
);
