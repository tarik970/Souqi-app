import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/cost_change_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/unit_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/cost_change.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/products/bulk_cost_screen.dart';
import 'package:souqi/features/products/package_edit_screen.dart';
import 'package:souqi/features/products/product_form_screen.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/settings/profit_settings.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'invoice_test_utils.dart';
import 'turkish_test_kit.dart';

/// COST PRICES ON THE SMALLEST PHONE, AT THE LARGEST FONT — 360×640, font
/// scale 1.3 — in Arabic, English and Turkish, with the REAL fonts and the
/// app's theme (with the test font every letter is a square, and a fit test
/// passes or fails for the wrong reason).
///
/// The product form's cost with its currency and its hint, the package
/// page's cost, the bulk cost change with its preview, Settings → Profit &
/// expenses, and the "below cost" note on a sale line: nothing may overflow;
/// what does not fit scrolls.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  const phone = Size(360, 640);
  const keyboardInset = 280.0;
  const longProduct = {
    'ar': 'زيت دوار الشمس المكرر عبوة معدنية كبيرة للمطاعم والفنادق ٥ لتر',
    'en': 'Refined sunflower oil, large tin for restaurants and hotels, 5 L',
    'tr': 'Rafine ayçiçek yağı, lokanta ve oteller için büyük teneke, 5 L',
  };

  late AppDatabase database;
  late Product oil;
  late int cartonId;

  setUp(() async {
    database = await openTestDb();
    FeatureGate.switchOn([Feature.profit, Feature.packages]);
  });
  tearDown(() async {
    FeatureGate.reset();
    RegionFormats.reset();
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

  Future<void> animated(WidgetTester tester) async {
    await settle(tester, 28);
    for (var i = 0; i < 20 && tester.binding.transientCallbackCount > 0; i++) {
      await settle(tester, 4);
    }
  }

  /// A shop with prices in the millions: a long-named product costed in
  /// dollars, with a carton that has a cost of its own and a pack that has
  /// none; three more costed products and one without a cost.
  Future<void> seed(WidgetTester tester, String language) async {
    await tester.runAsync(() async {
      final db = database.db;
      await db.update(
        'currencies',
        {
          'rate_num': 13450,
          'rate_den': 1,
          'rate_updated_at': DateTime.utc(2026).millisecondsSinceEpoch,
        },
        where: 'code = ?',
        whereArgs: ['USD'],
      );
      final units = UnitRepository(db);
      final piece = await units.insertCustom('عبوة معدنية صغيرة');
      final carton = await units.insertCustom('كرتونة كبيرة للتصدير');
      final pack = await units.insertCustom('شدّة بلاستيكية مغلّفة');
      final products = ProductRepository(db);
      final id = await products.insert(Product(
        name: longProduct[language]!,
        code: '1001',
        kind: ProductKind.goods,
        unitId: piece,
        priceMinor: 12500000,
        currencyCode: 'SYP',
        costMinor: 87525, // 875.25 USD
        costCurrencyCode: 'USD',
        isFavorite: true,
      ));
      final saved = await PricingRepository(db).savePackages(id, [
        ProductPackage(
          productId: id,
          unitId: carton,
          factorThousandths: 12000,
          priceMinor: 145000000,
          costMinor: 1025050,
        ),
        ProductPackage(productId: id, unitId: pack, factorThousandths: 6500),
      ]);
      cartonId = saved.first.id!;
      oil = (await products.getById(id))!;
      for (final (name, cost) in [
        ('سكر أبيض ناعم كيس ٥٠ كغ للمعامل', 48750000),
        ('Basmati rice, extra long grain, 25 kg sack', 61250000),
        ('Çay, siyah, dökme, 10 kg çuval', 23999950),
      ]) {
        await products.insert(Product(
          name: name,
          kind: ProductKind.goods,
          unitId: piece,
          priceMinor: cost + 1250000,
          currencyCode: 'SYP',
          costMinor: cost,
          costCurrencyCode: 'SYP',
        ));
      }
      await products.insert(Product(
        name: 'Salt',
        kind: ProductKind.goods,
        unitId: piece,
        priceMinor: 5000,
        currencyCode: 'SYP',
      ));
    });
  }

  Future<void> pumpPhone(
    WidgetTester tester,
    Widget screen, {
    required String locale,
  }) async {
    const dpr = 2.0;
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = phone * dpr;
    tester.view.padding = const FakeViewPadding(top: 24 * dpr, bottom: 48 * dpr);
    tester.view.viewPadding = tester.view.padding;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          databaseProvider.overrideWithValue(database),
          appLocaleProvider
              .overrideWith(() => AppLocaleNotifier(Locale(locale))),
          nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
          appRestartProvider.overrideWithValue((_, _) async {}),
        ],
        child: MaterialApp(
          locale: Locale(locale),
          theme: buildTheme(locale),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: screen,
        ),
      ),
    );
    await settle(tester, 24);
    expect(tester.takeException(), isNull, reason: 'first frame, $locale');
  }

  /// Nothing overflowed since the last look — and when something did, WHAT.
  void expectNoOverflow(WidgetTester tester, String what) {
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
    fail([what, error, ...culprits].join('\n'));
  }

  Finder key(String value) => find.byKey(ValueKey(value));

  Future<void> keyboard(WidgetTester tester, {required bool up}) async {
    tester.view.viewInsets = up
        ? FakeViewPadding(bottom: keyboardInset * tester.view.devicePixelRatio)
        : FakeViewPadding.zero;
    await settle(tester);
    expectNoOverflow(tester, 'keyboard ${up ? 'up' : 'down'}');
  }

  Finder vertical() => find
      .byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      )
      .first;

  /// Drags the page to its end, checking for an overflow on the way.
  Future<void> scrollThrough(WidgetTester tester, String what) async {
    final list = vertical();
    for (var i = 0; i < 40; i++) {
      final position = tester.state<ScrollableState>(list).position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(list, const Offset(0, -150));
      await settle(tester, 4);
      expectNoOverflow(tester, '$what, after $i drags');
    }
  }

  Future<void> toTop(WidgetTester tester) async {
    await tester.drag(vertical(), const Offset(0, 6000));
    await settle(tester, 4);
  }

  Future<void> to(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(target, 100, scrollable: vertical());
    await tester.ensureVisible(target);
    await settle(tester, 4);
    expectNoOverflow(tester, 'scrolling to $target');
  }

  Future<void> tapOn(WidgetTester tester, Finder target) async {
    await to(tester, target);
    await tester.tap(target);
    await animated(tester);
    expectNoOverflow(tester, 'after tapping $target');
  }

  /// On screen, inside the screen's width.
  void expectInside(WidgetTester tester, Finder finder, String what) {
    expect(finder, findsOneWidget, reason: what);
    final rect = tester.getRect(finder);
    expect(rect.left, greaterThanOrEqualTo(0), reason: what);
    expect(rect.right, lessThanOrEqualTo(phone.width), reason: what);
    expect(rect.width, greaterThan(0), reason: what);
  }

  for (final locale in ['ar', 'en', 'tr']) {
    group(locale, () {
      testWidgets('the product form with the cost, its currency and its hint',
          (tester) async {
        await seed(tester, locale);
        await pumpPhone(tester, ProductFormScreen(product: oil), locale: locale);
        await to(tester, key('product-cost'));
        expectInside(tester, key('product-cost'), 'the cost field');
        expectInside(tester, key('product-cost-currency'), 'its currency');
        // The stored cost, in dollars with their two decimals.
        expect(
          tester.widget<TextFormField>(key('product-cost')).controller!.text,
          startsWith('875'),
        );
        // The longest hint: the price is below the cost (red, two lines).
        await tester.enterText(key('product-cost'), '9999999.99');
        await settle(tester, 4);
        expectNoOverflow(tester, 'a cost above the price');
        // Not an amount: the error line.
        await tester.enterText(key('product-cost'), '12x');
        await settle(tester, 4);
        await keyboard(tester, up: true);
        await scrollThrough(tester, 'the form, keyboard up');
        await keyboard(tester, up: false);
        await toTop(tester);
        await scrollThrough(tester, 'the form');

        // The same currency as the price: "profit per unit" with millions.
        await tester.runAsync(
          () => database.db.update(
            'products',
            {'cost_minor': 11999950, 'cost_currency_code': 'SYP'},
            where: 'id = ?',
            whereArgs: [oil.id],
          ),
        );
        final inPounds = (await tester.runAsync(
          () => ProductRepository(database.db).getById(oil.id!),
        ))!;
        await pumpPhone(
          tester,
          ProductFormScreen(product: inPounds),
          locale: locale,
        );
        await to(tester, key('product-cost'));
        await keyboard(tester, up: true);
        await keyboard(tester, up: false);
        // The cost currency's menu.
        await tapOn(tester, key('product-cost-currency'));
      });

      testWidgets('the product form with the cost hidden behind the PIN',
          (tester) async {
        await seed(tester, locale);
        await tester.runAsync(() async {
          final settings = SettingsRepository(database.db);
          await PinRepository(settings).set('2580');
          await settings.setBool(SettingsKeys.adminRequirePin, true);
        });
        await pumpPhone(tester, ProductFormScreen(product: oil), locale: locale);
        await to(tester, key('product-cost-hidden'));
        expectInside(tester, key('product-cost-hidden'), 'the hidden tile');
        expectInside(tester, key('product-cost-show'), '"Show"');
        expect(key('product-cost'), findsNothing);
        await scrollThrough(tester, 'the form, cost hidden');
        // "Show": the PIN dialog, with the keyboard up.
        await tapOn(tester, key('product-cost-show'));
        expect(key('pin-entry-dialog'), findsOneWidget);
        await keyboard(tester, up: true);
        await keyboard(tester, up: false);
      });

      testWidgets('the package page with a cost of its own, and with none',
          (tester) async {
        await seed(tester, locale);
        await pumpPhone(tester, ProductFormScreen(product: oil), locale: locale);

        // The carton: its own cost.
        await tapOn(tester, key('package-row-0'));
        expect(find.byType(PackageEditScreen), findsOneWidget);
        await to(tester, key('package-cost'));
        expectInside(tester, key('package-cost'), 'the package cost');
        expect(
          tester.widget<TextFormField>(key('package-cost')).controller!.text,
          startsWith('10250'),
        );
        await keyboard(tester, up: true);
        await scrollThrough(tester, 'the carton, keyboard up');
        await keyboard(tester, up: false);
        // Not an amount: the error line under it.
        await tester.enterText(key('package-cost'), '1x');
        await tapOn(tester, key('package-done'));
        expect(find.byType(PackageEditScreen), findsOneWidget);
        await to(tester, key('package-cost'));
        await tester.enterText(key('package-cost'), '10250.50');
        await tapOn(tester, key('package-done'));
        expect(find.byType(PackageEditScreen), findsNothing);

        // The pack: empty, with what it falls back to (6.5 × 875.25 USD).
        await tapOn(tester, key('package-row-1'));
        expect(find.byType(PackageEditScreen), findsOneWidget);
        await to(tester, key('package-cost'));
        expect(
          tester.widget<TextFormField>(key('package-cost')).controller!.text,
          '',
        );
        await keyboard(tester, up: true);
        await scrollThrough(tester, 'the pack, keyboard up');
        await keyboard(tester, up: false);
      });

      testWidgets('the bulk cost change: choices, preview, apply, undo',
          (tester) async {
        await seed(tester, locale);
        await pumpPhone(tester, const BulkCostScreen(), locale: locale);
        await scrollThrough(tester, 'before the preview');
        await toTop(tester);
        // The scope "one cost currency" with its menu.
        await tapOn(tester, key('bulk-cost-scope-currency'));
        expectInside(tester, key('bulk-cost-currency'), 'the currency menu');
        await tapOn(tester, key('bulk-cost-scope-selected'));
        expectInside(tester, key('bulk-cost-choose'), '"choose"');
        await tapOn(tester, key('bulk-cost-scope-all'));

        // Not a percentage: the error line (three lines at this size).
        await tapOn(tester, key('bulk-cost-preview'));
        await to(tester, key('bulk-cost-percent'));
        await tester.enterText(key('bulk-cost-percent'), '7.5');
        await settle(tester, 4);
        await keyboard(tester, up: true);
        await keyboard(tester, up: false);
        await tapOn(tester, key('bulk-cost-round-100'));
        await tapOn(tester, key('bulk-cost-preview'));

        // Five costs (four products and the carton); salt has none.
        await to(tester, key('bulk-cost-preview-count'));
        expectInside(tester, key('bulk-cost-preview-count'), 'the count');
        await to(tester, key('bulk-cost-without'));
        expectInside(tester, key('bulk-cost-without'), 'the note');
        await to(tester, key('bulk-cost-line-${oil.id}'));
        await to(tester, key('bulk-cost-line-${oil.id}-$cartonId'));
        expectInside(
          tester,
          key('bulk-cost-new-${oil.id}-$cartonId'),
          'the carton\'s new cost',
        );
        await scrollThrough(tester, 'the preview');
        await to(tester, key('bulk-cost-apply'));
        expectInside(tester, key('bulk-cost-apply'), 'the apply button');
        await tester.tap(key('bulk-cost-apply'));
        await animated(tester);
        expectNoOverflow(tester, 'applied: the snack bar');
        final changed = await tester.runAsync(
          () => CostChangeRepository(database.db).lastUndoable(),
        );
        expect(changed!.costCount, 5);

        // The "last change" card with its undo.
        await toTop(tester);
        expectInside(tester, key('bulk-cost-last'), 'the last change');
        expectInside(tester, key('bulk-cost-undo'), 'undo');
        await scrollThrough(tester, 'after applying');
        await toTop(tester);
        await tester.tap(key('bulk-cost-undo'));
        await animated(tester);
        expectNoOverflow(tester, 'undone: the snack bar');
        expect(key('bulk-cost-last'), findsNothing);
      });

      testWidgets('a bulk change undone after costs changed again: the long '
          'snack bar', (tester) async {
        await seed(tester, locale);
        await tester.runAsync(() async {
          final costs = CostChangeRepository(database.db);
          await costs.apply(await costs.preview(
            basisPoints: 1250,
            rounding: PriceRounding.none,
            scope: PriceChangeScope.all,
          ));
          await database.db.update(
            'products',
            {'cost_minor': 1},
            where: 'cost_currency_code = ?',
            whereArgs: ['SYP'],
          );
        });
        await pumpPhone(tester, const BulkCostScreen(), locale: locale);
        expectInside(tester, key('bulk-cost-last'), 'the last change');
        await tester.tap(key('bulk-cost-undo'));
        await animated(tester);
        expectNoOverflow(tester, 'restored and skipped');
        expect(find.byType(SnackBar), findsOneWidget);
      });

      testWidgets('Settings → Profit & expenses, both switches',
          (tester) async {
        await pumpPhone(
          tester,
          Scaffold(body: ListView(children: const [ProfitSettingsSection()])),
          locale: locale,
        );
        expectInside(tester, key('setting-profit'), 'the switch');
        expectInside(tester, key('setting-warn-below-cost'), 'the warning');
        await scrollThrough(tester, 'the section');
        await toTop(tester);
        await tester.tap(key('setting-warn-below-cost'));
        await animated(tester);
        expectNoOverflow(tester, 'the warning switched on');
        expect(
          tester
              .widget<SwitchListTile>(key('setting-warn-below-cost'))
              .value,
          isTrue,
        );

        // Not switched on yet: the one switch.
        FeatureGate.reset();
        await pumpPhone(
          tester,
          Scaffold(body: ListView(children: const [ProfitSettingsSection()])),
          locale: locale,
        );
        expectInside(tester, key('setting-profit'), 'the switch');
        expect(key('setting-warn-below-cost'), findsNothing);
      });

      testWidgets('the sale screen: the "below cost" note under a line with '
          'a long name, a package and a hint', (tester) async {
        await seed(tester, locale);
        await tester.runAsync(
          () => SettingsRepository(database.db)
              .setBool(SettingsKeys.warnBelowCost, true),
        );
        await pumpPhone(tester, const SaleScreen(), locale: locale);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(SaleScreen)),
          listen: false,
        );
        final cart = container.read(cartProvider.notifier);
        // Sold under its cost of 875.25 USD (11,772,112 pounds)…
        cart.add(CartLine(
          productId: oil.id,
          name: oil.name,
          unitName: 'عبوة معدنية صغيرة',
          unitPriceMinor: 9999950,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 12500,
        ));
        // …and a carton under its own.
        cart.add(CartLine(
          productId: oil.id,
          name: oil.name,
          unitName: 'كرتونة كبيرة للتصدير',
          unitPriceMinor: 99999950,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 3000,
          packageId: cartonId,
          packageFactorThousandths: 12000,
          baseUnitName: 'عبوة معدنية صغيرة',
        ));
        await settle(tester, 24);
        expectNoOverflow(tester, 'two lines below cost');
        final lines = container.read(cartProvider).lines;
        for (final line in lines) {
          final note = key('cart-line-below-cost-${line.id}');
          await tester.ensureVisible(note);
          await settle(tester, 4);
          expectInside(tester, note, 'the note of line ${line.id}');
        }
        expectNoOverflow(tester, 'the notes on screen');
        await keyboard(tester, up: true);
        await keyboard(tester, up: false);
      });
    });
  }
}
