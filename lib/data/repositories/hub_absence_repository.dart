import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/licensing/license_status.dart';
import '../../domain/models/device_removed.dart';
import '../../domain/models/hub_absence.dart';
import '../../domain/models/voucher.dart';
import '../sync/hand_in.dart';
import '../sync/sync_store.dart';
import 'audit_repository.dart';
import 'settings_repository.dart';
import 'sync_repository.dart';

/// THE RULE "A CLIENT THAT HAS NOT MET THE MAIN DEVICE STOPS SELLING"
/// (app 1.4.1, `HubAbsence`), read from this device's own database.
///
/// WHAT COUNTS AS "MET": the newest of the three things the connection
/// writes down — the last greeting (`SyncStore.lastSeenAt`), the last rows
/// taken (`SyncStore.lastSyncAt`) and "the main device is at the other end
/// right now" (`SyncStore.hubLiveAt`, written every few seconds while
/// connected). A device that has not connected since it joined counts from
/// the moment it joined — the join itself writes the first two, and a
/// database that holds neither falls back to its own row in `devices`
/// (`paired_at`). A client whose database knows none of these is not
/// stopped: the rule must never hit a device that has just joined.
///
/// THE CLOCK is the one handed in: the app gives the licensing clock
/// (`LicenseService.now`), which does not follow a date that was set back.
class HubAbsenceRepository {
  HubAbsenceRepository(this._db, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DatabaseExecutor _db;
  final DateTime Function() _clock;

  /// When the Owner's extension was given (epoch ms) — beside
  /// `SyncStore.absenceExtendedUntil`, so that the extension ends with the
  /// first meeting AFTER it, whatever the shop's limit is by then.
  static const String grantedAtKey = 'absence_granted_at';

  /// THE SHOP DAY FOR WHICH THE WARNING WAS PUT AWAY ("Hide for today"),
  /// kept on this device (app 1.4.2) so that it stays away when the app is
  /// closed and opened again — until the next shop day, when it is back.
  static const String hiddenDayKey = 'absence_hidden';

  /// THE DAY A COUNTDOWN LINE STANDS FOR, as it is remembered: the
  /// deadline it counts down to and how many days are left. The next day
  /// one day fewer is left, and a device that met the main device (or was
  /// allowed more days) has another deadline: either way the line is back.
  static String dayOf(HubAbsence absence) =>
      '${absence.deadline?.millisecondsSinceEpoch}:${absence.daysLeft}';

  /// The shop day the warning was hidden for; null = never, or forgotten.
  Future<String?> hiddenDay() => SyncStore(_db).readString(hiddenDayKey);

  /// "Hide for today": the warning stays away for the shop day [day].
  Future<void> hideForDay(String day) =>
      SyncStore(_db).write(hiddenDayKey, day);

  /// The shop's limit in days (7–60, default 30).
  Future<int> limitDays() async {
    final days = await SettingsRepository(_db).getInt(
      SettingsKeys.syncHubAbsenceDays,
      fallback: 30,
    );
    return days
        .clamp(
          SettingsKeys.syncHubAbsenceDaysMin,
          SettingsKeys.syncHubAbsenceDaysMax,
        )
        .toInt();
  }

  /// What the rule says now. [HubAbsence.none] on a device that is not a
  /// client.
  Future<HubAbsence> status() async {
    _removed = false;
    final identity = await SyncRepository(_db).identity();
    if (identity == null || identity.role != DeviceRole.client) {
      return HubAbsence.none;
    }
    final store = SyncStore(_db);
    // One read for all of it: this stands in front of every sale.
    final known = <String, int>{
      for (final row in await _db.query(
        'sync_state',
        columns: ['key', 'value'],
        where: 'key IN (?, ?, ?, ?, ?, ?)',
        whereArgs: const [
          SyncStore.lastSeenAt,
          SyncStore.lastSyncAt,
          SyncStore.hubLiveAt,
          SyncStore.absenceExtendedUntil,
          grantedAtKey,
          RemovedDevice.key,
        ],
      ))
        if (row['value'] is int) row['key']! as String: row['value']! as int,
    };
    // REMOVED FROM THE SHOP (app 1.4.3): this rule is not what stops it —
    // [ensurePresent] says what does.
    if ((known[RemovedDevice.key] ?? 0) != 0) {
      _removed = true;
      return HubAbsence.none;
    }
    var seen = 0;
    for (final key in const [
      SyncStore.lastSeenAt,
      SyncStore.lastSyncAt,
      SyncStore.hubLiveAt,
    ]) {
      final at = known[key] ?? 0;
      if (at > seen) seen = at;
    }
    if (seen <= 0) {
      final rows = await _db.query(
        'devices',
        columns: ['paired_at'],
        where: 'device_no = ?',
        whereArgs: [identity.deviceNo],
        limit: 1,
      );
      seen = rows.isEmpty ? 0 : (rows.first['paired_at'] as int?) ?? 0;
    }
    if (seen <= 0) return HubAbsence.none;

    var until = known[SyncStore.absenceExtendedUntil] ?? 0;
    if (until > 0 && seen > (known[grantedAtKey] ?? 0)) {
      // The main device was met after the Owner extended: the extension
      // has done its work and is gone.
      until = 0;
      try {
        await store.write(SyncStore.absenceExtendedUntil, null);
        await store.write(grantedAtKey, null);
      } on Object {
        // (Read inside a transaction that is being rolled back, a database
        // that is closing: it is ignored the next time just the same.)
      }
    }
    return HubAbsence(
      now: _clock().toUtc(),
      limitDays: await limitDays(),
      lastSeen: DateTime.fromMillisecondsSinceEpoch(seen, isUtc: true),
      extendedUntil: until > 0
          ? DateTime.fromMillisecondsSinceEpoch(until, isUtc: true)
          : null,
    );
  }

  /// What the last [status] found: this device was removed from its shop.
  bool _removed = false;

  /// Throws [HubAbsentException] when this device has stopped selling —
  /// and [DeviceRemovedException] when it was removed from its shop (app
  /// 1.4.3: it sells nothing more, whatever the day; found with the same
  /// one read).
  Future<void> ensurePresent() async {
    final absence = await status();
    if (_removed) throw const DeviceRemovedException();
    if (absence.blocked) throw HubAbsentException(absence);
  }

  /// THE OWNER ALLOWS THIS DEVICE TO GO ON: for the shop's limit again,
  /// counted from now. Written to the audit log — which goes up to the main
  /// device with everything else this device made — with until when, for
  /// how many days and, when somebody else's PIN allowed it, whose
  /// ([approvedBy]); [confirmedWithoutPin] = the shop has no PIN at all and
  /// the extension was only confirmed. Whoever is signed in is stamped on
  /// the line by the database, like on every line.
  ///
  /// Nothing happens (and [HubAbsence.none] comes back) on a device that is
  /// not a client.
  Future<HubAbsence> extend({
    String? approvedBy,
    bool confirmedWithoutPin = false,
  }) async {
    Future<HubAbsence> body(DatabaseExecutor txn) async {
      final rule = HubAbsenceRepository(txn, clock: _clock);
      final before = await rule.status();
      if (!before.applies) return before;
      final now = _clock().toUtc();
      final days = await rule.limitDays();
      final until = now.add(Duration(days: days));
      final store = SyncStore(txn);
      await store.write(
        SyncStore.absenceExtendedUntil,
        until.millisecondsSinceEpoch,
      );
      await store.write(grantedAtKey, now.millisecondsSinceEpoch);
      await AuditRepository(txn).log(
        AuditAction.hubAbsenceExtend,
        entityType: 'device',
        details: {
          'days': days,
          'until': until.millisecondsSinceEpoch,
          'absent_days': before.daysAbsent,
          'approved_by': approvedBy,
          'no_pin': confirmedWithoutPin ? 1 : null,
        },
      );
      return rule.status();
    }

    final db = _db;
    if (db is Database) return db.transaction(body);
    return body(db);
  }
}

/// WHAT STANDS IN FRONT OF EVERY SALE, EVERY RETURN OR VOID AND EVERY ENTRY
/// OF THE DEBT LEDGER: the license ([license], when the app has one) and
/// then — on a client of a shop — "the main device was met recently enough"
/// ([HubAbsenceRepository]). Printing and exporting ask the license alone:
/// a device that has stopped selling still reads and prints everything.
///
/// The repositories take it where they took the license service
/// (`guard:`), so every write the license covers is covered by both.
class SellingGuard implements LicenseGuard {
  SellingGuard(DatabaseExecutor db, {this.license, DateTime Function()? clock})
      : _absence = HubAbsenceRepository(db, clock: clock);

  final LicenseGuard? license;
  final HubAbsenceRepository _absence;

  @override
  Future<void> ensureCanSell() async {
    await license?.ensureCanSell();
    await _absence.ensurePresent();
  }

  @override
  Future<void> ensureCanRecordDebt() async {
    await license?.ensureCanRecordDebt();
    await _absence.ensurePresent();
  }

  @override
  Future<void> ensureCanPrint() async => license?.ensureCanPrint();

  @override
  Future<void> saleSaved() async => license?.saleSaved();
}
