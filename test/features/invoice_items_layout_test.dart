import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/config/wholesale.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/printing/png_encoder.dart';
import 'package:souqi/core/printing/print_job.dart';
import 'package:souqi/core/printing/raster.dart';
import 'package:souqi/core/printing/widget_capture.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/profit.dart';
import 'package:souqi/domain/models/tax.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/invoice/invoice_items_table.dart';
import 'package:souqi/features/invoice/invoice_output.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/core/text/app_fonts.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/features/invoice/invoice_settings_screen.dart';
import 'package:souqi/features/invoice/invoice_text.dart';
import 'package:souqi/features/invoice/invoice_view.dart';
import 'package:souqi/features/invoice/legal_text.dart';
import 'package:souqi/features/returns/return_paper.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'hub_only_test_kit.dart' as hub_only;
import 'invoice_test_utils.dart';
import 'items_table_144.dart' as v144;
import 'turkish_test_kit.dart' show loadAppFonts;

/// The "Items layout" setting (`invoice_items_layout`, first shipped on the
/// 1.0.x hotfix line in 1.0.3+4, ported to main in 1.4.4): List — the layout
/// every earlier version printed, and still the default — or Table (Item |
/// Qty | Price | Total).
///
/// The table is checked with the REAL fonts (Tajawal, and Barlow, which a
/// Turkish paper is set in), on 58 mm (384 dots), 80 mm (512 dots) and
/// custom widths, in Arabic, English and Turkish, with a long item name and
/// amounts in the hundreds of millions: it is exactly as wide as the paper,
/// its columns follow the invoice language, and no number is ever cut,
/// clipped or broken across lines — with every kind of line main sells
/// (packages, price levels, units, card codes, discounts, cost, other
/// currencies, tax), on the invoice, the voided invoice and the return.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  tearDown(() {
    RegionFormats.reset();
    FeatureGate.reset();
    DeviceGate.reset();
  });

  const languages = ['ar', 'en', 'tr'];

  String say(String language, String ar, String en, String tr) =>
      switch (language) { 'ar' => ar, 'tr' => tr, _ => en };

  String longName(String language) => say(
        language,
        'زيت دوار الشمس النقي الممتاز عبوة عائلية كبيرة الحجم خمسة لترات',
        'Extra virgin olive oil, premium family size bottle, five litres',
        'Sızma zeytinyağı, büyük aile boyu şişe, beş litre çeşidi',
      );
  String kg(String language) => say(language, 'كغ', 'kg', 'kg');

  /// A number as the paper writes it in [language]: 1,250.50 — or
  /// 1.250,50 on a Turkish paper (the region format is automatic).
  String n(String language, String commaDot) => language != 'tr'
      ? commaDot
      : commaDot
          .replaceAll(',', '\u0000')
          .replaceAll('.', ',')
          .replaceAll('\u0000', '.');

  /// The column headers, in reading order.
  List<String> headersOf(String language, {String? total}) => switch (language) {
        'ar' => ['الصنف', 'الكمية', 'السعر', total ?? 'المجموع'],
        'tr' => ['Ürün', 'Miktar', 'Fiyat', total ?? 'Tutar'],
        _ => ['Item', 'Qty', 'Price', total ?? 'Total'],
      };
  String totalLabelOf(String language) =>
      say(language, 'الإجمالي', 'Total', 'Toplam');

  final shortNames = {
    for (final l in languages) ...[
      say(l, 'سكر', 'Sugar', 'Şeker'),
      say(l, 'مولدة', 'Generator', 'Jeneratör'),
      say(l, 'شاي', 'Tea', 'Çay'),
      longName(l),
    ],
    'Oil',
  };

  /// A SYP invoice with a long name, a large quantity and a large price.
  Invoice bigInvoice(
    String language, {
    int hugePrice = 98765432,
    Discount? discount,
    TaxConfig tax = TaxConfig.off,
  }) {
    final ctx = CurrencyContext.of([syp, usd], baseCode: 'SYP', tax: tax);
    var cart = const Cart()
        .add(CartLine(
          name: say(language, 'سكر', 'Sugar', 'Şeker'),
          code: '101',
          unitName: kg(language),
          unitPriceMinor: 8500,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 2500,
        ))
        .add(CartLine(
          name: longName(language),
          code: '102',
          unitName: kg(language),
          unitPriceMinor: 9850,
          priceCurrencyCode: 'SYP',
          // 12,345.5 kg
          qtyThousandths: 12345500,
        ))
        .add(CartLine(
          name: say(language, 'مولدة', 'Generator', 'Jeneratör'),
          code: '103',
          unitPriceMinor: hugePrice,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 3000,
        ));
    if (discount != null) cart = cart.withDiscount(discount);
    return Invoice.fromCart(
      cart: cart,
      ctx: ctx,
      createdAt: DateTime(2026, 12, 11, 10, 30),
    ).copyWith(invoiceNo: 41);
  }

  InvoiceSettings table(
    String language, {
    double paper = 80,
    int? dots,
    int font = 22,
    bool showUnitPrice = true,
    bool showUnit = true,
    bool showItemCode = false,
    CurrencyDisplay currencyDisplay = CurrencyDisplay.symbol,
    InvoiceItemsLayout layout = InvoiceItemsLayout.table,
  }) =>
      InvoiceSettings(
        language: language,
        paperWidthMm: paper,
        sideMarginMm: paper == 58 ? 5 : 7.5,
        printableDotsOverride: dots,
        baseFontSize: font,
        showUnitPrice: showUnitPrice,
        showUnit: showUnit,
        showItemCode: showItemCode,
        currencyDisplay: currencyDisplay,
        itemsLayout: layout,
      );

  // ---- The setting ------------------------------------------------------

  group('the setting', () {
    test('key and values are exactly the ones 1.0.3+4 wrote', () {
      expect(SettingsKeys.invoiceItemsLayout, 'invoice_items_layout');
      expect(InvoiceItemsLayout.list.db, 'list');
      expect(InvoiceItemsLayout.table.db, 'table');
      expect(SettingsKeys.defaults[SettingsKeys.invoiceItemsLayout], 'list');
    });

    test('it is the shop\'s: in neither the printer nor the device keys',
        () {
      expect(SettingsKeys.printerKeys,
          isNot(contains(SettingsKeys.invoiceItemsLayout)));
      expect(SettingsKeys.deviceKeys,
          isNot(contains(SettingsKeys.invoiceItemsLayout)));
      expect(SettingsKeys.scopeOf(SettingsKeys.invoiceItemsLayout),
          SettingScope.shop);
    });

    test('List stays the default; only "table" turns the table on', () {
      expect(const InvoiceSettings().itemsLayout, InvoiceItemsLayout.list);
      expect(InvoiceSettings.fromMap(const {}).itemsLayout,
          InvoiceItemsLayout.list);
      InvoiceItemsLayout read(String value) => InvoiceSettings.fromMap(
              {SettingsKeys.invoiceItemsLayout: value}).itemsLayout;
      expect(read('table'), InvoiceItemsLayout.table);
      expect(read('list'), InvoiceItemsLayout.list);
      // Anything else — a later version's value, a typo — is the list.
      expect(read('TABLE'), InvoiceItemsLayout.list);
      expect(read('grid'), InvoiceItemsLayout.list);
      expect(read(''), InvoiceItemsLayout.list);
    });

    test('round-trips through toMap', () {
      const table = InvoiceSettings(itemsLayout: InvoiceItemsLayout.table);
      expect(table.toMap()[SettingsKeys.invoiceItemsLayout], 'table');
      expect(InvoiceSettings.fromMap(table.toMap()).itemsLayout,
          InvoiceItemsLayout.table);
      expect(const InvoiceSettings().toMap()[SettingsKeys.invoiceItemsLayout],
          'list');
      expect(table.copyWith(shopName: 'x').itemsLayout,
          InvoiceItemsLayout.table);
    });

    test('is stored as one settings row, written only when it changes, and '
        'read back after a restart', () async {
      final database = await openTestDb();
      var container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(database)],
      );
      addTearDown(() async {
        container.dispose();
        await database.close();
      });
      Future<String?> row() async {
        final rows = await database.db.query('settings',
            where: 'key = ?', whereArgs: [SettingsKeys.invoiceItemsLayout]);
        return rows.isEmpty ? null : rows.single['value'] as String;
      }

      await container.read(invoiceSettingsProvider.future);
      final notifier = container.read(invoiceSettingsProvider.notifier);
      // A shop that never touches the setting has no row, and another
      // change does not write one.
      await notifier.change((s) => s.copyWith(shopName: 'Shop'));
      expect(await row(), isNull);

      await notifier
          .change((s) => s.copyWith(itemsLayout: InvoiceItemsLayout.table));
      expect(await row(), 'table');

      // The app started again: a new container over the same database.
      container.dispose();
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(database)],
      );
      expect((await container.read(invoiceSettingsProvider.future)).itemsLayout,
          InvoiceItemsLayout.table);

      await container
          .read(invoiceSettingsProvider.notifier)
          .change((s) => s.copyWith(itemsLayout: InvoiceItemsLayout.list));
      expect(await row(), 'list');
    });
  });

  // ---- On paper ---------------------------------------------------------

  Future<void> pump(WidgetTester tester, InvoiceSettings settings, Widget paper,
      {double height = 7000}) async {
    tester.view.physicalSize = Size(1400, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: settings.printableDots.toDouble(),
            child: paper,
          ),
        ),
      ),
    );
  }

  Future<void> pumpInvoice(
    WidgetTester tester,
    InvoiceSettings settings,
    Invoice invoice, {
    List<InvoiceCode> codes = const [],
    bool isCopy = false,
  }) =>
      pump(
        tester,
        settings,
        InvoiceView(
          invoice: invoice,
          settings: settings,
          currencies: testCurrencies,
          codes: codes,
          isCopy: isCopy,
        ),
      );

  Finder theTable() => find.byKey(const ValueKey('invoice-items-table'));
  Finder inTable(Finder finder) =>
      find.descendant(of: theTable(), matching: finder);

  /// No word of [p] is wider than its box (nothing broken inside a
  /// number), a text kept on one line is not clipped, and every word sits
  /// on one line.
  void expectWhole(RenderParagraph p, {String? where}) {
    final text = p.text.toPlainText();
    expect(p.getMinIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(p.size.width + 0.01),
        reason: '"$text" does not fit its box${where ?? ''}');
    if (!p.softWrap) {
      expect(p.getMaxIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(p.size.width + 0.01),
          reason: '"$text" is clipped${where ?? ''}');
    }
    var start = 0;
    for (final word in text.split(' ')) {
      if (word.isNotEmpty) {
        final boxes = p.getBoxesForSelection(TextSelection(
            baseOffset: start, extentOffset: start + word.length));
        // (Runs of another direction inside a word sit a dot or two apart;
        // a word broken over two lines is a whole line apart.)
        final tops = [for (final b in boxes) b.top];
        final spread = tops.isEmpty
            ? 0.0
            : tops.reduce((a, b) => a > b ? a : b) -
                tops.reduce((a, b) => a < b ? a : b);
        expect(spread, lessThan(10),
            reason: '"$word" of "$text" is broken${where ?? ''}');
      }
      start += word.length + 1;
    }
  }

  /// Every text in the table lies inside it and is whole. With [namesWhole]
  /// false (absurd amounts on narrow paper) a long word of an item name may
  /// break at the end of its cell — never a number.
  void expectNothingCut(WidgetTester tester, {bool namesWhole = true}) {
    expect(tester.takeException(), isNull);
    final tableBox = tester.renderObject<RenderBox>(theTable());
    final tableRect = tableBox.localToGlobal(Offset.zero) & tableBox.size;
    final paragraphs =
        tester.renderObjectList<RenderParagraph>(inTable(find.byType(RichText)));
    expect(paragraphs, isNotEmpty);
    for (final p in paragraphs) {
      final text = p.text.toPlainText();
      final rect = p.localToGlobal(Offset.zero) & p.size;
      expect(rect.left, greaterThanOrEqualTo(tableRect.left - 0.01),
          reason: '"$text" starts outside the table');
      expect(rect.right, lessThanOrEqualTo(tableRect.right + 0.01),
          reason: '"$text" ends outside the table');
      if (!namesWhole && shortNames.contains(text)) continue;
      expectWhole(p);
    }
  }

  /// Every value and label of every [PaperPair] on the paper is whole.
  void expectPairsWhole(WidgetTester tester) {
    for (final element in find.byType(PaperPair).evaluate()) {
      for (final p in tester.renderObjectList<RenderParagraph>(find.descendant(
          of: find.byWidget(element.widget), matching: find.byType(RichText)))) {
        expectWhole(p, where: ' (a PaperPair)');
      }
    }
  }

  double centreX(WidgetTester tester, String text) =>
      tester.getCenter(inTable(find.text(text))).dx;

  /// The form the table on screen is drawn in (app 1.4.5): its columns, or
  /// — when they could not hold the numbers at a readable size — the name
  /// over its numbers, or every number beside its label.
  ItemsTableForm formOf(WidgetTester tester) {
    final widths = tester.widget<Table>(theTable()).columnWidths!;
    if (widths.length > 1) return ItemsTableForm.columns;
    return inTable(find.byType(PaperPair)).evaluate().isEmpty
        ? ItemsTableForm.stacked
        : ItemsTableForm.pairs;
  }

  /// No number of the table is printed under the smallest size
  /// ([itemsTableMinNumberFont]), and none is squeezed by a FittedBox.
  void expectNumbersReadable(WidgetTester tester, int base) {
    final floor = itemsTableMinNumberFont(
      base.toDouble(),
      width: tester.getSize(theTable()).width,
    );
    for (final text in tester.widgetList<Text>(inTable(find.byType(Text)))) {
      expect(text.style?.fontSize ?? base, greaterThanOrEqualTo(floor - 0.001),
          reason: '"${text.data}" is printed too small');
    }
    for (final box in tester
        .renderObjectList<RenderFittedBox>(inTable(find.byType(FittedBox)))) {
      final child = box.child!;
      expect(child.size.width, lessThanOrEqualTo(box.size.width + 0.01),
          reason: 'a number is scaled down to fit');
    }
  }

  void expectColumnOrder(WidgetTester tester, String language,
      {List<String>? headers}) {
    final rtl = language == 'ar';
    var wanted = headers ?? headersOf(language);
    final form = formOf(tester);
    if (form == ItemsTableForm.pairs) {
      // Every number beside its own label: no columns to be in order.
      wanted = const [];
    } else if (form == ItemsTableForm.stacked) {
      // The item header has a line of its own, over the number headers.
      final item = tester.getRect(inTable(find.text(wanted.first)));
      for (final h in wanted.skip(1)) {
        expect(tester.getRect(inTable(find.text(h))).top,
            greaterThanOrEqualTo(item.bottom - 0.01),
            reason: '$h is not under ${wanted.first}');
      }
      wanted = wanted.skip(1).toList();
    }
    final xs = [
      for (final h in wanted) centreX(tester, h),
    ];
    for (var i = 1; i < xs.length; i++) {
      expect(rtl ? xs[i] < xs[i - 1] : xs[i] > xs[i - 1], isTrue,
          reason: 'column $i is out of order: $xs');
    }
    expect(
      Directionality.of(tester.element(theTable())),
      rtl ? TextDirection.rtl : TextDirection.ltr,
    );
  }

  double tableBottom(WidgetTester tester) =>
      tester.getBottomLeft(theTable()).dy;

  group('the table on paper', () {
    for (final language in languages) {
      for (final paper in [58.0, 80.0]) {
        final dots = paper == 58 ? 384 : 512;
        testWidgets('$language, ${paper.toInt()} mm: fits $dots dots, '
            'columns follow the language, nothing is cut', (tester) async {
          final settings = table(language, paper: paper);
          expect(settings.printableDots, dots);
          await pumpInvoice(tester, settings, bigInvoice(language));

          expect(theTable(), findsOneWidget);
          expect(tester.getSize(theTable()).width, closeTo(dots, 0.01));
          expectNothingCut(tester);
          expectPairsWhole(tester);

          for (final header in headersOf(language)) {
            expect(inTable(find.text(header)), findsOneWidget, reason: header);
          }
          expectColumnOrder(tester, language);

          // The numbers are the list layout's own texts, unchanged: the
          // unit with the quantity, money in the paper's format.
          final unit = kg(language);
          for (final text in [
            '${n(language, '12,345.5')} $unit',
            n(language, '9,850'),
            n(language, '121,603,175'),
            n(language, '98,765,432'),
            n(language, '296,296,296'),
            '${n(language, '2.5')} $unit',
          ]) {
            expect(inTable(find.text(text)), findsOneWidget, reason: text);
          }

          // The long name wraps inside its cell, over several lines.
          final name = tester
              .renderObject<RenderParagraph>(inTable(find.text(longName(language))));
          expect(name.size.height, greaterThan(1.5 * settings.baseFontSize * 1.3));

          // The total stays under the table, as under the list.
          final total = find.text(totalLabelOf(language)).last;
          expect(tester.getTopLeft(total).dy, greaterThan(tableBottom(tester)));
        });
      }

      for (final dots in [304, 448, 576, 640]) {
        testWidgets('$language: a custom printable width of $dots dots',
            (tester) async {
          final settings = table(language, dots: dots);
          expect(settings.printableDots, dots);
          await pumpInvoice(tester, settings, bigInvoice(language));
          expect(tester.getSize(theTable()).width, closeTo(dots, 0.01));
          expectColumnOrder(tester, language);
          // 304 dots (37.5 mm) with amounts in the hundreds of millions:
          // only there may a word of the long name break.
          expectNothingCut(tester, namesWhole: dots >= 448);
          expectPairsWhole(tester);
        });
      }

      testWidgets('$language: ordinary amounts on 58 mm keep the full font '
          'size, on one line', (tester) async {
        final ctx = CurrencyContext.of([syp, usd], baseCode: 'SYP');
        final cart = const Cart()
            .add(CartLine(
              name: say(language, 'سكر', 'Sugar', 'Şeker'),
              unitName: kg(language),
              unitPriceMinor: 15000,
              priceCurrencyCode: 'SYP',
              qtyThousandths: 2500,
            ))
            .add(CartLine(
              name: longName(language),
              unitPriceMinor: 125000,
              priceCurrencyCode: 'SYP',
              qtyThousandths: 1000,
            ))
            .add(CartLine(
              name: say(language, 'شاي', 'Tea', 'Çay'),
              unitName: say(language, 'علبة', 'box', 'kutu'),
              unitPriceMinor: 4500,
              priceCurrencyCode: 'SYP',
              qtyThousandths: 3000,
            ));
        final invoice = Invoice.fromCart(
          cart: cart,
          ctx: ctx,
          createdAt: DateTime(2026, 12, 11),
        );
        await pumpInvoice(tester, table(language, paper: 58), invoice);
        expectNothingCut(tester);
        for (final text in tester.widgetList<Text>(inTable(find.byType(Text)))) {
          expect(text.style?.fontSize ?? 22, 22, reason: text.data);
        }
        for (final number in ['37,500', '125,000', '13,500']) {
          final found = tester.renderObjectList<RenderParagraph>(
              inTable(find.text(n(language, number))));
          expect(found, isNotEmpty, reason: number);
          for (final p in found) {
            expect(p.softWrap, isFalse, reason: '$number stays on one line');
            expect(p.size.height, lessThan(22 * 1.3 * 1.5),
                reason: '$number is one line high');
          }
        }
      });

      testWidgets('$language: absurd amounts at the largest font on 58 mm '
          'still fit — the row changes, the digits stay readable',
          (tester) async {
        // (Until 1.4.4 the numbers got as small as it took here: 10 dots
        // beside names of 40.)
        final settings = table(language,
            paper: 58, font: InvoiceSettings.maxFontSize);
        await pumpInvoice(
            tester, settings, bigInvoice(language, hugePrice: 9876543210));
        expect(tester.getSize(theTable()).width, closeTo(384, 0.01));
        // The names are whole too: they have the table's width to
        // themselves.
        expectNothingCut(tester);
        expectPairsWhole(tester);
        expect(inTable(find.text(n(language, '9,876,543,210'))), findsOneWidget);
        expect(inTable(find.text(n(language, '29,629,629,630'))), findsOneWidget);
        expect(formOf(tester), isNot(ItemsTableForm.columns));
        expectNumbersReadable(tester, InvoiceSettings.maxFontSize);
      });
    }

    testWidgets('a Turkish paper writes 1.250,50 (the automatic region '
        'format), item at the left', (tester) async {
      RegionFormats.apply(const RegionFormat(), appLanguage: 'tr');
      final ctx = CurrencyContext.of([syp, usd], baseCode: 'SYP');
      final invoice = Invoice.fromCart(
        cart: const Cart()
            .add(const CartLine(
              name: 'Şeker',
              unitName: 'kg',
              unitPriceMinor: 125050,
              priceCurrencyCode: 'USD',
              qtyThousandths: 2000,
            ))
            .withInvoiceCurrency('USD'),
        ctx: ctx,
        createdAt: DateTime(2026, 12, 11),
      );
      await pumpInvoice(tester, table('tr'), invoice);
      expect(inTable(find.text('1.250,50')), findsOneWidget);
      expect(inTable(find.text('2.501,00')), findsOneWidget);
      expect(inTable(find.text('2 kg')), findsOneWidget);
      expectColumnOrder(tester, 'tr');
      expect(centreX(tester, 'Ürün'), lessThan(centreX(tester, 'Tutar')));
      expectNothingCut(tester);
    });

    testWidgets('without unit prices the Price column is left out; the item '
        'code goes before the name when shown', (tester) async {
      for (final language in languages) {
        await pumpInvoice(
          tester,
          table(language,
              showUnitPrice: false, showUnit: false, showItemCode: true),
          bigInvoice(language),
        );
        final headers = headersOf(language);
        expect(find.text(headers[2]), findsNothing, reason: language);
        expect(inTable(find.text(headers[1])), findsOneWidget);
        expect(inTable(find.text(n(language, '9,850'))), findsNothing);
        expect(inTable(find.text(n(language, '12,345.5'))), findsOneWidget);
        expect(inTable(find.text('102')), findsOneWidget);
        expectColumnOrder(tester, language,
            headers: [headers[0], headers[1], headers[3]]);
        expectNothingCut(tester);

        // Codes hidden: no code in the table.
        await pumpInvoice(tester, table(language), bigInvoice(language));
        expect(inTable(find.text('102')), findsNothing);
        expectNothingCut(tester);
      }
    });

    testWidgets('a cross-currency line keeps its currencies', (tester) async {
      for (final language in languages) {
        await pumpInvoice(
          tester,
          table(language, currencyDisplay: CurrencyDisplay.code),
          crossCurrencyInvoice(),
        );
        expect(inTable(find.text('10 kg')), findsOneWidget);
        expect(inTable(find.text('${n(language, '5,000')} SYP')), findsOneWidget);
        expect(inTable(find.text('${n(language, '3.85')} USD')), findsOneWidget);
        expect(inTable(find.text(n(language, '2.50'))), findsOneWidget);
        expectNothingCut(tester);
        expectPairsWhole(tester);
      }
    });

    testWidgets('a package line: the package and its count, as the list '
        'prints them', (tester) async {
      for (final language in languages) {
        final box = say(language, 'كرتونة', 'Carton', 'Koli');
        final invoice = Invoice.fromCart(
          cart: const Cart().add(CartLine(
            name: say(language, 'زيت', 'Oil', 'Yağ'),
            unitName: box,
            unitPriceMinor: 120000,
            priceCurrencyCode: 'SYP',
            qtyThousandths: 2000,
            packageId: 7,
            packageFactorThousandths: 12000,
            baseUnitName: say(language, 'قطعة', 'piece', 'adet'),
          )),
          ctx: CurrencyContext.of([syp, usd], baseCode: 'SYP'),
          createdAt: DateTime(2026, 12, 11),
        );
        expect(invoice.items.single.unitName, box);
        await pumpInvoice(tester, table(language), invoice);
        expect(inTable(find.text('2 $box')), findsOneWidget);
        expect(inTable(find.text(n(language, '120,000'))), findsOneWidget);
        expect(inTable(find.text(n(language, '240,000'))), findsOneWidget);
        expectNothingCut(tester);

        // The list says the same.
        await pumpInvoice(tester,
            table(language, layout: InvoiceItemsLayout.list), invoice);
        expect(find.text('2 $box'), findsOneWidget);
      }
    });

    testWidgets('a price level is printed above the table', (tester) async {
      FeatureGate.switchOn([Feature.priceLevels]);
      for (final language in languages) {
        final level = say(language, 'جملة', 'Wholesale', 'Toptan');
        final invoice = Invoice.fromCart(
          cart: const Cart().add(const CartLine(
            name: 'Tea',
            unitPriceMinor: 9000,
            priceCurrencyCode: 'SYP',
            qtyThousandths: 5000,
          )),
          ctx: CurrencyContext.of([syp, usd], baseCode: 'SYP'),
          createdAt: DateTime(2026, 12, 11),
          priceLevel: const PriceLevel(id: 2, nameAr: 'جملة', nameEn: 'Wholesale'),
          priceLevelName: level,
        );
        await pumpInvoice(
          tester,
          table(language).copyWith(showPriceLevel: true),
          invoice,
        );
        expect(find.text(level), findsOneWidget);
        expect(tester.getBottomLeft(find.text(level)).dy,
            lessThan(tester.getTopLeft(theTable()).dy));
        expect(inTable(find.text(n(language, '45,000'))), findsOneWidget);
        expectNothingCut(tester);
      }
    });

    testWidgets('the card codes stay under the totals, as today',
        (tester) async {
      for (final language in languages) {
        await pumpInvoice(
          tester,
          table(language),
          bigInvoice(language),
          codes: const [
            InvoiceCode(
              id: 1,
              productName: 'Card 5000',
              code: '1111222233334444',
              masked: '•••• •••• 4444',
              serial: 'SN-77',
            ),
          ],
        );
        final block = find.byType(InvoiceCodeBlock);
        expect(block, findsOneWidget);
        final total = find.text(totalLabelOf(language)).last;
        expect(tester.getTopLeft(block).dy,
            greaterThan(tester.getBottomLeft(total).dy));
        expect(find.descendant(of: block, matching: find.text('Card 5000')),
            findsOneWidget);
        expectNothingCut(tester);
      }
    });

    testWidgets('the invoice discount is printed under the table, whole',
        (tester) async {
      for (final language in languages) {
        for (final paper in [58.0, 80.0]) {
          await pumpInvoice(
            tester,
            table(language, paper: paper),
            bigInvoice(language, discount: const Discount.percent(1000)),
          );
          final subtotal = find.text(say(
              language, 'المجموع قبل الحسم', 'Subtotal', 'Ara toplam'));
          expect(subtotal, findsOneWidget, reason: language);
          expect(tester.getTopLeft(subtotal).dy, greaterThan(tableBottom(tester)));
          expect(find.textContaining('10%'), findsOneWidget);
          expectNothingCut(tester);
          expectPairsWhole(tester);
        }
      }
    });

    testWidgets('the cost of a line is never on paper', (tester) async {
      final invoice = bigInvoice('en');
      final costed = invoice.copyWith(items: [
        for (final item in invoice.items)
          item.withProfit(
            cost: const CostSnapshot(
              unitMinor: 7777,
              currencyCode: 'SYP',
              rate: RateFraction.one,
              basis: CostBasis.unit,
              baseMinor: 19442,
            ),
            netBaseMinor: 12345,
          ),
      ]);
      await pumpInvoice(tester, table('en'), costed);
      expect(find.textContaining('7,777'), findsNothing);
      expect(find.textContaining('19,442'), findsNothing);
      expect(find.textContaining('12,345 '), findsNothing);
      expectNothingCut(tester);
    });

    testWidgets('the tax lines are printed under the table, whole',
        (tester) async {
      for (final language in languages) {
        final settings = table(language, paper: 58);
        final invoice = bigInvoice(language,
            tax: const TaxConfig(enabled: true, pricesIncludeTax: false));
        expect(invoice.tax, isNotNull);
        await pumpInvoice(tester, settings, invoice);
        final lines = taxLines(invoice.tax!, settings,
            lookupAppLocalizations(Locale(language)));
        expect(lines, isNotEmpty);
        for (final line in lines) {
          final label = find.text(line.label);
          expect(label, findsOneWidget, reason: line.label);
          expect(tester.getTopLeft(label).dy, greaterThan(tableBottom(tester)));
        }
        expectNothingCut(tester);
        expectPairsWhole(tester);
      }
    });

    testWidgets('a reprint from the archive carries the table under its '
        'marks', (tester) async {
      await pumpInvoice(
        tester,
        table('ar'),
        bigInvoice('ar').copyWith(fromArchive: true),
        isCopy: true,
      );
      expect(theTable(), findsOneWidget);
      expect(find.byKey(const ValueKey('paper-archive-mark')), findsOneWidget);
      expectNothingCut(tester);
    });

    testWidgets('a voided invoice: the stamp on top, the table under it',
        (tester) async {
      for (final language in languages) {
        final voided = bigInvoice(language).copyWith(
          voidedAt: DateTime(2026, 12, 11, 12, 0),
          voidReason: 'duplicate',
        );
        await pumpInvoice(tester, table(language, paper: 58), voided);
        final stamp = find.byKey(const ValueKey('paper-void-mark'));
        expect(stamp, findsOneWidget);
        expect(theTable(), findsOneWidget);
        expect(tester.getBottomLeft(stamp).dy,
            lessThan(tester.getTopLeft(theTable()).dy));
        expectColumnOrder(tester, language);
        expectNothingCut(tester);
        expectPairsWhole(tester);
      }
    });

    testWidgets('List draws no table and keeps the "qty × price" lines',
        (tester) async {
      for (final language in languages) {
        await pumpInvoice(tester,
            table(language, layout: InvoiceItemsLayout.list), bigInvoice(language));
        expect(theTable(), findsNothing);
        expect(find.byType(InvoiceItemsTable), findsNothing);
        expect(find.text(headersOf(language)[1]), findsNothing);
        expect(find.text('×'), findsNWidgets(3));
        expect(find.text('${n(language, '12,345.5')} ${kg(language)}'),
            findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    test('the plan always adds up to the width it was given', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      for (final family in ['Tajawal', 'Barlow']) {
        final style = TextStyle(fontFamily: family, fontSize: 22, height: 1.3);
        for (final width in [200.0, 304.0, 384.0, 512.0, 640.0]) {
          for (final cells in [
            ['1', '2', '3'],
            ['12,345.5 kg', '98,765,432', '9,999,999,999,999'],
          ]) {
            final plan = planItemsTable(
              width: width,
              base: 22,
              columns: [for (final c in cells) [c]],
              headers: const ['Miktar', 'Fiyat', 'Tutar'],
              styles: [style, style, style],
              headerStyle: style,
              direction: TextDirection.ltr,
            );
            expect(plan.width, closeTo(width, 0.001));
            expect(plan.nameWidth, greaterThan(0));
            expect(plan.numberScale, lessThanOrEqualTo(1));
          }
        }
      }
    });
  });

  // ---- The return paper ----------------------------------------------------

  InvoiceReturn returnOf(String language, {int refund = 12000}) => InvoiceReturn(
        id: 5,
        returnNo: 12,
        invoiceId: 3,
        invoiceNo: 152,
        createdAt: DateTime(2026, 11, 27, 16, 30),
        currencyCode: 'SYP',
        baseCurrencyCode: 'SYP',
        rate: RateFraction.one,
        refundMinor: refund + 1000,
        refundBaseMinor: refund + 1000,
        method: RefundMethod.cash,
        cashMinor: refund + 1000,
        debtMinor: 0,
        creditMinor: 0,
        reason: 'damaged',
        items: [
          InvoiceReturnItem(
            id: 1,
            invoiceItemId: 1,
            productName: longName(language),
            productCode: '101',
            kind: ProductKind.goods,
            unitName: kg(language),
            qtyThousandths: 12345500,
            grossMinor: refund,
            refundMinor: refund,
          ),
          InvoiceReturnItem(
            id: 2,
            invoiceItemId: 2,
            productName: say(language, 'شاي', 'Tea', 'Çay'),
            kind: ProductKind.goods,
            qtyThousandths: 1000,
            grossMinor: 1000,
            refundMinor: 1000,
          ),
        ],
      );

  group('the return paper follows the setting', () {
    for (final language in languages) {
      for (final paper in [58.0, 80.0]) {
        testWidgets('$language, ${paper.toInt()} mm: Item | Qty | Refund',
            (tester) async {
          final settings = table(language, paper: paper);
          await pump(
            tester,
            settings,
            ReturnView(
              document: returnOf(language, refund: 121603175),
              settings: settings,
              currencies: testCurrencies,
            ),
          );
          expect(theTable(), findsOneWidget);
          expect(tester.getSize(theTable()).width,
              closeTo(settings.printableDots, 0.01));
          final refund = say(language, 'المردود', 'Refund', 'İade tutarı');
          final h = headersOf(language);
          expectColumnOrder(tester, language, headers: [h[0], h[1], refund]);
          // A return has no unit price: no Price column.
          expect(find.text(h[2]), findsNothing);
          expect(inTable(find.text('${n(language, '12,345.5')} ${kg(language)}')),
              findsOneWidget);
          expect(inTable(find.text(n(language, '121,603,175'))), findsOneWidget);
          expectNothingCut(tester);
          expectPairsWhole(tester);
          // The refund total is under the table.
          final total = find.text(
              say(language, 'المبلغ المردود', 'Refund total', 'İade tutarı'));
          expect(tester.getTopLeft(total.last).dy, greaterThan(tableBottom(tester)));
        });
      }
    }

    testWidgets('List keeps the return as it was', (tester) async {
      final settings = table('en', layout: InvoiceItemsLayout.list);
      await pump(
        tester,
        settings,
        ReturnView(
          document: returnOf('en'),
          settings: settings,
          currencies: testCurrencies,
        ),
      );
      expect(theTable(), findsNothing);
      expect(find.text('12,345.5 kg'), findsOneWidget);
    });

    testWidgets('the return\'s printer image has the table in solid lines',
        (tester) async {
      final settings = table('ar', paper: 58);
      final image = (await tester.runAsync(() => captureWidget(
            ReturnView(
              document: returnOf('ar'),
              settings: settings,
              currencies: testCurrencies,
            ),
            logicalWidth: settings.printableDots,
          )))!;
      expect(image.width, 384);
      expect(_fullRows(toMonochrome(image)), isNotEmpty);
    });
  });

  // ---- The numbers stay readable (app 1.4.5) --------------------------------

  /// An invoice by the size of its amounts: `ordinary` (tens of thousands
  /// of SYP), `millions` (a 13,500,000 generator), `usd` (dollars and
  /// cents), `big` (hundreds of millions — [bigInvoice]) or `absurd` (tens
  /// of thousands of millions).
  Invoice amounts(String language, String kind) {
    if (kind == 'big') return bigInvoice(language);
    if (kind == 'absurd') return bigInvoice(language, hugePrice: 9876543210);
    final ctx = CurrencyContext.of([syp, usd], baseCode: 'SYP');
    final sugar = say(language, 'سكر', 'Sugar', 'Şeker');
    final generator = say(language, 'مولدة', 'Generator', 'Jeneratör');
    final lines = switch (kind) {
      'ordinary' => [
          (sugar, kg(language), 15000, 2500, 'SYP'),
          (longName(language), null, 125000, 1000, 'SYP'),
          (say(language, 'شاي', 'Tea', 'Çay'), null, 4500, 3000, 'SYP'),
        ],
      'millions' => [
          (sugar, kg(language), 15000, 2500, 'SYP'),
          (longName(language), null, 1250000, 3000, 'SYP'),
          (generator, null, 13500000, 2000, 'SYP'),
        ],
      _ => [
          (sugar, kg(language), 125050, 2500, 'USD'),
          (longName(language), null, 9999, 12000, 'USD'),
        ],
    };
    var cart = const Cart();
    for (final (name, unit, price, qty, currency) in lines) {
      cart = cart.add(CartLine(
        name: name,
        unitName: unit,
        unitPriceMinor: price,
        priceCurrencyCode: currency,
        qtyThousandths: qty,
      ));
    }
    if (kind == 'usd') cart = cart.withInvoiceCurrency('USD');
    return Invoice.fromCart(
      cart: cart,
      ctx: ctx,
      createdAt: DateTime(2026, 12, 13, 9),
    ).copyWith(invoiceNo: 77);
  }

  /// The paper's own text style, as [InvoiceView] sets it.
  TextStyle paperStyle(String language, double base) => TextStyle(
        fontFamily: fontFamilyFor(language),
        fontFamilyFallback: fontFallbackFor(language),
        fontSize: base,
        height: 1.3,
        color: const Color(0xFF000000),
        fontWeight: FontWeight.w500,
        decoration: TextDecoration.none,
      );

  Widget onPaper(String language, TextStyle body, Widget child) =>
      Directionality(
        textDirection: language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        child: ColoredBox(
          color: const Color(0xFFFFFFFF),
          child: DefaultTextStyle(style: body, child: child),
        ),
      );

  group('the numbers stay readable (app 1.4.5)', () {
    test('the smallest size on 58 mm: half the paper\'s font size, never '
        'under 14 dots; on 80 mm the 14 dots of 1.4.4', () {
      // 58 mm: the paper (384 dots) and its shared image (340).
      for (final width in [384.0, 340.0, 304.0]) {
        expect(itemsTableMinNumberFont(30, width: width), 15);
        expect(itemsTableMinNumberFont(34, width: width), 17);
        expect(itemsTableMinNumberFont(40, width: width), 20);
        // Up to 28 it is the floor 1.4.4 had before its last step:
        // whatever fitted its columns there prints exactly as it did.
        for (var base = InvoiceSettings.minFontSize; base <= 28; base++) {
          expect(itemsTableMinNumberFont(base.toDouble(), width: width),
              InvoiceSettings.minFontSize,
              reason: 'base $base at $width dots');
        }
      }
      // 80 mm: the paper (512 dots) and its shared image (468) — at every
      // font size the floor 1.4.4 had.
      for (final width in [512.0, 468.0, 576.0]) {
        for (var base = InvoiceSettings.minFontSize;
            base <= InvoiceSettings.maxFontSize;
            base++) {
          expect(itemsTableMinNumberFont(base.toDouble(), width: width),
              InvoiceSettings.minFontSize,
              reason: 'base $base at $width dots');
        }
      }
      expect(const InvoiceSettings(paperWidthMm: 58, sideMarginMm: 5)
          .printableDots, lessThan(itemsTableNarrowPaper));
      expect(const InvoiceSettings(paperWidthMm: 80, sideMarginMm: 7.5)
          .printableDots, greaterThan(itemsTableNarrowPaper));
    });

    for (final language in languages) {
      testWidgets('$language: the largest font on 58 mm, millions of SYP — '
          'the name on a line of its own, its numbers under it in columns, '
          'none under 20 dots', (tester) async {
        final settings =
            table(language, paper: 58, font: InvoiceSettings.maxFontSize);
        await pumpInvoice(tester, settings, amounts(language, 'millions'));
        expect(tester.takeException(), isNull);
        expect(tester.getSize(theTable()).width, closeTo(384, 0.01));
        expect(formOf(tester), ItemsTableForm.stacked);
        expectNumbersReadable(tester, 40);
        expectNothingCut(tester);
        expectPairsWhole(tester);
        expectColumnOrder(tester, language);

        // Every item: its name, and under it the quantity at the start
        // edge, the total at the end edge — the same edges on every row,
        // so the numbers stand in columns.
        final rtl = language == 'ar';
        final rows = [
          (say(language, 'سكر', 'Sugar', 'Şeker'),
              '${n(language, '2.5')} ${kg(language)}', '37,500'),
          (longName(language), '3', '3,750,000'),
          (say(language, 'مولدة', 'Generator', 'Jeneratör'), '2', '27,000,000'),
        ];
        for (final (name, quantity, total) in rows) {
          final nameBox = tester.getRect(inTable(find.text(name)));
          final qtyBox = tester.getRect(inTable(find.text(quantity)));
          final totalBox =
              tester.getRect(inTable(find.text(n(language, total))));
          expect(qtyBox.top, greaterThanOrEqualTo(nameBox.bottom - 0.01),
              reason: '$quantity is not under $name');
          expect(totalBox.top, greaterThanOrEqualTo(nameBox.bottom - 0.01),
              reason: '$total is not under $name');
          expect(rtl ? qtyBox.right : qtyBox.left,
              closeTo(rtl ? nameBox.right : nameBox.left, 0.01));
          expect(rtl ? totalBox.left : totalBox.right,
              closeTo(rtl ? nameBox.left : nameBox.right, 0.01));
        }
        // The total stays under the table.
        final total = find.text(totalLabelOf(language)).last;
        expect(tester.getTopLeft(total).dy, greaterThan(tableBottom(tester)));
      });

      testWidgets('$language: the largest font on 58 mm, everyday amounts '
          'and dollars — readable too', (tester) async {
        for (final kind in ['ordinary', 'usd']) {
          final settings =
              table(language, paper: 58, font: InvoiceSettings.maxFontSize);
          await pumpInvoice(tester, settings, amounts(language, kind));
          expect(tester.takeException(), isNull, reason: kind);
          expect(tester.getSize(theTable()).width, closeTo(384, 0.01));
          expectNumbersReadable(tester, 40);
          expectNothingCut(tester);
          expectPairsWhole(tester);
          expectColumnOrder(tester, language);
        }
      });

      testWidgets('$language: the return paper at the largest font on 58 mm '
          '— Item, Qty, Refund, readable', (tester) async {
        final settings =
            table(language, paper: 58, font: InvoiceSettings.maxFontSize);
        await pump(
          tester,
          settings,
          ReturnView(
            document: returnOf(language, refund: 121603175),
            settings: settings,
            currencies: testCurrencies,
          ),
        );
        expect(tester.takeException(), isNull);
        expect(tester.getSize(theTable()).width, closeTo(384, 0.01));
        expectNumbersReadable(tester, 40);
        expectNothingCut(tester);
        expectPairsWhole(tester);
        expect(inTable(find.text(n(language, '121,603,175'))), findsOneWidget);
        final refund = say(language, 'المردود', 'Refund', 'İade tutarı');
        final h = headersOf(language);
        expectColumnOrder(tester, language, headers: [h[0], h[1], refund]);
        expect(find.text(h[2]), findsNothing);
      });
    }

    final tryLira = Currency(
      code: 'TRY',
      nameAr: 'ليرة تركية',
      nameEn: 'Turkish Lira',
      symbol: '₺',
      decimalPlaces: 2,
      rate: const RateFraction(400, 1),
      rateUpdatedAt: DateTime.utc(2026),
      sortOrder: 2,
    );

    for (final language in ['ar', 'tr']) {
      testWidgets('$language: three currencies on one invoice at the largest '
          'font on 58 mm', (tester) async {
        final ctx = CurrencyContext.of([syp, usd, tryLira], baseCode: 'SYP');
        final cart = const Cart()
            .add(CartLine(
              name: say(language, 'سكر', 'Sugar', 'Şeker'),
              unitName: kg(language),
              unitPriceMinor: 1250000,
              priceCurrencyCode: 'SYP',
              qtyThousandths: 2500,
            ))
            .add(CartLine(
              name: longName(language),
              unitPriceMinor: 125050,
              priceCurrencyCode: 'USD',
              qtyThousandths: 12000,
            ))
            .add(CartLine(
              name: say(language, 'شاي', 'Tea', 'Çay'),
              unitPriceMinor: 4599900,
              priceCurrencyCode: 'TRY',
              qtyThousandths: 3000,
            ))
            .withInvoiceCurrency('USD');
        final invoice = Invoice.fromCart(
          cart: cart,
          ctx: ctx,
          createdAt: DateTime(2026, 12, 13, 9),
        );
        final settings = table(
          language,
          paper: 58,
          font: InvoiceSettings.maxFontSize,
          currencyDisplay: CurrencyDisplay.code,
        );
        await pump(
          tester,
          settings,
          InvoiceView(
            invoice: invoice,
            settings: settings,
            currencies: {...testCurrencies, 'TRY': tryLira},
          ),
        );
        expect(tester.takeException(), isNull);
        expect(tester.getSize(theTable()).width, closeTo(384, 0.01));
        expect(formOf(tester), isNot(ItemsTableForm.columns));
        expectNumbersReadable(tester, 40);
        expectNothingCut(tester);
        expectPairsWhole(tester);
        // The lines priced in another currency still say which.
        expect(inTable(find.textContaining('SYP')), findsWidgets);
        expect(inTable(find.textContaining('TRY')), findsWidgets);
      });
    }

    testWidgets('numbers that no line holds at that size: each on a line of '
        'its own beside its label, at full size', (tester) async {
      tester.view.physicalSize = const Size(1400, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const base = 40.0;
      for (final language in languages) {
        final body = paperStyle(language, base);
        final bold = body.copyWith(fontWeight: FontWeight.w700);
        final h = headersOf(language);
        await tester.pumpWidget(Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 384,
            child: onPaper(
              language,
              body,
              InvoiceItemsTable(
                rows: [
                  ItemsTableRow(
                    name: longName(language),
                    text: InvoiceLineText(
                      quantity:
                          '${n(language, '912,345,678.5')} ${kg(language)}',
                      unitPrice: n(language, '198,765,432,100'),
                      total: n(language, '629,629,629,630'),
                      isCrossCurrency: false,
                    ),
                  ),
                  ItemsTableRow(
                    name: say(language, 'شاي', 'Tea', 'Çay'),
                    text: const InvoiceLineText(
                      quantity: '4',
                      unitPrice: '5',
                      total: '20',
                      isCrossCurrency: false,
                    ),
                  ),
                ],
                headers: ItemsTableHeaders(
                  item: h[0],
                  qty: h[1],
                  price: h[2],
                  total: h[3],
                ),
                showCode: false,
                showPrice: true,
                base: base,
                body: body,
                bold: bold,
              ),
            ),
          ),
        ));
        expect(tester.takeException(), isNull, reason: language);
        expect(formOf(tester), ItemsTableForm.pairs, reason: language);
        expect(tester.getSize(theTable()).width, closeTo(384, 0.01));
        // Full size, every one of them: the digits were not touched.
        for (final text
            in tester.widgetList<Text>(inTable(find.byType(Text)))) {
          expect(text.style?.fontSize ?? base, base, reason: text.data);
        }
        expectNumbersReadable(tester, 40);
        expectNothingCut(tester);
        for (final label in h.skip(1)) {
          expect(inTable(find.text('$label:')), findsNWidgets(2),
              reason: '$language $label');
        }
        expect(inTable(find.text(n(language, '629,629,629,630'))),
            findsOneWidget);
      }
    });

    for (final language in languages) {
      // 384 and 512: the two papers. 468: the shared image of 80 mm.
      for (final width in [384, 468, 512]) {
        testWidgets(
            width == 384
                ? '$language, 58 mm: up to the default font the table is the '
                    'one 1.4.4 printed — dot for dot, whatever the amounts; '
                    'above it the row changes where the numbers got too small'
                : '$language, 80 mm${width == 512 ? '' : ' (its shared image, '
                    '$width dots)'}: at every font size the table is the one '
                    '1.4.4 printed — dot for dot, whatever the amounts',
            (tester) async {
          tester.view.physicalSize = const Size(1400, 9000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          var same = 0;
          final changed = <String>[];
          final h = headersOf(language);
          final money = InvoiceMoney(
            currencies: testCurrencies,
            display: CurrencyDisplay.symbol,
            locale: language,
          );
          for (final base in [14, 22, 30, 40]) {
            for (final kind in ['ordinary', 'millions', 'usd', 'big', 'absurd']) {
              for (final showPrice in [true, false]) {
                final where = '$language, $width dots, font $base, $kind'
                    '${showPrice ? '' : ', no unit prices'}';
                final invoice = amounts(language, kind);
                final lines = [
                  for (final item in invoice.items)
                    describeInvoiceLine(
                      item,
                      invoiceCurrencyCode: invoice.currencyCode,
                      money: money,
                      showUnit: true,
                      showUnitPrice: showPrice,
                    ),
                ];
                final body = paperStyle(language, base.toDouble());
                final bold = body.copyWith(fontWeight: FontWeight.w700);
                final now = onPaper(
                  language,
                  body,
                  InvoiceItemsTable(
                    rows: [
                      for (var i = 0; i < lines.length; i++)
                        ItemsTableRow.ofItem(invoice.items[i], lines[i]),
                    ],
                    headers: ItemsTableHeaders(
                        item: h[0], qty: h[1], price: h[2], total: h[3]),
                    showCode: false,
                    showPrice: showPrice,
                    base: base.toDouble(),
                    body: body,
                    bold: bold,
                  ),
                );
                final then = onPaper(
                  language,
                  body,
                  v144.InvoiceItemsTable(
                    rows: [
                      for (var i = 0; i < lines.length; i++)
                        v144.ItemsTableRow.ofItem(invoice.items[i], lines[i]),
                    ],
                    headers: v144.ItemsTableHeaders(
                        item: h[0], qty: h[1], price: h[2], total: h[3]),
                    showCode: false,
                    showPrice: showPrice,
                    base: base.toDouble(),
                    body: body,
                    bold: bold,
                  ),
                );
                await tester.pumpWidget(Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(width: width.toDouble(), child: now),
                ));
                expect(tester.takeException(), isNull, reason: where);
                final form = formOf(tester);
                // What must not have changed: 80 mm — the paper and its
                // shared image — at every font size, and 58 mm up to the
                // default font; whatever the amounts.
                final mustBeSame = width >= 468 || base <= 22;
                if (mustBeSame) {
                  expect(form, ItemsTableForm.columns, reason: where);
                }
                if (form != ItemsTableForm.columns) {
                  // The row changed: its numbers are readable and whole.
                  expectNumbersReadable(tester, base);
                  expectNothingCut(tester);
                  changed.add(where);
                  continue;
                }
                final images = await tester.runAsync(() async => [
                      await captureWidget(then, logicalWidth: width),
                      await captureWidget(now, logicalWidth: width),
                    ]);
                expect(images![1].height, images[0].height, reason: where);
                expect(images[1].rgba, images[0].rgba, reason: where);
                same++;
              }
            }
          }
          if (width == 384) {
            // 2 sizes × 5 kinds, with and without prices, at the least —
            // and the largest font is where the row changed.
            expect(same, greaterThanOrEqualTo(2 * 5 * 2));
            expect(changed.where((c) => c.contains('font 40')), isNotEmpty);
            expect(changed.where((c) => c.contains('font 14')), isEmpty);
            expect(changed.where((c) => c.contains('font 22')), isEmpty);
          } else {
            // 4 sizes × 5 kinds, with and without prices: every one.
            expect(changed, isEmpty);
            expect(same, 4 * 5 * 2);
          }
        });
      }
    }
  });

  // ---- PaperPair: a number is never broken ----------------------------------

  group('a number is never broken beside its label', () {
    // The case seen while 1.0.3 was built: base font 40 on 80 mm, amounts in
    // the hundreds of millions ("417,985,72" / "1" under List and Table).
    for (final layout in InvoiceItemsLayout.values) {
      for (final language in languages) {
        testWidgets('${layout.db}, $language: base font 40 on 80 mm, '
            'hundreds of millions', (tester) async {
          final settings =
              table(language, font: 40, layout: layout).copyWith(
            showPreviousBalance: true,
            showNewBalance: true,
          );
          final invoice = bigInvoice(language,
                  hugePrice: 139328573, discount: const Discount.percent(1000))
              .copyWith(
            paidMinor: 1000,
            prevBalanceBaseMinor: 250000000,
            newBalanceBaseMinor: 625000000,
          );
          await pumpInvoice(tester, settings, invoice);
          expect(tester.takeException(), isNull);
          expectPairsWhole(tester);
          // The subtotal is on the paper whole, on one line.
          final subtotal = tester.renderObject<RenderParagraph>(
              find.text(n(language, '417,985,719')));
          expect(subtotal.size.height, lessThan(40 * 1.3 * 1.5));
        });
      }
    }

    testWidgets('every pair that fitted before is drawn exactly as before',
        (tester) async {
      // 1.4.3's PaperPair (below, as it was) against today's, over labels
      // short and long, values short and long, three widths and four sizes:
      // wherever the old one broke no word, the two images are identical.
      var compared = 0;
      for (final language in languages) {
        for (final width in [280, 384, 512]) {
          for (final font in [14.0, 22.0, 30.0, 40.0]) {
            for (final label in [
              say(language, 'المجموع', 'Total', 'Toplam'),
              say(language, 'الرصيد المرحّل من الفترة السابقة',
                  'Balance brought forward', 'Önceki dönemden devreden bakiye'),
            ]) {
              for (final value in ['1,000', '5,000 ل.س', '417,985,721 ل.س']) {
                final style = TextStyle(
                  fontFamily: language == 'tr' ? 'Barlow' : 'Tajawal',
                  fontSize: font,
                  height: 1.3,
                  color: const Color(0xFF000000),
                );
                Widget paper(Widget pair) => Directionality(
                      textDirection:
                          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
                      child: ColoredBox(
                        color: const Color(0xFFFFFFFF),
                        child: DefaultTextStyle(style: style, child: pair),
                      ),
                    );
                final old = paper(_PaperPair143(
                    label: label, value: Text(value), gap: font * 0.4));
                final now = paper(PaperPair(
                    label: label, value: Text(value), gap: font * 0.4));
                // Did the old one break a word?
                await tester.pumpWidget(Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(width: width.toDouble(), child: old),
                ));
                final broke = tester
                    .renderObjectList<RenderParagraph>(find.byType(RichText))
                    .any((p) =>
                        p.getMinIntrinsicWidth(double.infinity) >
                        p.size.width + 0.01);
                if (broke) continue;
                final images = await tester.runAsync(() async => [
                      await captureWidget(old, logicalWidth: width),
                      await captureWidget(now, logicalWidth: width),
                    ]);
                expect(images![1].height, images[0].height,
                    reason: '$language $width $font "$label" "$value"');
                expect(images[1].rgba, images[0].rgba,
                    reason: '$language $width $font "$label" "$value"');
                compared++;
              }
            }
          }
        }
      }
      expect(compared, greaterThan(100));
    });

    testWidgets('a label that cannot give way puts the value on a line of '
        'its own; a value wider than the paper is made smaller, not cut',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const style = TextStyle(fontFamily: 'Tajawal', fontSize: 40, height: 1.3);
      await tester.pumpWidget(const Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            child: DefaultTextStyle(
              style: style,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PaperPair(
                    key: ValueKey('stacked'),
                    label: 'Remaining',
                    value: Text('417,985,721'),
                    gap: 16,
                  ),
                  PaperPair(
                    key: ValueKey('scaled'),
                    label: 'Total',
                    value: Text('9,999,999,999,999,999'),
                    gap: 16,
                  ),
                ],
              ),
            ),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      final label = tester.getRect(find.text('Remaining:'));
      final value = tester.getRect(find.text('417,985,721'));
      expect(value.top, greaterThanOrEqualTo(label.bottom - 0.01));
      expect(value.right, closeTo(300, 0.01));
      final wide = tester.getRect(find.text('9,999,999,999,999,999'));
      expect(wide.width, lessThanOrEqualTo(300.01));
      expectPairsWhole(tester);
    });
  });

  // ---- Every output ---------------------------------------------------------

  group('every output uses it', () {
    late AppDatabase database;
    late ProviderContainer container;

    Future<T> real<T extends Object>(
      WidgetTester tester,
      Future<T> Function() action,
    ) async {
      final result = await tester.runAsync(action);
      if (result == null) throw StateError('runAsync returned no result');
      return result;
    }

    Future<void> open(WidgetTester tester, Map<String, String> settings) async {
      database = await real(tester, openTestDb);
      await tester.runAsync(() async {
        for (final entry in settings.entries) {
          await database.db.insert('settings', {
            'key': entry.key,
            'value': entry.value,
            'updated_at': 0,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      });
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(database)],
      );
      addTearDown(() async {
        container.dispose();
        await tester.runAsync(database.close);
      });
    }

    for (final paper in ['58', '80']) {
      testWidgets('the printer image ($paper mm) has the table drawn in solid '
          'lines edge to edge, and both printer languages print it',
          (tester) async {
        final dots = paper == '58' ? 384 : 512;
        await open(tester, {
          SettingsKeys.invoiceItemsLayout: 'table',
          SettingsKeys.paperWidthMm: paper,
          SettingsKeys.sideMarginMm: paper == '58' ? '5' : '7.5',
          SettingsKeys.printerMac: 'AA:BB',
          SettingsKeys.printerLanguages: jsonEncode({'AA:BB': 'ESCPOS'}),
        });
        final output = container.read(invoiceOutputProvider);
        final image =
            await real(tester, () => output.renderForPrinter(bigInvoice('ar')));
        expect(image.width, dots);
        final mono = toMonochrome(image);
        // Top frame, the double line under the header, one line between
        // items and the bottom frame — every one solid after the 1-bit cut.
        final rows = _fullRows(mono);
        var runs = 0;
        for (var i = 0; i < rows.length; i++) {
          if (i == 0 || rows[i] != rows[i - 1] + 1) runs++;
        }
        expect(runs, 3 + 2, reason: 'rows: $rows');
        // The side frames reach the paper's edges.
        expect(mono.isBlack(0, rows.first + 8), isTrue);
        expect(mono.isBlack(dots - 1, rows.first + 8), isTrue);

        final escpos = await real(tester, () => output.printJob(bigInvoice('ar')));
        expect(escpos.sublist(2, 6), [0x1D, 0x76, 0x30, 0x00]); // GS v 0
        expect(escpos[6] | (escpos[7] << 8), dots ~/ 8);

        await real(tester, () async {
          await container.read(invoiceSettingsProvider.notifier).change((s) =>
              s.copyWith(printerLanguages: {'AA:BB': PrinterLanguage.tspl}));
          return true;
        });
        final tspl = await real(tester, () => output.printJob(bigInvoice('ar')));
        final head = latin1.decode(tspl.sublist(0, 200), allowInvalid: true);
        expect(head, contains('SIZE '));
        expect(head, contains('BITMAP '));
        expect(head, contains(',${dots ~/ 8},'));
      });
    }

    testWidgets('the printer image at the largest font on 58 mm: the rows are '
        'changed (app 1.4.5), the frame is the same solid lines edge to edge, '
        'and both printer languages print it', (tester) async {
      await open(tester, {
        SettingsKeys.invoiceItemsLayout: 'table',
        SettingsKeys.paperWidthMm: '58',
        SettingsKeys.sideMarginMm: '5',
        SettingsKeys.printerMac: 'AA:BB',
        SettingsKeys.printerLanguages: jsonEncode({'AA:BB': 'ESCPOS'}),
      });
      final output = container.read(invoiceOutputProvider);
      final usual =
          await real(tester, () => output.renderForPrinter(bigInvoice('ar')));
      await real(tester, () async {
        await container
            .read(invoiceSettingsProvider.notifier)
            .change((s) => s.copyWith(baseFontSize: InvoiceSettings.maxFontSize));
        return true;
      });
      expect(
        container.read(invoiceSettingsProvider).value!.baseFontSize,
        40,
      );
      final image =
          await real(tester, () => output.renderForPrinter(bigInvoice('ar')));
      expect(image.width, 384);
      expect(image.height, greaterThan(usual.height));
      final mono = toMonochrome(image);
      // The same frame as ever: the top, the double line under the header,
      // a line between the items, the bottom — each solid after the 1-bit
      // cut, from the first dot of the paper to the last.
      final rows = _fullRows(mono);
      var runs = 0;
      for (var i = 0; i < rows.length; i++) {
        if (i == 0 || rows[i] != rows[i - 1] + 1) runs++;
      }
      expect(runs, 3 + 2, reason: 'rows: $rows');
      expect(mono.isBlack(0, rows.first + 8), isTrue);
      expect(mono.isBlack(383, rows.first + 8), isTrue);

      final escpos = await real(tester, () => output.printJob(bigInvoice('ar')));
      expect(escpos.sublist(2, 6), [0x1D, 0x76, 0x30, 0x00]); // GS v 0
      expect(escpos[6] | (escpos[7] << 8), 384 ~/ 8);

      await real(tester, () async {
        await container.read(invoiceSettingsProvider.notifier).change((s) =>
            s.copyWith(printerLanguages: {'AA:BB': PrinterLanguage.tspl}));
        return true;
      });
      final tspl = await real(tester, () => output.printJob(bigInvoice('ar')));
      final head = latin1.decode(tspl.sublist(0, 200), allowInvalid: true);
      expect(head, contains('SIZE '));
      expect(head, contains('BITMAP '));
      expect(head, contains(',${384 ~/ 8},'));
    });

    testWidgets('the shared image and the PDF carry the table; List has no '
        'such line', (tester) async {
      await open(tester, {SettingsKeys.invoiceItemsLayout: 'table'});
      final output = container.read(invoiceOutputProvider);
      final png = await real(tester, () => output.sharePng(bigInvoice('tr')));
      expect(readPngSize(png)!.width, 2 * 512);
      final shared =
          await real(tester, () => output.renderForShare(bigInvoice('tr')));
      // At 2× the lines are twice as thick; the share has a margin, so the
      // table lines run across all but its edges.
      expect(_fullRows(toMonochrome(shared), slack: 2 * 22 + 2), isNotEmpty);
      final pdf = await real(tester, () => output.sharePdf(bigInvoice('tr')));
      expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');

      await real(tester, () async {
        await container
            .read(invoiceSettingsProvider.notifier)
            .change((s) => s.copyWith(itemsLayout: InvoiceItemsLayout.list));
        return true;
      });
      final listed =
          await real(tester, () => output.renderForShare(bigInvoice('tr')));
      expect(_fullRows(toMonochrome(listed), slack: 2 * 22 + 2), isEmpty);
      final listedPrint =
          await real(tester, () => output.renderForPrinter(bigInvoice('tr')));
      expect(_fullRows(toMonochrome(listedPrint)), isEmpty);
    });
  });

  // ---- The settings screen ----------------------------------------------------

  group('the settings screen', () {
    late AppDatabase database;

    Future<void> settle(WidgetTester tester, [int rounds = 14]) async {
      for (var i = 0; i < rounds; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
      }
      await tester.pump();
    }

    Future<String> stored(WidgetTester tester, String key) async {
      final value = await tester.runAsync(() async {
        final rows = await database.db
            .query('settings', where: 'key = ?', whereArgs: [key]);
        return rows.isEmpty ? '<absent>' : rows.single['value'] as String;
      });
      return value!;
    }

    Future<void> pumpScreen(
      WidgetTester tester,
      String locale, {
      Size size = const Size(600, 1300),
      double textScale = 1,
      Map<String, String> settings = const {},
    }) async {
      database = (await tester.runAsync(openTestDb))!;
      addTearDown(() => tester.runAsync(database.close));
      await tester.runAsync(() async {
        for (final entry in settings.entries) {
          await database.db.insert('settings',
              {'key': entry.key, 'value': entry.value, 'updated_at': 0},
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      });
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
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
          ],
          child: MaterialApp(
            locale: Locale(locale),
            theme: buildTheme(locale),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const InvoiceSettingsScreen(),
          ),
        ),
      );
      await settle(tester);
    }

    Finder form() => find
        .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
        .first;

    Future<void> reveal(WidgetTester tester, Finder finder) async {
      await tester.scrollUntilVisible(finder, 150, scrollable: form());
      await settle(tester, 2);
    }

    Finder smallPreviewTable() => find.descendant(
          of: find.byKey(const ValueKey('invoice-items-layout-preview')),
          matching: theTable(),
        );
    Finder bigPreviewTable() => find.descendant(
          of: find.byKey(const ValueKey('invoice-preview')),
          matching: theTable(),
        );

    for (final (locale, label, list, tableWord, item) in [
      ('en', 'Items layout', 'List', 'Table', 'Item'),
      ('ar', 'شكل المنتجات بالفاتورة', 'قائمة', 'جدول', 'الصنف'),
      ('tr', 'Ürünlerin görünümü', 'Liste', 'Tablo', 'Ürün'),
    ]) {
      testWidgets('$locale: List / Table switches both previews and is saved',
          (tester) async {
        await pumpScreen(tester, locale,
            settings: {SettingsKeys.invoiceLanguage: locale});
        final control = find.byKey(const ValueKey('invoice-items-layout'));
        await reveal(tester, control);
        expect(find.text(label), findsOneWidget);
        // The control sits UNDER the title, as wide as the tile.
        expect(tester.getTopLeft(control).dy,
            greaterThan(tester.getTopLeft(find.text(label)).dy));
        // List by default: the small preview shows the sample's items.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('invoice-items-layout-preview')),
            matching: find.byType(InvoiceView),
          ),
          findsOneWidget,
        );
        expect(smallPreviewTable(), findsNothing);
        expect(bigPreviewTable(), findsNothing);
        expect(await stored(tester, SettingsKeys.invoiceItemsLayout),
            '<absent>');

        await tester
            .tap(find.descendant(of: control, matching: find.text(tableWord)));
        await settle(tester);
        expect(smallPreviewTable(), findsOneWidget);
        expect(bigPreviewTable(), findsOneWidget);
        expect(find.descendant(of: smallPreviewTable(), matching: find.text(item)),
            findsOneWidget);
        expect(await stored(tester, SettingsKeys.invoiceItemsLayout), 'table');
        expect(tester.takeException(), isNull);

        await tester.tap(find.descendant(of: control, matching: find.text(list)));
        await settle(tester);
        expect(smallPreviewTable(), findsNothing);
        expect(bigPreviewTable(), findsNothing);
        expect(await stored(tester, SettingsKeys.invoiceItemsLayout), 'list');
        // No A4 here: no A4 hint.
        expect(find.text(textsOf(locale).invoiceItemsLayoutA4Hint), findsNothing);
      });

      testWidgets('$locale: 360 × 640 at font ×1.3 with the table chosen',
          (tester) async {
        await pumpScreen(
          tester,
          locale,
          size: const Size(360, 640),
          textScale: 1.3,
          settings: {
            SettingsKeys.invoiceLanguage: locale,
            SettingsKeys.invoiceItemsLayout: 'table',
          },
        );
        expect(tester.takeException(), isNull);
        final control = find.byKey(const ValueKey('invoice-items-layout'));
        await reveal(tester, control);
        expect(tester.takeException(), isNull);
        final rect = tester.getRect(control);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(360));
        await reveal(tester,
            find.byKey(const ValueKey('invoice-items-layout-preview')));
        expect(smallPreviewTable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        // Through to the end of the form.
        for (var i = 0; i < 80; i++) {
          final position = tester.state<ScrollableState>(form()).position;
          if (position.pixels >= position.maxScrollExtent) break;
          await tester.drag(form(), const Offset(0, -200));
          await settle(tester, 2);
          expect(tester.takeException(), isNull, reason: 'drag $i');
        }
      });
    }

    testWidgets('invoices on A4: a line says the setting is for the receipt '
        'printer', (tester) async {
      FeatureGate.switchOn([Feature.a4]);
      for (final locale in languages) {
        await pumpScreen(tester, locale, settings: {
          SettingsKeys.docFormatInvoice: DocumentFormat.a4.db,
        });
        final hint = find.text(textsOf(locale).invoiceItemsLayoutA4Hint);
        await reveal(tester, hint);
        expect(hint, findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    for (final locale in languages) {
      hub_only.hubOnlyTest('$locale: on a counter the control is greyed '
          '("Changed on the main device only"); the preview stays',
          (tester) async {
        final db = await hub_only.onDb(tester, openTestDb);
        addTearDown(() => tester.runAsync(db.close));
        await hub_only.onDb(tester, () async {
          await db.db.insert('settings', {
            'key': SettingsKeys.invoiceItemsLayout,
            'value': 'table',
            'updated_at': 0,
          });
          return true;
        });
        await hub_only.pumpAs(
          tester,
          db,
          hub_only.As.client,
          const InvoiceSettingsScreen(),
          locale: locale,
          size: const Size(360, 640),
          textScale: 1.3,
          realTheme: true,
        );
        final control = find.byKey(const ValueKey('invoice-items-layout'));
        await reveal(tester, control);
        expect(hub_only.isLocked(tester, control), isTrue);
        expect(tester.takeException(), isNull);
        // A tap moves nothing and says why.
        await tester.tap(control, warnIfMissed: false);
        await settle(tester);
        expect(find.text(textsOf(locale).hubOnlyBanner), findsWidgets);
        final row = await hub_only.onDb(
          tester,
          () async => (await db.db.query('settings',
                  where: 'key = ?',
                  whereArgs: [SettingsKeys.invoiceItemsLayout]))
              .single['value']!,
        );
        expect(row, 'table');
        await reveal(tester,
            find.byKey(const ValueKey('invoice-items-layout-preview')));
        expect(smallPreviewTable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    hub_only.hubOnlyTest('on the main device it is not greyed',
        (tester) async {
      final db = await hub_only.onDb(tester, openTestDb);
      addTearDown(() => tester.runAsync(db.close));
      await hub_only.pumpAs(
          tester, db, hub_only.As.hub, const InvoiceSettingsScreen());
      final control = find.byKey(const ValueKey('invoice-items-layout'));
      await reveal(tester, control);
      expect(hub_only.isLocked(tester, control), isFalse);
    });
  });
}

AppLocalizations textsOf(String locale) => lookupAppLocalizations(Locale(locale));

/// The rows of [image] that are solid black across the whole width but the
/// outermost [slack] dots: the table's horizontal lines.
List<int> _fullRows(MonoImage image, {int slack = 0}) => [
      for (var y = 0; y < image.height; y++)
        if ([
          for (var x = slack; x < image.width - slack; x++) image.isBlack(x, y)
        ].every((b) => b))
          y,
    ];

/// `PaperPair` as it was in 1.4.3, before a number could no longer be
/// broken: what every pair that fitted then must still look like.
class _PaperPair143 extends StatelessWidget {
  const _PaperPair143({
    required this.label,
    required this.value,
    required this.gap,
  });

  final String label;
  final Widget value;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: constraints.maxWidth * PaperPair.maxLabelFraction,
            ),
            child: Text('$label:'),
          ),
          SizedBox(width: gap),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: value,
            ),
          ),
        ],
      ),
    );
  }
}
