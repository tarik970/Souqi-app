import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/domain/models/activity.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/activity/activity_alerts_screen.dart';
import 'package:souqi/features/activity/activity_details_screen.dart';
import 'package:souqi/features/activity/activity_filter_screen.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/purchases/purchase_dialogs.dart';
import 'package:souqi/features/security/audit_log_screen.dart';
import 'package:souqi/features/security/audit_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../permissions/permissions_test_kit.dart';
import '../turkish_test_kit.dart' show loadAppFonts;
import 'activity_seed.dart';

/// THE ACTIVITY LOG ON THE SMALLEST PHONE (app 2.0.4): 360×640 at font scale
/// 1.3 with the REAL fonts and the app's theme, in Arabic, English and
/// Turkish — a line of every action the log knows, with long names and
/// amounts in the hundred millions; nothing may overflow. (Sideways:
/// test/features/landscape.)
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  late PermShop shop;

  setUp(() async {
    shop = await PermShop.open();
    FeatureGate.switchOn([Feature.users, Feature.customers]);
    await busyActivityLog(shop.database);
  });
  tearDown(() async {
    FeatureGate.reset();
    RegionFormats.reset();
    await shop.close();
  });

  Finder key(String name) => find.byKey(ValueKey(name));

  Finder vertical() => find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );

  Future<void> scrollThrough(WidgetTester tester, String what) async {
    if (vertical().evaluate().isEmpty) return;
    for (var i = 0; i < 260; i++) {
      final position =
          tester.state<ScrollableState>(vertical().first).position;
      if (position.pixels >= position.maxScrollExtent) return;
      await tester.drag(vertical().first, const Offset(0, -420));
      await settle(tester, 2);
      expect(tester.takeException(), isNull, reason: '$what, drag $i');
    }
  }

  Future<void> look(WidgetTester tester, Widget screen, String locale) async {
    await pumpAs(
      tester,
      shop.database,
      screen,
      userId: shop.owner.id,
      locale: locale,
      size: const Size(360, 640),
      textScale: 1.3,
      realTheme: true,
    );
    await settle(tester, 12);
    expect(tester.takeException(), isNull, reason: 'first frame, $locale');
  }

  for (final locale in ['ar', 'en', 'tr']) {
    group(locale, () {
      permTest('the log: every kind of line, and filters on', (tester) async {
        await look(tester, const AuditLogScreen(), locale);
        await scrollThrough(tester, 'log');
        await look(
          tester,
          const AuditLogScreen(
            filter: ActivityFilter(
              kind: ActivityKind.voids,
              minAmount: 123456789,
              maxAmount: 987654321,
              deviceNo: 0,
              text: '100',
            ),
          ),
          locale,
        );
        await scrollThrough(tester, 'filtered');
      });

      permTest('a line in full: a change, a sale, a shift', (tester) async {
        final entries =
            await onDb(tester, () => AuditRepository(shop.database.db).list());
        for (final action in [
          AuditAction.customerEdit,
          AuditAction.priceChange,
          AuditAction.sale,
          AuditAction.shiftClose,
        ]) {
          await look(
            tester,
            ActivityDetailsScreen(
              entry: entries.firstWhere((e) => e.action == action.db),
            ),
            locale,
          );
          await scrollThrough(tester, action.db);
        }
      });

      permTest('the filters, choosing a customer', (tester) async {
        await look(
          tester,
          const ActivityFilterScreen(
            filter: ActivityFilter(
              kind: ActivityKind.voids,
              minAmount: 123456789,
              maxAmount: 1,
            ),
            reader: ActivityReader.everything,
          ),
          locale,
        );
        await scrollThrough(tester, 'filters');
        await reach(tester, key('activity-customer'));
        await tester.tap(key('activity-customer'));
        await animated(tester);
        expect(find.byType(ActivityPickScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      permTest('the alerts, their limits, the card on the home page',
          (tester) async {
        await look(tester, const HomeScreen(), locale);
        expect(key('home-alerts'), findsOneWidget);
        await scrollThrough(tester, 'home');
        await look(tester, const ActivityAlertsScreen(), locale);
        expect(key('alerts-list'), findsOneWidget);
        await scrollThrough(tester, 'alerts');
        await look(tester, const ActivityAlertSettingsScreen(), locale);
        await scrollThrough(tester, 'limits');
      });

      permTest('"Void anyway": the choice and the warning', (tester) async {
        for (final dialog in [
          const PurchaseWaitingDialog(
            device: 'Counter by the back door, upstairs',
          ),
          const PurchaseWaitingDialog(
            device: 'Counter by the back door, upstairs',
            correct: true,
          ),
        ]) {
          await look(tester, Scaffold(body: Center(child: dialog)), locale);
        }
      });
    });
  }
}
