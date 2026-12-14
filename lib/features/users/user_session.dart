import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../data/repositories/pin_repository.dart';
import '../../data/repositories/settings_repository.dart';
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
///
/// SEVERAL DEVICES (app 1.4.5):
/// - A COUNTER FOLLOWS ITS SHOP: on a client the shop has users as soon as
///   the main device made a second one — whatever the counter's own licence
///   says. (Its users, roles and PINs come from the main device; a counter
///   whose licence lacks the feature must not be the one phone of the shop
///   where everybody may do everything.)
/// - A COUNTER OF A SHOP WITHOUT USERS ([openCounter]) is an open till: it
///   sells for cash, on credit and with part payments, takes payments,
///   records returns, voids and expenses, runs its shifts and adds
///   customers WITHOUT A PIN. What stays the owner's
///   (`ownerAreaPermissions`: settings, users, backup, devices) asks for
///   the shop's PIN, and what only a PIN ever opened (a card code in full,
///   a ledger reversal) still does. Products and prices on such a counter
///   follow one switch of the main device ([countersCatalog]).
/// - THE PIN WHEN THE APP OPENS ([pinAtOpen], a setting of each device, off
///   unless switched on): a shop without users opens straight on the home
///   screen; with the setting on — and a PIN to ask for — the app starts
///   behind the shop's PIN ([appLocked]). A shop WITH users always starts on
///   "Who is selling?".
class UserSession {
  const UserSession({
    this.users = const [],
    this.roles = const {},
    this.currentId,
    this.countersCatalog = true,
    this.pinAtOpen = false,
    this.appLocked = false,
  });

  /// No users: a shop as it always was.
  static const UserSession none = UserSession();

  /// The users who can sign in, the primary owner first.
  final List<AppUser> users;

  /// Every role, by id.
  final Map<int, Role> roles;

  /// Who is signed in; null = nobody (no users, or the sign-in screen).
  final int? currentId;

  /// The main device's switch "Other devices can add products and change
  /// prices" (on unless switched off). Only asked on a counter of a shop
  /// without users — with users, the roles say it.
  final bool countersCatalog;

  /// "Ask for a PIN when the app opens" is on for this device AND the shop
  /// has a PIN to ask for.
  final bool pinAtOpen;

  /// The app is behind the shop's PIN (a shop without users, [pinAtOpen]).
  final bool appLocked;

  AppUser? get current {
    for (final user in users) {
      if (user.id == currentId) return user;
    }
    return null;
  }

  Role? roleOf(AppUser? user) => user == null ? null : roles[user.roleId];

  Role? get role => roleOf(current);

  /// Whether a shop with [count] users who can sign in asks who is there:
  /// two or more, and the license has the feature — or this device is a
  /// counter, which follows its shop.
  static bool _asksWho(int count) =>
      count >= 2 && (featureOn(Feature.users) || DeviceGate.isClient);

  /// Two or more users can sign in (and the license has the feature, or
  /// this is a counter of a shop that has users).
  bool get multiUser => _asksWho(users.length);

  /// The sign-in screen is up: nobody is signed in although somebody must
  /// be — or, without users, the app is behind the shop's PIN.
  bool get locked => multiUser ? current == null : appLocked;

  /// A counter of a shop without users: the open till (see the class).
  bool get openCounter => !multiUser && DeviceGate.isClient;

  /// THE question about the signed-in user. Without users: yes — except,
  /// on a counter, products and prices while the main device has switched
  /// them off for the other devices.
  bool allows(Permission permission) {
    if (multiUser) return role?.allows(permission) ?? false;
    return countersCatalog ||
        !DeviceGate.isClient ||
        !catalogPermissions.contains(permission);
  }

  /// Either of [permissions] is enough.
  bool allowsAny(Iterable<Permission> permissions) => permissions.any(allows);

  /// HOW MUCH OF A LIST whoever is signed in sees. Without users: all of
  /// it. With users and nobody signed in: nothing but their own (there is
  /// nobody — the lists are behind the sign-in screen anyway).
  DataScope scopeOf(ScopeArea area) => !multiUser
      ? DataScope.all
      : (role?.scopeOf(area) ?? DataScope.own);

  /// [scopeOf] as what a list's query needs.
  ListScope listScope(ScopeArea area) => switch (scopeOf(area)) {
        DataScope.all => ListScope.all,
        DataScope.device => const ListScope(thisDeviceOnly: true),
        DataScope.own => ListScope(userId: currentId ?? -1),
      };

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

  UserSession withCurrent(int? userId) => UserSession(
        users: users,
        roles: roles,
        currentId: userId,
        countersCatalog: countersCatalog,
        pinAtOpen: pinAtOpen,
        // Signing in is entering a PIN.
        appLocked: userId == null && appLocked,
      );

  UserSession withAppLocked(bool locked) => UserSession(
        users: users,
        roles: roles,
        currentId: currentId,
        countersCatalog: countersCatalog,
        pinAtOpen: pinAtOpen,
        appLocked: locked && pinAtOpen && !multiUser,
      );

  /// Reads the users and roles of [db] and decides who is signed in:
  /// - no user can sign in: nobody;
  /// - ONE user: that one — there is nobody to tell them apart from, so
  ///   nobody is asked, and what they write carries their name;
  /// - several: [keepUserId] when that user can still sign in, otherwise
  ///   nobody (the sign-in screen).
  ///
  /// The answer is written to `local_state.user_id`: it is what the
  /// database stamps on every row from now on (`SyncSchema`).
  ///
  /// [lockAtOpen]: this is a new start of the app — with "Ask for a PIN
  /// when the app opens" on, a shop without users starts behind its PIN.
  /// [appLocked]: the app was behind the PIN when this was read again.
  static Future<UserSession> load(
    Database db, {
    int? keepUserId,
    bool lockAtOpen = false,
    bool appLocked = false,
  }) async {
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
    } else if (_asksWho(users.length)) {
      current = users.any((u) => u.id == keepUserId) ? keepUserId : null;
    }
    final sync = SyncRepository(db);
    if (await sync.currentUserId() != current) {
      await sync.setCurrentUser(current);
    }
    final settings = SettingsRepository(db);
    final stored = await settings.getAll();
    bool on(String key) =>
        (stored[key] ?? SettingsKeys.defaults[key] ?? '0') == '1';
    final pinAtOpen = on(SettingsKeys.askPinOnOpen) &&
        (stored[SettingsKeys.pinHash] ?? '').isNotEmpty;
    return UserSession(
      users: users,
      roles: roles,
      currentId: current,
      countersCatalog: on(SettingsKeys.countersCatalog),
      pinAtOpen: pinAtOpen,
      // (A shop without users usually has no user row at all: the lock is
      // the SHOP's PIN, whoever — if anybody — is in `users`.)
      appLocked:
          (lockAtOpen || appLocked) && pinAtOpen && !_asksWho(users.length),
    );
  }
}

/// What a list may show to whoever is signed in (`UserSession.listScope`):
/// everything, the rows of the device they work on, or the rows they
/// recorded themselves.
class ListScope {
  const ListScope({this.userId, this.thisDeviceOnly = false});

  /// No narrowing.
  static const ListScope all = ListScope();

  /// Only rows this user recorded; null = whoever recorded them.
  final int? userId;

  /// Only rows of the device the app runs on.
  final bool thisDeviceOnly;

  bool get isAll => userId == null && !thisDeviceOnly;

  @override
  bool operator ==(Object other) =>
      other is ListScope &&
      other.userId == userId &&
      other.thisDeviceOnly == thisDeviceOnly;

  @override
  int get hashCode => Object.hash(userId, thisDeviceOnly);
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
      ..listen(pinLockSignalProvider, (_, _) => _checkIdle())
      ..listen(appReturnSignalProvider, (_, back) {
        final since = back.awaySince;
        if (since != null) unawaited(_cameBack(since));
      });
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
    state = state.withCurrent(userId).withAppLocked(false);
    touch();
  }

  /// The app is in front again after having been away since [since]: with
  /// "ask for a PIN when the app opens" on (a shop without users), longer
  /// than the "lock again after" time away is a new opening of the app.
  /// Never while somebody is using it — a till does not lock between two
  /// customers.
  Future<void> _cameBack(PinStamp since) async {
    if (!state.pinAtOpen || state.multiUser || state.appLocked) return;
    // (Read only now: a shop that never switched this on never asks.)
    final known = ref.read(pinAutoLockMinutesProvider).value;
    final int minutes;
    if (known != null) {
      minutes = known;
    } else {
      var read = PinAutoLock.defaultMinutes;
      try {
        read = await ref.read(pinAutoLockMinutesProvider.future);
      } on Object {
        // The setting could not be read: the usual time.
      }
      if (!ref.mounted) return;
      minutes = read;
    }
    if (ref.read(pinClockProvider).passed(since, Duration(minutes: minutes))) {
      lockApp();
    }
  }

  /// "ASK FOR A PIN WHEN THE APP OPENS" (a shop without users): the app
  /// goes behind the shop's PIN again ([_cameBack]). Nothing happens with
  /// the setting off, without a PIN, or in a shop with users.
  void lockApp() {
    if (!ref.mounted) return;
    final next = state.withAppLocked(true);
    if (!next.appLocked || state.appLocked) return;
    state = next;
    // Whatever the PIN opened closes with it.
    ref.read(pinLockSignalProvider.notifier).lockNow();
  }

  /// One attempt at the SHOP's PIN on the app's lock ([UserSession
  /// .appLocked]) — with the shop PIN's own rules (five free attempts, then
  /// a lock that doubles). Open when the answer is [PinCorrect].
  Future<PinCheck> unlockApp(String pin) async {
    final result = await ref.read(pinRepositoryProvider).verify(pin);
    if (result is PinCorrect) appUnlocked();
    return result;
  }

  /// The app's lock opens without a PIN typed on it: the owner has just
  /// chosen a new one with the recovery code — choosing it counts as
  /// entering it, as everywhere.
  void appUnlocked() {
    if (!ref.mounted || !state.appLocked) return;
    state = state.withAppLocked(false);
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
  ///
  /// ON A COUNTER (app 1.4.5: its users arrive while it runs) a shop that
  /// had no users until now signs NOBODY in: with the Owner's row alone
  /// the session carried the Owner's name — nobody was asked — and the
  /// person at the counter must not become the Owner of a shop with users
  /// because the second user was made on the main device. (On the main
  /// device it is the Owner who made that user, behind the PIN: they stay.)
  Future<void> reload() async {
    final keep = DeviceGate.isClient && !state.multiUser
        ? null
        : state.currentId;
    final next = await UserSession.load(
      ref.read(databaseProvider).db,
      keepUserId: keep,
      appLocked: state.appLocked,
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

/// What the list of [area] may show to whoever is signed in.
final listScopeProvider = Provider.family<ListScope, ScopeArea>(
  (ref, area) =>
      ref.watch(userSessionProvider.select((s) => s.listScope(area))),
);
