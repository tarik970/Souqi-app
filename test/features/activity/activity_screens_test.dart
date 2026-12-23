import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/data/repositories/activity_repository.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/activity.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/activity/activity_alerts_screen.dart';
import 'package:souqi/features/activity/activity_details_screen.dart';
import 'package:souqi/features/activity/activity_filter_screen.dart';
import 'package:souqi/features/activity/activity_text.dart';
import 'package:souqi/features/archive/invoice_detail_screen.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/products/product_form_screen.dart';
import 'package:souqi/features/security/audit_log_screen.dart';
import 'package:souqi/features/users/roles_screen.dart';
import 'package:souqi/l10n/generated/app_localizations_ar.dart';
import 'package:souqi/l10n/generated/app_localizations_en.dart';
import 'package:souqi/l10n/generated/app_localizations_tr.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import '../permissions/permissions_test_kit.dart';

/// THE ACTIVITY LOG ON SCREEN (app 2.0.4): the list, its search and filters,
/// a line in full and the way to its document, who may read what of it, the
/// alerts on the home page and their limits.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  final en = AppLocalizationsEn();
  Finder key(String name) => find.byKey(ValueKey(name));

  late PermShop shop;
  Database db() => shop.database.db;

  setUp(() async {
    shop = await PermShop.open();
    FeatureGate.switchOn([Feature.users, Feature.customers]);
  });
  tearDown(() async {
    FeatureGate.reset();
    DeviceGate.reset();
    await shop.close();
  });

  Future<int> write(
    AuditAction action, {
    AppUser? by,
    int? amount,
    int? product,
    int? customer,
    String? entity,
    int? entityId,
    DateTime? at,
    Map<String, Object?> details = const {},
  }) async {
    await SyncRepository(db()).setCurrentUser(by?.id);
    final id = await AuditRepository(db()).log(
      action,
      amountMinor: amount,
      productId: product,
      customerId: customer,
      entityType: entity,
      entityId: entityId,
      at: at,
      details: details,
    );
    await SyncRepository(db()).setCurrentUser(null);
    return id;
  }

  /// The titles on the list, from the top.
  List<String> titles(WidgetTester tester) => [
        for (final tile in tester.widgetList<ActivityTile>(
          find.byType(ActivityTile, skipOffstage: false),
        ))
          tile.entry.action,
      ];

  test('every action has words and a picture, in each language', () {
    for (final l10n in [
      en,
      AppLocalizationsAr(),
      AppLocalizationsTr(),
    ]) {
      for (final action in AuditAction.values) {
        final label = auditActionLabel(l10n, action.db);
        expect(label, isNotEmpty, reason: action.db);
        expect(label, isNot(action.db), reason: action.db);
      }
      for (final kind in ActivityKind.values) {
        expect(activityKindLabel(l10n, kind), isNotEmpty);
      }
    }
    for (final action in AuditAction.values) {
      expect(auditActionIcon(action.db), isNotNull);
    }
    // A line of a newer version: its own word, not a crash.
    expect(auditActionLabel(en, 'FROM_TOMORROW'), 'FROM_TOMORROW');
  });

  group('the list', () {
    permTest('newest first, more when the end comes into sight; who and when '
        'on every line', (tester) async {
      await onDb(tester, () async {
        await emptyAuditLog(db());
        for (var i = 0; i < 130; i++) {
          await write(
            i == 129 ? AuditAction.invoiceVoid : AuditAction.cashIn,
            by: shop.cashier,
            at: DateTime(2026, 11, 1, 10).add(Duration(minutes: i)),
            details: {'amount': i, 'currency': 'SYP'},
          );
        }
        return true;
      });
      await pumpAs(tester, shop.database, const AuditLogScreen(),
          userId: shop.owner.id);
      expect(titles(tester).first, AuditAction.invoiceVoid.db);
      expect(find.textContaining('Sami'), findsWidgets);
      final list = key('audit-list');
      for (var i = 0; i < 60; i++) {
        final position = tester
            .state<ScrollableState>(find
                .descendant(of: list, matching: find.byType(Scrollable))
                .first)
            .position;
        if (position.pixels >= position.maxScrollExtent) break;
        await tester.drag(list, const Offset(0, -900));
        await settle(tester, 4);
      }
      // The oldest of the 130 was reached without a tap on anything.
      expect(find.byKey(const ValueKey('audit-load-more')), findsNothing);
      expect(titles(tester), isNotEmpty);
      final last = tester
          .widgetList<ActivityTile>(find.byType(ActivityTile))
          .last
          .entry;
      expect(last.details['amount'], 0);
      expect(tester.takeException(), isNull);
    });

    permTest('typing finds; the cross brings everything back; nothing found '
        'says so', (tester) async {
      await onDb(tester, () async {
        await emptyAuditLog(db());
        await write(AuditAction.sale,
            by: shop.cashier,
            details: {'invoice_no': 17, 'amount': 500, 'customer': 'Ahmad'});
        await write(AuditAction.sale,
            by: shop.cashier, details: {'invoice_no': 170, 'amount': 900});
        return true;
      });
      await pumpAs(tester, shop.database, const AuditLogScreen(),
          userId: shop.owner.id);
      expect(titles(tester), hasLength(2));
      Future<void> search(String text) async {
        await tester.enterText(key('activity-search'), text);
        await animated(tester);
      }

      await search('17');
      expect(titles(tester), hasLength(1));
      await search('ahmad');
      expect(titles(tester), hasLength(1));
      await search('nothing like it');
      expect(key('audit-empty'), findsOneWidget);
      expect(find.text(en.actEmptyFiltered), findsOneWidget);
      await tester.tap(key('activity-search-clear'));
      await animated(tester);
      expect(titles(tester), hasLength(2));
    });

    permTest('the filter page: a type, an amount, a product, a customer; a '
        'chip takes one of them away again', (tester) async {
      late int tea;
      late int sara;
      await onDb(tester, () async {
        await emptyAuditLog(db());
        tea = await insertProduct(db(), name: 'Tea');
        sara = await insertCustomer(db(), name: 'Sara');
        await write(AuditAction.priceChange,
            by: shop.manager,
            product: tea,
            entity: 'product',
            entityId: tea,
            details: {'from': 100, 'to': 200, 'currency': 'SYP'});
        await write(AuditAction.debtPayment,
            by: shop.cashier,
            customer: sara,
            details: {'customer': 'Sara', 'amount': 5000});
        await write(AuditAction.cashIn,
            by: shop.cashier, details: {'amount': 50, 'currency': 'SYP'});
        return true;
      });
      await pumpAs(tester, shop.database, const AuditLogScreen(),
          userId: shop.owner.id);
      expect(titles(tester), hasLength(3));

      Future<void> open() async {
        await tester.tap(key('activity-filter'));
        await animated(tester);
        expect(find.byType(ActivityFilterScreen), findsOneWidget);
      }

      Future<void> show() async {
        await tester.tap(key('activity-show'));
        await animated(tester);
        expect(find.byType(ActivityFilterScreen), findsNothing);
      }

      await open();
      await reach(tester, key('activity-kind-prices'));
      await tester.tap(key('activity-kind-prices'));
      await settle(tester, 4);
      await show();
      expect(titles(tester), [AuditAction.priceChange.db]);

      await tester.tap(key('activity-clear'));
      await animated(tester);
      expect(titles(tester), hasLength(3));

      await open();
      await reach(tester, key('activity-customer'));
      await tester.tap(key('activity-customer'));
      await animated(tester);
      await tester.enterText(key('activity-pick-search'), 'sar');
      await animated(tester);
      await tester.tap(key('activity-pick-$sara'));
      await animated(tester);
      await show();
      expect(titles(tester), [AuditAction.debtPayment.db]);

      await open();
      await reach(tester, key('activity-filter-clear'));
      await tester.tap(key('activity-filter-clear'));
      await animated(tester);
      expect(titles(tester), hasLength(3));
      await open();
      await reach(tester, key('activity-min'));
      await tester.enterText(key('activity-min'), '40');
      await tester.enterText(key('activity-max'), '250');
      await show();
      expect(titles(tester),
          unorderedEquals([AuditAction.priceChange.db, AuditAction.cashIn.db]));
      expect(tester.takeException(), isNull);
    });
  });

  group('one line in full', () {
    permTest('who, when, what it was and is — and the product opens',
        (tester) async {
      late int id;
      await onDb(tester, () async {
        await emptyAuditLog(db());
        final tea = await insertProduct(db(), name: 'Tea');
        await SyncRepository(db()).setCurrentUser(shop.manager.id);
        final products = ProductRepository(db());
        final row = (await products.getById(tea))!;
        await products.update(row.copyWith(priceMinor: 7777));
        await SyncRepository(db()).setCurrentUser(null);
        id = (await AuditRepository(db()).list())
            .firstWhere((e) => e.action == AuditAction.priceChange.db)
            .id;
        return true;
      });
      await pumpAs(tester, shop.database, const AuditLogScreen(),
          userId: shop.owner.id);
      await tester.tap(key('audit-$id'));
      await animated(tester);
      expect(find.byType(ActivityDetailsScreen), findsOneWidget);
      expect(
        find.descendant(
            of: key('activity-details-who'), matching: find.text('Mona')),
        findsOneWidget,
      );
      expect(key('activity-details-when'), findsOneWidget);
      expect(key('activity-details-where'), findsNothing,
          reason: 'a shop of one device');
      final change = find.descendant(
        of: key('activity-details-change-0'),
        matching: find.byType(Text),
      );
      expect(
        [for (final text in tester.widgetList<Text>(change)) text.data ?? '']
            .join('|'),
        contains('7,777'),
      );
      await reach(tester, key('activity-open'));
      await tester.tap(key('activity-open'));
      await animated(tester);
      expect(find.byType(ProductFormScreen), findsOneWidget);
    });

    permTest('an invoice opens; one that was deleted says so; a setting leads '
        'nowhere; who may not see it is not offered it', (tester) async {
      late AuditEntry sale;
      late AuditEntry gone;
      late AuditEntry setting;
      await onDb(tester, () async {
        final invoice = await insertInvoice(db(), invoiceNo: 1);
        final ids = [
          await write(AuditAction.sale,
              entity: 'invoice',
              entityId: invoice,
              details: {'invoice_no': 1, 'amount': 1000}),
          await write(AuditAction.sale,
              entity: 'invoice',
              entityId: 9999,
              details: {'invoice_no': 2, 'amount': 1000}),
          await write(AuditAction.settingChange,
              entity: 'settings',
              details: {
                'key': SettingsKeys.shopName,
                'from': 'A',
                'to': 'B',
              }),
        ];
        final entries = await AuditRepository(db()).byIds(ids);
        AuditEntry of(int id) => entries.firstWhere((e) => e.id == id);
        (sale, gone, setting) = (of(ids[0]), of(ids[1]), of(ids[2]));
        return true;
      });
      Future<void> look(AuditEntry entry, {AppUser? as}) => pumpAs(
            tester,
            shop.database,
            ActivityDetailsScreen(entry: entry),
            userId: (as ?? shop.owner).id,
          );
      await look(gone);
      expect(key('activity-open'), findsNothing);
      expect(key('activity-gone'), findsOneWidget);
      await look(setting);
      expect(key('activity-open'), findsNothing);
      expect(key('activity-gone'), findsNothing);
      await look(sale);
      await tester.tap(key('activity-open'));
      await animated(tester);
      expect(find.byType(InvoiceDetailScreen), findsOneWidget);
      await onDb(tester, () async {
        await shop.setRole(RolePreset.cashier,
            remove: {Permission.viewArchive});
        return true;
      });
      await look(sale, as: shop.cashier);
      expect(key('activity-open'), findsNothing);
    });
  });

  group('WHO MAY READ IT', () {
    Widget opener() => Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              key: const ValueKey('open'),
              onPressed: () => openActivityLog(context),
              child: const Text('open'),
            ),
          ),
        );

    Future<void> open(WidgetTester tester, AppUser as) async {
      await pumpAs(tester, shop.database, opener(), userId: as.id);
      await tester.tap(key('open'));
      await animated(tester);
    }

    Future<void> give(WidgetTester tester, String preset, ActivityScope scope) =>
        onDb(tester, () async {
          final users = UserRepository(db());
          final role =
              (await users.roles()).firstWhere((r) => r.presetKey == preset);
          await users.saveRole(role.copyWith(
            permissions: {...role.permissions, Permission.viewActivityLog},
            activity: scope,
          ));
          return true;
        });

    setUp(() async {
      await emptyAuditLog(db());
      await write(AuditAction.cashIn, by: shop.cashier);
      await write(AuditAction.cashOut, by: shop.manager);
    });

    permTest('the owner: everything', (tester) async {
      await open(tester, shop.owner);
      expect(titles(tester),
          [AuditAction.cashOut.db, AuditAction.cashIn.db]);
      expect(key('activity-scope-note'), findsNothing);
    });

    permTest('a manager without it is refused, and a manager\'s PIN is asked '
        'for; the owner\'s lends all of it, once', (tester) async {
      await open(tester, shop.manager);
      expect(find.byType(AuditLogScreen), findsNothing);
      await approve(tester, ownerPin, approverName: 'Tarek');
      expect(find.byType(AuditLogScreen), findsOneWidget);
      // That the owner lent it is a line itself.
      expect(titles(tester), [
        AuditAction.managerOverride.db,
        AuditAction.cashOut.db,
        AuditAction.cashIn.db,
      ]);
    });

    permTest('one user: only their lines, no chips of the others, and the page '
        'says so', (tester) async {
      final scope = await onDb(
        tester,
        () async =>
            (await ActivityRepository(db()).scopeOfUser(shop.cashier.id!))!,
      );
      await give(tester, RolePreset.manager, scope);
      await open(tester, shop.manager);
      expect(key('activity-scope-note'), findsOneWidget);
      expect(key('audit-user-filter'), findsNothing);
      expect(titles(tester), [AuditAction.cashIn.db]);
    });

    permTest('one device: the lines of another are not there', (tester) async {
      await give(tester, RolePreset.manager, ActivityScope.device(3));
      await open(tester, shop.manager);
      expect(titles(tester), isEmpty);
      expect(key('activity-scope-note'), findsOneWidget);
      await give(tester, RolePreset.manager, ActivityScope.device(0));
      await open(tester, shop.manager);
      expect(titles(tester), isNotEmpty);
    });

    permTest('the role editor: the permission, and how much of it',
        (tester) async {
      final roles = await onDb(tester, () => UserRepository(db()).roles());
      final manager =
          roles.firstWhere((r) => r.presetKey == RolePreset.manager);
      await pumpAs(tester, shop.database, const RolesScreen(),
          userId: shop.owner.id);
      await reach(tester, key('role-row-${manager.id}'));
      await tester.tap(key('role-row-${manager.id}'));
      await animated(tester);
      final box = key('perm-viewActivityLog');
      expect(key('role-activity-scope'), findsNothing);
      await reach(tester, box);
      await tester.tap(box);
      await settle(tester, 6);
      await reach(tester, key('role-activity-scope'));
      await tester.tap(key('role-activity-scope'));
      await animated(tester);
      await tester.tap(key('role-activity-own').last);
      await animated(tester);
      await tester.tap(key('role-save'));
      await animated(tester);
      final saved = await onDb(
        tester,
        () async => (await UserRepository(db()).roleById(manager.id!))!,
      );
      expect(saved.allows(Permission.viewActivityLog), isTrue);
      expect(saved.activityScope, ActivityScope.own);
    });
  });

  group('THE ALERTS', () {
    setUp(() async {
      await emptyAuditLog(db());
      for (var i = 0; i < 3; i++) {
        await write(AuditAction.invoiceVoid, by: shop.cashier, amount: 1000);
      }
    });

    permTest('a card on the home page of the owner; opening the list is having '
        'seen them; a tap opens their lines', (tester) async {
      await pumpAs(tester, shop.database, const HomeScreen(),
          userId: shop.owner.id);
      expect(key('home-alerts'), findsOneWidget);
      expect(find.textContaining('3 voids'), findsOneWidget);
      await tester.tap(key('home-alerts'));
      await animated(tester);
      expect(find.byType(ActivityAlertsScreen), findsOneWidget);
      expect(find.textContaining('Sami'), findsOneWidget);
      await tester.tap(key('alert-0'));
      await animated(tester);
      expect(find.byType(AuditLogScreen), findsOneWidget);
      expect(titles(tester),
          [for (var i = 0; i < 3; i++) AuditAction.invoiceVoid.db]);
      await tester.tap(find.byType(BackButton));
      await animated(tester);
      await tester.tap(find.byType(BackButton));
      await animated(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(key('home-alerts'), findsNothing);
    });

    permTest('not for a cashier, not on a counter', (tester) async {
      await pumpAs(tester, shop.database, const HomeScreen(),
          userId: shop.cashier.id);
      expect(key('home-alerts'), findsNothing);
      DeviceGate.role = DeviceRole.client;
      await pumpAs(tester, shop.database, const HomeScreen(),
          userId: shop.owner.id);
      expect(key('home-alerts'), findsNothing);
    });

    permTest('the limits: switched off, changed, refused when it is no number '
        '— and written down in the log like any setting', (tester) async {
      await onDb(tester, () async {
        await SettingsRepository(db())
            .setString(SettingsKeys.setupDone, '1');
        return true;
      });
      await pumpAs(tester, shop.database, const ActivityAlertSettingsScreen(),
          userId: shop.owner.id);
      await reach(tester, key('alert-limit-alert_voids'));
      await tester.enterText(key('alert-limit-alert_voids'), '');
      await reach(tester, key('alerts-save'));
      await tester.tap(key('alerts-save'));
      await animated(tester);
      expect(find.byType(ActivityAlertSettingsScreen), findsOneWidget);
      await reach(tester, key('alert-limit-alert_voids'));
      await tester.enterText(key('alert-limit-alert_voids'), '4');
      await reach(tester, key('alert-switch-alert_pin'));
      await tester.tap(key('alert-switch-alert_pin'));
      await settle(tester, 4);
      await reach(tester, key('alerts-save'));
      await tester.tap(key('alerts-save'));
      await animated(tester);
      final stored = await onDb(
        tester,
        () => SettingsRepository(db()).getAll(),
      );
      expect(stored[SettingsKeys.alertVoids], '4');
      expect(stored[SettingsKeys.alertPin], '');
      final said = await onDb(tester, () => AuditRepository(db()).list());
      expect(
        [
          for (final entry in said)
            if (entry.action == AuditAction.settingChange.db)
              entry.details['key'],
        ],
        containsAll([SettingsKeys.alertVoids, SettingsKeys.alertPin]),
      );
    });
  });
}
