/// "STOP SELLING IF THE MAIN DEVICE HAS NOT BEEN SEEN" (app 1.4.1;
/// docs/sync-design.md §11.3, "Decisions" Q13).
///
/// A CLIENT of a shop that has not reached the main device for longer than
/// the shop allows (`SettingsKeys.syncHubAbsenceDays`, 7–60 days, default
/// 30) is treated like an expired license: it keeps all its data, opens
/// everything, exports and backs up, goes on trying to sync and sends what
/// it still holds — and does not sell, take back, or write the debt ledger.
/// The Owner can allow it that many more days on the device itself; the
/// first meeting with the main device ends the matter either way.
///
/// The main device and a device that never paired have no such rule.
library;

/// What the rule says about this device at one moment. Pure: worked out
/// from four facts, so the rule is tested without a database or a clock.
class HubAbsence {
  const HubAbsence({
    required this.now,
    required this.limitDays,
    required this.lastSeen,
    this.extendedUntil,
  });

  /// No rule at all (the main device, a device on its own, a client whose
  /// database says nothing about when it joined).
  static final HubAbsence none = HubAbsence(
    now: DateTime.utc(2000),
    limitDays: 0,
    lastSeen: null,
  );

  /// From this many days before selling stops, the device says so.
  static const int warnDays = 3;

  /// The moment this was worked out at (UTC).
  final DateTime now;

  /// The shop's limit, in days.
  final int limitDays;

  /// When the main device was last reached — or, for a device that has not
  /// connected since it joined, when it joined. Null = no rule.
  final DateTime? lastSeen;

  /// Until when the Owner allowed this device to go on (null = not at all).
  final DateTime? extendedUntil;

  bool get applies => lastSeen != null;

  /// When selling stops: the limit after the last meeting, or the end of
  /// the Owner's extension when that is later.
  DateTime? get deadline {
    final seen = lastSeen;
    if (seen == null) return null;
    final byRule = seen.add(Duration(days: limitDays));
    final extended = extendedUntil;
    return extended != null && extended.isAfter(byRule) ? extended : byRule;
  }

  /// The device has stopped selling.
  bool get blocked {
    final end = deadline;
    return end != null && !now.isBefore(end);
  }

  /// The device sells only because the Owner extended it.
  bool get onExtension {
    final seen = lastSeen;
    final extended = extendedUntil;
    return seen != null &&
        extended != null &&
        !blocked &&
        !now.isBefore(seen.add(Duration(days: limitDays)));
  }

  /// Whole days since the main device was last reached.
  int get daysAbsent {
    final seen = lastSeen;
    if (seen == null) return 0;
    final days = now.difference(seen).inDays;
    return days < 0 ? 0 : days;
  }

  /// How many days are left before selling stops, as a person counts them:
  /// by the calendar of this device — 0 = it stops today, 1 = tomorrow.
  /// Null with no rule; 0 once it has stopped.
  int? get daysLeft {
    final end = deadline;
    if (end == null) return null;
    if (blocked) return 0;
    final last = end.toLocal();
    final today = now.toLocal();
    // Dates only, compared in UTC: a day of 23 or 25 hours (the clocks
    // changed) must not make it one day more or less.
    final days = DateTime.utc(last.year, last.month, last.day)
        .difference(DateTime.utc(today.year, today.month, today.day))
        .inDays;
    return days < 0 ? 0 : days;
  }

  /// The countdown is due: selling stops within [warnDays] days.
  bool get warns {
    final left = daysLeft;
    return left != null && !blocked && left <= warnDays;
  }

  @override
  String toString() => !applies
      ? 'HubAbsence(none)'
      : 'HubAbsence(seen $lastSeen, limit $limitDays d, '
          'until $extendedUntil, ${blocked ? 'BLOCKED' : 'left $daysLeft d'})';
}

/// This client has not reached the main device for too long: it does not
/// sell, take back or write the debt ledger until it connects again — or
/// the Owner allows it more days. Thrown BEFORE anything is written.
class HubAbsentException implements Exception {
  const HubAbsentException(this.absence);

  final HubAbsence absence;

  @override
  String toString() =>
      'HubAbsentException(${absence.daysAbsent} days, limit ${absence.limitDays})';
}
