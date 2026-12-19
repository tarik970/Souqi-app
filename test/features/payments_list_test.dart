import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/list_filter.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/archive/archive_providers.dart';
import 'package:souqi/features/archive/archive_screen.dart';
import 'package:souqi/features/archive/invoice_detail_screen.dart';
import 'package:souqi/features/debts/debtors_screen.dart';
import 'package:souqi/features/debts/payments_screen.dart';
import 'package:souqi/features/returns/others_sale.dart';
import 'package:souqi/features/returns/return_items_screen.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/who_where_kit.dart';
import 'permissions/permissions_test_kit.dart'
    show overrideDialog, cancelOverride;
import 'sync_test_kit.dart';
import 'turkish_test_kit.dart' show loadAppFonts;

/// THE SHOP'S PAYMENTS LIST and CORRECTING ANOTHER USER'S SALE (app 1.4.6),
/// in the shop of `who_where_kit.dart`: three devices, three users, one day.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  final en = lookupAppLocalizations(const Locale('en'));
  final evening = DateTime(2026, 11, 25, 22);

  late WhoWhereShop world;
  late FakeSyncState state;

  setUp(() async {
    world = await WhoWhereShop.seed();
    state = FakeSyncState(const SyncStatus());
  });

  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    RegionFormats.reset();
    await state.close();
    await world.close();
  });

  Future<void> asHub(WidgetTester tester) => onDb(tester, () async {
        final database = world.shop.database;
        await makeHub(database);
        await admit(
          database,
          pairRequest(installId: 'install-b', name: 'Counter 2'),
        );
        await admit(
          database,
          pairRequest(installId: 'install-c', name: 'Counter 3'),
        );
        DeviceGate.apply(await SyncRepository(world.db).identity());
        state.set(const SyncStatus(role: DeviceRole.hub));
        return true;
      });

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget home, {
    required AppUser user,
    String locale = 'en',
    Size size = const Size(600, 1300),
    double textScale = 1.0,
    bool realTheme = false,
  }) async {
    final session = await onDb(
      tester,
      () => UserSession.load(world.db, keepUserId: user.id),
    );
    return pumpSync(
      tester,
      world.shop.database,
      home,
      locale: locale,
      size: size,
      textScale: textScale,
      realTheme: realTheme,
      clock: () => evening,
      overrides: [
        state.override,
        userSessionProvider.overrideWith(() => UserSessionNotifier(session)),
      ],
    );
  }

  Future<void> until(
    WidgetTester tester,
    bool Function() done, {
    required String what,
  }) async {
    for (var i = 0; i < 400 && !done(); i++) {
      await settle(tester, 1);
    }
    expect(done(), isTrue, reason: what);
    await settle(tester, 4);
  }

  /// Sami takes 500 of Ahmad's debt on the main device, at 19:00.
  Future<DebtEntry> samiTakes(WidgetTester tester) => onDb(
        tester,
        () => world.by(
          world.sami,
          0,
          () => DebtRepository(world.db).recordPayment(
            customerId: world.shop.ahmad,
            amountMinor: 500,
            currencyCode: 'SYP',
            currencyDecimals: 0,
            baseCode: 'SYP',
            baseDecimals: 0,
            at: WhoWhereShop.at(19),
          ),
        ),
      );

  Future<void> letSamiTakePayments(WidgetTester tester) => onDb(
        tester,
        () async {
          await world.setRole(
            RolePreset.cashier,
            add: {Permission.viewDebts, Permission.debtPayments},
          );
          return true;
        },
      );

  String total(WidgetTester tester) =>
      tester.widget<Text>(syncKey('payments-total')).data!;

  group('the payments of every customer', () {
    syncTest('the query: the period, the device, the user; a reversed payment '
        'is listed and not counted', (tester) async {
      final mine = await samiTakes(tester);
      final debts = DebtRepository(world.db);
      Future<ShopPayments> list([
        ListFilter who = ListFilter.none,
        int limit = 50,
      ]) =>
          onDb(
            tester,
            () => debts.payments(
              from: WhoWhereShop.day,
              to: WhoWhereShop.nextDay,
              limit: limit,
              who: who,
              names: true,
            ),
          );
      final all = await list();
      expect(
        [for (final row in all.rows) row.entry.id],
        containsAllInOrder([mine.id, world.payment.id]),
      );
      expect(all.rows.first.customerName, 'Ahmad');
      expect(all.rows.first.entry.userName, 'Sami');
      expect(
        [
          for (final row in (await list(
            ListFilter(userId: world.sami.id),
          ))
              .rows)
            row.entry.id,
        ],
        [mine.id],
      );
      final counter = await list(const ListFilter(deviceNo: 1));
      expect(
        [for (final row in counter.rows) row.entry.id],
        [world.payment.id],
      );
      expect(counter.totalBaseMinor, 2000);
      final one = await list(ListFilter.none, 1);
      expect(one.rows, hasLength(1));
      expect(one.hasMore, isTrue);
      expect(one.count, all.count);
      expect(one.totalBaseMinor, all.totalBaseMinor);

      await onDb(tester, () => debts.reverse(mine.id, reason: 'typed twice'));
      final after = await list();
      expect(after.rows, hasLength(all.rows.length));
      expect(after.rows.first.entry.isReversed, isTrue);
      expect(after.count, all.count - 1);
      expect(after.totalBaseMinor, all.totalBaseMinor - 500);
      final yesterday = await onDb(
        tester,
        () => debts.payments(
          to: WhoWhereShop.day,
          limit: 50,
        ),
      );
      expect(yesterday.rows, isEmpty);
      expect(yesterday.totalBaseMinor, 0);
    });

    syncTest('the main device, the Owner: opened from the debts; narrowed by '
        'device and by user, with its total; a tap opens the entry',
        (tester) async {
      final mine = await samiTakes(tester);
      await asHub(tester);
      await pump(tester, const DebtorsScreen(), user: world.tarek);
      await until(tester, () => syncShown('debtors-payments'), what: 'debts');
      await tester.tap(syncKey('debtors-payments'));
      await animated(tester);
      await until(tester, () => syncShown('payments-total'), what: 'the list');
      expect(find.byType(PaymentsScreen), findsOneWidget);
      expect(syncShown('payment-${mine.id}'), isTrue);
      expect(syncShown('payment-${world.payment.id}'), isTrue);
      expect(total(tester), contains('2,500'));

      await tester.tap(syncKey('list-filter-device'));
      await animated(tester);
      await tester.tap(syncKey('list-filter-device-1'));
      await animated(tester);
      await until(tester, () => !syncShown('payment-${mine.id}'),
          what: 'the counter\'s payments');
      expect(syncShown('payment-${world.payment.id}'), isTrue);
      expect(total(tester), contains('2,000'));

      await tester.tap(syncKey('list-filter-device'));
      await animated(tester);
      await tester.tap(syncKey('list-filter-device-all'));
      await animated(tester);
      await tester.tap(syncKey('list-filter-user'));
      await animated(tester);
      await tester.tap(syncKey('list-filter-user-${world.sami.id}'));
      await animated(tester);
      await until(tester, () => !syncShown('payment-${world.payment.id}'),
          what: 'Sami\'s payments');
      expect(total(tester), contains('500'));

      await tester.tap(syncKey('payment-${mine.id}'));
      await animated(tester);
      expect(syncShown('entry-reverse'), isTrue);
    });

    syncTest('a cashier who sees only their own payments: those, and the line '
        'that says so; another period is empty and says so', (tester) async {
      final mine = await samiTakes(tester);
      await letSamiTakePayments(tester);
      await asHub(tester);
      await pump(tester, const PaymentsScreen(), user: world.sami);
      await until(tester, () => syncShown('payments-total'), what: 'the list');
      expect(syncShown('payment-${mine.id}'), isTrue);
      expect(syncShown('payment-${world.payment.id}'), isFalse);
      expect(syncShown('list-scope-note'), isTrue);
      expect(syncShown('list-filter-device'), isFalse);
      expect(syncShown('list-filter-user'), isFalse);
      await tester.tap(syncKey('payments-period-yesterday'));
      await animated(tester);
      await until(tester, () => syncShown('payments-empty'), what: 'nothing');
    });

    syncTest('whoever may not open the debts sees no payments', (tester) async {
      await asHub(tester);
      await pump(tester, const PaymentsScreen(), user: world.sami);
      await animated(tester);
      expect(syncShown('payments-total'), isFalse);
    });

    for (final locale in const ['ar', 'en', 'tr']) {
      for (final size in const [Size(360, 640), Size(640, 360)]) {
        syncTest('fits $size in $locale with large text', (tester) async {
          await samiTakes(tester);
          await asHub(tester);
          await pump(
            tester,
            const PaymentsScreen(),
            user: world.tarek,
            locale: locale,
            size: size,
            textScale: 1.3,
            realTheme: true,
          );
          await until(tester, () => syncShown('payments-list'), what: 'list');
          await animated(tester);
          expect(tester.takeException(), isNull);
          await tester.drag(syncKey('payments-list'), const Offset(0, -400));
          await animated(tester);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('"Return or void other users\' sales"', () {
    Future<void> allow(WidgetTester tester, Set<Permission> add) => onDb(
          tester,
          () async {
            await world.setRole(RolePreset.cashier, add: add);
            return true;
          },
        );

    syncTest('without it, a user limited to their own invoices is refused '
        'somebody else\'s; with it the invoice opens, and its number finds it '
        'in the list — which stays their own', (tester) async {
      await asHub(tester);
      await allow(tester, {Permission.returns, Permission.voidInvoices});
      await pump(tester, InvoiceDetailScreen(invoiceId: world.a.id!),
          user: world.sami);
      await until(tester, () => syncShown('scope-refused'), what: 'refused');
      await pump(tester, const ArchiveScreen(), user: world.sami);
      await until(tester, () => syncShown('archive-list'), what: 'the list');
      expect(syncShown('archive-others-note'), isFalse);
      await unpumpNow(tester);

      await allow(tester, {Permission.correctOthers});
      await pump(tester, InvoiceDetailScreen(invoiceId: world.a.id!),
          user: world.sami);
      await until(tester, () => syncShown('invoice-return'), what: 'opened');
      expect(syncShown('scope-refused'), isFalse);
      await unpumpNow(tester);

      final container =
          await pump(tester, const ArchiveScreen(), user: world.sami);
      await until(tester, () => syncShown('archive-list'), what: 'the list');
      expect(syncShown('archive-others-note'), isTrue);
      expect(syncShown('archive-invoice-${world.a.invoiceNo}'), isFalse);
      expect(syncShown('archive-invoice-${world.b.invoiceNo}'), isTrue);
      container
          .read(archiveFilterProvider.notifier)
          .setInvoiceNo('${world.a.invoiceNo}');
      await until(
        tester,
        () => syncShown('archive-invoice-${world.a.invoiceNo}'),
        what: 'found by its number',
      );
    });

    syncTest('a role that sees every invoice but may not correct others\': '
        'their own sale is asked nothing more, another user\'s asks a '
        'manager — one PIN', (tester) async {
      await onDb(tester, () async {
        await world.setRole(
          RolePreset.cashier,
          add: {Permission.returns, Permission.voidInvoices},
          scopes: {ScopeArea.invoices: DataScope.all},
        );
        return true;
      });
      await asHub(tester);
      await pump(
        tester,
        const Scaffold(key: ValueKey('host'), body: SizedBox.expand()),
        user: world.sami,
      );
      Future<OthersSale> check(int invoiceId) => checkOthersSale(
            tester.element(syncKey('host')),
            invoiceId: invoiceId,
            action: Permission.returns,
          );

      OthersSale? said;
      check(world.b.id!).then((value) => said = value).ignore();
      await until(tester, () => said != null, what: 'his own');
      expect(said, OthersSale.ownCheck);
      expect(overrideDialog, findsNothing);

      said = null;
      check(world.a.id!).then((value) => said = value).ignore();
      await until(
        tester,
        () => overrideDialog.evaluate().isNotEmpty,
        what: 'ask a manager',
      );
      await cancelOverride(tester);
      expect(said, OthersSale.refused);

      said = null;
      check(world.a.id!).then((value) => said = value).ignore();
      await until(
        tester,
        () => overrideDialog.evaluate().isNotEmpty,
        what: 'ask a manager',
      );
      await tester.enterText(syncKey('manager-override-pin'), '1234');
      await tester.tap(syncKey('manager-override-allow'));
      await until(tester, () => said != null, what: 'allowed');
      expect(said, OthersSale.approved);
    });

    syncTest('the return screen asks for it: another user\'s sale is not '
        'returned without a yes', (tester) async {
      await onDb(tester, () async {
        await world.setRole(
          RolePreset.cashier,
          add: {Permission.returns},
          scopes: {ScopeArea.invoices: DataScope.all},
        );
        return true;
      });
      await asHub(tester);
      await pump(tester, ReturnItemsScreen(invoiceId: world.a.id!),
          user: world.sami);
      await until(tester, () => syncShown('return-all'), what: 'the lines');
      await tester.tap(syncKey('return-all'));
      await settle(tester, 4);
      await tester.tap(syncKey('return-continue'));
      await animated(tester);
      await tester.tap(syncKey('return-confirm'));
      await animated(tester);
      expect(overrideDialog, findsOneWidget);
      final before = await onDb(
        tester,
        () => world.db.query('invoice_returns'),
      );
      await cancelOverride(tester);
      expect(
        await onDb(tester, () => world.db.query('invoice_returns')),
        hasLength(before.length),
      );
    });

    test('its name in the three languages', () {
      expect(en.fixPermCorrectOthers, "Return or void other users' sales");
      for (final code in ['ar', 'tr']) {
        expect(
          lookupAppLocalizations(Locale(code)).fixPermCorrectOthers,
          isNot(en.fixPermCorrectOthers),
        );
      }
    });
  });
}

/// Takes the app off the screen, so that the next [pumpSync] is a new one.
Future<void> unpumpNow(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}
