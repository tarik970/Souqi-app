import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/vouchers/code_import.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/sync/review_list_screen.dart';
import 'package:souqi/features/vouchers/card_stock_screen.dart';
import 'package:souqi/features/vouchers/lease_widgets.dart';
import 'package:souqi/features/vouchers/product_stock_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'sync_test_kit.dart';
import 'turkish_test_kit.dart' show loadAppFonts;

/// THE OWNER'S REVIEW LIST AND THE CARD CODES ACROSS DEVICES AS THE SCREENS
/// SHOW THEM (app 1.4.2): what a line of the list says and what its two
/// buttons do, the count on the home screen, the per-device card counts on
/// the main device's stock screens with what the owner does there — and
/// what a counter sees of its own block.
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

  /// This phone is the main device of a shop with «Counter 2» (device 1).
  Future<void> shop(WidgetTester tester, {bool second = true}) => onDb(
        tester,
        () async {
          await makeHub(database);
          if (second) await admit(database, pairRequest());
          DeviceGate.apply(await SyncRepository(db()).identity());
          return true;
        },
      );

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
            [for (var i = 0; i < count; i++) '$name-CODE-${1000 + i}']
                .join('\n'),
            columns: CodeColumns.codeOnly,
          ),
        );
        expect(report.added, count);
        return id;
      });

  /// Puts a line of the merge on the review list. Its id.
  Future<int> line(
    WidgetTester tester,
    AuditAction action,
    Map<String, Object?> details, {
    int? productId,
    String? productName,
  }) =>
      onDb(tester, () async {
        final id = await AuditRepository(db()).log(
          action,
          productId: productId,
          productName: productName,
          details: details,
        );
        await ReviewList.open(db(), id);
        return id;
      });

  Future<String> uuidOf(WidgetTester tester, String table, int id) => onDb(
        tester,
        () async => SyncSchema.uuidText(
          (await db().query(table, where: 'id = ?', whereArgs: [id]))
              .single['uuid'],
        ),
      );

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

  group('the review list', () {
    testWidgets('a price that lost: what happened, which device — and one '
        'tap puts it back', (tester) async {
      await shop(tester);
      final tea = await onDb(tester, () => insertProduct(db(), name: 'Tea'));
      final id = await line(
        tester,
        AuditAction.syncConflict,
        {
          'table': 'products',
          'row': await uuidOf(tester, 'products', tea),
          'label': 'Tea',
          'names': 'price_minor',
          'kept': ['price_minor'],
          'lost': {'price_minor': 1500},
          'device': 1,
          'device_name': 'Counter 2',
        },
        productId: tea,
        productName: 'Tea',
      );
      await pumpSync(tester, database, const ReviewListScreen());

      expect(find.text(en.reviewConflictTitle('Tea')), findsOneWidget);
      expect(
        find.textContaining('${en.reviewFieldPrice} 1,500'),
        findsOneWidget,
      );
      expect(
        textOf(tester, 'review-when-$id'),
        startsWith(en.reviewDeviceLine('Counter 2')),
      );
      expect(find.text(en.reviewConflictRestore), findsOneWidget);
      expect(find.text(en.reviewKeep), findsOneWidget);

      await tap(tester, 'review-restore-$id');
      expect(
        (await onDb(tester, () => db().query('products')))
            .single['price_minor'],
        1500,
      );
      expect(find.text(en.reviewRestoredSnack), findsOneWidget);
      expect(syncKey('review-empty'), findsOneWidget);
      expect(await onDb(tester, () => ReviewList(db()).count()), 0);
      expect(await audit(tester, AuditAction.reviewDecision), hasLength(1));
    });

    testWidgets('"Keep" leaves everything as the merge decided and takes '
        'the line off the list', (tester) async {
      await shop(tester);
      final tea = await onDb(tester, () => insertProduct(db(), name: 'Tea'));
      final id = await line(
        tester,
        AuditAction.syncConflict,
        {
          'table': 'products',
          'row': await uuidOf(tester, 'products', tea),
          'label': 'Tea',
          'names': 'name',
          'kept': ['name'],
          'lost': {'name': 'Green tea', 'name_norm': 'green tea'},
          'device': 1,
          'device_name': 'Counter 2',
        },
        productId: tea,
      );
      await pumpSync(tester, database, const ReviewListScreen());
      expect(
        find.textContaining('${en.reviewFieldName} «Green tea»'),
        findsOneWidget,
      );
      // The normalised name is not a fact of its own.
      expect(find.textContaining(en.reviewFieldOther), findsNothing);

      await tap(tester, 'review-keep-$id');
      expect(find.text(en.reviewKeptSnack), findsOneWidget);
      expect(syncKey('review-empty'), findsOneWidget);
      expect(
        (await onDb(tester, () => db().query('products'))).single['name'],
        'Tea',
      );
    });

    testWidgets('every kind of line reads as a sentence; a line with '
        'nothing to put back has one button', (tester) async {
      await shop(tester);
      final tea = await onDb(tester, () => insertProduct(db(), name: 'Tea'));
      final row = await uuidOf(tester, 'products', tea);
      const who = {'device': 1, 'device_name': 'Counter 2'};
      final duplicate = await line(tester, AuditAction.syncDuplicate, {
        'table': 'products',
        'row': row,
        'label': 'Tea',
        'names': 'barcode: 6221234',
        'column': 'barcode',
        'value': '6221234',
        ...who,
      });
      final over = await line(tester, AuditAction.syncOverLimit, {
        'customer': 'Ahmad',
        'new_balance': 120000,
        'limit': 100000,
        ...who,
      });
      final kept = await line(
        tester,
        AuditAction.syncProductKept,
        {'label': 'Tea', ...who},
        productId: tea,
        productName: 'Tea',
      );
      final sold = await line(
        tester,
        AuditAction.syncSoldDeleted,
        {'names': 'Old biscuits', ...who},
      );
      final extended = await line(tester, AuditAction.hubAbsenceExtend, {
        'days': 3,
        'until': DateTime(2026, 12, 9, 12).toUtc().millisecondsSinceEpoch,
        'approved_by': 'Layla',
        ...who,
      });
      final twice = await line(
        tester,
        AuditAction.codeSoldTwice,
        {
          'invoice_no': 12,
          'other_invoice_no': SyncSchema.numberSpan + 7,
          ...who,
        },
        productName: 'Top-up 5',
      );
      await pumpSync(tester, database, const ReviewListScreen());

      expect(find.text(en.reviewDuplicateTitle('Tea')), findsOneWidget);
      expect(find.textContaining('6221234'), findsOneWidget);
      expect(syncKey('review-restore-$duplicate'), findsOneWidget);

      expect(find.text(en.reviewOverLimitTitle('Ahmad')), findsOneWidget);
      expect(find.textContaining('120,000'), findsOneWidget);
      expect(syncKey('review-restore-$over'), findsNothing);
      expect(
        tester.widget<Text>(
          find.descendant(
            of: syncKey('review-keep-$over'),
            matching: find.byType(Text),
          ),
        ).data,
        en.reviewSeen,
      );

      expect(find.text(en.reviewProductKeptTitle('Tea')), findsOneWidget);
      expect(syncKey('review-restore-$kept'), findsOneWidget);
      expect(
        find.text(en.reviewSoldDeletedTitle('Old biscuits')),
        findsOneWidget,
      );
      expect(syncKey('review-restore-$sold'), findsNothing);
      expect(find.text(en.reviewExtendTitle('Counter 2')), findsOneWidget);
      expect(find.textContaining(en.reviewApprovedBy('Layla')), findsOneWidget);
      expect(syncKey('review-restore-$extended'), findsNothing);
      await reach(tester, syncKey('review-item-$twice'));
      expect(find.text(en.reviewTwiceTitle('Top-up 5')), findsOneWidget);
      // Each paper by its own device's number: 12, and 7 of the counter.
      expect(find.textContaining('12'), findsWidgets);
      expect(syncKey('review-restore-$twice'), findsNothing);

      // A product that was kept, switched off: one tap puts it on sale.
      await onDb(
        tester,
        () => db().update('products', {'is_active': 0}),
      );
      await tap(tester, 'review-restore-$kept');
      expect(
        (await onDb(tester, () => db().query('products'))).single['is_active'],
        1,
      );
      expect(syncKey('review-item-$kept'), findsNothing);
    });

    testWidgets('A SALE THE REPLACED MAIN DEVICE DELETED that was kept (app '
        '1.4.4): the returns it lost with their money; "Delete it" asks, '
        'then deletes it', (tester) async {
      await shop(tester);
      final invoice = await onDb(
        tester,
        () => insertInvoice(db(), invoiceNo: 41, totalMinor: 5000),
      );
      final id = await line(tester, AuditAction.syncDeleteKept, {
        'invoice_no': 41,
        'amount': 5000,
        'customer': null,
        'returns': [
          {'return_no': 7, 'amount': 2000, 'method': 'CASH'},
        ],
        'table': 'invoices',
        'row': await uuidOf(tester, 'invoices', invoice),
        'device': 0,
        'device_name': 'Old phone',
      });
      await pumpSync(tester, database, const ReviewListScreen());

      // (The number is isolated for right-to-left text.)
      expect(find.textContaining(RegExp('^Invoice .*41.* kept\$')),
          findsOneWidget);
      expect(find.textContaining('Old phone'), findsWidgets);
      expect(find.textContaining('2,000'), findsOneWidget);
      expect(find.text(en.hubrDeleteIt), findsOneWidget);

      // "Delete it": the question first — "Cancel" keeps it.
      await tap(tester, 'review-restore-$id');
      expect(syncKey('hubr-delete-kept-dialog'), findsOneWidget);
      await tester.tap(syncKey('sync-confirm-cancel'));
      await animated(tester);
      expect(
        await onDb(tester, () => db().query('invoices')),
        hasLength(1),
      );
      expect(syncKey('review-item-$id'), findsOneWidget);

      await tap(tester, 'review-restore-$id');
      await tester.tap(syncKey('sync-confirm-yes'));
      await animated(tester);
      expect(await onDb(tester, () => db().query('invoices')), isEmpty);
      expect(syncKey('review-item-$id'), findsNothing);
      expect(await audit(tester, AuditAction.reviewDecision), hasLength(1));
    });

    testWidgets('the home screen says how many wait, and nothing when '
        'none does — or on a device that is not the main one',
        (tester) async {
      await shop(tester);
      var opened = 0;
      Widget home() => Scaffold(
            body: ListView(
              children: [HomeReviewCard(onOpen: () => opened++)],
            ),
          );
      await pumpSync(tester, database, home());
      expect(syncKey('home-review'), findsNothing);

      await line(tester, AuditAction.syncOverLimit, {'customer': 'Ahmad'});
      await line(tester, AuditAction.syncOverLimit, {'customer': 'Salma'});
      await pumpSync(tester, database, home());
      expect(syncKey('home-review'), findsOneWidget);
      expect(
        find.descendant(
          of: syncKey('home-review-badge'),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      await tap(tester, 'home-review');
      expect(opened, 1);

      DeviceGate.reset();
      await pumpSync(tester, database, home());
      expect(syncKey('home-review'), findsNothing);
    });
  });

  group('the card codes of a removed device', () {
    /// Counter 2 was handed five cards and is removed without being
    /// reached: they are frozen and the owner is asked.
    Future<int> frozen(WidgetTester tester) async {
      await shop(tester);
      await cards(tester, 40);
      return onDb(tester, () async {
        await CodeLeases(db()).topUp(1);
        final held = await CodeLeases.heldBy(db(), 1);
        expect(held, CodeLeases.defaultSize);
        await DeviceRepository(db()).revoke(1);
        expect(await CodeLeases.frozenWith(db(), 1), held);
        return (await ReviewList(db()).items()).single.id;
      });
    }

    testWidgets('released from the review list: a plain question first — '
        '"Keep frozen" chosen, the risk said — then the cards are the main '
        'device\'s again, with an audit line', (tester) async {
      final id = await frozen(tester);
      await pumpSync(tester, database, const ReviewListScreen());
      expect(find.text(en.reviewFrozenTitle('Counter 2')), findsOneWidget);
      expect(find.text(en.leaseFrozenText('10')), findsOneWidget);
      // One button (app 1.4.3): the question decides.
      expect(find.text(en.handinFrozenDecide), findsOneWidget);
      expect(syncKey('review-restore-$id'), findsNothing);

      await tap(tester, 'review-keep-$id');
      expect(syncKey('lease-frozen-dialog'), findsOneWidget);
      expect(find.text(en.handinFrozenRisk(10, 'Counter 2')), findsOneWidget);
      expect(
        find.descendant(
          of: syncKey('lease-frozen-yes'),
          matching: find.text(en.leaseKeepFrozen),
        ),
        findsOneWidget,
      );
      // "Cancel" changes nothing.
      await tap(tester, 'lease-frozen-cancel');
      expect(await onDb(tester, () => CodeLeases.frozenWith(db(), 1)), 10);

      await tap(tester, 'review-keep-$id');
      await tap(tester, 'lease-frozen-release');
      await tap(tester, 'lease-frozen-yes');
      expect(await onDb(tester, () => CodeLeases.frozenWith(db(), 1)), 0);
      expect(find.text(en.leaseReleasedSnack), findsOneWidget);
      expect(syncKey('review-empty'), findsOneWidget);
      expect(await audit(tester, AuditAction.codeLeaseRelease), hasLength(1));
    });

    testWidgets('in a shop with a PIN the decision asks for it; without '
        'the PIN nothing is decided', (tester) async {
      final id = await frozen(tester);
      await onDb(
        tester,
        () => PinRepository(SettingsRepository(db())).set('2468'),
      );
      await pumpSync(tester, database, const ReviewListScreen());

      await tap(tester, 'review-keep-$id');
      expect(syncKey('lease-frozen-dialog'), findsOneWidget);
      await tap(tester, 'lease-frozen-yes');
      // The PIN is asked; walking away decides nothing.
      expect(find.text(en.leasePinReason), findsOneWidget);
      await tester.tap(find.text(en.cancel).last);
      await animated(tester);
      expect(await audit(tester, AuditAction.codeLeaseKeep), isEmpty);
      expect(syncKey('review-item-$id'), findsOneWidget);
      expect(await onDb(tester, () => CodeLeases.frozenWith(db(), 1)), 10);
    });

    testWidgets('kept frozen: off the list, still frozen — and still '
        'releasable from the card stock screen', (tester) async {
      final id = await frozen(tester);
      await pumpSync(tester, database, const ReviewListScreen());
      await tap(tester, 'review-keep-$id');
      // "Keep frozen" is what is chosen.
      await tap(tester, 'lease-frozen-yes');
      expect(find.text(en.leaseKeptSnack), findsOneWidget);
      expect(await audit(tester, AuditAction.codeLeaseKeep), hasLength(1));
      expect(await onDb(tester, () => CodeLeases.frozenWith(db(), 1)), 10);

      await pumpSync(tester, database, const CardStockScreen());
      expect(textOf(tester, 'lease-frozen-1'), en.leaseFrozenCount('10'));
      await tap(tester, 'lease-release-1');
      expect(syncKey('lease-frozen-dialog'), findsOneWidget);
      await tap(tester, 'lease-frozen-release');
      await tap(tester, 'lease-frozen-yes');
      expect(await onDb(tester, () => CodeLeases.frozenWith(db(), 1)), 0);
      // Nothing is frozen any more: the removed device leaves the card.
      expect(syncKey('lease-frozen-1'), findsNothing);
    });
  });

  group('card stock across the devices (main device)', () {
    testWidgets('per device: handed over, sold, left — the main device '
        'first', (tester) async {
      await shop(tester);
      final product = await cards(tester, 30);
      await onDb(tester, () => CodeLeases(db()).topUp(1));
      await pumpSync(tester, database, const CardStockScreen());

      expect(syncKey('lease-devices'), findsOneWidget);
      expect(find.text(en.leaseThisDevice), findsOneWidget);
      expect(textOf(tester, 'lease-counts-0'), en.leaseCountsHub('0', '20'));
      expect(
        textOf(tester, 'lease-counts-1'),
        en.leaseCounts('10', '0', '10'),
      );
      expect(textOf(tester, 'lease-size-label'), en.leaseSizeLabel('10'));

      // The product's own page has the same counts, without the controls.
      await pumpSync(
        tester,
        database,
        ProductStockScreen(productId: product),
      );
      expect(
        textOf(tester, 'lease-counts-1'),
        en.leaseCounts('10', '0', '10'),
      );
      expect(syncKey('lease-menu-1'), findsNothing);
      expect(syncKey('lease-size'), findsNothing);
    });

    testWidgets('"Take its cards back" asks first, then the device is '
        'held; "Give it cards again" undoes it', (tester) async {
      await shop(tester);
      await cards(tester, 30);
      await onDb(tester, () => CodeLeases(db()).topUp(1));
      await pumpSync(tester, database, const CardStockScreen());

      await tap(tester, 'lease-menu-1');
      await tap(tester, 'lease-take-back');
      expect(syncKey('lease-takeback-dialog'), findsOneWidget);
      expect(find.text(en.leaseTakeBackTitle('Counter 2')), findsOneWidget);
      await tap(tester, 'sync-confirm-yes');
      expect(await onDb(tester, () => CodeLeases.isHeld(db(), 1)), isTrue);
      expect(textOf(tester, 'lease-held-1'), en.leaseHeldNote);
      expect(find.text(en.leaseTakeBackSnack), findsOneWidget);

      await tap(tester, 'lease-menu-1');
      expect(syncKey('lease-take-back'), findsNothing);
      await tap(tester, 'lease-give-again');
      expect(await onDb(tester, () => CodeLeases.isHeld(db(), 1)), isFalse);
      expect(syncKey('lease-held-1'), findsNothing);
    });

    testWidgets('how many cards a device is handed at a time is chosen '
        'here — "None" keeps the cards on the main device', (tester) async {
      await shop(tester);
      await cards(tester, 30);
      await pumpSync(tester, database, const CardStockScreen());

      await tap(tester, 'lease-size');
      for (final size in LeaseDevicesCard.sizes) {
        expect(syncKey('lease-size-$size'), findsOneWidget);
      }
      await tap(tester, 'lease-size-20');
      expect(await onDb(tester, () => CodeLeases.size(db())), 20);
      expect(textOf(tester, 'lease-size-label'), en.leaseSizeLabel('20'));

      await tap(tester, 'lease-size');
      await tap(tester, 'lease-size-0');
      expect(await onDb(tester, () => CodeLeases.size(db())), 0);
      expect(textOf(tester, 'lease-size-label'), en.leaseSizeNone);
    });

    testWidgets('a shop of one device sees none of this', (tester) async {
      await cards(tester, 5);
      await pumpSync(tester, database, const CardStockScreen());
      expect(syncKey('stock-list'), findsOneWidget);
      expect(syncKey('lease-devices'), findsNothing);

      // …nor the main device of a shop nobody has joined yet.
      await shop(tester, second: false);
      await pumpSync(tester, database, const CardStockScreen());
      expect(syncKey('lease-devices'), findsNothing);
    });
  });

  group('a counter', () {
    testWidgets('sees the shop\'s stock, how many cards are its own to '
        'sell, and where stock is managed', (tester) async {
      final product = await cards(tester, 6);
      await onDb(tester, () async {
        await makeClient(database);
        DeviceGate.apply(await SyncRepository(db()).identity());
        return true;
      });
      await pumpSync(tester, database, const CardStockScreen());

      expect(find.text(en.hubOnlyCardCodes), findsOneWidget);
      expect(textOf(tester, 'lease-here-$product'), en.leaseHere('0'));
      expect(syncKey('lease-devices'), findsNothing);
    });
  });

  group('fits the smallest phone', () {
    const phone = Size(360, 640);

    for (final locale in ['ar', 'en', 'tr']) {
      testWidgets('the review list and the card stock screen, 360×640 at '
          'font 1.3 ($locale)', (tester) async {
        const long = 'الكاشير الثاني عند الباب الخلفي';
        await onDb(tester, () async {
          await makeHub(database);
          await admit(database, pairRequest(name: long));
          DeviceGate.apply(await SyncRepository(db()).identity());
          return true;
        });
        final product = await cards(
          tester,
          30,
          name: 'بطاقة شحن خمسة آلاف ليرة سورية',
        );
        final row = await uuidOf(tester, 'products', product);
        const who = {'device': 1, 'device_name': long};
        await line(tester, AuditAction.syncConflict, {
          'table': 'products',
          'row': row,
          'label': 'بطاقة شحن خمسة آلاف ليرة سورية',
          'names': 'price_minor, name, barcode, cost_minor, unit_id',
          'kept': ['price_minor', 'name', 'barcode', 'cost_minor', 'unit_id'],
          'lost': {
            'price_minor': 123456789,
            'name': 'بطاقة شحن خمسة آلاف ليرة سورية الجديدة',
            'barcode': '6221234567890',
            'cost_minor': 98765432,
            'unit_id': 3,
          },
          ...who,
        });
        await line(tester, AuditAction.syncDuplicate, {
          'table': 'products',
          'row': row,
          'label': long,
          'column': 'barcode',
          'value': '6221234567890',
          ...who,
        });
        await line(tester, AuditAction.syncOverLimit, {
          'customer': long,
          'new_balance': 1234567890,
          'limit': 1000000000,
          ...who,
        });
        await line(
          tester,
          AuditAction.syncProductKept,
          {'label': long, ...who},
          productId: product,
        );
        await line(tester, AuditAction.syncSoldDeleted, {'names': long, ...who});
        await line(tester, AuditAction.hubAbsenceExtend, {
          'until': DateTime(2026, 12, 9, 12).toUtc().millisecondsSinceEpoch,
          'approved_by': long,
          ...who,
        });
        await line(
          tester,
          AuditAction.codeSoldTwice,
          {
            'invoice_no': 99999,
            'other_invoice_no': SyncSchema.numberSpan + 88888,
            ...who,
          },
          productName: long,
        );
        // A sale the replaced main device deleted, kept, with returns it
        // lost (app 1.4.4).
        await line(tester, AuditAction.syncDeleteKept, {
          'invoice_no': 99999,
          'amount': 1234567890,
          'customer': long,
          'returns': [
            for (var i = 0; i < 3; i++)
              {'return_no': 88880 + i, 'amount': 123456789, 'method': 'CASH'},
          ],
          'table': 'invoices',
          'row': row,
          ...who,
        });
        await onDb(tester, () async {
          await CodeLeases(db()).topUp(1);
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

        Future<void> scrollThrough() async {
          final list = find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .first;
          for (var i = 0; i < 14; i++) {
            await tester.drag(list, const Offset(0, -420));
            await settle(tester, 4);
            expect(tester.takeException(), isNull, reason: '$locale: page $i');
          }
        }

        await pump(const ReviewListScreen());
        await scrollThrough();

        await pump(const CardStockScreen());
        await scrollThrough();
        await pump(ProductStockScreen(productId: product));
        await scrollThrough();

        // The frozen cards and their two questions.
        await onDb(tester, () => DeviceRepository(db()).revoke(1));
        await pump(const CardStockScreen());
        await tester.tap(syncKey('lease-release-1'));
        await animated(tester);
        expect(syncKey('lease-frozen-dialog'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$locale: release');
        await tester.tap(syncKey('lease-frozen-cancel'));
        await animated(tester);

        await pump(
          Scaffold(body: ListView(children: [HomeReviewCard(onOpen: () {})])),
        );
        expect(syncKey('home-review'), findsOneWidget);
      });
    }
  });
}
