import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/customer_merge_repository.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/customers/customer_detail_screen.dart';
import 'package:souqi/features/customers/customer_merge_text.dart';
import 'package:souqi/features/sync/review_list_screen.dart';
import 'package:souqi/features/sync/sync_dialogs.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'sync_test_kit.dart';
import 'turkish_test_kit.dart' show loadAppFonts;

/// THE SAME CUSTOMER TWICE, AND AN ACCOUNT RENEWED TWICE, AS THE SCREENS
/// SHOW THEM (app 1.4.3): the two lines of the owner's review list and what
/// their buttons do, "Undo merge" on the customer's page — and that all of
/// it fits the smallest phone in three languages.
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
  Future<void> shop(WidgetTester tester) => onDb(tester, () async {
        await makeHub(database);
        await admit(database, pairRequest());
        DeviceGate.apply(await SyncRepository(db()).identity());
        return true;
      });

  Future<String> uuidOf(WidgetTester tester, int id) => onDb(
        tester,
        () async => SyncSchema.uuidText(
          (await db().query('customers', where: 'id = ?', whereArgs: [id]))
              .single['uuid'],
        ),
      );

  /// «[keptName]» is here and owes 500; «[newName]» came from Counter 2
  /// with the same phone number and owes 300. The line of the review list
  /// about them: (line, kept, newcomer).
  Future<(int, int, int)> twins(
    WidgetTester tester, {
    String keptName = 'Ahmad Hasan',
    String newName = 'Abu Ali',
    String? phone = '0944 123 456',
  }) async {
    final (kept, merged) = await onDb(tester, () async {
      final customers = CustomerRepository(db());
      final kept = await customers.insert(Customer(name: keptName, phone: phone));
      final merged =
          await customers.insert(Customer(name: newName, phone: phone));
      await DebtRepository(db())
          .addManualDebt(customerId: kept, amountBaseMinor: 500);
      await DebtRepository(db())
          .addManualDebt(customerId: merged, amountBaseMinor: 300);
      return (kept, merged);
    });
    final row = await uuidOf(tester, merged);
    final other = await uuidOf(tester, kept);
    final line = await onDb(tester, () async {
      final id = await AuditRepository(db()).log(
        AuditAction.syncCustomerTwin,
        entityType: 'customer',
        entityId: merged,
        details: {
          'table': 'customers',
          'row': row,
          'other': other,
          'device': 1,
          'device_name': 'Counter 2',
          'customer': newName,
          'other_name': keptName,
          'phone': phone,
          'by': phone == null ? 'name' : 'phone',
        },
      );
      await ReviewList.open(db(), id);
      return id;
    });
    return (line, kept, merged);
  }

  Future<int> renewedTwice(
    WidgetTester tester, {
    String customer = 'Ahmad Hasan',
    String account = '0011-2233',
    int? due,
  }) =>
      onDb(tester, () async {
        final id = await AuditRepository(db()).log(
          AuditAction.syncDoubleRenewal,
          entityType: 'invoice',
          details: {
            'table': 'customer_accounts',
            'device': 1,
            'device_name': 'Counter 2',
            'customer': customer,
            'account': account,
            'invoice_no': 7,
            'other_invoice_no': SyncSchema.numberSpan + 3,
            'due': due,
          },
        );
        await ReviewList.open(db(), id);
        return id;
      });

  Future<void> tap(WidgetTester tester, String key) async {
    await reach(tester, syncKey(key));
    await tester.tap(syncKey(key));
    await animated(tester);
  }

  Future<int> balance(WidgetTester tester, int customer) =>
      onDb(tester, () => DebtRepository(db()).balanceOf(customer));

  Future<Map<String, Object?>> customer(WidgetTester tester, int id) => onDb(
        tester,
        () async =>
            (await db().query('customers', where: 'id = ?', whereArgs: [id]))
                .single,
      );

  group('the review list', () {
    testWidgets('two customers with one phone number: what happened, which '
        'device — and "They are one — merge" merges them with one tap',
        (tester) async {
      await shop(tester);
      final (line, kept, merged) = await twins(tester);
      await pumpSync(tester, database, const ReviewListScreen());

      expect(find.text(en.custTwinTitle), findsOneWidget);
      expect(find.textContaining('«Abu Ali»'), findsOneWidget);
      expect(find.textContaining('«Ahmad Hasan»'), findsOneWidget);
      expect(find.textContaining('0944 123 456'), findsOneWidget);
      expect(
        tester.widget<Text>(syncKey('review-when-$line')).data,
        startsWith(en.reviewDeviceLine('Counter 2')),
      );
      expect(find.text(en.custTwinMerge), findsOneWidget);
      expect(find.text(en.custTwinKeep), findsOneWidget);

      await tap(tester, 'review-restore-$line');
      expect(find.text(en.custMergedSnack('Ahmad Hasan')), findsOneWidget);
      expect(syncKey('review-empty'), findsOneWidget);
      expect(await balance(tester, kept), 800);
      expect(await balance(tester, merged), 0);
      expect((await customer(tester, merged))['is_active'], 0);
      // The two ledger entries say it in the app's language.
      final notes = await onDb(
        tester,
        () => db().query(
          'debt_transactions',
          columns: ['note'],
          where: "type = 'ADJUSTMENT'",
          orderBy: 'id',
        ),
      );
      expect(notes.map((row) => row['note']), [
        en.custMergeNoteInto('Ahmad Hasan'),
        en.custMergeNoteFrom('Abu Ali'),
      ]);
    });

    testWidgets('"They are two people" leaves both as they are',
        (tester) async {
      await shop(tester);
      final (line, kept, merged) = await twins(tester, phone: null);
      await pumpSync(tester, database, const ReviewListScreen());
      expect(find.text(en.custTwinByName('Abu Ali')), findsOneWidget);

      await tap(tester, 'review-keep-$line');
      expect(syncKey('review-empty'), findsOneWidget);
      expect(await balance(tester, kept), 500);
      expect(await balance(tester, merged), 300);
      expect((await customer(tester, merged))['is_active'], 1);
    });

    testWidgets('in a shop with a PIN the merge asks for it; without the '
        'PIN nothing is merged', (tester) async {
      await shop(tester);
      final (line, kept, merged) = await twins(tester);
      await onDb(
        tester,
        () => PinRepository(SettingsRepository(db())).set('2468'),
      );
      await pumpSync(tester, database, const ReviewListScreen());

      await tap(tester, 'review-restore-$line');
      expect(find.text(en.custMergePinReason), findsOneWidget);
      await tester.tap(find.text(en.cancel).last);
      await animated(tester);
      expect(syncKey('review-item-$line'), findsOneWidget);
      expect(await balance(tester, kept), 500);
      expect(await balance(tester, merged), 300);
    });

    testWidgets('an account renewed on two devices: both invoices, the day '
        'it is paid until — to be read, nothing to put back',
        (tester) async {
      await shop(tester);
      final due = DateTime(2027, 2, 3).toUtc().millisecondsSinceEpoch;
      final line = await renewedTwice(tester, due: due);
      await pumpSync(tester, database, const ReviewListScreen());

      expect(find.textContaining('0011-2233'), findsOneWidget);
      expect(find.textContaining(custDate(due, 'en')), findsOneWidget);
      expect(find.textContaining('Ahmad Hasan'), findsOneWidget);
      expect(syncKey('review-restore-$line'), findsNothing);
      expect(find.text(en.reviewSeen), findsOneWidget);

      await tap(tester, 'review-keep-$line');
      expect(syncKey('review-empty'), findsOneWidget);
    });
  });

  group('the customer\'s page', () {
    testWidgets('the merged customer says where it went, the kept one who '
        'came — and "Undo merge" gives both back', (tester) async {
      await shop(tester);
      final (_, kept, merged) = await twins(tester);
      await onDb(tester, () async {
        await CustomerMergeRepository(db()).merge(keepId: kept, mergeId: merged);
        return true;
      });

      await pumpSync(tester, database, CustomerDetailScreen(customerId: kept));
      expect(find.text(en.custAbsorbedLine('Abu Ali')), findsOneWidget);
      expect(syncKey('cust-undo-merge-$merged'), findsOneWidget);

      await pumpSync(tester, database, CustomerDetailScreen(customerId: merged));
      expect(
        find.text(en.custMergedIntoBanner('Ahmad Hasan')),
        findsOneWidget,
      );
      await tap(tester, 'cust-undo-merge');
      expect(syncKey('cust-undo-merge-dialog'), findsOneWidget);
      expect(
        find.text(en.custUndoMergeText('Abu Ali', 'Ahmad Hasan')),
        findsOneWidget,
      );
      // Walking away undoes nothing.
      await tap(tester, 'sync-confirm-cancel');
      expect(await balance(tester, merged), 0);

      await tap(tester, 'cust-undo-merge');
      await tap(tester, 'sync-confirm-yes');
      expect(find.text(en.custUndoneSnack), findsOneWidget);
      expect(await balance(tester, kept), 500);
      expect(await balance(tester, merged), 300);
      expect((await customer(tester, merged))['is_active'], 1);
      expect(syncKey('cust-merge-notice'), findsNothing);
      final reversals = await onDb(
        tester,
        () => db().query('debt_transactions', where: "type = 'REVERSAL'"),
      );
      expect(reversals, hasLength(2));
      expect(reversals.first['note'], en.custMergeNoteUndo);
    });

    testWidgets('a customer nobody merged shows nothing of it',
        (tester) async {
      await shop(tester);
      final (_, kept, _) = await twins(tester);
      await pumpSync(tester, database, CustomerDetailScreen(customerId: kept));
      expect(syncKey('cust-merge-notice'), findsNothing);
      expect(find.text(en.custUndoMerge), findsNothing);
    });
  });

  // ---- 360×640, font 1.3, the real fonts ------------------------------------

  group('fits the smallest phone', () {
    const phone = Size(360, 640);
    const longKept = 'عبد الرحمن عبد اللطيف الحلبي وأولاده للتجارة';
    const longNew = 'Abdurrahman Abdüllatif Halepli ve Oğulları Ticaret';

    /// Scrolls to the end, checking every frame; true when [lookFor] was on
    /// the screen at some point (the list builds what is in view only).
    Future<bool> scrollThrough(WidgetTester tester, {Finder? lookFor}) async {
      var seen = lookFor != null && lookFor.evaluate().isNotEmpty;
      final lists = find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );
      if (lists.evaluate().isEmpty) return seen;
      for (var i = 0; i < 40; i++) {
        final position = tester.state<ScrollableState>(lists.first).position;
        if (position.pixels >= position.maxScrollExtent) break;
        await tester.drag(lists.first, const Offset(0, -160));
        await settle(tester, 4);
        expect(tester.takeException(), isNull, reason: 'after $i drags');
        seen = seen || (lookFor != null && lookFor.evaluate().isNotEmpty);
      }
      return seen;
    }

    for (final locale in const ['ar', 'en', 'tr']) {
      testWidgets('$locale: the two lines of the review list', (tester) async {
        await shop(tester);
        await twins(tester, keptName: longKept, newName: longNew);
        await twins(tester, keptName: longNew, newName: longKept, phone: null);
        await renewedTwice(
          tester,
          customer: longKept,
          account: '0011-2233-4455-6677',
          due: DateTime(2027, 2, 3).toUtc().millisecondsSinceEpoch,
        );
        await renewedTwice(tester, customer: longNew);
        await pumpSync(
          tester,
          database,
          const ReviewListScreen(),
          locale: locale,
          size: phone,
          textScale: 1.3,
          realTheme: true,
        );
        expect(tester.takeException(), isNull, reason: 'first frame');
        expect(
          await scrollThrough(
            tester,
            lookFor: find.text(syncTexts(locale).custTwinMerge),
          ),
          isTrue,
          reason: 'the merge button',
        );
      });

      testWidgets('$locale: the customer\'s page with its merges, and the '
          'question before an undo', (tester) async {
        await shop(tester);
        final (_, kept, merged) =
            await twins(tester, keptName: longKept, newName: longNew);
        final third = await onDb(tester, () async {
          final id = await CustomerRepository(db())
              .insert(const Customer(name: 'Third'));
          final merges = CustomerMergeRepository(db());
          await merges.merge(keepId: kept, mergeId: merged);
          await merges.merge(keepId: kept, mergeId: id);
          return id;
        });
        for (final id in [kept, merged]) {
          await pumpSync(
            tester,
            database,
            CustomerDetailScreen(customerId: id),
            locale: locale,
            size: phone,
            textScale: 1.3,
            realTheme: true,
          );
          expect(tester.takeException(), isNull, reason: 'customer $id');
          expect(syncKey('cust-merge-notice'), findsOneWidget);
          await scrollThrough(tester);
        }
        expect(third, isPositive);

        await pumpSync(
          tester,
          database,
          CustomerDetailScreen(customerId: merged),
          locale: locale,
          size: phone,
          textScale: 1.3,
          realTheme: true,
        );
        await tap(tester, 'cust-undo-merge');
        expect(find.byType(SyncConfirmDialog), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'the question');
        // Both buttons are on the screen, whole.
        for (final key in const ['sync-confirm-cancel', 'sync-confirm-yes']) {
          final box = tester.getRect(syncKey(key));
          expect(box.left, greaterThanOrEqualTo(0));
          expect(box.right, lessThanOrEqualTo(phone.width));
          expect(box.bottom, lessThanOrEqualTo(phone.height));
        }
      });
    }
  });
}
