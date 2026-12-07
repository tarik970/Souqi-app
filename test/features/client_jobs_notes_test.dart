import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/backup/backup_crypto.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/backup/backup_service.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/features/backup/auto_backup.dart';
import 'package:souqi/features/backup/backup_screen.dart';
import 'package:souqi/features/daily_summary/daily_summary_settings.dart';
import 'package:souqi/features/daily_summary/daily_summary_settings_section.dart';
import 'package:souqi/features/debts/report/debt_report_settings_screen.dart';
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/debts/report/report_settings.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'hub_only_test_kit.dart';
import 'report_test_utils.dart';
import 'turkish_test_kit.dart' show loadAppFonts;

/// THE AUTOMATIC JOBS ON A CLIENT'S SETTINGS PAGES (app 1.4.1): the daily
/// debt report and the daily summary are shown OFF, greyed, with the reason
/// — they run on the main device, which has the whole shop's figures —
/// whatever the device's own switch holds, and that switch is not touched;
/// the backup page says that the automatic backup is the main device's and
/// which state this device is in ("1 waiting — backup still on" / "all
/// uploaded — off"). On the main device and on a device on its own the
/// pages are what they always were.
///
/// Then the same pages on the smallest phone (360×640, font scale 1.3, the
/// real fonts and the app's theme) in Arabic, English and Turkish.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  late AppDatabase database;
  late InMemoryKeyStore keys;
  late FakeReportPlatform platform;
  final en = textsOf('en');

  setUp(() async {
    database = await openTestDb();
    keys = InMemoryKeyStore();
    platform = FakeReportPlatform();
  });

  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    RegionFormats.reset();
    await database.close();
  });

  List<Override> overrides() => [
        reportPlatformProvider.overrideWithValue(platform),
        reportFontsProvider.overrideWithValue(testReportFonts),
      ];

  const notAClient = [As.hub, As.standalone];
  String named(As device) => switch (device) {
        As.client => 'a client',
        As.hub => 'the main device',
        As.standalone => 'a device on its own',
      };

  /// What the DATABASE says the device is (the job and the repositories
  /// read it from there): a client, the way the join leaves it.
  Future<void> joinAsClient(WidgetTester tester) => onDb(tester, () async {
        await database.db.update(
          'local_state',
          {
            'role': 'C',
            'device_no': 1,
            'ro_mask': SyncSchema.clientReadOnlyMask,
          },
          where: 'id = 1',
        );
        return true;
      });

  /// The three jobs switched on in this device's own settings, the backup
  /// with its password on the phone.
  Future<void> switchOn(
    WidgetTester tester, {
    bool backup = true,
  }) =>
      onDb(tester, () async {
        final key = await newBackupKey('nightly-1', iterations: 1000);
        await keys.write(autoBackupKeyName, key.toStored());
        await SettingsRepository(database.db).setMany({
          ...DebtReportSettings(enabled: true, enabledAt: DateTime(2026, 12))
              .toMap(),
          ...DailySummarySettings(enabled: true, enabledAt: DateTime(2026, 12))
              .toMap(),
          ...AutoBackupSettings(
            enabled: backup,
            keepDays: 7,
            enabledAt: DateTime(2026, 12),
          ).toMap(),
        });
        return true;
      });

  Future<Map<String, String>> stored(WidgetTester tester) =>
      onDb(tester, () => SettingsRepository(database.db).getAll());

  /// A sale this device made and the main device has not received.
  Future<void> sell(WidgetTester tester) => onDb(tester, () async {
        final invoice = await insertInvoice(database.db, invoiceNo: 1);
        await insertInvoiceItem(database.db, invoiceId: invoice);
        return true;
      });

  Future<PendingUploads> pending(WidgetTester tester) =>
      onDb(tester, () => SyncRepository(database.db).pendingUploads());

  Future<List<String>> audit(WidgetTester tester) => onDb(tester, () async {
        final rows = await database.db.query('audit_log', orderBy: 'id');
        return [for (final row in rows) row['action']! as String];
      });

  const summarySection = Scaffold(
    body: SingleChildScrollView(child: DailySummarySettingsSection()),
  );

  // ---- The daily debt report --------------------------------------------------

  group('the daily debt report', () {
    hubOnlyTest('on a client: the reason on top, the switch shown OFF and '
        'greyed although it is ON in the settings — which stay as they are',
        (tester) async {
      await switchOn(tester);
      await joinAsClient(tester);
      await pumpAs(
        tester,
        database,
        As.client,
        const DebtReportSettingsScreen(),
        overrides: overrides(),
      );

      expect(find.text(en.clientJobsReportNote), findsOneWidget);
      expect(
        tester.widget<SwitchListTile>(key('debt-report-enabled')).value,
        isFalse,
      );
      for (final name in const [
        'debt-report-enabled',
        'debt-report-time',
        'debt-report-xlsx',
        'debt-report-folder',
        'debt-report-keep',
        'debt-report-notify',
        'debt-report-run-now',
      ]) {
        expect(isLocked(tester, key(name)), isTrue, reason: name);
      }
      // Nothing on the page reacts any more.
      expect(openControls(tester), isEmpty);
      // No "last report" from the days the device was on its own, no
      // "next report" that will never be made here.
      expect(key('debt-report-status'), findsNothing);
      expect(key('debt-report-battery'), findsNothing);

      // A tap on the switch says where it runs, and nothing moves.
      await tester.tap(key('debt-report-enabled'), warnIfMissed: false);
      await animated(tester);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text(en.clientJobsRunsOnMain),
        ),
        findsOneWidget,
      );
      // "Create report now" makes nothing.
      await tester.tap(key('debt-report-run-now'), warnIfMissed: false);
      await animated(tester);
      expect(platform.folders, isEmpty);
      expect(platform.status, isNull);

      // The device's own switch was not written: it counts again, as it
      // is, the day this device is on its own.
      expect(DebtReportSettings.fromMap(await stored(tester)).enabled, isTrue);
      expect(await audit(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });

    hubOnlyTest('on a client: the settings tile says where it runs',
        (tester) async {
      await switchOn(tester);
      await pumpAs(
        tester,
        database,
        As.client,
        Scaffold(body: ListView(children: const [DebtReportTile()])),
        overrides: overrides(),
      );
      expect(
        find.descendant(
          of: key('setting-debt-report'),
          matching: find.text(en.clientJobsRunsOnMain),
        ),
        findsOneWidget,
      );
    });

    for (final device in notAClient) {
      hubOnlyTest('on ${named(device)}: the page as it always was',
          (tester) async {
        await switchOn(tester);
        await pumpAs(
          tester,
          database,
          device,
          const DebtReportSettingsScreen(),
          overrides: overrides(),
        );

        expect(find.text(en.clientJobsReportNote), findsNothing);
        expect(find.text(en.clientJobsRunsOnMain), findsNothing);
        expect(
          tester.widget<SwitchListTile>(key('debt-report-enabled')).value,
          isTrue,
        );
        expect(isLocked(tester, key('debt-report-enabled')), isFalse);
        expect(isLocked(tester, key('debt-report-run-now')), isFalse);
        expect(key('debt-report-status'), findsOneWidget);
        expect(
          tester
              .widget<ButtonStyleButton>(key('debt-report-run-now'))
              .onPressed,
          isNotNull,
        );

        await pumpAs(
          tester,
          database,
          device,
          Scaffold(body: ListView(children: const [DebtReportTile()])),
          overrides: overrides(),
        );
        expect(find.text(en.clientJobsRunsOnMain), findsNothing);
      });
    }
  });

  // ---- The daily summary --------------------------------------------------------

  group('the daily summary', () {
    hubOnlyTest('on a client: shown OFF, it does not move, the reason is '
        'under it — and the stored switch stays ON', (tester) async {
      await switchOn(tester);
      await joinAsClient(tester);
      await pumpAs(
        tester,
        database,
        As.client,
        summarySection,
        overrides: overrides(),
      );

      final tile = tester.widget<SwitchListTile>(key('setting-daily-summary'));
      expect(tile.value, isFalse);
      expect(tile.onChanged, isNull);
      expect(
        find.descendant(
          of: key('setting-daily-summary'),
          matching: find.text(en.clientJobsSummaryNote),
        ),
        findsOneWidget,
      );
      // Nothing of a summary that is on: no time to pick here.
      expect(key('setting-daily-summary-time'), findsNothing);
      // The day's figures are still opened and read.
      expect(
        tester.widget<ListTile>(key('setting-daily-summary-open')).onTap,
        isNotNull,
      );

      await tester.tap(key('setting-daily-summary'), warnIfMissed: false);
      await animated(tester);
      expect(
        tester.widget<SwitchListTile>(key('setting-daily-summary')).value,
        isFalse,
      );
      expect(
        DailySummarySettings.fromMap(await stored(tester)).enabled,
        isTrue,
      );
      expect(await audit(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });

    for (final device in notAClient) {
      hubOnlyTest('on ${named(device)}: the switch is the device\'s, ON and '
          'moving', (tester) async {
        await switchOn(tester);
        await pumpAs(
          tester,
          database,
          device,
          summarySection,
          overrides: overrides(),
        );
        final tile =
            tester.widget<SwitchListTile>(key('setting-daily-summary'));
        expect(tile.value, isTrue);
        expect(tile.onChanged, isNotNull);
        expect(find.text(en.clientJobsSummaryNote), findsNothing);
        expect(key('setting-daily-summary-time'), findsOneWidget);
      });
    }
  });

  // ---- The automatic backup ---------------------------------------------------

  group('the automatic backup', () {
    hubOnlyTest('on a client that holds an unsent sale: the note, "1 waiting '
        '— backup still on", and the next backup is announced',
        (tester) async {
      await switchOn(tester);
      await joinAsClient(tester);
      await sell(tester);
      expect((await pending(tester)).shown, 1);
      await pumpAs(
        tester,
        database,
        As.client,
        const BackupScreen(),
        keyStore: keys,
        overrides: overrides(),
      );

      expect(key('backup-client-note'), findsOneWidget);
      expect(find.text(en.clientJobsBackupNote), findsOneWidget);
      expect(
        tester.widget<Text>(key('backup-client-state')).data,
        en.clientJobsBackupWaiting(1),
      );
      expect(key('backup-auto-next'), findsOneWidget);
      // The switch is this device's own and still moves.
      final tile = tester.widget<SwitchListTile>(key('backup-auto'));
      expect(tile.value, isTrue);
      expect(tile.onChanged, isNotNull);
      expect(isLocked(tester, key('backup-auto')), isFalse);
      // A backup by hand is made on every device.
      expect(
        tester.widget<ButtonStyleButton>(key('backup-create')).onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
    });

    hubOnlyTest('on a client with everything uploaded: the note, "all '
        'uploaded — off here", no next backup — the switch stays as it is',
        (tester) async {
      await switchOn(tester);
      // The shop has something worth keeping, and no backup was ever made.
      await onDb(tester, () => insertProduct(database.db));
      await joinAsClient(tester);
      // (The main device has acknowledged everything: the outbox is empty,
      // as the sync leaves it.)
      await onDb(tester, () => database.db.delete('change_log'));
      expect((await pending(tester)).isEmpty, isTrue);
      await pumpAs(
        tester,
        database,
        As.client,
        const BackupScreen(),
        keyStore: keys,
        overrides: overrides(),
      );

      expect(find.text(en.clientJobsBackupNote), findsOneWidget);
      expect(
        tester.widget<Text>(key('backup-client-state')).data,
        en.clientJobsBackupDone,
      );
      expect(key('backup-auto-next'), findsNothing);
      expect(tester.widget<SwitchListTile>(key('backup-auto')).value, isTrue);
      expect(AutoBackupSettings.fromMap(await stored(tester)).enabled, isTrue);
      // "No backup for 7 days" is not said: the main device's covers it.
      expect(key('backup-reminder'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    hubOnlyTest('on a client with the automatic backup switched off: the '
        'note alone', (tester) async {
      await switchOn(tester, backup: false);
      await joinAsClient(tester);
      await sell(tester);
      await pumpAs(
        tester,
        database,
        As.client,
        const BackupScreen(),
        keyStore: keys,
        overrides: overrides(),
      );
      expect(find.text(en.clientJobsBackupNote), findsOneWidget);
      expect(key('backup-client-state'), findsNothing);
      expect(tester.widget<SwitchListTile>(key('backup-auto')).value, isFalse);
    });

    for (final device in notAClient) {
      hubOnlyTest('on ${named(device)}: no note, the next backup announced',
          (tester) async {
        await switchOn(tester);
        await pumpAs(
          tester,
          database,
          device,
          const BackupScreen(),
          keyStore: keys,
          overrides: overrides(),
        );
        expect(key('backup-client-note'), findsNothing);
        expect(find.text(en.clientJobsBackupNote), findsNothing);
        expect(key('backup-auto-next'), findsOneWidget);
        expect(tester.widget<SwitchListTile>(key('backup-auto')).value, isTrue);
      });
    }
  });

  // ---- The smallest phone -----------------------------------------------------

  group('360×640 at font scale 1.3, the real fonts', () {
    const phone = Size(360, 640);

    Future<void> pumpPhone(
      WidgetTester tester,
      Widget screen,
      String locale,
    ) async {
      await pumpAs(
        tester,
        database,
        As.client,
        screen,
        locale: locale,
        size: phone,
        textScale: 1.3,
        realTheme: true,
        keyStore: keys,
        overrides: overrides(),
      );
      await settle(tester, 12);
      expect(tester.takeException(), isNull, reason: 'first frame, $locale');
    }

    Finder vertical() => find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        );

    /// Drags the page to its end: a lazy list only lays out what it
    /// reaches.
    Future<void> scrollThrough(WidgetTester tester) async {
      final target = vertical().first;
      for (var i = 0; i < 120; i++) {
        final position = tester.state<ScrollableState>(target).position;
        if (position.pixels >= position.maxScrollExtent) break;
        await tester.drag(target, const Offset(0, -160), warnIfMissed: false);
        await settle(tester, 4);
        expect(tester.takeException(), isNull, reason: 'after $i drags');
      }
    }

    /// The note is whole on the screen, and every letter of it is drawn.
    void whole(WidgetTester tester, String text) {
      final finder = find.text(text);
      expect(finder, findsOneWidget, reason: text);
      final rect = tester.getRect(finder);
      expect(rect.left, greaterThanOrEqualTo(0), reason: text);
      expect(rect.right, lessThanOrEqualTo(phone.width), reason: text);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: finder, matching: find.byType(RichText)),
      );
      expect(paragraph.didExceedMaxLines, isFalse, reason: text);
    }

    for (final locale in const ['ar', 'en', 'tr']) {
      final l10n = textsOf(locale);

      hubOnlyTest('$locale: the daily debt report page of a client',
          (tester) async {
        await switchOn(tester);
        await joinAsClient(tester);
        await pumpPhone(tester, const DebtReportSettingsScreen(), locale);
        whole(tester, l10n.clientJobsReportNote);
        await scrollThrough(tester);
        expect(tester.takeException(), isNull);
      });

      hubOnlyTest('$locale: the daily summary of a client', (tester) async {
        await switchOn(tester);
        await joinAsClient(tester);
        await pumpPhone(tester, summarySection, locale);
        whole(tester, l10n.clientJobsSummaryNote);
        expect(tester.takeException(), isNull);
      });

      hubOnlyTest('$locale: the backup page of a client, with sales waiting',
          (tester) async {
        await switchOn(tester);
        await joinAsClient(tester);
        await sell(tester);
        await pumpPhone(tester, const BackupScreen(), locale);
        await reach(tester, key('backup-client-note'));
        whole(tester, l10n.clientJobsBackupNote);
        whole(tester, l10n.clientJobsBackupWaiting(1));
        await scrollThrough(tester);
        expect(tester.takeException(), isNull);
      });

      hubOnlyTest('$locale: the backup page of a client, all uploaded',
          (tester) async {
        await switchOn(tester);
        await joinAsClient(tester);
        await pumpPhone(tester, const BackupScreen(), locale);
        await reach(tester, key('backup-client-note'));
        whole(tester, l10n.clientJobsBackupNote);
        whole(tester, l10n.clientJobsBackupDone);
        await scrollThrough(tester);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
