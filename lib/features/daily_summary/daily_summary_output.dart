import '../../data/repositories/daily_summary_repository.dart';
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
      data = await DailySummaryRepository(context.db)
          .forDay(day, withProfit: withProfit);
    } on Object {
      data = null;
    }
    return const [];
  }
}
