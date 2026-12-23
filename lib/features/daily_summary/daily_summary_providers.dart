import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/features.dart';
import '../../core/providers.dart';
import '../../data/repositories/daily_summary_repository.dart';
import '../../domain/models/daily_summary.dart';
import '../../domain/models/permission.dart';
import '../reports/report_device.dart';
import '../users/user_session.dart';
import 'daily_summary_settings.dart';

class DailySummarySettingsNotifier
    extends AsyncNotifier<DailySummarySettings> {
  @override
  Future<DailySummarySettings> build() async => DailySummarySettings.fromMap(
        await ref.watch(settingsRepositoryProvider).getAll(),
      );

  /// Applies [next] at once and writes it.
  Future<void> save(DailySummarySettings next) async {
    state = AsyncData(next);
    await ref.read(settingsRepositoryProvider).setMany(next.toMap());
  }
}

/// Settings → "Daily summary notification": on/off.
final dailySummarySettingsProvider =
    AsyncNotifierProvider<DailySummarySettingsNotifier, DailySummarySettings>(
  DailySummarySettingsNotifier.new,
);

final dailySummaryRepositoryProvider = Provider<DailySummaryRepository>(
  (ref) => DailySummaryRepository(ref.watch(databaseProvider).db),
);

/// The summary of one local day (the midnight that starts it), read again
/// every time its screen opens.
///
/// SEVERAL DEVICES (app 1.4.1): the whole shop's on the main device, or the
/// one device chosen there; a client's own day on a client.
final dailySummaryProvider =
    FutureProvider.autoDispose.family<DailySummary, DateTime>(
  (ref, day) => ref
      .watch(dailySummaryRepositoryProvider)
      .forDay(
        day,
        withProfit: featureOn(Feature.profit),
        withShifts: featureOn(Feature.shifts),
        withStock: featureOn(Feature.inventory),
        // Names and amounts out of the activity log: for who may read all of
        // it.
        withAlerts:
            ref.watch(userSessionProvider).activityScope == ActivityScope.all,
        deviceNo: ref.watch(reportDeviceProvider(ReportArea.dailySummary)),
      ),
);
