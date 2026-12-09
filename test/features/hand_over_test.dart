import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/vouchers/code_import.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/security/audit_log_screen.dart';
import 'package:souqi/features/sync/review_list_screen.dart';
import 'package:souqi/features/vouchers/card_stock_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'sync_test_kit.dart';
import 'turkish_test_kit.dart' show loadAppFonts;

/// WHAT APP 1.4.3 ADDS FOR PRODUCTS AND CARDS, AS THE SCREENS SHOW IT:
/// - "Hand it cards…" on the main device's card stock → "Cards on each
///   device" → a device's menu (`CodeLeases.handOver`): which card, how
///   many, the PIN, and what really changed hands;
/// - "Bring it back" on the review list's line "sold after it was deleted"
///   (`ProductRevival.bringBack`);
/// - what the audit log says of both;
/// - all of it on the smallest phone, in three languages.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  late AppDatabase database;

  setUp(() async {
    database = await openTestDb();
  });

  tearDown(() async {
    FeatureGate.reset();
    DeviceGate.reset();
    await database.close();
  });

  final en = syncTexts('en');
  Database db() => database.db;
  const pin = '2468';

  /// This phone is the main device of a shop with [name] (device 1). Cards
  /// stay on the main device ([blocks] false): what a device holds below
  /// was handed to it by hand.
  Future<void> shop(
    WidgetTester tester, {
    String name = 'Counter 2',
    bool blocks = false,
    bool withPin = true,
  }) =>
      onDb(tester, () async {
        await makeHub(database);
        await admit(database, pairRequest(name: name));
        DeviceGate.apply(await SyncRepository(db()).identity());
        final settings = SettingsRepository(db());
        if (!blocks) await settings.setInt(SettingsKeys.codeLeaseSize, 0);
        if (withPin) await PinRepository(settings).set(pin);
        return true;
      });

  /// A card product with [count] codes on the main device. Its id.
  Future<int> cards(WidgetTester tester, int count, {String name = 'Top-up 5'}) =>
      onDb(tester, () async {
        final id = await insertProduct(
          db(),
          name: name,
          kind: 'SERVICE',
          soldFromCodeStock: 1,
        );
        final report =
            await VoucherRepository(db(), CodeCipher(InMemoryKeyStore()))
                .addBatch(
          productId: id,
          parsed: parseCodeList(
            [for (var i = 0; i < count; i++) 'C$id-CODE-${1000 + i}'].join('\n'),
            columns: CodeColumns.codeOnly,
          ),
        );
        expect(report.added, count);
        return id;
      });

  Future<void> tap(WidgetTester tester, String key) async {
    await reach(tester, syncKey(key));
    await tester.tap(syncKey(key));
    await animated(tester);
  }

  String textOf(WidgetTester tester, String key) =>
      tester.widget<Text>(syncKey(key)).data!;

  Future<List<Map<String, Object?>>> audit(
    WidgetTester tester,
    AuditAction action,
  ) =>
      onDb(
        tester,
        () => db().query('audit_log', where: 'action = ?', whereArgs: [action.db]),
      );

  /// Opens "Hand it cards…" for device 1 and waits for what the main
  /// device has.
  Future<void> openHandOver(WidgetTester tester) async {
    await tap(tester, 'lease-menu-1');
    await tap(tester, 'lease-hand-over');
    await until(
      tester,
      () => syncShown('hand-count') || syncShown('hand-none'),
      what: 'what the main device has',
    );
    expect(syncKey('lease-hand-dialog'), findsOneWidget);
  }

  Future<void> enterPin(WidgetTester tester) async {
    expect(syncKey('pin-entry-dialog'), findsOneWidget);
    await tester.enterText(syncKey('pin-entry-field'), pin);
    await tester.tap(syncKey('pin-entry-ok'));
    // Checking a PIN is slow on purpose.
    await until(
      tester,
      () => !syncShown('pin-entry-dialog'),
      what: 'the PIN to be checked',
    );
    await animated(tester);
  }

  group('"Hand it cards…" (main device, card stock)', () {
    testWidgets('which card and how many — never more than the main device '
        'has; after the PIN the cards are that device\'s, and the screen '
        'and the audit log say so', (tester) async {
      await shop(tester);
      final product = await cards(tester, 30);
      await pumpSync(tester, database, const CardStockScreen());
      expect(textOf(tester, 'lease-counts-1'), en.leaseCounts('0', '0', '0'));

      await openHandOver(tester);
      expect(find.text(en.prodHandTitle('Counter 2')), findsOneWidget);
      expect(textOf(tester, 'hand-product-name'), 'Top-up 5');
      expect(textOf(tester, 'hand-has'), en.prodHandHas('30'));
      expect(find.text(en.prodHandHint), findsOneWidget);
      expect(syncKey('hand-held'), findsNothing);

      // Nothing typed; more than there is: said in the dialog, which stays.
      await tap(tester, 'hand-confirm');
      expect(find.text(en.prodHandEnterNumber), findsOneWidget);
      await tester.enterText(syncKey('hand-count'), '31');
      await tap(tester, 'hand-confirm');
      expect(find.text(en.prodHandTooMany('30')), findsOneWidget);
      expect(await onDb(tester, () => CodeLeases.heldBy(db(), 1)), 0);

      // Twelve, typed on an Arabic keyboard.
      await tester.enterText(syncKey('hand-count'), '١٢');
      await tap(tester, 'hand-confirm');
      expect(syncKey('lease-hand-dialog'), findsNothing);
      // Not before the PIN.
      expect(await onDb(tester, () => CodeLeases.heldBy(db(), 1)), 0);
      await enterPin(tester);

      expect(await onDb(tester, () => CodeLeases.heldBy(db(), 1)), 12);
      expect(await onDb(tester, () => CodeLeases.heldBy(db(), 0)), 18);
      expect(
        find.text(en.prodHandDone(12, '12', 'Counter 2')),
        findsOneWidget,
      );
      expect(textOf(tester, 'lease-counts-1'), en.leaseCounts('12', '0', '12'));
      final line = (await audit(tester, AuditAction.codeLeaseHand)).single;
      expect(line['product_id'], product);
      expect(line['details'], contains('"count":12'));
      expect(line['details'], contains('"device_name":"Counter 2"'));

      // And the audit log reads it.
      expect(auditActionLabel(en, line['action']! as String), en.prodAuditHand);
    });

    testWidgets('walking away from the PIN hands nothing over',
        (tester) async {
      await shop(tester);
      await cards(tester, 30);
      await pumpSync(tester, database, const CardStockScreen());
      await openHandOver(tester);
      await tester.enterText(syncKey('hand-count'), '5');
      await tap(tester, 'hand-confirm');
      expect(syncKey('pin-entry-dialog'), findsOneWidget);
      await tester.tap(find.text(en.cancel).last);
      await animated(tester);
      expect(await onDb(tester, () => CodeLeases.heldBy(db(), 1)), 0);
      expect(await audit(tester, AuditAction.codeLeaseHand), isEmpty);

      // "Cancel" in the dialog itself: nothing either, and no PIN asked.
      await openHandOver(tester);
      await tap(tester, 'hand-cancel');
      expect(syncKey('lease-hand-dialog'), findsNothing);
      expect(syncKey('pin-entry-dialog'), findsNothing);
    });

    testWidgets('several cards: the one chosen is handed over — and a '
        'device whose cards were taken back is told that this gives it '
        'cards again', (tester) async {
      await shop(tester);
      await cards(tester, 8, name: 'Alpha 1000');
      final beta = await cards(tester, 20, name: 'Beta 5000');
      await onDb(tester, () async {
        await CodeLeases(db()).setHold(1, on: true);
        return true;
      });
      await pumpSync(tester, database, const CardStockScreen());
      expect(syncKey('lease-held-1'), findsOneWidget);

      await openHandOver(tester);
      expect(syncKey('hand-held'), findsOneWidget);
      // The first by name is offered.
      expect(textOf(tester, 'hand-has'), en.prodHandHas('8'));
      await tester.tap(syncKey('hand-product'));
      await animated(tester);
      await tester.tap(find.text('Beta 5000').last);
      await animated(tester);
      expect(textOf(tester, 'hand-has'), en.prodHandHas('20'));
      await tester.enterText(syncKey('hand-count'), '20');
      await tap(tester, 'hand-confirm');
      await enterPin(tester);

      final held = await onDb(
        tester,
        () => db().rawQuery(
          'SELECT product_id, COUNT(*) AS n FROM voucher_codes '
          "WHERE reserved_device_id = '1' GROUP BY product_id",
        ),
      );
      expect(held.single['product_id'], beta);
      expect(held.single['n'], 20);
      expect(await onDb(tester, () => CodeLeases.isHeld(db(), 1)), isFalse);
      expect(syncKey('lease-held-1'), findsNothing);
      final line = (await audit(tester, AuditAction.codeLeaseHand)).single;
      expect(line['details'], contains('"again":1'));
    });

    testWidgets('the main device has no cards: it says so, and there is '
        'nothing to confirm', (tester) async {
      await shop(tester, blocks: true);
      await cards(tester, 2);
      // Both went out with the device's block… and one is sold out here.
      await onDb(tester, () async {
        await db().update('voucher_codes', {'reserved_device_id': '1'});
        return true;
      });
      await pumpSync(tester, database, const CardStockScreen());
      await openHandOver(tester);
      expect(find.text(en.prodHandNone), findsOneWidget);
      expect(syncKey('hand-confirm'), findsNothing);
      await tap(tester, 'hand-cancel');
      expect(syncKey('lease-hand-dialog'), findsNothing);
    });

    testWidgets('a shop without a PIN is asked to choose one first — as '
        'for every card action', (tester) async {
      await shop(tester, withPin: false);
      await cards(tester, 10);
      await pumpSync(tester, database, const CardStockScreen());
      await openHandOver(tester);
      await tester.enterText(syncKey('hand-count'), '3');
      await tap(tester, 'hand-confirm');
      expect(syncKey('pin-set-dialog'), findsOneWidget);
      expect(await onDb(tester, () => CodeLeases.heldBy(db(), 1)), 0);
    });
  });

  group('"Bring it back" (main device, review list)', () {
    /// «Tea» (barcode 6281000000017) was deleted here; Counter 2 sold it
    /// meanwhile: the line as the merge leaves it, on the list. The id of
    /// the review item.
    Future<int> soldDeleted(WidgetTester tester, {String name = 'Tea'}) =>
        onDb(tester, () async {
          final products = ProductRepository(db());
          final tea = await products.insert(
            Product(
              name: name,
              barcode: '6281000000017',
              kind: ProductKind.goods,
              priceMinor: 1500,
              currencyCode: 'SYP',
            ),
          );
          final uuid = SyncSchema.uuidText(
            (await db().query('products', where: 'id = ?', whereArgs: [tea]))
                .single['uuid'],
          );
          expect(await products.delete(tea), ProductDeleteResult.deleted);
          final invoice = await insertInvoice(db(), invoiceNo: 1);
          final item = await insertInvoiceItem(
            db(),
            invoiceId: invoice,
            name: name,
            unitPriceMinor: 1500,
          );
          final row = SyncSchema.uuidText(
            (await db()
                    .query('invoice_items', where: 'id = ?', whereArgs: [item]))
                .single['uuid'],
          );
          final id = await AuditRepository(db()).log(
            AuditAction.syncSoldDeleted,
            entityType: 'sync',
            details: {
              'table': 'invoice_items',
              'row': row,
              'device': 1,
              'device_name': 'Counter 2',
              'names': name,
              'product': uuid,
              'barcode': '6281000000017',
              'name': name,
            },
          );
          await ReviewList.open(db(), id);
          return id;
        });

    testWidgets('one tap: the product is in the catalog again as it was, '
        'the sale is linked to it, the line leaves the list', (tester) async {
      await shop(tester);
      final id = await soldDeleted(tester);
      await pumpSync(tester, database, const ReviewListScreen());
      expect(find.text(en.reviewSoldDeletedTitle('Tea')), findsOneWidget);
      expect(find.text(en.prodSoldDeletedText), findsOneWidget);
      expect(
        find.descendant(
          of: syncKey('review-restore-$id'),
          matching: find.text(en.prodBringBackName('Tea')),
        ),
        findsOneWidget,
      );

      await tap(tester, 'review-restore-$id');
      final product = (await onDb(tester, () => db().query('products'))).single;
      expect(product['name'], 'Tea');
      expect(product['barcode'], '6281000000017');
      expect(product['price_minor'], 1500);
      expect(product['is_active'], 1);
      final item =
          (await onDb(tester, () => db().query('invoice_items'))).single;
      expect(item['product_id'], product['id']);
      expect(syncKey('review-item-$id'), findsNothing);
      expect(find.text(en.prodBroughtBackSnack('Tea')), findsOneWidget);
      final said = (await audit(tester, AuditAction.productRelinked)).single;
      expect(said['product_id'], product['id']);
      expect(said['details'], contains('"made":1'));
      expect(
        auditActionLabel(en, said['action']! as String),
        en.prodAuditRelinked,
      );
    });

    testWidgets('"Keep" still only takes the line off the list',
        (tester) async {
      await shop(tester);
      final id = await soldDeleted(tester);
      await pumpSync(tester, database, const ReviewListScreen());
      await tap(tester, 'review-keep-$id');
      expect(syncKey('review-item-$id'), findsNothing);
      expect(await onDb(tester, () => db().query('products')), isEmpty);
    });

    testWidgets('the product was made again meanwhile: the list no longer '
        'asks', (tester) async {
      await shop(tester);
      final id = await soldDeleted(tester);
      await onDb(
        tester,
        () => ProductRepository(db()).insert(
          const Product(
            name: 'Green tea',
            barcode: '6281000000017',
            kind: ProductKind.goods,
            priceMinor: 1700,
            currencyCode: 'SYP',
          ),
        ),
      );
      await pumpSync(tester, database, const ReviewListScreen());
      expect(syncKey('review-item-$id'), findsNothing);
      expect(syncKey('review-empty'), findsOneWidget);
      final item =
          (await onDb(tester, () => db().query('invoice_items'))).single;
      expect(item['product_id'], isNotNull);
    });
  });

  group('fits the smallest phone', () {
    const phone = Size(360, 640);
    const long = 'الكاشير الثاني عند الباب الخلفي للمحل';
    const longCard = 'بطاقة شحن خمسة آلاف ليرة سورية للخطوط المسبقة الدفع';

    for (final locale in ['ar', 'en', 'tr']) {
      testWidgets('"Hand it cards…" with the keyboard open, its messages, '
          'and the line "Bring it back" — 360×640 at font 1.3 ($locale)',
          (tester) async {
        final l10n = syncTexts(locale);
        await shop(tester, name: long);
        await cards(tester, 1200, name: longCard);
        await cards(tester, 7, name: 'Zeta — $longCard');
        await onDb(tester, () async {
          await CodeLeases(db()).setHold(1, on: true);
          return true;
        });

        Future<void> pump(Widget screen) async {
          await pumpSync(
            tester,
            database,
            screen,
            locale: locale,
            size: phone,
            textScale: 1.3,
            realTheme: true,
          );
          await settle(tester, 12);
          expect(tester.takeException(), isNull, reason: '$locale: first frame');
        }

        await pump(const CardStockScreen());
        await reach(tester, syncKey('lease-menu-1'));
        await tester.tap(syncKey('lease-menu-1'));
        await animated(tester);
        expect(tester.takeException(), isNull, reason: '$locale: the menu');
        expect(find.text(l10n.prodHandMenu), findsOneWidget);
        await tester.tap(syncKey('lease-hand-over'));
        await until(
          tester,
          () => syncShown('hand-count'),
          what: 'what the main device has',
        );
        await animated(tester);
        expect(tester.takeException(), isNull, reason: '$locale: the dialog');
        expect(find.text(l10n.prodHandTitle(long)), findsOneWidget);
        expect(syncKey('hand-held'), findsOneWidget);

        // The keyboard is up, and the longest message is shown.
        tester.view.viewInsets = const FakeViewPadding(bottom: 560);
        addTearDown(tester.view.resetViewInsets);
        await tester.enterText(syncKey('hand-count'), '999999');
        await tester.tap(syncKey('hand-confirm'));
        await animated(tester);
        expect(tester.takeException(), isNull, reason: '$locale: too many');
        expect(syncKey('lease-hand-dialog'), findsOneWidget);
        tester.view.resetViewInsets();
        await animated(tester);
        expect(tester.takeException(), isNull, reason: '$locale: keyboard off');

        // The other card, by its long name.
        await tester.tap(syncKey('hand-product'));
        await animated(tester);
        expect(tester.takeException(), isNull, reason: '$locale: the cards');
        await tester.tap(find.text('Zeta — $longCard').last);
        await animated(tester);
        expect(tester.takeException(), isNull, reason: '$locale: chosen');
        await tester.tap(syncKey('hand-cancel'));
        await animated(tester);

        // The messages a hand-over ends with, on the page below.
        final messenger = ScaffoldMessenger.of(
          tester.element(find.byType(CardStockScreen)),
        );
        for (final message in [
          l10n.prodHandDone(123456, '123,456', long),
          l10n.prodHandShort(long, '123,456', '999,999'),
          l10n.prodHandNothing,
        ]) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(message)));
          await animated(tester);
          expect(tester.takeException(), isNull, reason: '$locale: $message');
        }

        // The review list's line, and what the audit log says.
        final item = await onDb(tester, () async {
          final id = await AuditRepository(db()).log(
            AuditAction.syncSoldDeleted,
            entityType: 'sync',
            details: {
              'table': 'invoice_items',
              'row': '00112233445566778899aabbccddeeff',
              'device': 1,
              'device_name': long,
              'names': longCard,
              'product': 'ffeeddccbbaa99887766554433221100',
              'barcode': '6281000000017',
              'name': longCard,
            },
          );
          await ReviewList.open(db(), id);
          final audit = AuditRepository(db());
          await audit.log(
            AuditAction.codeLeaseHand,
            productName: longCard,
            entityType: 'device',
            details: {
              'device': 1,
              'device_name': long,
              'count': 123456,
              'asked': 999999,
              'again': 1,
              'approved_by': long,
            },
          );
          await audit.log(
            AuditAction.productRelinked,
            productName: longCard,
            entityType: 'product',
            details: {
              'device': 1,
              'device_name': long,
              'lines': 123456,
              'was_name': long,
              'made': 1,
              'on_sale_again': 1,
              'twin': 'ffeeddccbbaa99887766554433221100',
              'barcode': '6281000000017',
              'approved_by': long,
            },
          );
          return id;
        });
        await pump(const ReviewListScreen());
        expect(syncKey('review-restore-$item'), findsOneWidget);
        expect(find.text(l10n.prodBringBackName(longCard)), findsOneWidget);
        expect(find.text(l10n.prodSoldDeletedText), findsOneWidget);

        await pump(const AuditLogScreen());
        await settle(tester, 12);
        expect(tester.takeException(), isNull, reason: '$locale: audit log');
        expect(find.text(l10n.prodAuditHand), findsOneWidget);
        expect(find.text(l10n.prodAuditRelinked), findsOneWidget);
      });
    }
  });
}
