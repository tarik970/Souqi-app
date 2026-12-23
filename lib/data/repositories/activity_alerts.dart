import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/activity.dart';
import '../../domain/models/voucher.dart';
import '../db/migrations/migration_v16.dart';
import 'activity_repository.dart';
import 'settings_repository.dart';

/// The limits of the alerts, as the shop set them; null = that one is off.
class AlertLimits {
  const AlertLimits({
    this.voids,
    this.discountBp,
    this.discountAmount,
    this.belowCost = false,
    this.shortage,
    this.priceBackMinutes,
    this.offlineMinutes,
    this.wrongPins,
    this.inSummary = true,
  });

  factory AlertLimits.of(Map<String, String> settings) {
    String read(String key) =>
        settings[key] ?? SettingsKeys.defaults[key] ?? '';
    int? limit(String key, {int least = 1}) {
      final value = int.tryParse(read(key));
      return value == null || value < least ? null : value;
    }

    return AlertLimits(
      voids: limit(SettingsKeys.alertVoids),
      discountBp: limit(SettingsKeys.alertDiscountBp),
      discountAmount: limit(SettingsKeys.alertDiscountAmount),
      belowCost: read(SettingsKeys.alertBelowCost) == '1',
      shortage: limit(SettingsKeys.alertShortage, least: 0),
      priceBackMinutes: limit(SettingsKeys.alertPriceBack),
      offlineMinutes: limit(SettingsKeys.alertOffline),
      wrongPins: limit(SettingsKeys.alertPin),
      inSummary: read(SettingsKeys.alertInSummary) == '1',
    );
  }

  final int? voids;
  final int? discountBp;
  final int? discountAmount;
  final bool belowCost;
  final int? shortage;
  final int? priceBackMinutes;
  final int? offlineMinutes;
  final int? wrongPins;
  final bool inSummary;
}

/// THE ALERTS (app 2.0.4): read out of the activity log each time — nothing is
/// stored but the limits and how far the owner has looked. By day (the day of
/// the shop's phone), newest first.
class ActivityAlerts {
  ActivityAlerts(this._db);

  final DatabaseExecutor _db;

  /// How far back the card on the home page looks. (What a counter sold
  /// while it was away arrives late, under the day it was sold.)
  static const int days = 14;

  Future<AlertLimits> limits() async =>
      AlertLimits.of(await SettingsRepository(_db).getAll());

  /// The alerts of the last [days] days with a line the owner has not seen.
  Future<List<ActivityAlert>> unseen({
    ActivityReach reach = (userId: null, deviceNo: null),
    DateTime? now,
  }) async {
    final seen = await SettingsRepository(_db).getInt(SettingsKeys.activitySeen);
    return [
      for (final alert in await recent(reach: reach, now: now))
        if (alert.newestId > seen) alert,
    ];
  }

  Future<List<ActivityAlert>> recent({
    ActivityReach reach = (userId: null, deviceNo: null),
    DateTime? now,
  }) {
    final today = (now ?? ShopClock.now()).toLocal();
    return between(
      DateTime(today.year, today.month, today.day - days + 1),
      DateTime(today.year, today.month, today.day + 1),
      reach: reach,
    );
  }

  /// Everything the log holds now has been looked at.
  Future<void> markSeen() async => SettingsRepository(_db)
      .setInt(SettingsKeys.activitySeen, await newestLine());

  /// The newest line of the log on this device, by the order it came in
  /// (0 = an empty log).
  Future<int> newestLine() async {
    final rows = await _db.rawQuery('SELECT MAX(id) AS id FROM audit_log');
    return (rows.first['id'] as int?) ?? 0;
  }

  /// The alerts of the lines from [from] (inclusive) to [to] (exclusive).
  Future<List<ActivityAlert>> between(
    DateTime from,
    DateTime to, {
    ActivityReach reach = (userId: null, deviceNo: null),
    AlertLimits? limits,
  }) async {
    final limit = limits ?? await this.limits();
    final names = await _deviceNames();
    int ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

    Future<List<_Line>> lines(
      AuditAction action, {
      String and = '',
      Duration before = Duration.zero,
    }) async {
      final rows = await _db.rawQuery(
        'SELECT a.id, a.created_at, a.created_by_user_id AS user_id, '
        'u.name AS user_name, a.device_id, a.amount_minor, a.product_id, '
        'a.product_name, a.entity_type, a.entity_id, a.details '
        'FROM audit_log a LEFT JOIN users u ON u.id = a.created_by_user_id '
        'WHERE a.action = ? AND a.created_at >= ? AND a.created_at < ? $and '
        'ORDER BY a.created_at, a.id',
        [action.db, ms(from.subtract(before)), ms(to)],
      );
      return [
        for (final row in rows)
          if (_Line(row) case final line)
            if (reach.deviceNo == null || line.deviceNo == reach.deviceNo)
              if (reach.userId == null ||
                  line.userId == reach.userId ||
                  line.about == reach.userId)
                line,
      ];
    }

    final out = <ActivityAlert>[];

    /// One alert for each person (else device) and day of [of].
    void grouped(
      ActivityAlertKind kind,
      List<_Line> of, {
      int least = 1,
      int? Function(List<_Line> lines)? amount,
      int? Function(List<_Line> lines)? basisPoints,
      int? Function(List<_Line> lines)? minutes,
      bool byUser = true,
    }) {
      final groups = <(DateTime, int?, int), List<_Line>>{};
      for (final line in of) {
        // A person is one, on whichever device; without users it is the
        // device.
        final user = byUser ? line.person : null;
        groups.putIfAbsent(
          (line.day, user, user == null ? line.deviceNo : -1),
          () => [],
        ).add(line);
      }
      for (final MapEntry(key: (day, user, _), value: lines)
          in groups.entries) {
        if (lines.length < least) continue;
        final last = lines.last;
        final devices = {for (final line in lines) line.deviceNo};
        out.add(
          ActivityAlert(
            kind: kind,
            day: day,
            newestId: lines.map((l) => l.id).reduce((a, b) => a > b ? a : b),
            at: last.at,
            count: lines.length,
            userId: user,
            userName: user == null ? null : last.personName,
            deviceNo: last.deviceNo,
            deviceName:
                devices.length == 1 ? names[last.deviceNo] : null,
            amountMinor: amount?.call(lines),
            basisPoints: basisPoints?.call(lines),
            minutes: minutes?.call(lines),
          ),
        );
      }
    }

    int sum(List<_Line> lines) =>
        lines.fold(0, (total, line) => total + (line.amount ?? 0).abs());
    int most(List<_Line> lines, int Function(_Line) of) =>
        lines.map(of).reduce((a, b) => a > b ? a : b);

    if (limit.voids case final least?) {
      grouped(
        ActivityAlertKind.voids,
        await lines(AuditAction.invoiceVoid),
        least: least,
        amount: sum,
      );
    }
    if (limit.discountBp != null || limit.discountAmount != null) {
      grouped(
        ActivityAlertKind.discount,
        [
          for (final line in await lines(AuditAction.saleDiscount))
            if ((limit.discountBp != null &&
                    line.number('discount_bp') > limit.discountBp!) ||
                (limit.discountAmount != null &&
                    (line.amount ?? 0) > limit.discountAmount!))
              line,
        ],
        amount: sum,
        basisPoints: (lines) => most(lines, (l) => l.number('discount_bp')),
      );
    }
    if (limit.belowCost) {
      grouped(
        ActivityAlertKind.belowCost,
        await lines(AuditAction.saleBelowCost),
        amount: sum,
      );
    }
    if (limit.shortage case final most?) {
      for (final line in await lines(
        AuditAction.shiftClose,
        and: 'AND a.amount_minor < ${-most}',
      )) {
        out.add(
          ActivityAlert(
            kind: ActivityAlertKind.shortage,
            day: line.day,
            newestId: line.id,
            at: line.at,
            // Whose drawer it was (another may have closed it).
            userName: line.details['user'] as String? ?? line.personName,
            deviceNo: line.deviceNo,
            deviceName: names[line.deviceNo],
            amountMinor: line.amount!.abs(),
          ),
        );
      }
    }
    if (limit.priceBackMinutes case final minutes?) {
      final within = Duration(minutes: minutes);
      final last = <(int?, Object?, Object?), List<_Line>>{};
      for (final line in await lines(AuditAction.priceChange, before: within)) {
        final of = last.putIfAbsent(
          (line.productId, line.details['package_id'], line.details['level']),
          () => [],
        )..removeWhere((l) => line.at.difference(l.at) > within);
        final back = of.where((first) =>
            first.details['from'] == line.details['to'] &&
            (first.details['currency_before'] ?? first.details['currency']) ==
                line.details['currency']);
        if (back.isNotEmpty && !line.at.isBefore(from)) {
          final first = back.first;
          out.add(
            ActivityAlert(
              kind: ActivityAlertKind.priceBack,
              day: line.day,
              newestId: line.id,
              at: line.at,
              userId: line.userId,
              userName: line.personName,
              deviceNo: line.deviceNo,
              deviceName: first.deviceNo == line.deviceNo
                  ? names[line.deviceNo]
                  : null,
              minutes: line.at.difference(first.at).inMinutes,
              productId: line.productId,
              productName: line.productName,
            ),
          );
          // (There and back is one story; the next change begins another.)
          of.clear();
          continue;
        }
        of.add(line);
      }
    }
    // (Only a shop with counters has sales out of reach.)
    if (limit.offlineMinutes != null && names.length > 1) {
      grouped(
        ActivityAlertKind.offline,
        [
          for (final line in await lines(
            AuditAction.sale,
            and: "AND a.device_id <> '0' AND a.details LIKE "
                "'%\"offline_minutes\"%'",
          ))
            if (line.number('offline_minutes') >= limit.offlineMinutes!) line,
        ],
        byUser: false,
        amount: sum,
        minutes: (lines) => most(lines, (l) => l.number('offline_minutes')),
      );
    }
    if (limit.wrongPins case final least?) {
      grouped(
        ActivityAlertKind.pinFailed,
        await lines(AuditAction.pinFailed),
        least: least,
      );
    }
    return out..sort((a, b) => b.at.compareTo(a.at));
  }

  /// The shop's devices by number — none in a shop with one device.
  Future<Map<int, String>> _deviceNames() async {
    final rows = await _db.query(
      'devices',
      columns: ['device_no', 'name', 'prefix'],
    );
    if (rows.length < 2) return const {};
    return {
      for (final row in rows)
        row['device_no']! as int: [
          for (final part in [row['prefix'], row['name']])
            if (part is String && part.trim().isNotEmpty) part.trim(),
        ].join(' · '),
    };
  }
}

/// One line of the log, as far as an alert needs it.
class _Line {
  _Line(this._row);

  final Map<String, Object?> _row;

  late final Map<String, Object?> details =
      MigrationV16.detailsOf(_row['details']);

  int get id => _row['id']! as int;

  late final DateTime at = DateTime.fromMillisecondsSinceEpoch(
    _row['created_at']! as int,
    isUtc: true,
  );

  late final DateTime day = () {
    final local = at.toLocal();
    return DateTime(local.year, local.month, local.day);
  }();

  int? get userId => _row['user_id'] as int?;

  int get deviceNo => int.tryParse('${_row['device_id'] ?? 0}') ?? 0;

  int? get amount => _row['amount_minor'] as int?;

  int? get productId => _row['product_id'] as int?;

  String? get productName => _row['product_name'] as String?;

  /// The user the line is about (a wrong PIN: nobody is signed in then).
  int? get about =>
      _row['entity_type'] == 'user' ? _row['entity_id'] as int? : null;

  int? get person => about ?? userId;

  String? get personName => about == null
      ? _row['user_name'] as String?
      : details['user'] as String? ?? _row['user_name'] as String?;

  int number(String key) => switch (details[key]) {
        final int value => value,
        _ => 0,
      };
}
