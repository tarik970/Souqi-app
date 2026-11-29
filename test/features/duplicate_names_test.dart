import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/features/products/merge_duplicates_screen.dart';
import 'package:souqi/features/products/product_form_screen.dart';
import 'package:souqi/features/sale/quantity_sheet.dart';
import 'package:souqi/features/sale/sale_invoice_screen.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';

/// "أرز" typed, added, then "ارز" typed made a SECOND product in a shop.
/// On the real screens: the sale search, the sale's cart, the product form
/// and "Merge duplicates" for what the shop already has twice.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late AppDatabase database;

  setUp(() async => database = await openTestDb());
  tearDown(() async => database.close());

  Future<void> settle(WidgetTester tester, [int rounds = 12]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await tester.pump();
  }

  /// A sheet or a page slides in over 250–300 ms.
  Future<void> animated(WidgetTester tester) => settle(tester, 26);

  Future<T> db<T extends Object>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    final result = await tester.runAsync(action);
    if (result == null) throw StateError('runAsync returned no result');
    return result;
  }

  Future<int> product(WidgetTester tester, String name, {String? code}) =>
      db(
        tester,
        () => ProductRepository(database.db).insert(Product(
          name: name,
          code: code,
          kind: ProductKind.goods,
          priceMinor: 700,
          currencyCode: 'SYP',
        )),
      );

  Future<List<Map<String, Object?>>> rows(WidgetTester tester, String table) =>
      db(tester, () => database.db.query(table, orderBy: 'id ASC'));

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          databaseProvider.overrideWithValue(database),
          appLocaleProvider
              .overrideWith(() => AppLocaleNotifier(const Locale('en'))),
          ...overrides,
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(
        find.byKey(const ValueKey('sale-search-field')), text);
    await settle(tester);
  }

  Future<void> enter(WidgetTester tester) async {
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await animated(tester);
  }

  Future<void> keys(WidgetTester tester, String digits) async {
    for (final digit in digits.split('')) {
      await tester.tap(find.byKey(ValueKey('keypad-$digit')));
      await tester.pump();
    }
    await settle(tester, 2);
  }

  Future<void> add(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await animated(tester);
  }

  QuantitySheet sheet(WidgetTester tester) =>
      tester.widget<QuantitySheet>(find.byType(QuantitySheet));

  const pairs = [
    ('أرز', 'ارز'),
    ('إبريق', 'ابريق'),
    ('آيس', 'ايس'),
    ('السكر', 'سكر'),
    ('قهوة', 'قهوه'),
  ];

  group('the sale screen', () {
    for (final (first, second) in pairs) {
      testWidgets('"$second" finds the saved "$first": no "+ Add", Enter opens it',
          (tester) async {
        final id = await product(tester, first);
        await pump(tester, const SaleScreen());

        await type(tester, second);
        expect(find.byKey(const ValueKey('add-new-item')), findsNothing);
        expect(find.text(first), findsOneWidget);

        await enter(tester);
        expect(sheet(tester).line.productId, id);
        expect(sheet(tester).startAtPrice, isFalse);
      });

      testWidgets('"$first" then "$second" in one cart: one line, one product',
          (tester) async {
        await pump(tester, const SaleScreen());

        await type(tester, first);
        await enter(tester);
        expect(sheet(tester).line.productId, isNull);
        await keys(tester, '750');
        await add(tester);

        // The second spelling: the new item of this sale is the match.
        await type(tester, second);
        expect(find.byKey(const ValueKey('add-new-item')), findsNothing);
        expect(find.byKey(const ValueKey('pending-item-match')), findsOneWidget);

        await enter(tester);
        final line = sheet(tester).line;
        expect(line.name, first, reason: 'the product-to-be, not a new one');
        expect(line.unitPriceMinor, 750);
        await add(tester);

        final cart = ProviderScope.containerOf(
          tester.element(find.byType(SaleScreen)),
        ).read(cartProvider);
        expect(cart.lines, hasLength(1));
        expect(cart.lines.single.qtyThousandths, 2000);

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await animated(tester);
        expect(find.byType(SaleInvoiceScreen), findsOneWidget);
        final saved = await rows(tester, 'products');
        expect(saved, hasLength(1));
        expect(saved.single['name'], first);
      });
    }

    group('a "+ Add" row a keystroke behind the search', () {
      // Results that have not caught up with the typing (the row is offered
      // then, and tapped): every search answers "nothing found".
      final stale = saleSearchResultsProvider.overrideWith(
        (ref) async => SaleSearchResults(
          query: cleanSaleQuery(ref.watch(saleSearchProvider)),
        ),
      );

      testWidgets('opens the saved twin instead of a new item', (tester) async {
        final id = await product(tester, 'أرز');
        await pump(tester, const SaleScreen(), overrides: [stale]);
        await type(tester, 'ارز');
        await tester.tap(find.byKey(const ValueKey('add-new-item')));
        await animated(tester);
        expect(sheet(tester).line.productId, id);
      });

      testWidgets('opens the new twin of this sale instead of a second one',
          (tester) async {
        await pump(tester, const SaleScreen(), overrides: [stale]);
        await type(tester, 'أرز');
        await tester.tap(find.byKey(const ValueKey('add-new-item')));
        await animated(tester);
        await keys(tester, '750');
        await add(tester);

        await type(tester, 'ارز');
        await tester.tap(find.byKey(const ValueKey('add-new-item')));
        await animated(tester);
        expect(sheet(tester).line.name, 'أرز');
        expect(sheet(tester).line.unitPriceMinor, 750);
        expect(sheet(tester).startAtPrice, isFalse);
      });
    });
  });

  group('the product form', () {
    testWidgets('refuses a second product of the same name', (tester) async {
      await product(tester, 'أرز');
      await pump(tester, const ProductFormScreen());

      await tester.enterText(find.byType(TextFormField).first, 'ارز');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Price'), '700');
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await animated(tester);
      await tester.tap(find.text('kg').last);
      await animated(tester);
      // The price field is further down; Save is in the list's last row.
      final save = find.widgetWithText(FilledButton, 'Save');
      await tester.scrollUntilVisible(save, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(save);
      await settle(tester);

      expect(find.text('A product with this name already exists: «أرز»'),
          findsOneWidget);
      expect(await rows(tester, 'products'), hasLength(1));
    });
  });

  group('merge duplicates', () {
    testWidgets('keeps the picked product, deactivates the other, logs it',
        (tester) async {
      final first = await product(tester, 'أرز');
      final second = await product(tester, 'ارز', code: '7');
      await pump(tester, const MergeDuplicatesScreen());

      expect(find.byKey(const ValueKey('merge-group-ارز')), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('merge-keep-$second')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('merge-go-ارز')));
      await animated(tester);
      expect(find.byKey(const ValueKey('merge-confirm-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('merge-confirm')));
      await animated(tester);

      final products = await rows(tester, 'products');
      expect(products.firstWhere((r) => r['id'] == first)['is_active'], 0);
      expect(products.firstWhere((r) => r['id'] == second)['is_active'], 1);
      final log = (await rows(tester, 'audit_log')).single;
      expect(log['action'], 'PRODUCT_MERGE');
      expect(log['product_id'], second);
      expect(find.byKey(const ValueKey('merge-empty')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('asks for the PIN when one is set', (tester) async {
      await product(tester, 'قهوة');
      await product(tester, 'قهوه');
      await db(tester, () async {
        await PinRepository(SettingsRepository(database.db)).set('2580');
        return true;
      });
      await pump(tester, const MergeDuplicatesScreen());

      await tester.tap(find.byKey(const ValueKey('merge-go-قهوه')));
      await animated(tester);
      await tester.tap(find.byKey(const ValueKey('merge-confirm')));
      await animated(tester);
      expect(find.byKey(const ValueKey('pin-entry-dialog')), findsOneWidget);

      // Cancelled: nothing merged.
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await animated(tester);
      final active = (await rows(tester, 'products'))
          .where((r) => r['is_active'] == 1);
      expect(active, hasLength(2));
      expect(await rows(tester, 'audit_log'), isEmpty);
    });
  });
}
