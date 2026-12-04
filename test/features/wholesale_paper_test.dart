import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/repositories/stats_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/features/invoice/invoice_view.dart';
import 'package:souqi/features/stats/stats_screen.dart';

import 'invoice_test_utils.dart';

/// WHOLESALE on paper and in the statistics: the optional price-level line
/// of the receipt, a line sold by the carton, and "240 قطعة = 20 كرتونة".
void main() {
  tearDown(FeatureGate.reset);

  const wholesale = PriceLevel(id: 2, nameAr: 'جملة', nameEn: 'Wholesale');

  Invoice sale({PriceLevel? level = wholesale, String language = 'en'}) {
    final ctx = CurrencyContext.of([syp, usd], baseCode: 'SYP');
    return Invoice.fromCart(
      cart: const Cart().add(const CartLine(
        productId: 1,
        name: 'Sugar',
        unitName: 'carton',
        unitPriceMinor: 10200,
        priceCurrencyCode: 'SYP',
        qtyThousandths: 2000,
        packageId: 7,
        packageFactorThousandths: 12000,
        baseUnitName: 'pc',
        priceSource: PriceSource.level,
      )),
      ctx: ctx,
      createdAt: DateTime(2026, 12, 4, 10),
      priceLevel: level,
      priceLevelName: level?.nameFor(language),
    ).copyWith(invoiceNo: 9);
  }

  Future<void> pump(
    WidgetTester tester,
    InvoiceSettings settings,
    Invoice invoice,
  ) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: settings.printableDots.toDouble(),
            child: InvoiceView(
              invoice: invoice,
              settings: settings,
              currencies: testCurrencies,
            ),
          ),
        ),
      ),
    );
  }

  group('the price level on the receipt', () {
    testWidgets('printed by name when the shop asked for it', (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      await pump(
        tester,
        const InvoiceSettings(language: 'en', showPriceLevel: true),
        sale(),
      );
      expect(find.text('Price level:'), findsOneWidget);
      expect(find.text('Wholesale'), findsOneWidget);
      // The line is sold by the carton: its name and its quantity.
      expect(find.textContaining('carton'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('in Arabic, with the name the level had on the day',
        (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      await pump(
        tester,
        const InvoiceSettings(language: 'ar', showPriceLevel: true),
        sale(language: 'ar'),
      );
      expect(find.text('مستوى السعر:'), findsOneWidget);
      expect(find.text('جملة'), findsOneWidget);
    });

    testWidgets('not printed unless asked for (the default)', (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      await pump(tester, const InvoiceSettings(language: 'en'), sale());
      expect(find.text('Price level:'), findsNothing);
      expect(find.text('Wholesale'), findsNothing);
    });

    testWidgets('not printed with price levels off, whatever the setting — '
        'nor on an invoice that has no level', (tester) async {
      await pump(
        tester,
        const InvoiceSettings(language: 'en', showPriceLevel: true),
        sale(),
      );
      expect(find.text('Price level:'), findsNothing);

      FeatureGate.switchOn([Feature.priceLevels]);
      await pump(
        tester,
        const InvoiceSettings(language: 'en', showPriceLevel: true),
        sale(level: null),
      );
      expect(find.text('Price level:'), findsNothing);
    });
  });

  group('the statistics tell quantities in base units and packages', () {
    ProductStat stat(int qty, StatPackaging? packaging) => ProductStat(
          groupKey: 'p1',
          name: 'Sugar',
          productId: 1,
          salesCount: 3,
          qtyThousandths: qty,
          amountBaseMinor: 1000,
          packaging: packaging,
        );

    const cartons = StatPackaging(
      baseUnitAr: 'قطعة',
      baseUnitEn: 'pc',
      packageAr: 'كرتونة',
      packageEn: 'carton',
      packageFactorThousandths: 12000,
    );

    test('"240 قطعة = 20 كرتونة"', () {
      expect(statQuantityLine(stat(240000, cartons), 'ar'),
          '240 قطعة = 20 كرتونة');
      expect(statQuantityLine(stat(240000, cartons), 'en'),
          '240 pc = 20 carton');
      // Not a whole number of cartons: to three decimals at most.
      expect(statQuantityLine(stat(250000, cartons), 'en'),
          '250 pc = 20.833 carton');
      expect(statQuantityLine(stat(6000, cartons), 'en'), '6 pc = 0.5 carton');
    });

    test('a product without a package, or without a unit', () {
      expect(
        statQuantityLine(
          stat(2500, const StatPackaging(baseUnitAr: 'كغ', baseUnitEn: 'kg')),
          'en',
        ),
        '2.5 kg',
      );
      expect(statQuantityLine(stat(3000, const StatPackaging()), 'en'), '3');
    });
  });
}
