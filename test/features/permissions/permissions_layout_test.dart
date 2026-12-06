import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/invoice/invoice_text.dart'
    show formatBasisPoints;
import 'package:souqi/features/sale/discount_sheet.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../turkish_test_kit.dart' show loadAppFonts;
import 'permissions_test_kit.dart';

/// WHAT THE PERMISSIONS ADD TO THE SALE, ON A SMALL PHONE (app 1.3.0):
/// 360 × 640, the system font at 130 %, the fonts the phone really draws
/// with, in Arabic, English and Turkish — the limit line of the discount
/// sheet (in its three wordings) and "Ask a manager" with the line that
/// says what is being allowed. Nothing overflows, nothing is cut.
void main() {
  const phone = Size(360, 640);

  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  late PermShop shop;
  setUp(() async => shop = await PermShop.open());
  tearDown(() async {
    FeatureGate.reset();
    RegionFormats.reset();
    await shop.close();
  });

  void expectNoOverflow(WidgetTester tester, String what) {
    final error = tester.takeException();
    expect(error, isNull, reason: '$what: $error');
  }

  /// [finder] is drawn inside the screen, whole.
  void expectOnScreen(WidgetTester tester, Finder finder, String what) {
    expect(finder, findsOneWidget, reason: what);
    final box = tester.getRect(finder);
    expect(box.left, greaterThanOrEqualTo(0), reason: what);
    expect(box.right, lessThanOrEqualTo(phone.width), reason: what);
    expect(box.top, greaterThanOrEqualTo(0), reason: what);
    expect(box.bottom, lessThanOrEqualTo(phone.height), reason: what);
  }

  /// No line of [finder]'s text was cut off.
  void expectWholeText(WidgetTester tester, Finder finder, String what) {
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: finder, matching: find.byType(RichText)).first,
    );
    expect(paragraph.didExceedMaxLines, isFalse, reason: what);
  }

  for (final language in ['ar', 'en', 'tr']) {
    permTest('the discount limit and "Ask a manager" fit — $language',
        (tester) async {
      final l10n = lookupAppLocalizations(Locale(language));
      await tester.runAsync(() async {
        final now = DateTime.now().millisecondsSinceEpoch;
        await shop.database.db.insert('products', {
          'name': 'Tea',
          'name_norm': 'tea',
          'kind': 'GOODS',
          'price_minor': 125000,
          'currency_code': 'SYP',
          'is_favorite': 1,
          'is_active': 1,
          'created_at': now,
          'updated_at': now,
        });
        await shop.setRole(
          RolePreset.cashier,
          add: {Permission.discount},
          discountMaxBp: 750,
        );
      });
      await pumpAs(
        tester,
        shop.database,
        const SaleScreen(),
        userId: shop.cashier.id,
        locale: language,
        size: phone,
        textScale: 1.3,
        realTheme: true,
      );
      expectNoOverflow(tester, 'sale $language');
      await tester.tap(find.text('Tea'));
      await animated(tester);
      await tester.tap(find.widgetWithText(FilledButton, l10n.addToCart));
      await animated(tester);
      expectNoOverflow(tester, 'cart $language');

      final limit = find.byKey(const ValueKey('discount-limit'));
      final field = find.descendant(
        of: find.byType(DiscountSheet),
        matching: find.byType(TextField),
      );
      await tester.tap(find.text(l10n.discountTitle));
      await animated(tester);
      expectNoOverflow(tester, 'discount sheet $language');
      expect(
        tester.widget<Text>(limit).data,
        l10n.gateDiscountLimit(formatBasisPoints(750, locale: language)),
      );
      expectWholeText(tester, limit, 'limit $language');

      await tester.tap(find.text(l10n.discountTypePercent));
      await settle(tester, 4);
      await tester.enterText(field, '12.5');
      await settle(tester, 6);
      expectNoOverflow(tester, 'over the limit $language');
      expect(
        tester.widget<Text>(limit).data,
        l10n.gateDiscountOver(formatBasisPoints(750, locale: language)),
      );
      await tester.ensureVisible(limit);
      await settle(tester, 4);
      expectOnScreen(tester, limit, 'over the limit $language');
      expectWholeText(tester, limit, 'over the limit $language');

      final save = find.descendant(
        of: find.byType(DiscountSheet),
        matching: find.widgetWithText(FilledButton, l10n.save),
      );
      await tester.ensureVisible(save);
      await settle(tester, 4);
      await tester.tap(save);
      await animated(tester);
      expectNoOverflow(tester, 'ask a manager $language');
      expect(overrideDialog, findsOneWidget);
      final detail = find.byKey(const ValueKey('manager-override-detail'));
      expect(
        tester.widget<Text>(detail).data,
        l10n.gateDiscountDetail(formatBasisPoints(1250, locale: language)),
      );
      expectWholeText(tester, detail, 'detail $language');
      for (final key in [
        'manager-override-message',
        'manager-override-detail',
        'manager-override-cancel',
        'manager-override-allow',
      ]) {
        final part = find.byKey(ValueKey(key));
        await tester.ensureVisible(part);
        await settle(tester, 2);
        expectOnScreen(tester, part, '$key $language');
      }
      expectNoOverflow(tester, 'ask a manager, scrolled $language');
    });

    permTest('no discount permission: the sheet\'s line fits — $language',
        (tester) async {
      final l10n = lookupAppLocalizations(Locale(language));
      await tester.runAsync(() async {
        final now = DateTime.now().millisecondsSinceEpoch;
        await shop.database.db.insert('products', {
          'name': 'Tea',
          'name_norm': 'tea',
          'kind': 'GOODS',
          'price_minor': 125000,
          'currency_code': 'SYP',
          'is_favorite': 1,
          'is_active': 1,
          'created_at': now,
          'updated_at': now,
        });
      });
      await pumpAs(
        tester,
        shop.database,
        const SaleScreen(),
        userId: shop.cashier.id,
        locale: language,
        size: phone,
        textScale: 1.3,
        realTheme: true,
      );
      await tester.tap(find.text('Tea'));
      await animated(tester);
      await tester.tap(find.widgetWithText(FilledButton, l10n.addToCart));
      await animated(tester);
      await tester.tap(find.text(l10n.discountTitle));
      await animated(tester);
      final limit = find.byKey(const ValueKey('discount-limit'));
      expect(tester.widget<Text>(limit).data, l10n.gateDiscountNeedsManager);
      expectWholeText(tester, limit, 'needs a manager $language');
      expectNoOverflow(tester, 'needs a manager $language');
    });
  }
}
