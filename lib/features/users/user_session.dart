import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../data/repositories/audit_repository.dart';
import '../../data/repositories/pin_repository.dart';
import '../../data/repositories/settings_repository.dart';
import '../../data/repositories/sync_repository.dart';
import '../../data/repositories/user_repository.dart';
import '../../data/sync/sync_store.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/voucher.dart';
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
///   behind the shop's PIN ([appLocked]).
///
/// WHO STAYS SIGNED IN (app 1.4.6). Whoever entered their PIN stays signed
/// in on this device — when the app is closed and opened again too — until
/// they close their shift or somebody taps "Switch user" ([remembered]);
/// with the device's setting "Ask who is selling every time"
/// ([askEveryTime]) it is as it was: at every start, and after the "lock
/// again after" time. Being remembered is not having entered a PIN just
/// now: after a restart or that idle time the owner's part of the app and
/// the card codes ask for the user's own PIN again ([needsOwnPin]).
///
/// SIGNED OUT ON A COUNTER, whatever the setting (app 1.4.6): a user the
/// main device stopped or removed, or whose PIN it changed — as soon as the
/// change arrives. A shop whose LAST cashier was stopped still asks who is
/// there ([stopped]): its counters must not turn into open tills for the
/// very person who was shut out.
class UserSession {
  const UserSession({
    this.users = const [],
    this.roles = const {},
    this.currentId,
    this.countersCatalog = true,
    this.countersStock = true,
    this.pinAtOpen = false,
    this.appLocked = false,
    this.stopped = 0,
    this.askEveryTime = false,
    this.remembered = false,
    this.pinStale = false,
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

  /// The main device's switch "Other devices can count stock" (app 2.0.0;
  /// on unless switched off). Asked where [countersCatalog] is.
  final bool countersStock;

  /// "Ask for a PIN when the app opens" is on for this device AND the shop
  /// has a PIN to ask for.
  final bool pinAtOpen;

  /// The app is behind the shop's PIN (a shop without users: [pinAtOpen], or
  /// a counter whose shop had users until a moment ago).
  final bool appLocked;

  /// Users who were stopped but not removed: on a counter they still make
  /// this a shop that asks who is there.
  final int stopped;

  /// "Ask who is selling every time" is on for this device.
  final bool askEveryTime;

  /// The signed-in user stays signed in when the app starts again, and
  /// however long nobody touches it.
  final bool remembered;

  /// The signed-in user was remembered, or has not touched the app for the
  /// "lock again after" time: see [needsOwnPin].
  final bool pinStale;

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
  /// counter, which follows its shop. (A counter also counts the users who
  /// were [stopped]: see the class.)
  static bool _asksWho(int count, int stopped) => DeviceGate.isClient
      ? count >= 1 && count + stopped >= 2
      : count >= 2 && featureOn(Feature.users);

  /// Two or more users can sign in (and the license has the feature, or
  /// this is a counter of a shop that has users).
  bool get multiUser => _asksWho(users.length, stopped);

  /// The sign-in screen is up: nobody is signed in although somebody must
  /// be — or, without users, the app is behind the shop's PIN.
  bool get locked => multiUser ? current == null : appLocked;

  /// A counter of a shop without users: the open till (see the class).
  bool get openCounter => !multiUser && DeviceGate.isClient;

  /// THE question about the signed-in user. Without users: yes — except,
  /// on a counter, products and prices, and counting and writing off stock,
  /// while the main device has switched them off for the other devices.
  bool allows(Permission permission) {
    // A DISTRIBUTOR'S PHONE (app 2.0.7) does not hold them: not the
    // Owner's either.
    if (DeviceGate.isField && fieldPhonePermissions.contains(permission)) {
      return false;
    }
    if (multiUser) return role?.allows(permission) ?? false;
    if (!DeviceGate.isClient) return true;
    return (countersCatalog || !catalogPermissions.contains(permission)) &&
        (countersStock || !countersStockPermissions.contains(permission));
  }

  /// [permission] (null = an Owner's action) is theirs — but their PIN was
  /// entered too long ago for it: the owner's part of the app and the card
  /// codes ask for it again (`authorize`).
  bool needsOwnPin(Permission? permission) =>
      pinStale &&
      multiUser &&
      current != null &&
      (permission == null ||
          permission == Permission.cardCodes ||
          ownerAreaPermissions.contains(permission));

  /// Either of [permissions] is enough.
  bool allowsAny(Iterable<Permission> permissions) => permissions.any(allows);

  /// HOW MUCH OF A LIST whoever is signed in sees. Without users: all of
  /// it. With users and nobody signed in: nothing but their own (there is
  /// nobody — the lists are behind the sign-in screen anyway).
  ///
  /// THE STOCK ON A DISTRIBUTOR'S PHONE (app 2.0.7) is its own place,
  /// whoever looks: the others' never reached it.
  DataScope scopeOf(ScopeArea area) =>
      DeviceGate.isField && area == ScopeArea.stock
          ? DataScope.device
          : !multiUser
              ? DataScope.all
              : (role?.scopeOf(area) ?? DataScope.own);

  /// [scopeOf] as what a list's query needs.
  ListScope listScope(ScopeArea area) => switch (scopeOf(area)) {
        DataScope.all => ListScope.all,
        DataScope.device => const ListScope(thisDeviceOnly: true),
        DataScope.own => ListScope(userId: currentId ?? -1),
      };

  /// How much of the activity log whoever is signed in reads (app 2.0.4);
  /// null = none of it. Without users: all of it — the shop's PIN is in
  /// front of it.
  ActivityScope? get activityScope =>
      multiUser ? role?.activityScope : ActivityScope.all;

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

  UserSession _with({
    int? currentId,
    bool? appLocked,
    bool? remembered,
    bool? pinStale,
  }) =>
      UserSession(
        users: users,
        roles: roles,
        currentId: currentId,
        countersCatalog: countersCatalog,
        countersStock: countersStock,
        pinAtOpen: pinAtOpen,
        appLocked: appLocked ?? this.appLocked,
        stopped: stopped,
        askEveryTime: askEveryTime,
        remembered: remembered ?? this.remembered,
        pinStale: pinStale ?? this.pinStale,
      );

  /// [userId] has just entered their PIN; null = nobody is signed in.
  UserSession withCurrent(int? userId) => _with(
        currentId: userId,
        // Signing in is entering a PIN.
        appLocked: userId == null && appLocked,
        remembered: userId != null && !askEveryTime,
        pinStale: false,
      );

  UserSession withAppLocked(bool locked) => _with(
        currentId: currentId,
        appLocked: locked && pinAtOpen && !multiUser,
      );

  UserSession withRemembered(bool value) => _with(
        currentId: currentId,
        remembered: value && currentId != null && !askEveryTime,
      );

  UserSession withPinStale(bool value) =>
      _with(currentId: currentId, pinStale: value);

  /// Reads the users and roles of [db] and decides who is signed in:
  /// - no user can sign in: nobody;
  /// - ONE user: that one — there is nobody to tell them apart from, so
  ///   nobody is asked, and what they write carries their name;
  /// - several: [keepUserId] when that user can still sign in, otherwise
  ///   nobody (the sign-in screen). With [lockAtOpen] (the app starts) it is
  ///   the user this device remembers ([SessionMemory]), unless it asks
  ///   every time.
  ///
  /// ANOTHER PIN THAN THE ONE THEY SIGNED IN WITH signs a user out — on a
  /// counter at once, where it can only have come from the main device; on
  /// the main device, where a PIN is changed by whoever is signed in, at
  /// the next start if at all.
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
    final everybody = await repository.users();
    final users = [
      for (final user in everybody)
        if (user.canSignIn) user,
    ];
    final stopped = everybody.length - users.length;
    final roles = {
      for (final role in await repository.roles()) role.id!: role,
    };
    final settings = SettingsRepository(db);
    final stored = await settings.getAll();
    bool on(String key) =>
        (stored[key] ?? SettingsKeys.defaults[key] ?? '0') == '1';
    final hasPin = (stored[SettingsKeys.pinHash] ?? '').isNotEmpty;
    final askEveryTime = on(SettingsKeys.askWhoEveryTime);
    final asks = _asksWho(users.length, stopped);
    final memory = await SessionMemory.read(db);
    int? current;
    var remembered = false;
    var pinStale = false;
    if (asks) {
      var keep = keepUserId;
      if (keep == null && lockAtOpen && !askEveryTime && memory.goesOn) {
        keep = memory.userId;
        pinStale = true;
      }
      current = users.any((u) => u.id == keep) ? keep : null;
      if (current != null) {
        final pin = await SessionMemory.pinMark(db, current);
        final known = memory.userId == current;
        if (known &&
            memory.pin != pin &&
            (lockAtOpen || DeviceGate.isClient)) {
          current = null;
        } else {
          remembered = !askEveryTime && (!known || memory.goesOn);
          await SessionMemory(current, pin, goesOn: !known || memory.goesOn)
              .write(db);
        }
      }
      if (current == null) {
        pinStale = false;
        await SessionMemory.nobody.write(db);
      }
    } else if (users.length == 1) {
      current = users.first.id;
    }
    // A COUNTER WHOSE SHOP HAD USERS until now (the last one was removed,
    // not only stopped): the person who was signed in there must not find
    // an open till. It goes behind the shop's PIN, once.
    var shutOut = false;
    if (!asks && memory.shopHadUsers) {
      shutOut = DeviceGate.isClient && hasPin;
      if (!shutOut) await SessionMemory.forget(db);
    }
    final sync = SyncRepository(db);
    if (await sync.currentUserId() != current) {
      await sync.setCurrentUser(current);
    }
    final pinAtOpen = on(SettingsKeys.askPinOnOpen) && hasPin;
    return UserSession(
      users: users,
      roles: roles,
      currentId: current,
      countersCatalog: on(SettingsKeys.countersCatalog),
      countersStock: on(SettingsKeys.countersStock),
      pinAtOpen: pinAtOpen,
      // (A shop without users usually has no user row at all: the lock is
      // the SHOP's PIN, whoever — if anybody — is in `users`.)
      appLocked: shutOut || (lockAtOpen || appLocked) && pinAtOpen && !asks,
      stopped: stopped,
      askEveryTime: askEveryTime,
      remembered: remembered,
      pinStale: pinStale,
    );
  }
}

/// WHO WAS SIGNED IN ON THIS DEVICE, as its own `sync_state` keeps it
/// (`SyncStore.sessionUser`; never copied to another device, emptied by a
/// restore): the user, a mark of the PIN they had, and whether the next
/// start of the app goes on with them.
class SessionMemory {
  const SessionMemory(this.userId, this.pin, {this.goesOn = true});

  /// The shop has users; nobody is signed in.
  static const SessionMemory nobody = SessionMemory(0, '', goesOn: false);

  /// Nothing is kept: a shop without users, a new or restored database.
  static const SessionMemory none = SessionMemory(-1, '', goesOn: false);

  final int userId;

  /// [pinMark] when they signed in.
  final String pin;
  final bool goesOn;

  bool get shopHadUsers => userId >= 0;

  static Future<SessionMemory> read(DatabaseExecutor db) async {
    final parts =
        (await SyncStore(db).readString(SyncStore.sessionUser))?.split(':');
    final id = parts == null ? null : int.tryParse(parts.first);
    if (id == null) return none;
    if (id == 0 || parts!.length != 3) return nobody;
    return SessionMemory(id, parts[1], goesOn: parts[2] == '1');
  }

  Future<void> write(DatabaseExecutor db) async {
    final value = userId <= 0 ? '0' : '$userId:$pin:${goesOn ? 1 : 0}';
    final store = SyncStore(db);
    if (await store.readString(SyncStore.sessionUser) == value) return;
    await store.write(SyncStore.sessionUser, value);
  }

  static Future<void> forget(DatabaseExecutor db) =>
      SyncStore(db).write(SyncStore.sessionUser, null);

  /// A mark that changes when the PIN of user [userId] does: of the salted
  /// hash that is stored, never of the PIN. (The primary owner's PIN is the
  /// shop's.)
  static Future<String> pinMark(DatabaseExecutor db, int userId) async {
    final rows = await db.query(
      'users',
      columns: ['is_primary', 'pin_hash'],
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (rows.isEmpty) return '';
    final hash = rows.first['is_primary'] == 1
        ? await SettingsRepository(db).getStringOrNull(SettingsKeys.pinHash)
        : rows.first['pin_hash'] as String?;
    return crypto.sha256
        .convert(utf8.encode('souqi-session:${hash ?? ''}'))
        .toString()
        .substring(0, 24);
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
///
/// APP 1.4.6: that is the device's setting "Ask who is selling every time".
/// Without it (the default) the user stays ([UserSession.remembered]) and
/// only the PIN they entered grows old ([UserSession.pinStale]).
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
      _idle();
    }
  }

  /// Nobody touched the app for the "lock again after" time.
  void _idle() {
    if (!state.remembered) {
      unawaited(lock(idle: true));
      return;
    }
    _timer?.cancel();
    _timer = null;
    _touchedAt = null;
    if (state.pinStale) return;
    state = state.withPinStale(true);
    // Whatever a PIN or a manager opened closes, as it would with the user.
    ref.read(pinLockSignalProvider.notifier).lockNow();
  }

  /// The signed-in user has entered their own PIN again ([UserSession
  /// .needsOwnPin]).
  void ownPinEntered() {
    if (!ref.mounted || state.currentId == null) return;
    state = state.withPinStale(false);
    touch();
  }

  /// WHOEVER CLOSES THEIR SHIFT GOES HOME (app 1.4.6): they finish what they
  /// are looking at — the report of the shift — but the next start of the
  /// app, and the idle time, ask who is selling. [on] = they opened a new
  /// one after all.
  Future<void> remember(bool on) async {
    final id = state.currentId;
    if (!state.multiUser || id == null) return;
    state = state.withRemembered(on);
    if (on) touch();
    await _oneAfterTheOther(() async {
      final db = ref.read(databaseProvider).db;
      final memory = await SessionMemory.read(db);
      if (memory.userId != id) return;
      await SessionMemory(id, memory.pin, goesOn: on).write(db);
    });
  }

  /// What is written about the session is written in order: a user signing
  /// in while the main device's change of the users is being read.
  Future<void> _writing = Future<void>.value();

  Future<T> _oneAfterTheOther<T>(Future<T> Function() work) {
    final turn = _writing.then((_) => work());
    _writing = turn.then((_) {}, onError: (Object _) {});
    return turn;
  }

  /// The user did something. Only means anything while somebody is signed
  /// in to a multi-user shop.
  void touch() {
    if (!ref.mounted) return;
    if (!state.multiUser || state.currentId == null) return;
    _timer?.cancel();
    _timer = Timer(_timeout, _idle);
    _touchedAt = ref.read(pinClockProvider).stamp();
  }

  /// Who came and who went, for the activity log (app 2.0.4).
  Future<void> _said(AuditAction action, int userId) =>
      _saidIn(ref.read(databaseProvider).db, action, userId);

  static Future<void> _saidIn(
    DatabaseExecutor db,
    AuditAction action,
    int userId, {
    bool idle = false,
  }) async {
    final user = await db.query(
      'users',
      columns: ['name'],
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (user.isEmpty) return;
    await AuditRepository(db).log(
      action,
      entityType: 'user',
      entityId: userId,
      details: {'user': user.first['name'], 'idle': idle ? 1 : null},
    );
  }

  Future<void> _enter(int userId) => _oneAfterTheOther(() async {
        if (!ref.mounted) return;
        final db = ref.read(databaseProvider).db;
        final again = state.currentId == userId;
        await ref.read(syncRepositoryProvider).setCurrentUser(userId);
        if (!again) await _said(AuditAction.signIn, userId);
        await SessionMemory(userId, await SessionMemory.pinMark(db, userId))
            .write(db);
        if (!ref.mounted) return;
        state = state.withCurrent(userId).withAppLocked(false);
        touch();
      });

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
    // (A counter whose last user was removed: the PIN was entered, it is a
    // shop without users from now on.)
    final db = ref.read(databaseProvider).db;
    unawaited(_oneAfterTheOther(() => SessionMemory.forget(db)));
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
  Future<void> lock({bool idle = false}) async {
    _timer?.cancel();
    _timer = null;
    _touchedAt = null;
    if (!state.multiUser || state.currentId == null) return;
    final leaving = state.currentId!;
    state = state.withCurrent(null);
    // Whatever a PIN or a manager opened closes with the session.
    ref.read(pinLockSignalProvider.notifier).lockNow();
    final sync = ref.read(syncRepositoryProvider);
    final db = ref.read(databaseProvider).db;
    await _oneAfterTheOther(() async {
      // (Somebody may have signed in since.)
      if (ref.mounted && state.currentId != null) return;
      // (Before the session is empty: the line carries who left.)
      await _saidIn(db, AuditAction.signOut, leaving, idle: idle);
      await sync.setCurrentUser(null);
      await SessionMemory.nobody.write(db);
    });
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
  ///
  /// (App 1.4.6) A user the main device stopped or removed, or whose PIN it
  /// changed, is signed out here — with everything a PIN had opened.
  Future<void> reload() => _oneAfterTheOther(() async {
        UserSession next;
        int? before;
        do {
          if (!ref.mounted) return;
          before = state.currentId;
          next = await UserSession.load(
            ref.read(databaseProvider).db,
            keepUserId: DeviceGate.isClient && !state.multiUser ? null : before,
            appLocked: state.appLocked,
          );
          if (!ref.mounted) return;
          // "Switch user" was tapped while this was read: once more.
        } while (state.currentId != before);
        final signedOut =
            state.multiUser && before != null && next.currentId != before;
        final stale = state.pinStale && next.currentId == before;
        state = stale ? next.withPinStale(true) : next;
        if (signedOut) ref.read(pinLockSignalProvider.notifier).lockNow();
        if (next.multiUser && next.currentId != null) {
          touch();
        } else {
          _timer?.cancel();
          _timer = null;
          _touchedAt = null;
        }
      });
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
