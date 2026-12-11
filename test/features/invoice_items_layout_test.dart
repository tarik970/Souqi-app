import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/printing/png_encoder.dart';
import 'package:souqi/core/printing/print_job.dart';
import 'package:souqi/core/printing/raster.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_settings.dart';
import 'package:souqi/features/invoice/invoice_items_table.dart';
import 'package:souqi/features/invoice/invoice_output.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/invoice/invoice_settings_screen.dart';
import 'package:souqi/features/invoice/invoice_view.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'invoice_test_utils.dart';

/// The "Items layout" setting (`invoice_items_layout`, 1.0.3): List — the
/// layout every earlier version printed, and still the default — or Table
/// (Item | Qty | Price | Total).
///
/// The table is checked with the REAL font (Tajawal), on 58 mm (384 dots),
/// 80 mm (512 dots) and custom widths, in Arabic and English, with a long
/// item name and amounts in the hundreds of millions: it is exactly as wide
/// as the paper, its columns follow the invoice language, and no number is
/// ever cut, clipped or broken across lines.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    final tajawal = FontLoader('Tajawal');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      final bytes = File('assets/fonts/Tajawal-$weight.ttf').readAsBytesSync();
      tajawal.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await tajawal.load();
  });

  const longAr =
      'زيت دوار الشمس النقي الممتاز عبوة عائلية كبيرة الحجم خمسة لترات';
  const longEn =
      'Extra virgin olive oil, premium family size bottle, five litres';

  /// A SYP invoice with a long name, a large quantity and a large price.
  Invoice bigInvoice(String language, {int hugePrice = 98765432}) {
    final ar = language == 'ar';
    final ctx = CurrencyContext.of([syp, usd], baseCode: 'SYP');
    final cart = const Cart()
        .add(CartLine(
          name: ar ? 'سكر' : 'Sugar',
          code: '101',
          unitName: ar ? 'كغ' : 'kg',
          unitPriceMinor: 8500,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 2500,
        ))
        .add(CartLine(
          name: ar ? longAr : longEn,
          code: '102',
          unitName: ar ? 'كغ' : 'kg',
          unitPriceMinor: 9850,
          priceCurrencyCode: 'SYP',
          // 12,345.5 kg
          qtyThousandths: 12345500,
        ))
        .add(CartLine(
          name: ar ? 'مولدة' : 'Generator',
          code: '103',
          unitPriceMinor: hugePrice,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 3000,
        ));
    return Invoice.fromCart(
      cart: cart,
      ctx: ctx,
      createdAt: DateTime(2026, 12, 11, 10, 30),
    ).copyWith(invoiceNo: 41);
  }

  group('the setting', () {
    test('key and values are exactly the ones the main line will use', () {
      expect(SettingsKeys.invoiceItemsLayout, 'invoice_items_layout');
      expect(InvoiceItemsLayout.list.db, 'list');
      expect(InvoiceItemsLayout.table.db, 'table');
      expect(SettingsKeys.defaults[SettingsKeys.invoiceItemsLayout], 'list');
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

    test('is stored as one settings row, written only when it changes',
        () async {
      final database = await openTestDb();
      final container = ProviderContainer(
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
      // A shop that never touches the setting — every shop updated from
      // 1.0.2 — has no row, and another change does not write one.
      await notifier.change((s) => s.copyWith(shopName: 'Shop'));
      expect(await row(), isNull);

      await notifier.change((s) => s.copyWith(itemsLayout: InvoiceItemsLayout.table));
      expect(await row(), 'table');
      await notifier.change((s) => s.copyWith(itemsLayout: InvoiceItemsLayout.list));
      expect(await row(), 'list');

      // And it is read back from the table on the next start.
      await database.db.update('settings', {'value': 'table'},
          where: 'key = ?', whereArgs: [SettingsKeys.invoiceItemsLayout]);
      container.invalidate(invoiceSettingsProvider);
      final reloaded = await container.read(invoiceSettingsProvider.future);
      expect(reloaded.itemsLayout, InvoiceItemsLayout.table);
    });
  });

  group('the table on paper', () {
    Future<void> pump(
      WidgetTester tester,
      InvoiceSettings settings,
      Invoice invoice,
    ) async {
      tester.view.physicalSize = const Size(1400, 6000);
      tester.view.devicePixelRatio = 1;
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

    Finder table() => find.byKey(const ValueKey('invoice-items-table'));

    /// Every text in the table lies inside it, no word of it is broken
    /// across two lines, and a text kept on one line is not clipped. With
    /// [namesWhole] false (absurd amounts on narrow paper) a long word of an
    /// item name may break at the end of its cell — never a number.
    void expectNothingCut(WidgetTester tester, {bool namesWhole = true}) {
      expect(tester.takeException(), isNull);
      final tableBox = tester.renderObject<RenderBox>(table());
      final tableRect = tableBox.localToGlobal(Offset.zero) & tableBox.size;
      final paragraphs = tester
          .renderObjectList<RenderParagraph>(
              find.descendant(of: table(), matching: find.byType(RichText)))
          .toList();
      expect(paragraphs, isNotEmpty);
      for (final p in paragraphs) {
        final text = p.text.toPlainText();
        final rect = p.localToGlobal(Offset.zero) & p.size;
        final isName = [longAr, longEn, 'سكر', 'Sugar', 'مولدة', 'Generator',
          'شاي', 'Tea', 'Oil'].contains(text);
        expect(rect.left, greaterThanOrEqualTo(tableRect.left - 0.01),
            reason: '"$text" starts outside the table');
        expect(rect.right, lessThanOrEqualTo(tableRect.right + 0.01),
            reason: '"$text" ends outside the table');
        if (isName && !namesWhole) continue;
        // No word is wider than its box: nothing broken inside a number.
        expect(p.getMinIntrinsicWidth(double.infinity),
            lessThanOrEqualTo(p.size.width + 0.01),
            reason: '"$text" does not fit its cell');
        if (!p.softWrap) {
          expect(p.getMaxIntrinsicWidth(double.infinity),
              lessThanOrEqualTo(p.size.width + 0.01),
              reason: '"$text" is clipped');
        }
        // Each word on one line.
        var start = 0;
        for (final word in text.split(' ')) {
          if (word.isNotEmpty) {
            final boxes = p.getBoxesForSelection(TextSelection(
                baseOffset: start, extentOffset: start + word.length));
            final tops = boxes.map((b) => b.top.round()).toSet();
            expect(tops, hasLength(1), reason: '"$word" of "$text" is broken');
          }
          start += word.length + 1;
        }
      }
    }

    double centreX(WidgetTester tester, String text) => tester
        .getCenter(find.descendant(of: table(), matching: find.text(text)))
        .dx;

    for (final language in ['ar', 'en']) {
      for (final paper in [58.0, 80.0]) {
        final dots = paper == 58 ? 384 : 512;
        testWidgets('$language, ${paper.toInt()} mm: fits $dots dots, '
            'columns follow the language, nothing is cut', (tester) async {
          final settings = InvoiceSettings(
            language: language,
            paperWidthMm: paper,
            sideMarginMm: paper == 58 ? 5 : 7.5,
            itemsLayout: InvoiceItemsLayout.table,
          );
          expect(settings.printableDots, dots);
          await pump(tester, settings, bigInvoice(language));

          expect(table(), findsOneWidget);
          expect(tester.getSize(table()).width, closeTo(dots, 0.01));
          expectNothingCut(tester);

          final ar = language == 'ar';
          final item = ar ? 'الصنف' : 'Item';
          final qty = ar ? 'الكمية' : 'Qty';
          final price = ar ? 'السعر' : 'Price';
          final total = ar ? 'المجموع' : 'Total';
          for (final header in [item, qty, price, total]) {
            expect(find.descendant(of: table(), matching: find.text(header)),
                findsOneWidget);
          }
          final xs = [for (final h in [item, qty, price, total]) centreX(tester, h)];
          // Right to left on an Arabic invoice, left to right on English.
          for (var i = 1; i < xs.length; i++) {
            expect(ar ? xs[i] < xs[i - 1] : xs[i] > xs[i - 1], isTrue,
                reason: 'column $i is out of order: $xs');
          }
          expect(
            Directionality.of(tester.element(table())),
            ar ? TextDirection.rtl : TextDirection.ltr,
          );

          // The numbers are the list layout's own texts, unchanged: the
          // unit with the quantity, money in the shop's format.
          final unit = ar ? 'كغ' : 'kg';
          expect(find.text('12,345.5 $unit'), findsOneWidget);
          expect(find.text('9,850'), findsOneWidget);
          expect(find.text('121,603,175'), findsOneWidget);
          expect(find.text('98,765,432'), findsOneWidget);
          expect(find.text('296,296,296'), findsOneWidget);
          expect(find.text('2.5 $unit'), findsOneWidget);

          // The long name wraps inside its cell, over several lines.
          final name = tester.renderObject<RenderParagraph>(
              find.descendant(of: table(), matching: find.text(ar ? longAr : longEn)));
          final lineHeight = settings.baseFontSize * 1.3;
          expect(name.size.height, greaterThan(1.5 * lineHeight));

          // Discount and total stay under the table, as in the list.
          final totalLine = find.text(ar ? 'الإجمالي' : 'Total').last;
          expect(tester.getTopLeft(totalLine).dy,
              greaterThan(tester.getBottomLeft(table()).dy));
        });
      }
    }

    for (final dots in [304, 448, 576, 640]) {
      testWidgets('a custom printable width of $dots dots', (tester) async {
        final settings = InvoiceSettings(
          printableDotsOverride: dots,
          itemsLayout: InvoiceItemsLayout.table,
        );
        expect(settings.printableDots, dots);
        await pump(tester, settings, bigInvoice('ar'));
        expect(tester.getSize(table()).width, closeTo(dots, 0.01));
        // 304 dots (37.5 mm) with amounts in the hundreds of millions: only
        // there may a word of the long name break.
        expectNothingCut(tester, namesWhole: dots >= 448);
      });
    }

    testWidgets('ordinary amounts on 58 mm keep the full font size, '
        'on one line', (tester) async {
      for (final language in ['ar', 'en']) {
        final ctx = CurrencyContext.of([syp, usd], baseCode: 'SYP');
        final ar = language == 'ar';
        final cart = const Cart()
            .add(CartLine(
              name: ar ? 'سكر' : 'Sugar',
              unitName: ar ? 'كغ' : 'kg',
              unitPriceMinor: 15000,
              priceCurrencyCode: 'SYP',
              qtyThousandths: 2500,
            ))
            .add(CartLine(
              name: ar ? longAr : longEn,
              unitPriceMinor: 125000,
              priceCurrencyCode: 'SYP',
              qtyThousandths: 1000,
            ))
            .add(CartLine(
              name: ar ? 'شاي' : 'Tea',
              unitName: ar ? 'علبة' : 'box',
              unitPriceMinor: 4500,
              priceCurrencyCode: 'SYP',
              qtyThousandths: 3000,
            ));
        final invoice = Invoice.fromCart(
          cart: cart,
          ctx: ctx,
          createdAt: DateTime(2026, 12, 11),
        );
        final settings = InvoiceSettings(
          language: language,
          paperWidthMm: 58,
          sideMarginMm: 5,
          itemsLayout: InvoiceItemsLayout.table,
        );
        await pump(tester, settings, invoice);
        expectNothingCut(tester);
        final texts = tester.widgetList<Text>(
            find.descendant(of: table(), matching: find.byType(Text)));
        for (final text in texts) {
          expect(text.style?.fontSize ?? 22, 22, reason: text.data);
        }
        for (final number in ['37,500', '125,000', '13,500']) {
          final p = tester.renderObject<RenderParagraph>(find.text(number).first);
          expect(p.softWrap, isFalse, reason: '$number stays on one line');
        }
      }
    });

    testWidgets('absurd amounts at the largest font on 58 mm still fit: '
        'the numbers get smaller, never cut', (tester) async {
      for (final language in ['ar', 'en']) {
        final settings = InvoiceSettings(
          language: language,
          paperWidthMm: 58,
          sideMarginMm: 5,
          baseFontSize: InvoiceSettings.maxFontSize,
          itemsLayout: InvoiceItemsLayout.table,
        );
        await pump(tester, settings, bigInvoice(language, hugePrice: 9876543210));
        expect(tester.getSize(table()).width, closeTo(384, 0.01));
        expectNothingCut(tester, namesWhole: false);
        expect(find.text('9,876,543,210'), findsOneWidget);
        expect(find.text('29,629,629,630'), findsOneWidget);
      }
    });

    testWidgets('without unit prices the Price column is left out',
        (tester) async {
      await pump(
        tester,
        const InvoiceSettings(
          language: 'en',
          showUnitPrice: false,
          showUnit: false,
          showItemCode: true,
          itemsLayout: InvoiceItemsLayout.table,
        ),
        bigInvoice('en'),
      );
      expect(find.text('Price'), findsNothing);
      expect(find.text('Qty'), findsOneWidget);
      expect(find.text('9,850'), findsNothing);
      expect(find.text('12,345.5'), findsOneWidget); // no unit
      expect(find.descendant(of: table(), matching: find.text('102')),
          findsOneWidget); // the item code beside the name
      expectNothingCut(tester);
    });

    testWidgets('a cross-currency line keeps its currencies', (tester) async {
      await pump(
        tester,
        const InvoiceSettings(
          language: 'en',
          currencyDisplay: CurrencyDisplay.code,
          itemsLayout: InvoiceItemsLayout.table,
        ),
        crossCurrencyInvoice(),
      );
      expect(find.text('10 kg'), findsOneWidget);
      expect(find.text('5,000 SYP'), findsOneWidget);
      expect(find.text('3.85 USD'), findsOneWidget);
      expect(find.text('8.85 USD'), findsOneWidget);
      expectNothingCut(tester);
    });

    testWidgets('List draws no table and keeps the "qty × price" lines',
        (tester) async {
      await pump(tester, const InvoiceSettings(language: 'en'), bigInvoice('en'));
      expect(table(), findsNothing);
      expect(find.text('Qty'), findsNothing);
      expect(find.text('×'), findsNWidgets(3));
      expect(find.text('12,345.5 kg'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('the plan always adds up to the width it was given', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      const style = TextStyle(fontFamily: 'Tajawal', fontSize: 22, height: 1.3);
      for (final width in [200.0, 384.0, 512.0, 640.0]) {
        for (final cells in [
          ['1', '2', '3'],
          ['12,345.5 kg', '98,765,432', '9,999,999,999,999'],
        ]) {
          final plan = planItemsTable(
            width: width,
            base: 22,
            columns: [for (final c in cells) [c]],
            headers: const ['Qty', 'Price', 'Total'],
            styles: const [style, style, style],
            headerStyle: style,
            direction: TextDirection.ltr,
          );
          expect(plan.width, closeTo(width, 0.001));
          expect(plan.nameWidth, greaterThan(0));
          expect(plan.numberScale, lessThanOrEqualTo(1));
        }
      }
    });
  });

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
        await database.close();
      });
    }

    /// The rows of [image] that are solid black across the whole width
    /// but the outermost [slack] dots: the table's horizontal lines.
    List<int> fullRows(MonoImage image, {int slack = 0}) => [
          for (var y = 0; y < image.height; y++)
            if ([
              for (var x = slack; x < image.width - slack; x++) image.isBlack(x, y)
            ].every((b) => b))
              y,
        ];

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
        final image = await real(
            tester, () => output.renderForPrinter(bigInvoice('ar')));
        expect(image.width, dots);
        final mono = toMonochrome(image);
        // Top frame, the double line under the header, one line per item
        // and the bottom frame — every one solid after the 1-bit cut.
        final rows = fullRows(mono);
        var runs = 0;
        for (var i = 0; i < rows.length; i++) {
          if (i == 0 || rows[i] != rows[i - 1] + 1) runs++;
        }
        expect(runs, 3 + 2, reason: 'rows: $rows');
        // The side frames reach the paper's edges.
        expect(mono.isBlack(0, rows.first + 8), isTrue);
        expect(mono.isBlack(dots - 1, rows.first + 8), isTrue);

        final escpos =
            await real(tester, () => output.printJob(bigInvoice('ar')));
        expect(escpos.sublist(2, 6), [0x1D, 0x76, 0x30, 0x00]); // GS v 0
        expect(escpos[6] | (escpos[7] << 8), dots ~/ 8);

        await real(tester, () async {
          await container.read(invoiceSettingsProvider.notifier).change(
              (s) => s.copyWith(printerLanguages: {'AA:BB': PrinterLanguage.tspl}));
          return true;
        });
        final tspl = await real(tester, () => output.printJob(bigInvoice('ar')));
        final head = latin1.decode(tspl.sublist(0, 200), allowInvalid: true);
        expect(head, contains('SIZE '));
        expect(head, contains('BITMAP '));
        expect(head, contains(',${dots ~/ 8},'));
      });
    }

    testWidgets('the shared image and the PDF carry the table', (tester) async {
      await open(tester, {SettingsKeys.invoiceItemsLayout: 'table'});
      final output = container.read(invoiceOutputProvider);
      final png = await real(tester, () => output.sharePng(bigInvoice('en')));
      expect(readPngSize(png)!.width, 2 * 512);
      final shared = await real(
          tester, () => output.renderForShare(bigInvoice('en')));
      // At 2× the lines are twice as thick; the share has a margin, so the
      // table lines run across all but its edges.
      expect(fullRows(toMonochrome(shared), slack: 2 * 22 + 2), isNotEmpty);
      final pdf = await real(tester, () => output.sharePdf(bigInvoice('en')));
      expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');

      // With List the same invoice has no such line.
      await real(tester, () async {
        await container.read(invoiceSettingsProvider.notifier).change(
            (s) => s.copyWith(itemsLayout: InvoiceItemsLayout.list));
        return true;
      });
      final listed = await real(
          tester, () => output.renderForShare(bigInvoice('en')));
      expect(fullRows(toMonochrome(listed), slack: 2 * 22 + 2), isEmpty);
    });
  });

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

    Future<void> pumpScreen(WidgetTester tester, Locale locale) async {
      database = (await tester.runAsync(openTestDb))!;
      addTearDown(() => tester.runAsync(database.close));
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            databaseProvider.overrideWithValue(database),
            appLocaleProvider.overrideWith(() => AppLocaleNotifier(locale)),
            nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
          ],
          child: MaterialApp(
            locale: locale,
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

    Future<void> reveal(WidgetTester tester, Finder finder) async {
      final list = find.byType(Scrollable).last;
      for (var i = 0; i < 40 && finder.evaluate().isEmpty; i++) {
        await tester.drag(list, const Offset(0, -250));
        await settle(tester, 2);
      }
      await tester.ensureVisible(finder);
      await settle(tester, 2);
    }

    Finder smallPreviewTable() => find.descendant(
          of: find.byKey(const ValueKey('invoice-items-layout-preview')),
          matching: find.byKey(const ValueKey('invoice-items-table')),
        );
    Finder bigPreviewTable() => find.descendant(
          of: find.byKey(const ValueKey('invoice-preview')),
          matching: find.byKey(const ValueKey('invoice-items-table')),
        );

    testWidgets('List / Table switches the previews and is saved',
        (tester) async {
      await pumpScreen(tester, const Locale('en'));
      final control = find.byKey(const ValueKey('invoice-items-layout'));
      await reveal(tester, control);
      expect(find.text('Items layout'), findsOneWidget);
      // List by default: the small preview shows the sample's items, as a
      // list.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('invoice-items-layout-preview')),
          matching: find.byType(InvoiceView),
        ),
        findsOneWidget,
      );
      expect(smallPreviewTable(), findsNothing);
      expect(bigPreviewTable(), findsNothing);
      expect(await stored(tester, SettingsKeys.invoiceItemsLayout), '<absent>');

      await tester.tap(find.descendant(of: control, matching: find.text('Table')));
      await settle(tester);
      expect(smallPreviewTable(), findsOneWidget);
      expect(bigPreviewTable(), findsOneWidget);
      expect(await stored(tester, SettingsKeys.invoiceItemsLayout), 'table');
      expect(tester.takeException(), isNull);

      await tester.tap(find.descendant(of: control, matching: find.text('List')));
      await settle(tester);
      expect(smallPreviewTable(), findsNothing);
      expect(bigPreviewTable(), findsNothing);
      expect(await stored(tester, SettingsKeys.invoiceItemsLayout), 'list');
    });

    testWidgets('in Arabic', (tester) async {
      await pumpScreen(tester, const Locale('ar'));
      final control = find.byKey(const ValueKey('invoice-items-layout'));
      await reveal(tester, control);
      expect(find.text('شكل المنتجات بالفاتورة'), findsOneWidget);
      await tester.tap(find.descendant(of: control, matching: find.text('جدول')));
      await settle(tester);
      expect(smallPreviewTable(), findsOneWidget);
      // The sample invoice is Arabic by default: its table is right to left.
      expect(
        find.descendant(of: smallPreviewTable(), matching: find.text('الصنف')),
        findsOneWidget,
      );
      expect(await stored(tester, SettingsKeys.invoiceItemsLayout), 'table');
      expect(tester.takeException(), isNull);
    });

    testWidgets('fits a 360 × 640 phone', (tester) async {
      await pumpScreen(tester, const Locale('ar'));
      tester.view.physicalSize = const Size(720, 1280);
      await settle(tester);
      final control = find.byKey(const ValueKey('invoice-items-layout'));
      await reveal(tester, control);
      await tester.tap(find.descendant(of: control, matching: find.text('جدول')));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(smallPreviewTable(), findsOneWidget);
    });
  });
}
