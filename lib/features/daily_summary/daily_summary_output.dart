import '../../data/repositories/daily_summary_repository.dart';
import '../../data/repositories/sync_repository.dart';
import '../../domain/models/daily_summary.dart';
import '../debts/report/daily_job.dart';
import '../debts/report/report_schedule.dart';

/// THE DAILY SUMMARY AS AN OUTPUT OF THE DAILY JOB (app 1.2.0) — the third
/// one, beside the debt report and the automatic backup.
///
/// It writes NO FILE: it reads the figures of [day] and the job posts them
/// as a notification of their own ("Today: sales X, profit Y, cash Z"),
/// which opens the summary screen. Nothing goes to the folder, nothing is
/// rotated, and nothing is sent anywhere.
///
/// A summary that cannot be read must not cost the shop tonight's report or
/// backup: [build] never throws — [data] is then null and there is simply
/// no notification.
///
/// SEVERAL DEVICES IN ONE SHOP (app 1.4.1): the MAIN DEVICE's summary is
/// the day of EVERY device (it holds all of their work), as is a device's
/// on its own. A CLIENT's tells ITS OWN day — the figures of the summary
/// screen its notification opens; the shop's are on the main device. Who
/// runs the job is not decided here, only what a client's summary counts.
/// The role is read from the database: the job also runs in the background
/// engine, where `DeviceGate` is not set.
class DailySummaryOutput implements DailyOutput {
  DailySummaryOutput({required this.day, required this.withProfit});

  /// The local day it tells (see `summaryDayFor`).
  final DateTime day;

  /// The profit reports are on: the summary carries the day's profit.
  final bool withProfit;

  /// What the last [build] read.
  DailySummary? data;

  @override
  String get id => 'summary';

  /// No extension: no file is one of its own, so the keep-N rule and the
  /// staging sweep never touch anything for it.
  @override
  DatedFilePattern get files =>
      const DatedFilePattern(prefix: 'souqi-summary', extensions: []);

  @override
  int get keepDays => 1;

  @override
  Future<List<StagedFile>> build(DailyJobContext context) async {
    try {
      final identity = await SyncRepository(context.db).identity();
      final own = identity != null && identity.role == DeviceRole.client
          ? identity.deviceNo
          : null;
      data = await DailySummaryRepository(context.db)
          .forDay(day, withProfit: withProfit, deviceNo: own);
    } on Object {
      data = null;
    }
    return const [];
  }
}
