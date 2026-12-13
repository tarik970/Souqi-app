import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/widgets/hub_only_notice.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/hand_in.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/device_removed.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/sync/hand_in_review.dart';
import 'package:souqi/features/sync/removed_device.dart';
import 'package:souqi/features/sync/review_list_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'sync_test_kit.dart';
import 'turkish_test_kit.dart' show loadAppFonts;

/// A REMOVED DEVICE HANDS IN (app 1.4.3), AS THE SCREENS SHOW IT: the
/// question about the cards frozen with it ("Keep frozen" first and chosen,
/// the risk said before the PIN), the review list's handed-in documents
/// with "OK for all of «device»", and what the removed phone itself says —
/// in three languages, on the smallest phone at the largest font.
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

  Database db() => database.db;
  const phone = Size(360, 640);

  Future<void> tap(WidgetTester tester, String key) async {
    await reach(tester, syncKey(key));
    await tester.tap(syncKey(key));
    await animated(tester);
  }

  /// Every button of what is open can be reached and pressed.
  Future<void> reachable(WidgetTester tester, List<String> keys) async {
    for (final key in keys) {
      final button = syncKey(key);
      expect(button, findsOneWidget, reason: key);
      await tester.ensureVisible(button);
      await settle(tester, 2);
      expect(button.hitTestable(), findsOneWidget, reason: key);
      final rect = tester.getRect(button);
      expect(rect.left, greaterThanOrEqualTo(0), reason: key);
      expect(rect.right, lessThanOrEqualTo(phone.width), reason: key);
      expect(rect.bottom, lessThanOrEqualTo(phone.height), reason: key);
    }
    expect(tester.takeException(), isNull);
  }

  group('the cards frozen with a removed device: the question', () {
    for (final locale in const ['en', 'ar', 'tr']) {
      for (final retired in const [false, true]) {
        testWidgets('"Keep frozen" first and chosen, '
            '${retired ? 'it handed in everything' : 'the risk said'} '
            'before the PIN — 360×640 at font 1.3 ($locale)', (tester) async {
          final l10n = syncTexts(locale);
          const name = 'الكاشير الثاني عند الباب الخلفي';
          bool? answer;
          var answered = false;
          await pumpSync(
            tester,
            database,
            Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    key: const ValueKey('open-it'),
                    onPressed: () async {
                      answer = await showDialog<bool>(
                        context: context,
                        builder: (_) => FrozenCodesDialog(
                          key: const ValueKey('lease-frozen-dialog'),
                          deviceName: name,
                          count: 12,
                          retired: retired,
                        ),
                      );
                      answered = true;
                    },
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
            locale: locale,
            size: phone,
            textScale: 1.3,
            realTheme: true,
          );
          await tester.tap(syncKey('open-it'));
          await animated(tester);
          expect(tester.takeException(), isNull, reason: 'opened');
          expect(syncKey('lease-frozen-dialog'), findsOneWidget);

          // What is said, plainly — the one sentence or the other.
          expect(
            tester.widget<Text>(syncKey('lease-frozen-risk')).data,
            retired
                ? l10n.handinFrozenRetired(name)
                : l10n.handinFrozenRisk(12, name),
          );
          expect(find.text(l10n.handinFrozenCount(12)), findsOneWidget);
          if (locale == 'en' && !retired) {
            expect(
              l10n.handinFrozenRisk(12, name),
              startsWith('If «$name» still sells these 12 cards, every card '
                  'released here and sold again is sold twice.'),
            );
          }

          // "Keep frozen" comes first, and is what is chosen.
          expect(
            tester.widget<RadioGroup<bool>>(find.byType(RadioGroup<bool>))
                .groupValue,
            isFalse,
          );
          expect(
            tester.getRect(syncKey('lease-frozen-keep')).top,
            lessThan(tester.getRect(syncKey('lease-frozen-release')).top),
          );
          expect(
            find.descendant(
              of: syncKey('lease-frozen-yes'),
              matching: find.text(l10n.leaseKeepFrozen),
            ),
            findsOneWidget,
          );
          await reachable(tester, [
            'lease-frozen-keep',
            'lease-frozen-release',
            'lease-frozen-cancel',
            'lease-frozen-yes',
          ]);

          // Releasing is a choice of its own; the button says it.
          await tap(tester, 'lease-frozen-release');
          expect(
            find.descendant(
              of: syncKey('lease-frozen-yes'),
              matching: find.text(l10n.leaseRelease),
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull, reason: 'release chosen');
          await tap(tester, 'lease-frozen-keep');
          await tap(tester, 'lease-frozen-yes');
          expect(answered, isTrue);
          expect(answer, isFalse);
        });
      }
    }
  });

  /// This phone is the main device of a shop with «Counter 2» (device 1),
  /// which was removed and has handed in three documents — [gone]: and the
  /// void of a sale that had been deleted here (the fourth).
  Future<List<int>> handedIn(
    WidgetTester tester, {
    String? name,
    bool gone = false,
  }) =>
      onDb(tester, () async {
        await makeHub(database);
        await admit(database, pairRequest(name: name ?? 'Counter 2'));
        DeviceGate.apply(await SyncRepository(db()).identity());
        final who = {'device': 1, 'device_name': name ?? 'Counter 2'};
        final ids = <int>[];
        for (final details in [
          {
            'kind': 'sale',
            'invoice_no': SyncSchema.numberSpan + 17,
            'amount': 3000,
            'customer': 'Ali',
            'cards': 2,
            'table': 'invoices',
            'row': '0' * 32,
          },
          {
            'kind': 'payment',
            'receipt_no': SyncSchema.numberSpan + 4,
            'amount': 700,
            'customer': 'Ali',
            'table': 'debt_transactions',
            'row': '1' * 32,
          },
          {
            'kind': 'expense',
            'label': 'Rent',
            'amount': 300,
            'op': 'delete',
            'table': 'expenses',
            'row': '2' * 32,
          },
          if (gone)
            {
              'kind': 'void',
              'invoice_no': SyncSchema.numberSpan + 9,
              'amount': 4200,
              'gone': 1,
              'held': {'total_base_minor': 4200},
              'table': 'invoices',
              'row': '3' * 32,
            },
        ]) {
          final id = await AuditRepository(db()).log(
            AuditAction.syncHandedIn,
            details: {...details, ...who},
          );
          await ReviewList.open(db(), id);
          ids.add(id);
        }
        return ids;
      });

  group('the review list: what a removed device handed in', () {
    testWidgets('each document says what it is, and that it came from a '
        'removed device; "OK for all of «Counter 2»" answers them in one '
        'tap', (tester) async {
      final en = syncTexts('en');
      final ids = await handedIn(tester);
      await pumpSync(tester, database, const ReviewListScreen());
      // The sale: its number in the device's series, its money, who.
      final sale = find.descendant(
        of: syncKey('review-item-${ids[0]}'),
        matching: find.textContaining(en.handinReviewBody),
      );
      expect(sale, findsOneWidget);
      expect(
        find.descendant(
          of: syncKey('review-item-${ids[0]}'),
          matching: find.textContaining('17'),
        ),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: syncKey('review-item-${ids[0]}'),
          matching: find.textContaining('Ali'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: syncKey('review-item-${ids[2]}'),
          matching: find.text(en.handinReviewExpenseDeleted('Rent')),
        ),
        findsOneWidget,
      );
      // Only "seen": there is nothing to put back.
      expect(syncKey('review-restore-${ids[0]}'), findsNothing);
      expect(find.text(en.handinGroupText(3, 'Counter 2')), findsOneWidget);

      await tap(tester, 'handin-ok-all-1');
      expect(syncKey('review-empty'), findsOneWidget);
      expect(find.text(en.handinOkAllSnack(3)), findsOneWidget);
      final decisions = await onDb(
        tester,
        () => db().query(
          'audit_log',
          where: 'action = ?',
          whereArgs: [AuditAction.reviewDecision.db],
        ),
      );
      expect(decisions, hasLength(1));
      expect(decisions.single['details'], contains('"count":3'));
    });

    testWidgets('a change to a sale that had been deleted here says that it '
        'was not put back', (tester) async {
      final en = syncTexts('en');
      final ids = await handedIn(tester, gone: true);
      await pumpSync(tester, database, const ReviewListScreen());
      final item = syncKey('review-item-${ids[3]}');
      for (final text in [en.handinReviewGoneBody, en.handinFactGone]) {
        expect(
          find.descendant(of: item, matching: find.textContaining(text)),
          findsOneWidget,
          reason: text,
        );
      }
      expect(
        find.descendant(
          of: item,
          matching: find.textContaining(en.handinReviewBody),
        ),
        findsNothing,
      );
      expect(syncKey('review-restore-${ids[3]}'), findsNothing);
    });

    testWidgets('a change to the catalog it made is shown as not applied, '
        'and can be put in with one tap', (tester) async {
      final en = syncTexts('en');
      await handedIn(tester);
      final id = await onDb(tester, () async {
        final product = await insertProduct(db(), name: 'Sugar');
        final row = SyncSchema.uuidText(
          (await db().query('products', where: 'id = ?', whereArgs: [product]))
              .single['uuid'],
        );
        final line = await AuditRepository(db()).log(
          AuditAction.syncConflict,
          productId: product,
          productName: 'Sugar',
          details: {
            'table': 'products',
            'row': row,
            'label': 'Sugar',
            'names': 'name',
            'handin': 1,
            'kept': ['name'],
            'lost': {'name': 'Brown sugar'},
            'device': 1,
            'device_name': 'Counter 2',
          },
        );
        await ReviewList.open(db(), line);
        return line;
      });
      await pumpSync(tester, database, const ReviewListScreen());
      expect(find.text(en.handinConflictTitle('Sugar')), findsOneWidget);
      expect(find.text(en.handinConflictRestore), findsOneWidget);
      await tap(tester, 'review-restore-$id');
      expect(
        await onDb(
          tester,
          () async => (await db().query('products')).single['name']! as String,
        ),
        'Brown sugar',
      );
    });

    for (final locale in const ['ar', 'en', 'tr']) {
      testWidgets('fits the smallest phone at font 1.3 ($locale)',
          (tester) async {
        const long = 'الكاشير الثاني عند الباب الخلفي';
        await handedIn(tester, name: long, gone: true);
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
        await reachable(tester, ['handin-ok-all-1']);
        final list = find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first;
        for (var i = 0; i < 6; i++) {
          await tester.drag(list, const Offset(0, -400));
          await settle(tester, 4);
          expect(tester.takeException(), isNull, reason: 'page $i');
        }
      });
    }
  });

  group('the removed phone', () {
    /// This phone is a counter that learned it was removed: [unsent]
    /// records were still only here then; [phase] where it stands now.
    /// [replacedBy]: this phone was the main device, and that device
    /// replaced it (app 1.4.4).
    Future<void> removed(
      WidgetTester tester, {
      int unsent = 0,
      RemovedPhase phase = RemovedPhase.handingIn,
      String? replacedBy,
    }) =>
        onDb(tester, () async {
          await makeClient(database);
          await unsentWork(database, unsent);
          if (replacedBy != null) {
            await SyncStore(db()).write(
              RemovedDevice.formerMainKey,
              jsonEncode({'by': 4, 'name': replacedBy}),
            );
          }
          await RemovedDevice.freeze(db());
          if (phase == RemovedPhase.handedIn) {
            await allSent(database);
            await RemovedDevice.refused(db(), const {'retired': 1});
          } else if (phase == RemovedPhase.stranded) {
            await RemovedDevice.refused(db(), const {'retired': 1});
          }
          DeviceGate.apply(await SyncRepository(db()).identity());
          DeviceGate.removed = await RemovedDevice.isRemoved(db());
          DeviceGate.formerMain = await RemovedDevice.wasMain(db());
          return true;
        });

    testWidgets('a refusal says "this phone was removed", not "changed on '
        'the main device only"', (tester) async {
      await removed(tester);
      final en = syncTexts('en');
      expect(
        deviceRefusalText(en, const DeviceRemovedException()),
        en.handinRemovedRefusal,
      );
      expect(
        en.handinRemovedRefusal,
        'This phone was removed from the shop. Use it on its own (Leave the '
        'shop) or join the shop again.',
      );
      // The database's own refusal on such a phone reads the same.
      expect(deviceRefusalText(en, Exception('x')), en.handinRemovedRefusal);
    });

    for (final locale in const ['ar', 'en', 'tr']) {
      for (final (phase, unsent) in const [
        (RemovedPhase.handingIn, 12345),
        (RemovedPhase.handingIn, 0),
        (RemovedPhase.handedIn, 3),
        (RemovedPhase.stranded, 7),
      ]) {
        testWidgets('says where its hand-in stands (${phase.name}, $unsent) '
            '— 360×640 at font 1.3 ($locale)', (tester) async {
          final l10n = syncTexts(locale);
          await removed(tester, unsent: unsent, phase: phase);
          final status = await onDb(tester, () => RemovedDevice.status(db()));
          expect(status.phase, phase);
          for (final flat in const [false, true]) {
            await pumpSync(
              tester,
              database,
              Scaffold(
                body: ListView(
                  children: [RemovedDeviceBanner(flat: flat)],
                ),
              ),
              locale: locale,
              size: phone,
              textScale: 1.3,
              realTheme: true,
            );
            await until(
              tester,
              () => syncShown('removed-device-banner'),
              what: 'the banner',
            );
            expect(tester.takeException(), isNull, reason: 'flat $flat');
            final said = tester.widget<Text>(syncKey('removed-device-state'));
            expect(
              said.data,
              flat
                  ? '${l10n.handinBannerTitle}. ${removedStateText(l10n, status)}'
                  : removedStateText(l10n, status),
            );
          }
          expect(
            removedStateText(l10n, status),
            switch (phase) {
              RemovedPhase.handingIn => unsent > 0
                  ? l10n.handinBannerWaiting(unsent)
                  : l10n.handinBannerFinish,
              RemovedPhase.handedIn => l10n.handinBannerDone(unsent),
              RemovedPhase.stranded => l10n.handinBannerStranded(unsent),
              RemovedPhase.no => '',
            },
          );
        });
      }
    }

    for (final locale in const ['ar', 'en', 'tr']) {
      for (final (phase, unsent) in const [
        (RemovedPhase.handingIn, 12345),
        (RemovedPhase.handingIn, 0),
        (RemovedPhase.handedIn, 0),
        (RemovedPhase.stranded, 7),
      ]) {
        testWidgets('THE REPLACED MAIN DEVICE (app 1.4.4) says it hands in '
            'to the new one (${phase.name}, $unsent) — 360×640 at font 1.3 '
            '($locale)', (tester) async {
          final l10n = syncTexts(locale);
          const by = 'الكاشير الثاني عند الباب الخلفي';
          await removed(tester, unsent: unsent, phase: phase, replacedBy: by);
          final status = await onDb(tester, () => RemovedDevice.status(db()));
          expect(status.wasMain, isTrue);
          expect(DeviceGate.isFormerMain, isTrue);
          await pumpSync(
            tester,
            database,
            const Scaffold(
              body: SingleChildScrollView(
                child: Column(children: [RemovedDeviceBanner()]),
              ),
            ),
            locale: locale,
            size: phone,
            textScale: 1.3,
            realTheme: true,
          );
          await until(
            tester,
            () => syncShown('removed-device-banner'),
            what: 'the banner',
          );
          expect(tester.takeException(), isNull);
          expect(find.text(l10n.hubrBannerTitle), findsOneWidget);
          expect(
            tester.widget<Text>(syncKey('removed-device-state')).data,
            switch (phase) {
              RemovedPhase.handingIn => unsent > 0
                  ? l10n.hubrBannerWaiting(unsent, by)
                  : l10n.hubrBannerFinish(by),
              RemovedPhase.handedIn => l10n.hubrBannerDoneNone(by),
              RemovedPhase.stranded => l10n.hubrBannerStranded(unsent, by),
              RemovedPhase.no => '',
            },
          );
          expect(
            deviceRefusalText(l10n, const DeviceRemovedException()),
            l10n.hubrRefusal,
          );
        });
      }
    }

    testWidgets('no height on a phone that was not removed', (tester) async {
      await onDb(tester, () async {
        await makeClient(database);
        DeviceGate.apply(await SyncRepository(db()).identity());
        return true;
      });
      await pumpSync(
        tester,
        database,
        const Scaffold(body: Column(children: [RemovedDeviceBanner()])),
      );
      await settle(tester, 20);
      expect(syncKey('removed-device-banner'), findsNothing);
    });
  });

  group('the audit log', () {
    test('a removal with work not sent is no loss any more: the line says '
        'so, in records', () {
      final en = syncTexts('en');
      AuditEntry entry(AuditAction action, Map<String, Object?> details) =>
          AuditEntry(
            id: 1,
            createdAt: syncNow,
            action: action.db,
            details: details,
          );
      final removal =
          entry(AuditAction.deviceUnsentLost, {'count': 4, 'handin': 1});
      expect(handInAuditTitle(en, removal), en.handinAuditUnsent);
      expect(handInAuditFacts(en, removal, locale: 'en'), [
        en.handinAuditRecords(4),
      ]);
      // A device that LEFT with work unsent: that is still a loss.
      expect(
        handInAuditTitle(en, entry(AuditAction.deviceUnsentLost, {'count': 4})),
        isNull,
      );
      expect(
        handInAuditFacts(
          en,
          entry(AuditAction.deviceHandIn, {
            'name': 'Counter 2',
            'documents': 12,
            'rows': 40,
            'dropped': 1,
          }),
          locale: 'en',
        ),
        [
          'Counter 2',
          en.handinAuditDocuments(12),
          en.handinAuditRecords(40),
          en.handinAuditNotPlaced(1),
        ],
      );
      // A change to a sale deleted here: the log says it was not put back.
      expect(
        handInAuditFacts(
          en,
          entry(AuditAction.syncHandedIn, {'kind': 'void', 'gone': 1}),
          locale: 'en',
        ),
        [en.handinFactGone],
      );
    });
  });
}
