import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/format/document_number.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/counter_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/features/archive/archive_screen.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/security/audit_log_screen.dart';
import 'package:souqi/features/settings/device_settings.dart';
import 'package:souqi/features/sync/sync_providers.dart';
import 'package:souqi/features/vouchers/code_lookup_screen.dart';
import 'package:souqi/features/vouchers/product_stock_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/correction_test_kit.dart';
import 'invoice_test_utils.dart';
import 'sync_test_kit.dart' show FakeClient;

/// "B-17", NEVER A BARE 17 — on the three screens of the 1.4.0 review: the
/// card-code list, the code lookup and the audit log (app 1.4.1).
///
/// Device B sells a card on its invoice B-2, takes goods back (return B-1)
/// and opens its shift (B-1). The same rows are then on the MAIN DEVICE
/// (which numbers under A and has an invoice 1 and 2 of its own) and on
/// ANOTHER CLIENT (C): each screen must say whose paper it is — the number
/// with the prefix of the device that MADE it, whoever is looking. A shop of
/// one device that never set a prefix sees its numbers exactly as before.
///
/// (The lookup of the prefix: test/data/document_prefix_repository_test.dart.
/// Every other screen and paper: series_number_display_test.dart and
/// number_prefix_render_test.dart. That no screen forgets:
/// test/core/format/document_prefix_guard_test.dart.)
void main() {
  setUpAll(sqfliteFfiInit);

  const span = deviceNumberSpan;
  const codeA = '1111222233334444';
  const codeB = '5555666677778888';

  final lri = String.fromCharCode(0x2066);
  final pdi = String.fromCharCode(0x2069);
  String pinned(String number) => '$lri$number$pdi';

  final en = lookupAppLocalizations(const Locale('en'));

  late TestShop shop;
  Database database() => shop.db;

  setUp(() async {
    shop = await TestShop.open();
    await SyncRepository(shop.db).ensureIdentity();
  });
  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    await shop.close();
  });

  /// From here on the database is device [deviceNo]'s, and the screens know
  /// it (`DeviceGate`).
  Future<void> becomeDevice(
    int deviceNo, {
    String prefix = '',
    String role = 'S',
  }) async {
    final db = database();
    await db.update(
      'local_state',
      {'device_no': deviceNo, 'role': role, 'ro_mask': 0},
      where: 'id = 1',
    );
    for (final name in const [
      CounterRepository.invoiceNo,
      CounterRepository.receiptNo,
      CounterRepository.returnNo,
      CounterRepository.shiftNo,
    ]) {
      final base = deviceNo * span;
      final updated = await db.update(
        'counters',
        {'value': base},
        where: 'name = ?',
        whereArgs: [name],
      );
      if (updated == 0) {
        await db.insert('counters', {'name': name, 'value': base});
      }
    }
    // `granted`: on a counter the prefix is the main device's to give
    // (1.4.2); here it has said yes.
    await SyncRepository(db).setNumberPrefix(prefix, granted: true);
    if (role == 'C') {
      await db.update(
        'local_state',
        {
          'ro_mask': SyncSchema.clientReadOnlyMask,
          'shop_id': Uint8List.fromList(List<int>.filled(16, 9)),
        },
        where: 'id = 1',
      );
    }
    DeviceGate.apply(await SyncRepository(db).identity());
  }

  /// What this device does in a morning: a sale on credit (its number 1), a
  /// card sold (2), half the sugar back (return 1), the card's invoice
  /// printed again, its shift (1).
  Future<({Invoice sale, Invoice cards, InvoiceReturn back})> morning() async {
    final sale =
        await shop.sell([shop.sugar(qty: 2000)], customer: true, paid: 0);
    await shop.loadCodes('$codeA\n$codeB');
    final cards = await shop.sell([shop.card()]);
    final back = await shop.corrections.saveReturn(ReturnDraft(
      invoiceId: sale.id!,
      method: RefundMethod.debt,
      lines: [
        ReturnLineRequest(
          invoiceItemId: sale.items.single.id!,
          qtyThousandths: 500,
        ),
      ],
    ));
    await shop.vouchers.logReprint(
      invoiceNo: cards.invoiceNo,
      codeCount: 1,
      output: 'print',
    );
    await ShiftRepository(database()).open();
    return (sale: sale, cards: cards, back: back);
  }

  Future<int> batchId() async =>
      (await database().query('voucher_batches', columns: ['id'])).first['id']!
          as int;

  Future<void> settle(WidgetTester tester, [int rounds = 14]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await tester.pump();
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 1500 && !done(); i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(done(), isTrue, reason: 'timed out waiting');
    await settle(tester, 3);
  }

  Future<T> db<T extends Object>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    final result = await tester.runAsync(action);
    if (result == null) throw StateError('runAsync returned no result');
    return result;
  }

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget home, {
    String locale = 'en',
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(shop.database),
          appLocaleProvider.overrideWith(() => AppLocaleNotifier(Locale(locale))),
          nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
          secretKeyStoreProvider.overrideWithValue(shop.keyStore),
          ...overrides,
        ],
        child: MaterialApp(
          locale: Locale(locale),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(),
          home: home,
        ),
      ),
    );
    await settle(tester);
  }

  /// Every piece of text on the screen.
  List<String> wordsOf(WidgetTester tester) => [
        for (final text in tester.widgetList<Text>(find.byType(Text)))
          text.data ?? text.textSpan!.toPlainText(),
      ];

  /// The screen says [phrase] somewhere.
  void expectSays(WidgetTester tester, String phrase) => expect(
        wordsOf(tester).any((word) => word.contains(phrase)),
        isTrue,
        reason: '"$phrase" in:\n${wordsOf(tester).join('\n')}',
      );

  /// Nowhere on the screen does "Invoice no." / "Return no." / "Receipt
  /// no." / "Shift" go straight into digits: every number has its prefix.
  void expectNoBareNumber(WidgetTester tester) {
    final bare = RegExp(r'(no\.|Shift) [0-9]');
    for (final word in wordsOf(tester)) {
      expect(bare.hasMatch(word), isFalse, reason: word);
      expect(word.replaceAll(',', ''), isNot(contains('100000000')),
          reason: 'the stored number: $word');
    }
  }

  Future<void> lookUp(WidgetTester tester, String code) async {
    await tester.enterText(find.byKey(const ValueKey('lookup-field')), code);
    await tester.tap(find.byKey(const ValueKey('lookup-search')));
    await until(
      tester,
      () => find.byKey(const ValueKey('lookup-status')).evaluate().isNotEmpty,
    );
  }

  /// The two who look at B's rows.
  final viewers = <({String name, int deviceNo, String prefix, String role})>[
    (name: 'the main device', deviceNo: 0, prefix: 'A', role: 'H'),
    (name: 'another client', deviceNo: 2, prefix: 'C', role: 'C'),
  ];

  for (final viewer in viewers) {
    group('what device B made, on ${viewer.name}', () {
      late ({Invoice sale, Invoice cards, InvoiceReturn back}) b;

      setUp(() async {
        await becomeDevice(1, prefix: 'B');
        b = await morning();
        expect(b.cards.invoiceNo, span + 2);
        await becomeDevice(
          viewer.deviceNo,
          prefix: viewer.prefix,
          role: viewer.role,
        );
      });

      testWidgets('the card-code list: "Invoice no. B-2"', (tester) async {
        final batch = await db(tester, batchId);
        await pumpScreen(
          tester,
          BatchCodesScreen(batchId: batch, productName: 'Card 5000'),
        );
        expect(find.byKey(const ValueKey('batch-codes')), findsOneWidget);
        expectSays(tester, en.invoiceNoLabel(pinned('B-2')));
        expectNoBareNumber(tester);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the code lookup: "Invoice no. B-2"', (tester) async {
        await pumpScreen(tester, const CodeLookupScreen());
        await lookUp(tester, codeA);
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('lookup-invoice-no')))
              .data,
          en.invoiceNoLabel(pinned('B-2')),
        );
        expectNoBareNumber(tester);

        // …and after the invoice itself was deleted from the archive.
        await db(tester, () async {
          await database().update('local_state', {'paused': 1});
          await database()
              .delete('invoices', where: 'id = ?', whereArgs: [b.cards.id]);
          await database().update('local_state', {'paused': 0});
          return true;
        });
        await lookUp(tester, codeB);
        await lookUp(tester, codeA);
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('lookup-invoice-no')))
              .data,
          en.invoiceNoLabel(pinned('B-2')),
        );
        expect(find.byKey(const ValueKey('lookup-open-invoice')), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the audit log: B-2 reprinted, return B-1 of invoice B-1, '
          'shift B-1 — beside its own', (tester) async {
        // The viewer's own invoice 1, printed again.
        final own = await db(tester, () async {
          final sale = await shop.sell([shop.tea()]);
          await shop.vouchers.logReprint(
            invoiceNo: sale.invoiceNo,
            codeCount: 0,
            output: 'print',
          );
          return sale;
        });
        expect(own.seriesNo, 1);
        expect(own.seriesPrefix, viewer.prefix);

        await pumpScreen(tester, const AuditLogScreen());
        expectSays(tester, en.invoiceNoLabel(pinned('B-2')));
        expectSays(tester, en.returnNoLabel(pinned('B-1')));
        expectSays(tester, en.invoiceNoLabel(pinned('B-1')));
        expectSays(tester, en.auditUserShiftNo(pinned('B-1')));
        // Its own 1 is not B's 1.
        expectSays(tester, en.invoiceNoLabel(pinned('${viewer.prefix}-1')));
        expectNoBareNumber(tester);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the archive: typed as it is shown, "b-1" finds B\'s invoice '
          '1 and not its own', (tester) async {
        final own = await db(tester, () => shop.sell([shop.tea()]));
        expect(own.seriesNo, 1);
        await pumpScreen(tester, const ArchiveScreen());
        final bRow = ValueKey('archive-invoice-${span + 1}');
        final ownRow = ValueKey('archive-invoice-${own.invoiceNo}');
        expect(find.byKey(bRow), findsOneWidget);
        expect(find.byKey(ownRow), findsOneWidget);

        // "Invoice no." in the search box's menu.
        await tester.tap(find.byKey(const ValueKey('archive-search-target')));
        await settle(tester, 28);
        final item = find.ancestor(
          of: find.text(en.archiveInvoiceNoHint),
          matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
        );
        await tester.ensureVisible(item);
        await settle(tester, 28);
        await tester.tap(item);
        await settle(tester, 28);
        const box = ValueKey('archive-search');
        // In a shop with several devices the box takes letters.
        expect(
          tester.widget<TextField>(find.byKey(box)).keyboardType,
          TextInputType.text,
        );

        for (final typed in ['b-1', 'B1', pinned('B-1')]) {
          await tester.enterText(find.byKey(box), typed);
          await settle(tester);
          expect(find.byKey(bRow), findsOneWidget, reason: typed);
          expect(find.byKey(ownRow), findsNothing, reason: typed);
        }
        // Its own, by its own prefix; the number alone finds both.
        await tester.enterText(find.byKey(box), '${viewer.prefix}-1');
        await settle(tester);
        expect(find.byKey(bRow), findsNothing);
        expect(find.byKey(ownRow), findsOneWidget);
        await tester.enterText(find.byKey(box), '1');
        await settle(tester);
        expect(find.byKey(bRow), findsOneWidget);
        expect(find.byKey(ownRow), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('in Arabic the number stays "B-2", left to right',
          (tester) async {
        await pumpScreen(tester, const AuditLogScreen(), locale: 'ar');
        final ar = lookupAppLocalizations(const Locale('ar'));
        final words = wordsOf(tester);
        expect(
          words.any((word) => word.contains('${lri}B-')),
          isTrue,
          reason: words.join('\n'),
        );
        // "رقم الفاتورة" is never followed by a bare number.
        final label = ar.invoiceNoLabel('#').split('#').first.trim();
        for (final word in words.where((w) => w.contains(label))) {
          expect(word, contains(lri), reason: word);
        }
        expect(tester.takeException(), isNull);
      });
    });
  }

  group('a shop of one device that never set a prefix', () {
    late ({Invoice sale, Invoice cards, InvoiceReturn back}) own;

    setUp(() async {
      own = await morning();
      expect(own.cards.invoiceNo, 2);
      expect(own.cards.seriesPrefix, isNull);
    });

    testWidgets('the card-code list, the lookup and the audit log say the '
        'number as it always was', (tester) async {
      final batch = await db(tester, batchId);
      await pumpScreen(
        tester,
        BatchCodesScreen(batchId: batch, productName: 'Card 5000'),
      );
      expectSays(tester, en.invoiceNoLabel('2'));
      expect(wordsOf(tester).join(), isNot(contains(lri)));

      await pumpScreen(tester, const CodeLookupScreen());
      await lookUp(tester, codeA);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('lookup-invoice-no')))
            .data,
        en.invoiceNoLabel('2'),
      );

      await pumpScreen(tester, const AuditLogScreen());
      expectSays(tester, en.invoiceNoLabel('2'));
      expectSays(tester, en.returnNoLabel('1'));
      expectSays(tester, en.auditUserShiftNo('1'));
      expect(tester.takeException(), isNull);
    });
  });

  group('Settings → This device', () {
    testWidgets('a device other than the shop\'s first sees how its numbers '
        'read without a prefix: "D2-123"', (tester) async {
      await db(tester, () async {
        await becomeDevice(2, role: 'C');
        return true;
      });
      // (1.4.2) A counter changes its prefix only with the main device at
      // the other end: it is connected here.
      await pumpScreen(
        tester,
        const DeviceScreen(),
        overrides: [
          clientRuntimeProvider
              .overrideWithValue(FakeClient()..database = shop.database),
        ],
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('device-prefix')),
          matching: find.text(en.devicePrefixExample(pinned('D2-123'))),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('device-prefix')));
      await settle(tester, 28);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('device-prefix-preview')))
            .data,
        en.devicePrefixExample(pinned('D2-123')),
      );
      await tester.enterText(
        find.byKey(const ValueKey('device-prefix-field')),
        'k',
      );
      await settle(tester);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('device-prefix-preview')))
            .data,
        en.devicePrefixExample(pinned('K-123')),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the shop\'s first device without a prefix: none, as before',
        (tester) async {
      await pumpScreen(tester, const DeviceScreen());
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('device-prefix')),
          matching: find.text(en.devicePrefixNone),
        ),
        findsOneWidget,
      );
    });
  });
}
