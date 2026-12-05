import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/platform/report_platform.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/features/customers/customers_providers.dart';
import 'package:souqi/features/daily_summary/daily_summary_output.dart';
import 'package:souqi/features/daily_summary/daily_summary_providers.dart';
import 'package:souqi/features/daily_summary/daily_summary_settings.dart';
import 'package:souqi/features/debts/report/daily_job.dart';
import 'package:souqi/features/debts/report/debt_report_pdf.dart';
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/debts/report/report_schedule.dart';
import 'package:souqi/features/debts/report/report_settings.dart';
import 'package:souqi/features/license/background_license.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/licensing/license_test_kit.dart';
import '../features/report_test_utils.dart';
import 'correction_test_kit.dart';

/// THE DAILY SUMMARY AS THE THIRD OUTPUT OF THE DAILY JOB: when it is made
/// (its switch, the license, never by "Create report now"), that it shares
/// the one run and the one time with the debt report and the backup, that it
/// writes no file and breaks nothing, what the background engine makes of
/// the license — and the plan of the run.
///
/// The shop: 24 November, 2 kg of sugar for 16,000 in cash; 25 November,
/// 1 kg for 8,000 in cash. Sugar costs 6,000 a kilo. "Now" is 25 November
/// 2026, 22:00 — the time the job is due.
void main() {
  setUpAll(sqfliteFfiInit);

  late TestShop shop;
  late FakeReportPlatform platform;
  late Directory staging;
  late DateTime now;

  const folder =
      'content://com.android.externalstorage.documents/tree/1A2B-3C4D%3AReports';

  setUp(() async {
    shop = await TestShop.open();
    platform = FakeReportPlatform();
    staging = await Directory.systemTemp.createTemp('souqi-summary-job-');
    now = DateTime(2026, 11, 25, 22);
    await shop.db.update(
      'products',
      {'cost_minor': 6000, 'cost_currency_code': 'SYP'},
      where: 'id = ?',
      whereArgs: [shop.sugarId],
    );
    await shop.sell([shop.sugar(qty: 2000)], at: DateTime(2026, 11, 24, 12));
    await shop.sell([shop.sugar()], at: DateTime(2026, 11, 25, 12));
    await configure(shop, {SettingsKeys.appLanguage: 'en'});
  });

  tearDown(() async {
    FeatureGate.reset();
    RegionFormats.reset();
    await shop.close();
    if (staging.existsSync()) await staging.delete(recursive: true);
  });

  DailyReportJob job({
    bool summaryOn = true,
    bool profitOn = false,
    bool reportOn = false,
    ReportPlatform? on,
    List<DailyOutput> Function(
      DebtReportSettings settings, {
      required Future<ReportFonts> Function() loadFonts,
    })? outputsFor,
  }) =>
      DailyReportJob(
        db: shop.db,
        platform: on ?? platform,
        stagingDir: () async => staging,
        loadFonts: testReportFonts,
        featureOn: reportOn,
        clock: () => now,
        summaryOn: summaryOn,
        profitOn: profitOn,
        outputsFor: outputsFor ?? dailyOutputs,
      );

  Future<void> summarySetting(bool on) => configure(
        shop,
        DailySummarySettings(enabled: on, enabledAt: DateTime(2026, 11, 20))
            .toMap(),
      );

  List<ReportNotice> summaryNotices() => [
        for (final n in platform.notices)
          if (n.slot == ReportNoticeSlot.summary) n,
      ];

  final today = RegExp(r'^Today: sales 8,000 \S+, cash 8,000 \S+$');
  final todayWithProfit =
      RegExp(r'^Today: sales 8,000 \S+, profit 2,000 \S+, cash 8,000 \S+$');

  group('whether it is made', () {
    test('its switch off: nothing — the job does not even run', () async {
      final result = await job().run(ReportTrigger.scheduled);
      expect(result.outcome, isNull, reason: 'skipped');
      expect(result.busy, isFalse);
      expect(platform.notices, isEmpty);
      expect(platform.status, isNull);
    });

    test('its switch on but no license for it: nothing', () async {
      await summarySetting(true);
      final result = await job(summaryOn: false).run(ReportTrigger.scheduled);
      expect(result.outcome, isNull);
      expect(platform.notices, isEmpty);
      expect(platform.status, isNull);
    });

    test('on: one notification with the day\'s sales and cash', () async {
      await summarySetting(true);
      final result = await job().run(ReportTrigger.scheduled);
      expect(result.outcome, ReportOutcome.ok);
      expect(result.problem, isNull);

      final notice = platform.notices.single;
      expect(notice.slot, ReportNoticeSlot.summary);
      expect(notice.title, 'Daily summary');
      expect(notice.publicTitle, 'Daily summary');
      expect(notice.text, matches(today));
      expect(notice.channelName, 'Daily summary');
    });

    test('it writes no file anywhere and gives the lock back', () async {
      await summarySetting(true);
      await job().run(ReportTrigger.scheduled);
      expect(platform.folders.values.expand((f) => f.keys), isEmpty);
      expect(staging.listSync(), isEmpty);
      expect(platform.locked, isFalse);
      // The run is remembered: the catch-up rule will not make it twice.
      final status = DebtReportStatus.fromJson(platform.status);
      expect(status.outcome, ReportOutcome.ok);
      expect(status.lastSuccessAt!.isAtSameMomentAs(now), isTrue);
      expect(status.files, isEmpty);
    });

    test('with the profit reports on it tells the profit', () async {
      await summarySetting(true);
      await job(profitOn: true).run(ReportTrigger.scheduled);
      expect(platform.notices.single.text, matches(todayWithProfit));
    });

    test('"Create report now" never makes it', () async {
      await summarySetting(true);
      // Without the debt report there is nothing for the button to make.
      var result = await job().run(ReportTrigger.manual);
      expect(result.outcome, isNull);
      expect(platform.notices, isEmpty);
      // With it: the report, and no summary.
      result = await job(reportOn: true).run(ReportTrigger.manual);
      expect(result.outcome, ReportOutcome.ok);
      expect(platform.folder(null), isNotEmpty);
      expect(summaryNotices(), isEmpty);
    });

    test('the run of another job in progress is left alone', () async {
      await summarySetting(true);
      platform.locked = true;
      final result = await job().run(ReportTrigger.scheduled);
      expect(result.busy, isTrue);
      expect(platform.notices, isEmpty);
    });
  });

  group('one run for everything', () {
    test('with the debt report on: its files AND both notifications',
        () async {
      await summarySetting(true);
      await configure(
        shop,
        const DebtReportSettings(enabled: true, folderUri: folder).toMap(),
      );
      final result = await job(reportOn: true).run(ReportTrigger.scheduled);
      expect(result.outcome, ReportOutcome.ok);
      expect(platform.folder(folder).keys.toSet(), {
        'souqi-debts-2026-11-25.xlsx',
        'souqi-debts-2026-11-25.pdf',
      });
      expect(platform.notices, hasLength(2));
      expect(
        {for (final n in platform.notices) n.slot},
        {ReportNoticeSlot.report, ReportNoticeSlot.summary},
      );
      expect(summaryNotices().single.text, matches(today));
      // The report's status is the report's.
      expect(DebtReportStatus.fromJson(platform.status).files, hasLength(2));
    });

    test('the summary alone asks for no folder: a card that is out changes '
        'nothing', () async {
      await summarySetting(true);
      await configure(
        shop,
        const DebtReportSettings(enabled: false, folderUri: folder).toMap(),
      );
      platform.folderOk = false;
      final result = await job(reportOn: true).run(ReportTrigger.scheduled);
      expect(result.outcome, ReportOutcome.ok);
      expect(result.problem, isNull);
      expect(platform.notices.single.slot, ReportNoticeSlot.summary);
    });

    test('a report that cannot be built still leaves the summary', () async {
      await summarySetting(true);
      await configure(shop, const DebtReportSettings(enabled: true).toMap());
      final result = await job(
        reportOn: true,
        outputsFor: (settings, {required loadFonts}) => [_BrokenOutput()],
      ).run(ReportTrigger.scheduled);
      expect(result.outcome, ReportOutcome.failed);
      expect(summaryNotices().single.text, matches(today));
      // And the failure is told in the report's own notification.
      expect(
        platform.notices.where((n) => n.slot == ReportNoticeSlot.report),
        hasLength(1),
      );
    });

    test('a write that fails everywhere still leaves the summary', () async {
      await summarySetting(true);
      await configure(shop, const DebtReportSettings(enabled: true).toMap());
      platform.downloadsFail = true;
      final result = await job(reportOn: true).run(ReportTrigger.scheduled);
      expect(result.outcome, ReportOutcome.failed);
      expect(summaryNotices(), hasLength(1));
    });

    test('notifications that cannot be shown do not fail the run', () async {
      await summarySetting(true);
      final silent = _NoNotifications();
      final result = await job(on: silent).run(ReportTrigger.scheduled);
      expect(result.outcome, ReportOutcome.ok);
      expect(silent.attempts, 1);
    });

    test('a summary that cannot be read is no notification and no failure',
        () async {
      final output = DailySummaryOutput(day: now, withProfit: true);
      // A database file with nothing in it: every query fails.
      final work = await Directory.systemTemp.createTemp('souqi-summary-db-');
      final empty =
          await databaseFactoryFfi.openDatabase('${work.path}/empty.db');
      try {
        final files = await output.build(
          DailyJobContext(db: empty, now: now, stagingDir: staging),
        );
        expect(files, isEmpty);
        expect(output.data, isNull);
      } finally {
        await empty.close();
        await work.delete(recursive: true);
      }
    });
  });

  group('which day and which language', () {
    test('the catch-up of the next morning tells the day that was due',
        () async {
      await summarySetting(true);
      now = DateTime(2026, 11, 26, 8);
      await job(profitOn: true).run(ReportTrigger.catchUp);
      expect(
        platform.notices.single.text,
        matches(RegExp(
          r'^2026/11/25: sales 8,000 \S+, profit 2,000 \S+, cash 8,000 \S+$',
        )),
      );
    });

    test('a run before tonight\'s time tells yesterday', () async {
      await summarySetting(true);
      now = DateTime(2026, 11, 25, 15);
      await job().run(ReportTrigger.catchUp);
      expect(
        platform.notices.single.text,
        matches(RegExp(r'^2026/11/24: sales 16,000 \S+, cash 16,000 \S+$')),
      );
    });

    test('the time of the job is the debt report\'s one time', () async {
      await summarySetting(true);
      // Moved to 09:00: at 08:00 the last time it was due is yesterday's.
      await configure(
        shop,
        const DebtReportSettings(minuteOfDay: 9 * 60).toMap(),
      );
      now = DateTime(2026, 11, 25, 8);
      await job().run(ReportTrigger.scheduled);
      expect(platform.notices.single.text, startsWith('2026/11/24: '));
    });

    test('it speaks the APP language', () async {
      await summarySetting(true);
      await configure(shop, {SettingsKeys.appLanguage: 'tr'});
      await job(profitOn: true).run(ReportTrigger.scheduled);
      var notice = platform.notices.single;
      expect(notice.title, 'Günlük özet');
      expect(notice.publicTitle, 'Günlük özet');
      expect(
        notice.text,
        matches(RegExp(
          r'^Bugün: satış 8\.000 \S+, kâr 2\.000 \S+, kasa 8\.000 \S+$',
        )),
      );

      platform.notices.clear();
      await configure(shop, {SettingsKeys.appLanguage: 'ar'});
      await job().run(ReportTrigger.scheduled);
      notice = platform.notices.single;
      expect(notice.title, 'الملخص اليومي');
      expect(notice.text, startsWith('اليوم: المبيعات '));
      expect(notice.text, isNot(contains('الربح')));
    });
  });

  group('the background engine checks the license itself', () {
    late TestDeveloper developer;
    late FakeLicensePlatform phone;
    late InMemoryKeyStore keys;
    late TestClock clock;

    setUpAll(() async => developer = await TestDeveloper.create());

    setUp(() {
      phone = FakeLicensePlatform();
      keys = InMemoryKeyStore();
      clock = TestClock(DateTime(2026, 11, 25, 22));
    });

    Future<void> activate({Iterable<Feature>? features}) async {
      final licensing = testLicenseService(
        db: shop.db,
        keys: keys,
        platform: phone,
        clock: clock,
        developer: developer,
      );
      final result = await licensing.activate(await developer.license(
        device: phone.device,
        features: features,
        issuedAt: clock.now,
      ));
      expect(result.ok, isTrue);
      // The engine starts from nothing: it never saw this check.
      FeatureGate.reset();
    }

    Future<DailyJobResult> night() => runDailyJobInBackground(
          db: shop.db,
          platform: platform,
          license: testLicenseService(
            db: shop.db,
            keys: keys,
            platform: phone,
            clock: clock,
            developer: developer,
          ),
          stagingDir: () async => staging,
          loadFonts: testReportFonts,
          clock: clock.call,
          backupOutput: (_) async => null,
        );

    test('a license with the daily summary: the notification', () async {
      await activate();
      await summarySetting(true);
      final result = await night();
      expect(result.outcome, ReportOutcome.ok);
      expect(platform.notices.single.slot, ReportNoticeSlot.summary);
      // The shop never turned the profit reports on.
      expect(platform.notices.single.text, matches(today));
    });

    test('the shop\'s own profit switch is read by the engine', () async {
      await activate();
      await summarySetting(true);
      await configure(shop, {SettingsKeys.profitEnabled: '1'});
      await night();
      expect(platform.notices.single.text, matches(todayWithProfit));
    });

    test('a license WITHOUT the daily summary: no output at all', () async {
      await activate(features: [Feature.barcode, Feature.profit]);
      await summarySetting(true);
      final result = await night();
      expect(result.outcome, isNull);
      expect(platform.notices, isEmpty);
      expect(featureOn(Feature.dailySummary), isFalse);
    });

    test('a license with the summary but without profit: no profit in it',
        () async {
      await activate(features: [Feature.dailySummary]);
      await summarySetting(true);
      await configure(shop, {SettingsKeys.profitEnabled: '1'});
      await night();
      expect(platform.notices.single.text, matches(today));
    });

    test('the rights of the night, as the license has them', () async {
      await activate(features: [Feature.dailySummary]);
      final rights = await dailyJobRights(testLicenseService(
        db: shop.db,
        keys: keys,
        platform: phone,
        clock: clock,
        developer: developer,
      ));
      expect(rights.summary, isTrue);
      expect(rights.debtReport, isFalse);
      expect(rights.backup, isFalse);
    });
  });

  group('the plan of the run (one schedule for the three outputs)', () {
    ProviderContainer container({bool demo = false}) {
      final c = ProviderContainer(overrides: [
        demoModeProvider.overrideWithValue(demo),
        databaseProvider.overrideWithValue(shop.database),
        reportPlatformProvider.overrideWithValue(platform),
        reportStagingDirProvider.overrideWithValue(() async => staging),
        reportFontsProvider.overrideWithValue(testReportFonts),
        clockProvider.overrideWithValue(() => now),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('everything off: no plan, a plan left behind is dropped', () async {
      final c = container();
      expect(await dailyJobPlan(c), isNull);
      await replanDailyJob(c);
      expect(platform.schedules, isEmpty);
      expect(platform.cancels, 1);
    });

    test('the summary alone is enough to plan the run, at the shared time',
        () async {
      await summarySetting(true);
      await configure(
        shop,
        const DebtReportSettings(minuteOfDay: 21 * 60 + 30).toMap(),
      );
      final c = container();
      final plan = await dailyJobPlan(c);
      expect(plan, isNotNull);
      expect(plan!.minuteOfDay, 21 * 60 + 30);
      expect(plan.enabledAt!.isAtSameMomentAs(DateTime(2026, 11, 20)), isTrue);
      await replanDailyJob(c);
      expect(platform.schedules.single, (minute: 21 * 60 + 30, replace: true));
      expect(platform.cancels, 0);
    });

    test('on in the settings but not in the license: no plan', () async {
      await summarySetting(true);
      FeatureGate.applyWithout([Feature.dailySummary]);
      final c = container();
      expect(await dailyJobPlan(c), isNull);
      await replanDailyJob(c);
      expect(platform.cancels, 1);
      expect(platform.schedules, isEmpty);
    });

    test('demo mode: no plan and no summary of the made-up day', () async {
      await summarySetting(true);
      now = DateTime(2026, 11, 26, 8);
      final c = container(demo: true);
      expect(await dailyJobPlan(c), isNull);
      await debtReportOnAppStart(c);
      expect(platform.schedules, isEmpty);
      expect(platform.notices, isEmpty);
      // Even a run asked for by something else makes none.
      final result =
          await c.read(dailyReportJobProvider).run(ReportTrigger.catchUp);
      expect(result.skipped, isTrue);
      expect(platform.notices, isEmpty);
    });

    test('with the debt report: one plan, owed from the earlier of the two',
        () async {
      await summarySetting(true);
      await configure(
        shop,
        DebtReportSettings(
          enabled: true,
          enabledAt: DateTime(2026, 11, 10),
        ).toMap(),
      );
      final c = container();
      final plan = await dailyJobPlan(c);
      expect(plan!.enabledAt!.isAtSameMomentAs(DateTime(2026, 11, 10)), isTrue);
      await replanDailyJob(c);
      expect(platform.schedules, hasLength(1));
    });

    test('turning the summary off keeps the plan while the report is on',
        () async {
      await summarySetting(true);
      await configure(shop, const DebtReportSettings(enabled: true).toMap());
      final c = container();
      await c.read(dailySummarySettingsProvider.future);
      await c.read(debtReportSettingsProvider.future);
      await c
          .read(dailySummarySettingsProvider.notifier)
          .save(const DailySummarySettings(enabled: false));
      await replanDailyJob(c);
      expect(platform.cancels, 0);
      expect(platform.schedules, hasLength(1));
      // …and the report off too: dropped.
      await c
          .read(debtReportSettingsProvider.notifier)
          .save(const DebtReportSettings(enabled: false));
      await replanDailyJob(c);
      expect(platform.cancels, 1);
    });

    test('app start: plans the run and catches up a summary that was due',
        () async {
      await summarySetting(true);
      // The morning after: last night's run never happened.
      now = DateTime(2026, 11, 26, 8);
      final c = container();
      await debtReportOnAppStart(c);
      expect(platform.schedules.single, (minute: 22 * 60, replace: false));
      expect(platform.notices.single.slot, ReportNoticeSlot.summary);
      expect(platform.notices.single.text, startsWith('2026/11/25: '));

      // The next start the same morning: made already.
      await debtReportOnAppStart(c);
      expect(platform.notices, hasLength(1));
    });

    test('app start: a summary turned on after the time was due owes nothing',
        () async {
      await configure(
        shop,
        DailySummarySettings(
          enabled: true,
          enabledAt: DateTime(2026, 11, 26, 7),
        ).toMap(),
      );
      now = DateTime(2026, 11, 26, 8);
      final c = container();
      await debtReportOnAppStart(c);
      expect(platform.schedules, hasLength(1));
      expect(platform.notices, isEmpty);
      expect(
        needsCatchUp(
          now: now,
          minuteOfDay: 22 * 60,
          enabledAt: DateTime(2026, 11, 26, 7),
        ),
        isFalse,
      );
    });
  });
}

Future<void> configure(TestShop shop, Map<String, String> values) =>
    SettingsRepository(shop.db).setMany(values);

/// An output of the report that cannot be built.
class _BrokenOutput implements DailyOutput {
  @override
  String get id => 'report';

  @override
  DatedFilePattern get files =>
      const DatedFilePattern(prefix: 'souqi-debts', extensions: ['pdf']);

  @override
  int get keepDays => 1;

  @override
  Future<List<StagedFile>> build(DailyJobContext context) =>
      throw StateError('no fonts');
}

/// A phone on which notifications cannot be shown.
class _NoNotifications extends FakeReportPlatform {
  int attempts = 0;

  @override
  Future<void> showNotice(ReportNotice notice) async {
    attempts++;
    throw StateError('notifications are off');
  }
}
