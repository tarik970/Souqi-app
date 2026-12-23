import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/platform/report_platform.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';

import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/activity/activity_alerts_screen.dart';

import 'package:souqi/features/activity/alert_notifier.dart';
import 'package:souqi/features/debts/report/report_launch.dart';
import 'package:souqi/features/security/audit_log_screen.dart';
import 'package:souqi/features/security/audit_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import '../permissions/permissions_test_kit.dart';
import '../report_test_utils.dart';

/// THE ALERTS AS NOTIFICATIONS OF THE PHONE (app 2.0.5): on the main device
/// and for whoever may read the log on a counter; what they say where others
/// can read it; the switch; a tap opens the lines.
void main() {
  setUpAll(sqfliteFfiInit);
  Finder key(String name) => find.byKey(ValueKey(name));

  late PermShop shop;
  late FakeReportPlatform phone;
  Database db() => shop.database.db;

  setUp(() async {
    shop = await PermShop.open();
    phone = FakeReportPlatform();
    FeatureGate.switchOn([Feature.users, Feature.customers]);
    await emptyAuditLog(db());
    // (Told of everything up to here.)
    await SettingsRepository(db()).setInt(SettingsKeys.alertNotified, 0);
  });
  tearDown(() async {
    FeatureGate.reset();
    DeviceGate.reset();
    await shop.close();
  });

  Future<void> voids(WidgetTester tester, int count, {AppUser? by}) =>
      onDb(tester, () async {
        await SyncRepository(db()).setCurrentUser((by ?? shop.cashier).id);
        for (var i = 0; i < count; i++) {
          await AuditRepository(db())
              .log(AuditAction.invoiceVoid, amountMinor: 1000);
        }
        await SyncRepository(db()).setCurrentUser(null);
        return true;
      });

  Future<ProviderContainer> app(
    WidgetTester tester, {
    AppUser? as,
    Widget home = const Scaffold(),
  }) =>
      pumpAs(tester, shop.database, home, userId: as?.id, reports: phone);

  Future<List<ReportNotice>> check(
    WidgetTester tester,
    ProviderContainer container, {
    ActivityReader? last,
  }) =>
      onDb(tester, () async {
        phone.notices.clear();
        await container.read(alertNotifierProvider).check(lastReader: last);
        return [...phone.notices];
      });

  Future<void> give(WidgetTester tester, ActivityScope scope) =>
      onDb(tester, () async {
        final users = UserRepository(db());
        final role = (await users.roles())
            .firstWhere((r) => r.presetKey == RolePreset.manager);
        await users.saveRole(role.copyWith(
          permissions: {...role.permissions, Permission.viewActivityLog},
          activity: scope,
        ));
        return true;
      });

  permTest('the main device: what it is, once; one more replaces it; the lock '
      'screen says only that there is something', (tester) async {
    final container = await app(tester, as: shop.owner);
    expect(await check(tester, container), isEmpty);
    await voids(tester, 2);
    expect(await check(tester, container), isEmpty);
    await voids(tester, 1);
    final first = (await check(tester, container)).single;
    expect(first.slot, ReportNoticeSlot.alert);
    expect(first.text, contains('3 voids'));
    expect(first.text, contains('Sami'));
    expect(first.publicTitle, isNot(contains('Sami')));
    expect(first.entry, isNotNull);
    expect(await check(tester, container), isEmpty, reason: 'said once');
    await voids(tester, 1);
    final second = (await check(tester, container)).single;
    expect(second.text, contains('4 voids'));
    expect(second.tag, first.tag);
    expect(second.entry, greaterThan(first.entry!));
  });

  permTest('a cashier at the main device sees how many, not who; a tap is '
      'behind the log\'s door', (tester) async {
    final container = await app(tester, as: shop.cashier);
    await voids(tester, 3);
    final notice = (await check(tester, container)).single;
    expect('${notice.title} ${notice.text}', isNot(contains('Sami')));
    expect('${notice.title} ${notice.text}', isNot(contains('void')));
    expect(notice.entry, isNull);
  });

  permTest('many at once are one notification', (tester) async {
    final container = await app(tester, as: shop.owner);
    await voids(tester, 3);
    await voids(tester, 3, by: shop.manager);
    await onDb(tester, () async {
      for (final user in [shop.cashier, shop.manager]) {
        for (var i = 0; i < 3; i++) {
          await AuditRepository(db()).log(
            AuditAction.pinFailed,
            entityType: 'user',
            entityId: user.id,
            details: {'user': user.name},
          );
        }
      }
      return true;
    });
    final notice = (await check(tester, container)).single;
    expect(notice.title, contains('4'));
    expect(notice.entry, isNull);
  });

  permTest('A COUNTER: for a user who may see the log, about what they may '
      'see, also while it is locked; never about their own work; nothing for '
      'a cashier', (tester) async {
    await give(tester, ActivityScope.all);
    DeviceGate.role = DeviceRole.client;
    await voids(tester, 3);
    var container = await app(tester, as: shop.cashier);
    expect(await check(tester, container), isEmpty);

    // Told when the manager signs in there.
    container = await app(tester, as: shop.manager);
    expect((await check(tester, container)).single.text, contains('3 voids'));
    await voids(tester, 3, by: shop.manager);
    expect(await check(tester, container), isEmpty);

    // Locked, the manager was last: how many, without a name.
    container = await app(tester);
    await voids(tester, 1);
    expect(await check(tester, container), isEmpty);
    final locked = (await check(
      tester,
      container,
      last: ActivityReader(scope: ActivityScope.all, userId: shop.manager.id),
    ))
        .single;
    expect('${locked.title} ${locked.text}', isNot(contains('Sami')));

    // What is not theirs to see is not told.
    await give(tester, ActivityScope.own);
    container = await app(tester, as: shop.manager);
    await voids(tester, 1);
    expect(await check(tester, container), isEmpty);
  });

  permTest('switched off nothing comes, and switched on again only what is '
      'new since; the first time nothing old', (tester) async {
    final container = await app(
      tester,
      as: shop.owner,
      home: const ActivityAlertsScreen(),
    );
    await tester.tap(key('alerts-notify'));
    await settle(tester, 24);
    await voids(tester, 3);
    expect(await check(tester, container), isEmpty);
    phone.notifications = false;
    await tester.tap(key('alerts-notify'));
    await settle(tester, 24);
    expect(key('alerts-notify-blocked'), findsOneWidget);
    phone.notifications = true;
    expect(await check(tester, container), isEmpty);

    await onDb(tester, () async {
      await db().delete('settings',
          where: 'key = ?', whereArgs: [SettingsKeys.alertNotified]);
      return true;
    });
    await voids(tester, 1);
    expect(await check(tester, container), isEmpty);
    await voids(tester, 1);
    expect(await check(tester, container), hasLength(1));
  });

  permTest('in the running app a line that is written is enough, once things '
      'are quiet', (tester) async {
    final container = await app(tester, as: shop.owner);
    final running = AlertNotifier(container, enabled: true);
    await tester.pump();
    await voids(tester, 2);
    await voids(tester, 1);
    expect(phone.notices, isEmpty);
    await onDb(tester, () async {
      await Future<void>.delayed(
        AlertNotifier.pause + const Duration(milliseconds: 700),
      );
      return true;
    });
    expect(phone.notices, hasLength(1));
    running.dispose();
    expect(AuditRepository.onLine, isNull);
    await tester.pump(AlertNotifier.pause);
  });

  permTest('a tap opens the lines it is about — also when one more came since; '
      'one about several opens the list', (tester) async {
    final container = await app(tester, as: shop.owner);
    await voids(tester, 3);
    final entry = (await check(tester, container)).single.entry;
    await voids(tester, 1);
    phone.launchEntry = entry;
    final context = tester.element(find.byType(Scaffold));
    handleReportLaunch(context, ReportLaunchAction.openAlert).ignore();
    await animated(tester);
    expect(find.byType(AuditLogScreen), findsOneWidget);
    expect(
      tester
          .widgetList<ActivityTile>(find.byType(ActivityTile))
          .map((tile) => tile.entry.action),
      List.filled(4, AuditAction.invoiceVoid.db),
    );
    await tester.tap(find.byType(BackButton));
    await animated(tester);
    handleReportLaunch(context, ReportLaunchAction.openAlert).ignore();
    await animated(tester);
    expect(find.byType(ActivityAlertsScreen), findsOneWidget);
  });
}
