import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/config/wholesale.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/invoice_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/features/archive/invoice_detail_screen.dart';
import 'package:souqi/features/debts/receipt_screen.dart';
import 'package:souqi/features/invoice/invoice_settings_screen.dart';
import 'package:souqi/features/sale/sale_invoice_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

import '../settle.dart';
import 'invoice_test_utils.dart';

/// The A4 side of the app on the smallest phone it targets — 360×640, the
/// system font at 1.3, the keyboard up — in English and in Arabic: the
/// "Document format" section of the invoice settings, and every output bar
/// when its document goes out as A4 (the notice line, "Print (A4)", "Share
/// as PDF"). Nothing may overflow.
///
/// Registered from `layout_overflow_test.dart` (the layout matrix), which
/// owns the database: [database] hands over the one of the running test.
void a4LayoutTests(AppDatabase Function() database) {
  group('wholesale: A4', () {
    const phone = Size(360, 640);
    const keyboardInset = 300.0;
    const longName = 'عبد الرحمن محمد الأحمد الحسن الطويل';

    // A4 and price levels on for every test of this group, off after it.
    setUp(() => FeatureGate.switchOn([Feature.a4, Feature.priceLevels]));
    tearDown(FeatureGate.reset);

    Future<void> settle(WidgetTester tester, [int rounds = 12]) =>
        settleRounds(tester, rounds);

    Future<T> db<T extends Object>(
      WidgetTester tester,
      Future<T> Function() action,
    ) async {
      final result = await tester.runAsync(action);
      if (result == null) throw StateError('runAsync returned no result');
      return result;
    }

    /// Every document on A4, Print and Share both as main buttons, and the
    /// invoice worded in [language].
    Future<void> allOnA4(WidgetTester tester, String language) => db(
          tester,
          () async {
            await SettingsRepository(database().db).setMany({
              for (final kind in DocumentKind.values)
                kind.settingsKey: DocumentFormat.a4.db,
              SettingsKeys.outputMode: 'BOTH',
              SettingsKeys.invoiceLanguage: language,
              SettingsKeys.shopName: 'Al-Baraka Wholesale Trading',
            });
            return true;
          },
        );

    Future<void> pumpPhone(
      WidgetTester tester,
      Widget screen, {
      required String locale,
    }) async {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = phone * tester.view.devicePixelRatio;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            databaseProvider.overrideWithValue(database()),
            appLocaleProvider
                .overrideWith(() => AppLocaleNotifier(Locale(locale))),
          ],
          child: MaterialApp(
            locale: Locale(locale),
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
      expect(tester.takeException(), isNull);
    }

    Future<void> keyboard(WidgetTester tester, {required bool up}) async {
      tester.view.viewInsets = up
          ? FakeViewPadding(
              bottom: keyboardInset * tester.view.devicePixelRatio,
            )
          : FakeViewPadding.zero;
      await settle(tester);
      expect(tester.takeException(), isNull);
    }

    Finder byKey(String key) => find.byKey(ValueKey(key));

    /// Scrolls the screen's own list until [target] is on screen.
    Future<void> reach(
      WidgetTester tester,
      Finder target, {
      Finder? scrollable,
    }) async {
      await tester.scrollUntilVisible(
        target,
        120,
        scrollable: scrollable ??
            find
                .byWidgetPredicate(
                  (widget) =>
                      widget is Scrollable &&
                      widget.axisDirection == AxisDirection.down,
                )
                .first,
        maxScrolls: 200,
      );
      await settle(tester, 4);
      expect(tester.takeException(), isNull);
    }

    /// The bar is there in its A4 form; its "More" sheet opens and fits.
    Future<void> expectA4Bar(WidgetTester tester, String prefix) async {
      await reach(tester, byKey('$prefix-more'));
      expect(byKey('a4-output-notice'), findsOneWidget);
      expect(byKey('$prefix-primary-print'), findsOneWidget);
      expect(byKey('$prefix-primary-sharePdf'), findsOneWidget);
      expect(byKey('$prefix-primary-shareImage'), findsNothing);
      await tester.tap(byKey('$prefix-more'));
      await settle(tester, 28);
      expect(tester.takeException(), isNull);
      expect(byKey('$prefix-more-savePdf'), findsOneWidget);
      expect(byKey('$prefix-more-saveImage'), findsNothing);
      await tester.tapAt(const Offset(4, 4));
      await settle(tester, 28);
      expect(tester.takeException(), isNull);
    }

    for (final locale in ['en', 'ar', 'tr']) {
      testWidgets('the invoice settings fit with the document formats and '
          'the A4 extras ($locale)', (tester) async {
        await allOnA4(tester, locale);
        // (With purchases on their papers have a format as well, and with
        // several places the one of a transfer.)
        FeatureGate.switchOn([
          Feature.inventory,
          Feature.purchases,
          Feature.multiLocation,
        ]);
        await pumpPhone(tester, const InvoiceSettingsScreen(), locale: locale);
        // The form's own list: the preview above it scrolls too.
        final form = find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first;
        for (final kind in DocumentKind.values) {
          await reach(tester, byKey('doc-format-${kind.name}'), scrollable: form);
        }
        // Back to the receipt printer and to A4 again, on the small screen.
        // (The last row: the list stands at it.)
        final last = byKey('doc-format-${DocumentKind.values.last.name}');
        await tester.tap(
          find.descendant(of: last, matching: find.byType(Text)).first,
        );
        await settle(tester, 6);
        expect(tester.takeException(), isNull);
        await tester.tap(
          find.descendant(of: last, matching: find.byType(Text)).last,
        );
        await settle(tester, 6);
        expect(tester.takeException(), isNull);

        // The notes: focused, the keyboard up, as long as notes get.
        await reach(tester, byKey('a4-notes'), scrollable: form);
        await tester.tap(byKey('a4-notes'));
        await keyboard(tester, up: true);
        await tester.enterText(
          byKey('a4-notes'),
          List.filled(5, 'تُرد البضاعة خلال ثلاثة أيام من تاريخ الفاتورة')
              .join('\n'),
        );
        await settle(tester, 4);
        expect(tester.takeException(), isNull);
        await keyboard(tester, up: false);

        await reach(tester, byKey('a4-signature-lines'), scrollable: form);
        await reach(tester, byKey('a4-sample-print'), scrollable: form);
        await reach(tester, byKey('toggle-price-level'), scrollable: form);
      });

      testWidgets('the invoice screens fit with the A4 output bar ($locale)',
          (tester) async {
        await allOnA4(tester, locale);
        final invoice = await db(tester, () async {
          final customerId = await CustomerRepository(database().db).insert(
            const Customer(name: longName, phone: '+963 944 123 456'),
          );
          return InvoiceRepository(database().db).save(Invoice.fromCart(
            cart: const Cart().add(const CartLine(
              name: 'زيت زيتون بكر ممتاز عبوة معدنية كبيرة للمطاعم',
              unitPriceMinor: 1250000,
              priceCurrencyCode: 'SYP',
              qtyThousandths: 12000,
            )),
            ctx: CurrencyContext.of([syp], baseCode: 'SYP'),
            createdAt: DateTime.now().toUtc(),
            customerId: customerId,
            customerName: longName,
            customerPhone: '+963 944 123 456',
          ));
        });

        // Right after the sale.
        await pumpPhone(
          tester,
          SaleInvoiceScreen(invoice: invoice),
          locale: locale,
        );
        expect(byKey('invoice-whatsapp'), findsOneWidget);
        await expectA4Bar(tester, 'invoice');

        // From the archive (a reprint).
        await pumpPhone(
          tester,
          InvoiceDetailScreen(invoiceId: invoice.id!),
          locale: locale,
        );
        await expectA4Bar(tester, 'invoice');
      });

      testWidgets('the receipt and the statement fit with the A4 output bar '
          '($locale)', (tester) async {
        await allOnA4(tester, locale);
        // The customer owes 6,000: a debt (entry 1) and a payment (entry 2).
        final customerId = await db(tester, () async {
          final id = await CustomerRepository(database().db).insert(
            const Customer(name: longName, phone: '+963 944 123 456'),
          );
          final debts = DebtRepository(database().db);
          await debts.addManualDebt(
            customerId: id,
            amountBaseMinor: 10000,
            at: DateTime.now().subtract(const Duration(days: 3)),
          );
          await debts.recordPayment(
            customerId: id,
            amountMinor: 4000,
            currencyCode: 'SYP',
            currencyDecimals: 0,
            baseCode: 'SYP',
            baseDecimals: 0,
            at: DateTime.now().subtract(const Duration(days: 1)),
          );
          return id;
        });

        await pumpPhone(tester, const ReceiptScreen(entryId: 2), locale: locale);
        expect(byKey('paper-whatsapp'), findsOneWidget);
        await expectA4Bar(tester, 'paper');

        await pumpPhone(
          tester,
          StatementScreen(customerId: customerId),
          locale: locale,
        );
        await expectA4Bar(tester, 'paper');
      });
    }
  });
}
