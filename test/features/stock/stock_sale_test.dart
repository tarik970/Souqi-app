import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/features/returns/return_items_screen.dart';
import 'package:souqi/features/returns/return_screen.dart';
import 'package:souqi/features/sale/sale_invoice_screen.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../permissions/permissions_test_kit.dart'
    show PermShop, approve, managerPin, overrideDialog;
import 'stock_test_kit.dart';

/// THE SALE AND THE STOCK (app 2.0.0, docs/inventory-design.md §9.2): the
/// note on the line, one tap to save, what "Forbid" asks — and the return
/// that does not go back on the shelf.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late StockShop shop;

  tearDown(() => shop.close());

  final save = find.byKey(const ValueKey('sale-save'));

  Future<ProviderContainer> sale(WidgetTester tester, {int? userId}) =>
      pumpAs(tester, shop.database, const SaleScreen(), userId: userId);

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await settle(tester, 4);
    }
    expect(done(), isTrue, reason: 'timed out waiting');
    await animated(tester);
  }

  Future<int> put(
    WidgetTester tester,
    ProviderContainer container,
    int id,
    int pieces,
  ) async {
    final product = await onDb(tester, () => shop.product(id));
    container.read(cartProvider.notifier).add(lineOf(product, pieces: pieces));
    await settle(tester);
    return container.read(cartProvider).lines.last.id;
  }

  Future<int> sales(WidgetTester tester) => onDb(tester, shop.sales);
  Future<num> has(WidgetTester tester, int id) =>
      onDb(tester, () async => (await shop.has(id)) ?? -999);

  permTest('OFF: no note, nothing is asked, nothing is moved',
      (tester) async {
    shop = await onDb(tester, () => StockShop.open(on: false));
    final container = await sale(tester);
    final line = await put(tester, container, shop.sugar, 5);
    expect(key('cart-line-stock-$line'), findsNothing);
    await tester.tap(save);
    await animated(tester);
    expect(find.byType(SaleInvoiceScreen), findsOneWidget);
    expect(await onDb(tester, () => shop.moves(shop.sugar)), isEmpty);
  });

  permTest('"Warn": "Only 2 left" on the line, "Stock will be −3" with none — '
      'and Save is ONE TAP', (tester) async {
    shop = await onDb(tester, StockShop.open);
    await onDb(tester, () async {
      await shop.count(shop.sugar, 2);
      await shop.count(shop.tea, 0);
      return true;
    });
    final container = await sale(tester);
    final enough = await put(tester, container, shop.sugar, 2);
    expect(key('cart-line-stock-$enough'), findsNothing);
    // Two lines of one product are added up.
    final more = await put(tester, container, shop.sugar, 1);
    final none = await put(tester, container, shop.tea, 3);
    // Not counted yet: nothing is known, nothing is said.
    final open = await put(tester, container, shop.oil, 50);
    expect(textOf(tester, 'cart-line-stock-$more'), 'Only 2 piece left');
    expect(textOf(tester, 'cart-line-stock-$none'), contains('3 piece'));
    expect(textOf(tester, 'cart-line-stock-$none'), startsWith('Stock will be'));
    expect(key('cart-line-stock-$open'), findsNothing);

    await tester.tap(save);
    await animated(tester);
    expect(find.byType(SaleInvoiceScreen), findsOneWidget);
    expect(await has(tester, shop.sugar), -1);
    expect(await has(tester, shop.tea), -3);
  });

  permTest('"No warning": the line says nothing', (tester) async {
    shop = await onDb(tester, StockShop.open);
    await onDb(tester, () async {
      await shop.count(shop.sugar, 0);
      await shop.belowZero(BelowZero.off);
      return true;
    });
    final container = await sale(tester);
    final line = await put(tester, container, shop.sugar, 1);
    expect(key('cart-line-stock-$line'), findsNothing);
    await tester.tap(save);
    await animated(tester);
    expect(await sales(tester), 1);
  });

  group('"Forbid"', () {
    Future<void> forbid(WidgetTester tester) => onDb(tester, () async {
          await shop.count(shop.sugar, 2);
          await shop.belowZero(BelowZero.forbid);
          return true;
        });

    permTest('enough in stock: one tap, nothing is asked', (tester) async {
      shop = await onDb(tester, StockShop.open);
      await forbid(tester);
      final container = await sale(tester);
      await put(tester, container, shop.sugar, 2);
      await put(tester, container, shop.oil, 9);
      await tester.tap(save);
      await animated(tester);
      expect(await sales(tester), 1);
      expect(await onDb(tester, () => shop.audit('STOCK_BELOW_ZERO')), isEmpty);
    });

    permTest('a shop without a PIN: refused, and says what there is',
        (tester) async {
      shop = await onDb(tester, StockShop.open);
      await forbid(tester);
      final container = await sale(tester);
      await put(tester, container, shop.sugar, 3);
      await tester.tap(save);
      await animated(tester);
      expect(
        find.text('Not enough in stock. Sugar: 2 piece in stock'),
        findsOneWidget,
      );
      expect(await sales(tester), 0);
      expect(container.read(cartProvider).lines, hasLength(1));
    });

    permTest('with a PIN: asked for it; without it nothing is sold, with it '
        'the sale goes and the log says so', (tester) async {
      shop = await onDb(tester, StockShop.open);
      await forbid(tester);
      await onDb(tester, () async {
        await PinRepository(SettingsRepository(shop.db)).set('2580');
        return true;
      });
      final container = await sale(tester);
      await put(tester, container, shop.sugar, 3);
      await tester.tap(save);
      await until(
        tester,
        () => key('pin-entry-dialog').evaluate().isNotEmpty,
      );
      await tester.tap(find.descendant(
        of: key('pin-entry-dialog'),
        matching: find.text('Cancel'),
      ));
      await animated(tester);
      expect(await sales(tester), 0);

      await tester.tap(save);
      await until(
        tester,
        () => key('pin-entry-dialog').evaluate().isNotEmpty,
      );
      await tester.enterText(key('pin-entry-field'), '2580');
      await tester.tap(key('pin-entry-ok'));
      await until(
        tester,
        () => find.byType(SaleInvoiceScreen).evaluate().isNotEmpty,
      );
      expect(await has(tester, shop.sugar), -1);
      expect(
        await onDb(tester, () => shop.audit('STOCK_BELOW_ZERO')),
        hasLength(1),
      );
    });

    permTest('with users: a cashier asks a manager; a manager just sells',
        (tester) async {
      final people = await onDb(tester, PermShop.open);
      shop = await onDb(
          tester, () => StockShop.open(database: people.database));
      await forbid(tester);
      await onDb(tester, () async {
        await people.setRole(
          RolePreset.manager,
          add: {Permission.sellBelowStock, Permission.sell},
        );
        return true;
      });
      var container = await sale(tester, userId: people.cashier.id);
      await put(tester, container, shop.sugar, 3);
      await tester.tap(save);
      await until(tester, () => overrideDialog.evaluate().isNotEmpty);
      await approve(tester, managerPin, approverName: 'Mona');
      await until(
        tester,
        () => find.byType(SaleInvoiceScreen).evaluate().isNotEmpty,
      );
      final log = await onDb(tester, () => shop.audit('STOCK_BELOW_ZERO'));
      expect('${log.single['details']}', contains('Mona'));

      container = await sale(tester, userId: people.manager.id);
      await put(tester, container, shop.sugar, 1);
      await tester.tap(save);
      await until(
        tester,
        () => find.byType(SaleInvoiceScreen).evaluate().isNotEmpty,
      );
      expect(await sales(tester), 2);
      expect(await has(tester, shop.sugar), -2);
    });
  });

  permTest('A RETURN: back on the shelf, or damaged — refunded all the same',
      (tester) async {
    shop = await onDb(tester, StockShop.open);
    await onDb(tester, () async {
      await shop.count(shop.sugar, 10);
      await shop.count(shop.tea, 10);
      return true;
    });
    final container = await sale(tester);
    await put(tester, container, shop.sugar, 4);
    await put(tester, container, shop.tea, 4);
    await tester.tap(save);
    await animated(tester);
    final invoice = await onDb(
      tester,
      () async => (await shop.db.query('invoices')).single['id']! as int,
    );
    await pumpAs(
      tester,
      shop.database,
      ReturnItemsScreen(invoiceId: invoice),
    );
    // Asked only of a line something comes back of.
    expect(key('return-damaged-0'), findsNothing);
    await tester.tap(key('return-all'));
    await settle(tester);
    expect(key('return-shelf-0'), findsOneWidget);
    await tester.tap(key('return-damaged-1'));
    await settle(tester);
    await tester.tap(key('return-continue'));
    await animated(tester);
    await tester.tap(key('return-confirm'));
    await until(
      tester,
      () => find.byType(ReturnScreen).evaluate().isNotEmpty,
    );
    expect(await has(tester, shop.sugar), 10, reason: 'back on the shelf');
    expect(await has(tester, shop.tea), 6, reason: 'damaged: it is gone');
    final refund = await onDb(
      tester,
      () async => (await shop.db.query('invoice_returns')).single['refund_minor']! as int,
    );
    expect(refund, 8000);
  });

  permTest('OFF: the return page asks nothing new', (tester) async {
    shop = await onDb(tester, () => StockShop.open(on: false));
    final container = await sale(tester);
    await put(tester, container, shop.sugar, 2);
    await tester.tap(save);
    await animated(tester);
    final invoice = await onDb(
      tester,
      () async => (await shop.db.query('invoices')).single['id']! as int,
    );
    await pumpAs(
      tester,
      shop.database,
      ReturnItemsScreen(invoiceId: invoice),
    );
    await tester.tap(key('return-all'));
    await settle(tester);
    expect(key('return-damaged-0'), findsNothing);
    expect(FeatureGate.isOn(Feature.inventory), isFalse);
  });
}
