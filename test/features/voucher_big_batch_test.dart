import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/utils/voucher_format.dart';
import 'package:souqi/core/vouchers/code_import.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/vouchers/code_widgets.dart';
import 'package:souqi/features/vouchers/expired_codes_screen.dart';
import 'package:souqi/features/vouchers/product_stock_screen.dart';
import 'package:souqi/features/vouchers/voucher_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'hub_only_test_kit.dart';

/// THE LISTS OF CARD CODES BEYOND 500, ON SCREEN (app 1.4.5), on a real
/// database and a phone-sized window: the codes of a batch of 1,250, the
/// expired codes of a product that has 780 of them, the codes of an invoice
/// that sold 250.
///
/// What is checked: the numbers at the head are of ALL the codes; the list
/// reads a page and no more until it is scrolled; the last code can be
/// reached; a change made deep in the list leaves the list where it was;
/// and nothing but masks is ever on screen — on the main device and on a
/// counter.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    // A tap that lands on nothing must fail the test, not pass it vacuously.
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  const pin = '2580';
  const phone = Size(400, 800);

  late AppDatabase database;
  late InMemoryKeyStore keyStore;
  late VoucherRepository vouchers;
  late int cardId;

  setUp(() async {
    database = await openTestDb();
    keyStore = InMemoryKeyStore();
    vouchers = VoucherRepository(database.db, CodeCipher(keyStore));
    cardId = await insertProduct(
      database.db,
      name: 'Card 5000',
      kind: 'SERVICE',
      soldFromCodeStock: 1,
    );
  });

  tearDown(() async {
    DeviceGate.reset();
    await database.close();
  });

  String code(int i, {int from = 1000000000000000}) => '${from + i}';

  Future<int> load(
    WidgetTester tester,
    int count, {
    int from = 1000000000000000,
    int? productId,
    DateTime? lastDay,
  }) async {
    final report = await onDb(
      tester,
      () => vouchers.addBatch(
        productId: productId ?? cardId,
        parsed: parseCodeList(
          [for (var i = 0; i < count; i++) code(i, from: from)].join('\n'),
          columns: CodeColumns.codeOnly,
        ),
        expiryAt: lastDay == null ? null : expiryFromDate(lastDay),
      ),
    );
    expect(report.added, count);
    return report.batchId!;
  }

  Future<List<Map<String, Object?>>> codeRows(
    WidgetTester tester, {
    String? where,
    List<Object?>? args,
  }) =>
      onDb(
        tester,
        () => database.db.query(
          'voucher_codes',
          where: where,
          whereArgs: args,
          orderBy: 'id',
        ),
      );

  Future<void> setPin(WidgetTester tester) => onDb(tester, () async {
        await PinRepository(SettingsRepository(database.db)).set(pin);
        return true;
      });

  /// Waits on something that takes real time (hashing the PIN, decrypting
  /// the pages of a long list).
  Future<void> until(
    WidgetTester tester,
    bool Function() done, {
    required String what,
  }) async {
    for (var i = 0; i < 1500 && !done(); i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(done(), isTrue, reason: 'timed out waiting for $what');
    await settle(tester, 3);
  }

  Future<void> enterPin(WidgetTester tester) async {
    final dialog = key('pin-entry-dialog');
    expect(dialog, findsOneWidget);
    await tester.enterText(key('pin-entry-field'), pin);
    await tester.tap(key('pin-entry-ok'));
    await until(tester, () => dialog.evaluate().isEmpty, what: 'the PIN');
    await animated(tester);
  }

  String textOf(WidgetTester tester, String name) =>
      tester.widget<Text>(key(name)).data!;

  /// Every piece of text that is built, in one string.
  String allText(WidgetTester tester) => [
        for (final widget in tester.widgetList<Text>(
          find.byType(Text, skipOffstage: false),
        ))
          widget.data ?? widget.textSpan?.toPlainText() ?? '',
      ].join('|');

  /// No code of the series is on screen in the clear: fifteen digits in a
  /// row (or in groups of four) are nowhere.
  void expectOnlyMasks(WidgetTester tester) {
    final text = allText(tester);
    expect(RegExp(r'\d{12}').hasMatch(text), isFalse, reason: text);
    expect(RegExp(r'\d{4} \d{4} \d{4}').hasMatch(text), isFalse, reason: text);
  }

  ScrollPosition positionOf(WidgetTester tester, String list) => tester
      .state<ScrollableState>(
        find
            .descendant(of: key(list), matching: find.byType(Scrollable))
            .first,
      )
      .position;

  CodeList listOf(ProviderContainer container, int batch) =>
      container.read(batchCodesProvider(batch)).value!;

  /// The screen of [batch] on a device that is [device], once its head and
  /// its first page are there.
  Future<ProviderContainer> openBatch(
    WidgetTester tester,
    As device,
    int batch, {
    SecretKeyStore? keys,
  }) async {
    final container = await pumpAs(
      tester,
      database,
      device,
      BatchCodesScreen(batchId: batch, productName: 'Card 5000'),
      size: phone,
      keyStore: keys ?? keyStore,
    );
    await until(
      tester,
      () =>
          key('batch-codes-total').evaluate().isNotEmpty &&
          key('batch-codes').evaluate().isNotEmpty,
      what: 'the head and the first page',
    );
    return container;
  }

  /// Scrolls the list of a batch down the way a thumb does — to its end,
  /// again, and again while another page comes. How many codes the list
  /// held each time it had grown.
  Future<List<int>> scrollToTheEnd(
    WidgetTester tester,
    ProviderContainer container,
    int batch,
  ) async {
    final sizes = <int>[listOf(container, batch).codes.length];
    for (var i = 0; i < 1500; i++) {
      final position = positionOf(tester, 'batch-codes');
      position.jumpTo(position.maxScrollExtent);
      await settle(tester, 2);
      final list = listOf(container, batch);
      if (list.codes.length != sizes.last) sizes.add(list.codes.length);
      if (list.hasMore || list.loadingMore) continue;
      if (position.pixels >= position.maxScrollExtent) return sizes;
    }
    fail('the end of the list was never reached: $sizes');
  }

  group('the codes of a batch of 1,250', () {
    hubOnlyTest('the head counts all of them; the list reads one page, then '
        'more as it is scrolled, to the last code — masked', (tester) async {
      final batch = await load(tester, 1250);
      final container = await openBatch(tester, As.standalone, batch);

      expect(textOf(tester, 'batch-codes-total'), '1,250 cards');
      expect(textOf(tester, 'batch-codes-counts'), 'Available 1,250 · Sold 0');

      // One page was read — not the batch.
      var list = listOf(container, batch);
      expect(list.codes, hasLength(VoucherRepository.pageSize));
      expect(list.hasMore, isTrue);
      expect(find.text('•••• •••• 0000'), findsOneWidget);
      expect(find.text('•••• •••• 1249'), findsNothing);
      expectOnlyMasks(tester);

      // Page after page, each asked for when the scroll got to it.
      expect(
        await scrollToTheEnd(tester, container, batch),
        [for (var n = 100; n <= 1200; n += 100) n, 1250],
      );

      list = listOf(container, batch);
      expect(list.codes, hasLength(1250));
      expect(list.hasMore, isFalse);
      expect({for (final c in list.codes) c.id}, hasLength(1250));
      // The last code of the batch is on screen, and the row that asked
      // for more is gone.
      expect(find.text('•••• •••• 1249'), findsOneWidget);
      expect(key('batch-codes-more'), findsNothing);
      expectOnlyMasks(tester);
      // What the list holds of a code is its mask.
      expect(
        [for (final c in list.codes) c.masked],
        [for (var i = 0; i < 1250; i++) maskCode(code(i))],
      );
    });

    hubOnlyTest('a code voided at the far end of the list: the list stays '
        'where it was, and the head counts again', (tester) async {
      final batch = await load(tester, 1250);
      await setPin(tester);
      final last = (await codeRows(tester)).last['id']! as int;
      final container = await openBatch(tester, As.standalone, batch);
      await scrollToTheEnd(tester, container, batch);
      final before = positionOf(tester, 'batch-codes').pixels;
      expect(before, greaterThan(50000));

      // Through the row's own menu: a reason, the PIN.
      await tester.tap(key('code-menu-$last'));
      await animated(tester);
      await tester.tap(key('code-action-void'));
      await animated(tester);
      await tester.enterText(key('reason-field'), 'scratched');
      await tester.tap(key('reason-confirm'));
      await animated(tester);
      await enterPin(tester);
      await until(
        tester,
        () => find.text('Code voided').evaluate().isNotEmpty,
        what: '"Code voided"',
      );
      await until(
        tester,
        () =>
            !container.read(batchCodesProvider(batch)).isLoading &&
            listOf(container, batch).codes.last.status == VoucherStatus.voided,
        what: 'the list read again',
      );

      expect(
        (await codeRows(tester, where: 'id = ?', args: [last])).single['status'],
        'VOID',
      );
      // Read again as far as it had got: all 1,250, the voided row still
      // under the finger.
      final list = listOf(container, batch);
      expect(list.codes, hasLength(1250));
      expect(list.hasMore, isFalse);
      expect(key('code-$last'), findsOneWidget);
      expect(find.textContaining('Reason: scratched'), findsOneWidget);
      expect(
        positionOf(tester, 'batch-codes').pixels,
        closeTo(before, 200),
        reason: 'the list did not jump',
      );

      // Back at the top: the head counted the whole batch again.
      positionOf(tester, 'batch-codes').jumpTo(0);
      await until(
        tester,
        () => key('batch-codes-counts').evaluate().isNotEmpty,
        what: 'the head',
      );
      expect(textOf(tester, 'batch-codes-total'), '1,250 cards');
      expect(
        textOf(tester, 'batch-codes-counts'),
        'Available 1,249 · Sold 0 · Void 1',
      );
      expectOnlyMasks(tester);
    });

    hubOnlyTest('on a counter: the same 1,250 rows to the last one, the '
        'codes it cannot read fully masked, nothing to change',
        (tester) async {
      final batch = await load(tester, 1250);
      final last = (await codeRows(tester)).last['id']! as int;
      await onDb(
        tester,
        () => database.db.update('local_state', {'role': 'C', 'device_no': 2}),
      );
      final container = await openBatch(
        tester,
        As.client,
        batch,
        // The counter's own key: the main device's ciphertext means nothing
        // to it.
        keys: InMemoryKeyStore(),
      );

      expect(textOf(tester, 'batch-codes-total'), '1,250 cards');
      expect(textOf(tester, 'batch-codes-counts'), 'Available 1,250 · Sold 0');
      expect(listOf(container, batch).codes, hasLength(100));

      await scrollToTheEnd(tester, container, batch);
      final list = listOf(container, batch);
      expect(list.codes, hasLength(1250));
      expect({for (final c in list.codes) c.masked}, {codeFullyMasked});
      expect(key('code-$last'), findsOneWidget);
      expect(find.text(codeFullyMasked), findsWidgets);
      expectOnlyMasks(tester);

      // Its menu: nothing to show, nothing it may change.
      await tester.tap(key('code-menu-$last'));
      await animated(tester);
      final entries = menuEntries(tester);
      expect(entries, isNotEmpty);
      expect(entries.values, everyElement(isFalse));
    });
  });

  group('the expired codes of a product that has 780 of them', () {
    late int otherId;

    Future<void> seed(WidgetTester tester) async {
      final today = DateTime.now();
      otherId = await onDb(
        tester,
        () => insertProduct(
          database.db,
          name: 'Card 1000',
          kind: 'SERVICE',
          soldFromCodeStock: 1,
        ),
      );
      await load(tester, 380, lastDay: today.subtract(const Duration(days: 9)));
      await load(
        tester,
        400,
        from: 2000000000000000,
        lastDay: today.subtract(const Duration(days: 2)),
      );
      // Still good.
      await load(tester, 20, from: 3000000000000000);
      await load(
        tester,
        5,
        from: 4000000000000000,
        productId: otherId,
        lastDay: today.subtract(const Duration(days: 30)),
      );
    }

    hubOnlyTest('the count is of all of them; "Show more" reads the next '
        'hundred; "Void expired" says 780 and voids 780', (tester) async {
      await seed(tester);
      await setPin(tester);
      final container = await pumpAs(
        tester,
        database,
        As.standalone,
        const ExpiredCodesScreen(),
        size: phone,
        keyStore: keyStore,
      );

      CodeList? read() => container.read(expiredCodesProvider(cardId)).value;
      await until(
        tester,
        () =>
            key('expired-list').evaluate().isNotEmpty &&
            read()?.codes.length == 100,
        what: 'the list and the first hundred',
      );

      // The product whose codes expired longest ago comes first.
      expect(textOf(tester, 'expired-count-$otherId'), '5 cards');
      final position = positionOf(tester, 'expired-list');
      Future<void> toTheEnd() async {
        for (var i = 0; i < 4; i++) {
          position.jumpTo(position.maxScrollExtent);
          await settle(tester, 4);
        }
      }

      await toTheEnd();
      expect(read()!.codes, hasLength(100));
      expect(read()!.hasMore, isTrue);

      await tester.tap(key('expired-more-$cardId'));
      await until(
        tester,
        () => read()!.codes.length == 200 && !read()!.loadingMore,
        what: 'the second hundred',
      );
      expect({for (final c in read()!.codes) c.id}, hasLength(200));
      expectOnlyMasks(tester);

      // The head of the card: all 780, whatever was read.
      position.jumpTo(0);
      await settle(tester);
      await reach(tester, key('expired-count-$cardId'));
      expect(textOf(tester, 'expired-count-$cardId'), '780 cards');

      await toTheEnd();
      await tester.tap(key('expired-void-$cardId'));
      await animated(tester);
      expect(
        find.text('780 expired codes of "Card 5000" will be voided.'),
        findsOneWidget,
      );
      await tester.enterText(key('reason-field'), 'written off');
      await tester.tap(key('reason-confirm'));
      await animated(tester);
      await enterPin(tester);
      await until(
        tester,
        () => find.text('780 codes voided').evaluate().isNotEmpty,
        what: '"780 codes voided"',
      );

      final rows = await codeRows(
        tester,
        where: 'product_id = ?',
        args: [cardId],
      );
      expect(rows.where((row) => row['status'] == 'VOID'), hasLength(780));
      expect(rows.where((row) => row['status'] == 'AVAILABLE'), hasLength(20));
      // The other product's are still there; this one's card is gone.
      await until(
        tester,
        () => key('expired-product-$cardId').evaluate().isEmpty,
        what: 'the product leaving the list',
      );
      expect(key('expired-product-$cardId'), findsNothing);
      expect(key('expired-product-$otherId'), findsOneWidget);
    });
  });

  group('the codes of an invoice that sold 250 cards', () {
    hubOnlyTest('a hundred are shown, "Show more" adds a hundred, down to '
        'the last', (tester) async {
      final batch = await load(tester, 300);
      final invoiceId = await onDb(tester, () async {
        final id = await insertInvoice(database.db, invoiceNo: 1);
        await database.db.rawUpdate(
          "UPDATE voucher_codes SET status = 'SOLD', sold_at = 1, "
          'invoice_id = ?, sold_invoice_no = 1 WHERE id IN (SELECT id FROM '
          'voucher_codes WHERE batch_id = ? ORDER BY id LIMIT 250)',
          [id, batch],
        );
        return id;
      });
      await pumpAs(
        tester,
        database,
        As.standalone,
        Scaffold(
          body: SingleChildScrollView(
            key: const ValueKey('page'),
            child: InvoiceCodesSection(invoiceId: invoiceId),
          ),
        ),
        size: phone,
        keyStore: keyStore,
      );

      int tiles() => find
          .byWidgetPredicate(
            (widget) => widget is CodeTile,
            skipOffstage: false,
          )
          .evaluate()
          .length;
      await until(
        tester,
        () => key('invoice-codes').evaluate().isNotEmpty,
        what: 'the codes of the invoice',
      );
      final more = key('invoice-codes-more');
      final position = positionOf(tester, 'page');
      Future<void> showMore() async {
        position.jumpTo(position.maxScrollExtent);
        await settle(tester, 4);
        await tester.tap(more);
        await settle(tester, 4);
      }

      expect(tiles(), 100);
      await showMore();
      expect(tiles(), 200);
      await showMore();
      expect(tiles(), 250);
      expect(more, findsNothing);
      position.jumpTo(position.maxScrollExtent);
      await settle(tester, 4);
      expect(find.text('•••• •••• 0249'), findsOneWidget);
      expectOnlyMasks(tester);
    });
  });
}
