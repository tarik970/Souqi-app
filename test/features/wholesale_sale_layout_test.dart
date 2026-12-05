import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/features/sale/quantity_sheet.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';

/// WHOLESALE on the smallest phone the app targets — 360×640 — with the
/// keyboard up and the system font at 1.3, in English and in Arabic: the
/// sale screen with the price-level chip, the level menu, the quantity
/// sheet of a product with four packages, and the new-item sheet with
/// "also set as Retail". Nothing may overflow, and the button that finishes
/// the job stays on the screen.
///
/// Drawn with the app's own theme and its real font (Tajawal): with the
/// test font these would pass whatever the phone shows.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
    final tajawal = FontLoader('Tajawal');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      final bytes = File('assets/fonts/Tajawal-$weight.ttf').readAsBytesSync();
      tajawal.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await tajawal.load();
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  const phone = Size(360, 640);
  const keyboardInset = 300.0;
  const product = 'Sunflower oil 1 L, imported';
  const cartonBarcode = '5901234123457';

  late AppDatabase database;
  late int customerId;
  late List<ProductPackage> packages;

  setUp(() async {
    database = await openTestDb();
    FeatureGate.switchOn([Feature.priceLevels, Feature.packages]);
  });
  tearDown(() async {
    FeatureGate.reset();
    await database.close();
  });

  Future<void> settle(WidgetTester tester, [int rounds = 12]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await tester.pump();
  }

  Future<T> db<T extends Object>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    final result = await tester.runAsync(action);
    if (result == null) throw StateError('runAsync returned no result');
    return result;
  }

  /// A wholesaler at its busiest: all five levels in use under long names,
  /// dollars sellable (the currency picker and the rate shortcut share the
  /// chips' row), a product with a long name and four packages with long
  /// unit names, and a customer with a long name on the third level.
  Future<void> seed(WidgetTester tester) => db(tester, () async {
    final sql = database.db;
    await sql.update(
      'currencies',
      {'rate_num': 13000, 'rate_den': 1, 'rate_updated_at': 1},
      where: 'code = ?',
      whereArgs: ['USD'],
    );
    final pricing = PricingRepository(sql);
    for (final (id, ar, en) in [
      (2, 'جملة', 'Wholesale'),
      (3, 'نصف جملة للمحلات', 'Half wholesale for shops'),
      (4, 'موزع معتمد', 'Authorised distributor'),
      (5, 'سعر خاص بالمطاعم', 'Restaurants and hotels'),
    ]) {
      await pricing.saveLevel(
        PriceLevel(
          id: id,
          nameAr: ar,
          nameEn: en,
          isActive: true,
          ruleBasisPoints: id == 3 ? -1000 : null,
        ),
      );
    }
    Future<int> unit(String ar, String en) => sql.insert('units', {
      'name_ar': ar,
      'name_en': en,
      'is_preset': 0,
      'is_active': 1,
      'sort_order': 90,
    });
    final bottle = await unit('عبوة', 'bottle');
    final productId = await sql.insert('products', {
      'name': product,
      'name_norm': product.toLowerCase(),
      'kind': 'GOODS',
      'unit_id': bottle,
      'price_minor': 15250000,
      'currency_code': 'SYP',
      'is_favorite': 1,
      'is_active': 1,
      'created_at': 0,
      'updated_at': 0,
    });
    await pricing.setLevelPrice(productId, 2, 14500000);
    packages = await pricing.savePackages(productId, [
      ProductPackage(
        productId: productId,
        unitId: await unit('كرتونة كبيرة', 'large carton'),
        factorThousandths: 12000,
        barcode: cartonBarcode,
      ),
      ProductPackage(
        productId: productId,
        unitId: await unit('شدّة بلاستيك', 'shrink pack'),
        factorThousandths: 6000,
      ),
      ProductPackage(
        productId: productId,
        unitId: await unit('طبلية كاملة', 'full pallet'),
        factorThousandths: 720000,
      ),
      ProductPackage(
        productId: productId,
        unitId: await unit('نصف كرتونة', 'half carton'),
        factorThousandths: 6500,
      ),
    ]);
    customerId = await CustomerRepository(sql).insert(
      const Customer(
        name: 'عبد الرحمن محمد الأحمد — سوبر ماركت النور',
        priceLevelId: 3,
        address: 'دمشق، المزة، شارع الجلاء',
      ),
    );
    await pricing.setCustomerPrice(
      customerId: customerId,
      productId: productId,
      packageId: packages.first.id!,
      priceMinor: 170000000,
    );
    return productId;
  });

  Future<void> pumpSale(
    WidgetTester tester, {
    required double textScale,
    required String locale,
    Size size = phone,
  }) async {
    const dpr = 2.0;
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = size * dpr;
    tester.view.padding = const FakeViewPadding(
      top: 24 * dpr,
      bottom: 48 * dpr,
    );
    tester.view.viewPadding = tester.view.padding;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          databaseProvider.overrideWithValue(database),
          appLocaleProvider.overrideWith(
            () => AppLocaleNotifier(Locale(locale)),
          ),
        ],
        child: MaterialApp(
          locale: Locale(locale),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(),
          home: const SaleScreen(),
        ),
      ),
    );
    await settle(tester);
  }

  void raiseKeyboard(WidgetTester tester) {
    tester.view.viewInsets = FakeViewPadding(
      bottom: keyboardInset * tester.view.devicePixelRatio,
    );
  }

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(SaleScreen)));

  /// [finder] is wholly on the screen, above the navigation bar.
  void expectOnScreen(WidgetTester tester, Finder finder, String what) {
    final rect = tester.getRect(finder);
    expect(rect.left, greaterThanOrEqualTo(0), reason: what);
    expect(rect.right, lessThanOrEqualTo(phone.width), reason: what);
    expect(rect.top, greaterThanOrEqualTo(0), reason: what);
    expect(rect.bottom, lessThanOrEqualTo(phone.height - 48), reason: what);
  }

  /// Nothing overflowed since the last look — and when something did, WHAT:
  /// the framework's one-line message does not say which row.
  void expectNoOverflow(WidgetTester tester) {
    final error = tester.takeException();
    if (error == null) return;
    final culprits = <String>[];
    void visit(RenderObject node) {
      if (node.toStringShort().contains('OVERFLOWING')) {
        culprits.add(
          '${node.toStringShort()} ${node.paintBounds}: ${node.debugCreator}',
        );
      }
      node.visitChildren(visit);
    }

    visit(tester.binding.rootElement!.renderObject!);
    fail([error, ...culprits].join('\n'));
  }

  Future<void> scan(WidgetTester tester, String code) async {
    await tester.enterText(
      find.byKey(const ValueKey('sale-search-field')),
      code,
    );
    await settle(tester);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
  }

  group('the favorites bar on the smallest phones (every shop)', () {
    /// Is the favorites bar on the screen?
    bool favoritesShown(WidgetTester tester) =>
        find.widgetWithText(FilledButton, product).evaluate().isNotEmpty;

    Future<void> sellOne(WidgetTester tester, [String locale = 'en']) async {
      await tester.tap(find.widgetWithText(FilledButton, product));
      await settle(tester, 26);
      await tester.tap(
        find.widgetWithText(
          FilledButton,
          lookupAppLocalizations(Locale(locale)).addToCart,
        ),
      );
      await settle(tester, 26);
      expect(find.byType(QuantitySheet), findsNothing);
    }

    testWidgets('360×640 at font 1.3: the bar folds away while the cart has '
        'something, the line is on the screen, and it comes back with an '
        'empty cart', (tester) async {
      FeatureGate.reset(); // a grocery: no wholesale at all
      await seed(tester);
      await pumpSale(tester, textScale: 1.3, locale: 'en');
      expect(favoritesShown(tester), isTrue);
      await sellOne(tester);
      expectNoOverflow(tester);
      expect(favoritesShown(tester), isFalse);
      expectOnScreen(
        tester,
        find.byKey(const ValueKey('cart-line-detail-1')),
        'the cart line',
      );
      expectOnScreen(tester, find.byKey(const ValueKey('sale-save')), 'Save');
      // The search box still finds every product.
      await tester.enterText(
        find.byKey(const ValueKey('sale-search-field')),
        'Sunf',
      );
      await settle(tester);
      expect(find.text(product), findsWidgets);
      await tester.enterText(
        find.byKey(const ValueKey('sale-search-field')),
        '',
      );
      await settle(tester);

      containerOf(tester).read(cartProvider.notifier).remove(1);
      await settle(tester);
      expect(favoritesShown(tester), isTrue);
      expectNoOverflow(tester);
    });

    testWidgets('the same phone at the ordinary font keeps the bar', (
      tester,
    ) async {
      FeatureGate.reset();
      await seed(tester);
      await pumpSale(tester, textScale: 1.0, locale: 'en');
      await sellOne(tester);
      expect(favoritesShown(tester), isTrue);
      expectNoOverflow(tester);
    });

    testWidgets('a taller phone at font 1.3 keeps the bar', (tester) async {
      FeatureGate.reset();
      await seed(tester);
      await pumpSale(
        tester,
        textScale: 1.3,
        locale: 'ar',
        size: const Size(360, 780),
      );
      await sellOne(tester, 'ar');
      expect(favoritesShown(tester), isTrue);
      expectNoOverflow(tester);
    });
  });

  for (final locale in ['en', 'ar', 'tr']) {
    for (final scale in [1.0, 1.3]) {
      final at = '($locale, font $scale)';
      final l10n = lookupAppLocalizations(Locale(locale));

      testWidgets('the sale screen with the level chip, a customer, two '
          'currencies and package lines fits $at', (tester) async {
        await seed(tester);
        await pumpSale(tester, textScale: scale, locale: locale);
        expect(find.byKey(const ValueKey('sale-level-chip')), findsOneWidget);
        expectNoOverflow(tester);

        // A carton by its barcode, then the customer: their level, their
        // special price for the carton — and a discount on top.
        await scan(tester, cartonBarcode);
        await scan(tester, cartonBarcode);
        final container = containerOf(tester);
        container
            .read(saleCustomerProvider.notifier)
            .attach(
              SaleCustomer(
                customerId: customerId,
                name: 'عبد الرحمن محمد الأحمد — سوبر ماركت النور',
                priceLevelId: 3,
              ),
            );
        container
            .read(cartProvider.notifier)
            .setDiscount(const Discount.percent(250));
        await settle(tester);
        expectNoOverflow(tester);
        expect(container.read(cartProvider).priceLevelId, 3);
        expect(
          container.read(cartProvider).lines.single.priceSource,
          PriceSource.special,
        );
        // The line says so — on screen: at the large font the favorites bar
        // has folded away to give the cart its room.
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('cart-line-hint-1')))
              .data,
          l10n.cartSpecialPrice,
        );
        // Readable: the line's own text is not squeezed into a column by
        // its total — at the large font that total goes on its own line.
        expect(
          tester
              .getSize(find.byKey(const ValueKey('cart-line-detail-1')))
              .height,
          lessThan(80),
        );
        expectOnScreen(
          tester,
          find.byKey(const ValueKey('cart-line-total-1')),
          'the line total',
        );
        expectOnScreen(
          tester,
          find.byKey(const ValueKey('cart-line-hint-1')),
          "the line's mark",
        );
        // Save is on the screen, whole.
        expectOnScreen(tester, find.byKey(const ValueKey('sale-save')), 'Save');
        expectOnScreen(
          tester,
          find.byKey(const ValueKey('sale-level-chip')),
          'the chip',
        );

        // The level menu: five levels, long names.
        await tester.tap(find.byKey(const ValueKey('sale-level-chip')));
        await settle(tester, 24);
        expectNoOverflow(tester);
        for (var id = 1; id <= 5; id++) {
          expectOnScreen(
            tester,
            find.byKey(ValueKey('sale-level-$id')),
            'level $id',
          );
        }
        await tester.tap(find.byKey(const ValueKey('sale-level-2')));
        await settle(tester, 24);
        expect(container.read(cartProvider).priceLevelId, 2);
        expectNoOverflow(tester);

        // Typing in the search box, the keyboard up.
        await tester.enterText(
          find.byKey(const ValueKey('sale-search-field')),
          'Sunf',
        );
        await settle(tester);
        raiseKeyboard(tester);
        await settle(tester);
        expectNoOverflow(tester);
        expect(find.byKey(const ValueKey('cart-total')), findsOneWidget);
      });

      testWidgets('the quantity sheet of a product with four packages fits '
          '$at', (tester) async {
        await seed(tester);
        await pumpSale(tester, textScale: scale, locale: locale);
        await tester.tap(find.text(product).first);
        await settle(tester, 26);
        expect(find.byType(QuantitySheet), findsOneWidget);
        expectNoOverflow(tester);
        expect(find.byKey(const ValueKey('package-chip-base')), findsOneWidget);

        // The last package: the row of chips scrolls sideways to it.
        final last = find.byKey(ValueKey('package-chip-${packages.last.id}'));
        await tester.ensureVisible(last);
        await settle(tester, 4);
        await tester.tap(last);
        await settle(tester, 4);
        expect(find.byKey(const ValueKey('package-equals')), findsOneWidget);
        expectNoOverflow(tester);
        final addButton = find.widgetWithText(FilledButton, l10n.addToCart);
        expectOnScreen(tester, addButton, 'Add');

        // With a keyboard raised over the sheet: Add stays above it.
        raiseKeyboard(tester);
        await settle(tester);
        expectNoOverflow(tester);
        expect(
          tester.getRect(addButton).bottom,
          lessThanOrEqualTo(phone.height - keyboardInset),
        );
        tester.view.viewInsets = FakeViewPadding.zero;
        await settle(tester);

        await tester.tap(addButton);
        await settle(tester, 26);
        expect(find.byType(QuantitySheet), findsNothing);
        expectNoOverflow(tester);
        // 6.5 bottles in half a carton.
        expect(
          containerOf(tester)
              .read(cartProvider)
              .lines
              .single
              .baseQtyThousandths,
          6500,
        );
      });

      testWidgets('the new-item sheet at a price level, with "also set as '
          'Retail" and "More" open, fits $at', (tester) async {
        await seed(tester);
        await pumpSale(tester, textScale: scale, locale: locale);
        await tester.tap(find.byKey(const ValueKey('sale-level-chip')));
        await settle(tester, 24);
        // The longest level name there is.
        await tester.tap(find.byKey(const ValueKey('sale-level-5')));
        await settle(tester, 24);

        await scan(tester, 'Olive oil extra virgin');
        await settle(tester, 26);
        expect(find.byType(QuantitySheet), findsOneWidget);
        expect(
          find.byKey(const ValueKey('new-item-also-retail')),
          findsOneWidget,
        );
        expectNoOverflow(tester);
        await tester.ensureVisible(find.byKey(const ValueKey('new-item-more')));
        await settle(tester, 4);
        await tester.tap(find.byKey(const ValueKey('new-item-more')));
        await settle(tester, 4);
        expectNoOverflow(tester);
        final addButton = find.widgetWithText(FilledButton, l10n.addToCart);
        expectOnScreen(tester, addButton, 'Add');

        raiseKeyboard(tester);
        await settle(tester);
        expectNoOverflow(tester);
        expect(
          tester.getRect(addButton).bottom,
          lessThanOrEqualTo(phone.height - keyboardInset),
        );
      });
    }
  }
}
