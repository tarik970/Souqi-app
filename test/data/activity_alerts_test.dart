import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/data/repositories/activity_alerts.dart';
import 'package:souqi/data/repositories/activity_repository.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/daily_summary_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/activity.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/activity/alert_text.dart';
import 'package:souqi/l10n/generated/app_localizations_ar.dart';
import 'package:souqi/l10n/generated/app_localizations_en.dart';
import 'package:souqi/l10n/generated/app_localizations_tr.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';

/// THE ALERTS (app 2.0.4): each kind at its limit and just below it, each of
/// them off, who and which device they name, what "seen" means, and how they
/// read in the end-of-day summary.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting();
  });

  late TestShop shop;
  late Database db;
  late ActivityAlerts alerts;
  late SettingsRepository settings;
  late AppUser ahmad;

  final day = DateTime(2026, 11, 25);
  DateTime at(int hour, [int minute = 0]) => DateTime(2026, 11, 25, hour, minute);

  setUp(() async {
    shop = await TestShop.open();
    db = shop.db;
    alerts = ActivityAlerts(db);
    settings = SettingsRepository(db);
    final users = UserRepository(db);
    await PinRepository(settings).set('1234');
    await users.createPrimaryOwner(name: 'Tarek');
    ahmad = await users.createUser(
      name: 'Ahmad',
      roleId: (await users.roles())
          .firstWhere((r) => r.presetKey == RolePreset.cashier)
          .id!,
      pin: '5678',
    );
  });
  tearDown(() => shop.close());

  Future<int> write(
    AuditAction action, {
    DateTime? when,
    int? user,
    int? amount,
    int? product,
    Map<String, Object?> details = const {},
  }) async {
    await SyncRepository(db).setCurrentUser(user);
    final id = await AuditRepository(db).log(
      action,
      at: when ?? at(12),
      amountMinor: amount,
      productId: product,
      details: details,
    );
    await SyncRepository(db).setCurrentUser(null);
    return id;
  }

  /// A line another device wrote (0 = the main device).
  Future<void> fromDevice(int no, AuditAction action,
      {int? amount, String? details, DateTime? when}) async {
    await db.update('local_state', {'paused': 1});
    await db.insert('audit_log', {
      'created_at': (when ?? at(12)).toUtc().millisecondsSinceEpoch,
      'action': action.db,
      'device_id': '$no',
      'row_version': 1,
      'amount_minor': amount,
      'details': details,
    });
    await db.update('local_state', {'paused': 0});
  }

  Future<void> devices() async {
    for (final (no, name, prefix) in [(0, 'Main', 'A'), (1, 'Counter', 'B')]) {
      await db.insert('devices', {
        'device_no': no,
        'name': name,
        'prefix': prefix,
        'install_id': 'x$no',
        'paired_at': 1,
      });
    }
  }

  Future<List<ActivityAlert>> today([AlertLimits? limits]) => alerts.between(
        day,
        day.add(const Duration(days: 1)),
        limits: limits,
      );

  test('the limits: what the app starts with, what the shop chose, off',
      () async {
    var limits = await alerts.limits();
    expect(limits.voids, 3);
    expect(limits.discountBp, 2000);
    expect(limits.discountAmount, isNull);
    expect(limits.belowCost, isTrue);
    expect(limits.shortage, 0);
    expect(limits.priceBackMinutes, 30);
    expect(limits.offlineMinutes, 120);
    expect(limits.wrongPins, 3);
    expect(limits.inSummary, isTrue);
    await settings.setMany({
      SettingsKeys.alertVoids: '5',
      SettingsKeys.alertDiscountBp: '',
      SettingsKeys.alertBelowCost: '0',
      SettingsKeys.alertShortage: '',
      SettingsKeys.alertPin: 'nonsense',
    });
    limits = await alerts.limits();
    expect(limits.voids, 5);
    expect(limits.discountBp, isNull);
    expect(limits.belowCost, isFalse);
    expect(limits.shortage, isNull);
    expect(limits.wrongPins, isNull);
  });

  test('all of them off: nothing, whatever happened', () async {
    for (var i = 0; i < 9; i++) {
      await write(AuditAction.invoiceVoid, user: ahmad.id, amount: 100);
      await write(AuditAction.pinFailed);
      await write(AuditAction.saleBelowCost, amount: -10);
    }
    expect(await today(const AlertLimits()), isEmpty);
  });

  test('MANY VOIDS BY ONE USER IN A DAY: at the limit, not below it; not '
      'yesterday\'s, not another\'s', () async {
    const limits = AlertLimits(voids: 3);
    for (final hour in [9, 15]) {
      await write(AuditAction.invoiceVoid,
          user: ahmad.id, amount: 4000, when: at(hour));
    }
    await write(AuditAction.invoiceVoid, amount: 4000);
    await write(AuditAction.invoiceVoid,
        user: ahmad.id, amount: 4000, when: DateTime(2026, 11, 24, 23, 59));
    expect(await today(limits), isEmpty);
    await write(AuditAction.invoiceVoid,
        user: ahmad.id, amount: 4000, when: at(23, 59));
    final alert = (await today(limits)).single;
    expect(alert.kind, ActivityAlertKind.voids);
    expect(alert.count, 3);
    expect(alert.userName, 'Ahmad');
    expect(alert.amountMinor, 12000);
    // It opens the lines it is about.
    final page = await ActivityRepository(db).page(alert.filter);
    expect(page.entries, hasLength(3));
  });

  test('A DISCOUNT above the percent, or above the amount; exactly the limit '
      'is allowed', () async {
    await write(AuditAction.saleDiscount,
        user: ahmad.id, amount: 500, details: {'discount_bp': 1000});
    await write(AuditAction.saleDiscount,
        user: ahmad.id, amount: 900, details: {'discount_bp': 1500});
    expect(await today(const AlertLimits(discountBp: 1500)), isEmpty);
    expect((await today(const AlertLimits(discountBp: 1499))).single.count, 1);
    expect(await today(const AlertLimits(discountAmount: 900)), isEmpty);
    final both = (await today(const AlertLimits(discountAmount: 100))).single;
    expect((both.count, both.basisPoints, both.amountMinor), (2, 1500, 1400));
  });

  test('A SALE BELOW COST', () async {
    await write(AuditAction.saleBelowCost, user: ahmad.id, amount: -700);
    await write(AuditAction.saleBelowCost, user: ahmad.id, amount: -300);
    final alert = (await today(const AlertLimits(belowCost: true))).single;
    expect((alert.count, alert.amountMinor), (2, 1000));
  });

  test('CASH SHORT above the limit — not over, not exactly it', () async {
    for (final (amount, name) in [(-5000, 'Sami'), (-4000, 'x'), (9000, 'y')]) {
      await write(AuditAction.shiftClose,
          amount: amount, details: {'user': name, 'shift_no': 1});
    }
    expect(await today(const AlertLimits(shortage: 5000)), isEmpty);
    final alert = (await today(const AlertLimits(shortage: 4000))).single;
    expect((alert.userName, alert.amountMinor), ('Sami', 5000));
    expect(await today(const AlertLimits(shortage: 0)), hasLength(2));
  });

  test('A PRICE THERE AND BACK within the minutes: the same price, the same '
      'package — and one story is told once', () async {
    Future<void> price(int from, int to, DateTime when, {int? package}) =>
        write(AuditAction.priceChange,
            user: ahmad.id,
            when: when,
            product: shop.sugarId,
            details: {
              'from': from,
              'to': to,
              'currency': 'SYP',
              'package_id': package,
            });
    const limits = AlertLimits(priceBackMinutes: 30);
    await price(8000, 5000, at(10));
    await price(8000, 7000, at(10, 5), package: 4);
    await price(5000, 6000, at(10, 10));
    expect(await today(limits), isEmpty);
    await price(6000, 8000, at(10, 20));
    final alert = (await today(limits)).single;
    expect((alert.minutes, alert.productName), (20, 'Sugar'));
    // Down again and up after an hour: that is a new price, not a trick.
    await price(8000, 5000, at(14));
    await price(5000, 8000, at(15));
    expect(await today(limits), hasLength(1));
    // Around midnight: said on the day it came back.
    await price(8000, 1000, DateTime(2026, 11, 24, 23, 50));
    await price(1000, 8000, DateTime(2026, 11, 25, 0, 5));
    expect(await today(limits), hasLength(2));
  });

  test('SALES WHILE THE MAIN DEVICE WAS OUT OF REACH FOR LONG: of a counter, '
      'by device; never in a shop of one', () async {
    const limits = AlertLimits(offlineMinutes: 120);
    await fromDevice(1, AuditAction.sale,
        amount: 100, details: '{"offline_minutes":119}');
    await fromDevice(1, AuditAction.sale,
        amount: 100, details: '{"offline_minutes":200}');
    await fromDevice(1, AuditAction.sale, amount: 100, details: '{"items":1}');
    expect(await today(limits), isEmpty, reason: 'a shop of one device');
    await devices();
    final alert = (await today(limits)).single;
    expect((alert.count, alert.minutes, alert.deviceName),
        (1, 200, 'B · Counter'));
  });

  test('WRONG PINs: by the user they were tried for', () async {
    final users = UserRepository(db);
    final now = DateTime.now();
    for (var i = 0; i < 3; i++) {
      await users.verifyPin(ahmad.id!, '000$i');
    }
    final alert = (await alerts.between(
      DateTime(now.year, now.month, now.day - 1),
      DateTime(now.year, now.month, now.day + 1),
      limits: const AlertLimits(wrongPins: 3),
    ))
        .single;
    expect((alert.count, alert.userName, alert.userId), (3, 'Ahmad', ahmad.id));
    final page = await ActivityRepository(db).page(alert.filter);
    expect(page.entries, hasLength(3));
  });

  test('SEEN is a line of the log: what comes later — also a sale of days ago '
      'that a counter only brings now — is new again', () async {
    final now = at(18);
    await settings.setMany({SettingsKeys.alertVoids: '1'});
    await write(AuditAction.invoiceVoid, user: ahmad.id, amount: 1);
    expect(await alerts.unseen(now: now), hasLength(1));
    await alerts.markSeen();
    expect(await alerts.unseen(now: now), isEmpty);
    expect(await alerts.recent(now: now), hasLength(1));
    await fromDevice(1, AuditAction.invoiceVoid,
        amount: 5, when: DateTime(2026, 11, 20, 9));
    expect(await alerts.unseen(now: now), hasLength(1));
    // Two weeks back, no further.
    expect(await alerts.recent(now: DateTime(2026, 12, 20)), isEmpty);
  });

  test('looking at the alerts is no line of the log', () async {
    final before = await db.query('audit_log');
    await alerts.markSeen();
    expect(await db.query('audit_log'), hasLength(before.length));
  });

  test('A SCOPE sees the alerts of its lines only', () async {
    const limits = AlertLimits(belowCost: true);
    await write(AuditAction.saleBelowCost, user: ahmad.id, amount: -1);
    await fromDevice(1, AuditAction.saleBelowCost, amount: -2);
    Future<List<int?>> of(ActivityReach reach) async => [
          for (final alert in await alerts.between(
            day,
            day.add(const Duration(days: 1)),
            limits: limits,
            reach: reach,
          ))
            alert.amountMinor,
        ];
    expect(await of((userId: ahmad.id, deviceNo: null)), [1]);
    expect(await of((userId: null, deviceNo: 1)), [2]);
    expect(await of((userId: -1, deviceNo: null)), isEmpty);
  });

  test('THE DAY\'S SUMMARY holds them, unless the shop wants it without; and '
      'only who sees the whole log gets them', () async {
    await settings.setMany({SettingsKeys.alertVoids: '3'});
    for (var i = 0; i < 3; i++) {
      await write(AuditAction.invoiceVoid, user: ahmad.id, amount: 100);
    }
    final summaries = DailySummaryRepository(db);
    Future<int> said({bool withAlerts = true}) async => (await summaries.forDay(
          day,
          withProfit: false,
          withAlerts: withAlerts,
        ))
            .alerts
            .length;
    expect(await said(), 1);
    expect(await said(withAlerts: false), 0);
    await settings.setBool(SettingsKeys.alertInSummary, false);
    expect(await said(), 0);
  });

  test('in words, as the owner asked: "3 voids by Ahmad", what is missing on '
      'which device', () {
    String money(int minor) => '$minor';
    final voids = ActivityAlert(
      kind: ActivityAlertKind.voids,
      day: day,
      newestId: 1,
      at: day,
      count: 3,
      userName: 'Ahmad',
    );
    final short = ActivityAlert(
      kind: ActivityAlertKind.shortage,
      day: day,
      newestId: 2,
      at: day,
      amountMinor: 5000,
      deviceNo: 1,
      deviceName: 'B · Counter',
    );
    String en(ActivityAlert alert) => activityAlertText(
          AppLocalizationsEn(),
          alert,
          locale: 'en',
          money: money,
        );
    expect(en(voids), allOf(contains('3 '), contains('Ahmad')));
    expect(en(short), allOf(contains('5000'), contains('B · Counter')));
    // Every kind has its words, in each language, with and without a name.
    for (final kind in ActivityAlertKind.values) {
      for (final (l10n, locale) in [
        (AppLocalizationsEn(), 'en'),
        (AppLocalizationsAr(), 'ar'),
        (AppLocalizationsTr(), 'tr'),
      ]) {
        for (final name in [null, 'Sami']) {
          final text = activityAlertText(
            l10n,
            ActivityAlert(
              kind: kind,
              day: day,
              newestId: 1,
              at: day,
              count: 11,
              amountMinor: 700,
              basisPoints: 2550,
              minutes: 150,
              userName: name,
              deviceName: name == null ? null : '',
              productName: 'Sugar',
            ),
            locale: locale,
            money: money,
          );
          expect(text.trim(), isNotEmpty);
          expect(text, isNot(contains('null')));
          if (name != null) expect(text, contains(name));
        }
      }
    }
  });
}
