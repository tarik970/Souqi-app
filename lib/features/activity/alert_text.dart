import '../../core/money/money_format.dart';
import '../../domain/models/activity.dart';
import '../../l10n/generated/app_localizations.dart';

/// ONE ALERT IN WORDS: "3 voids by Ahmad", "cash short by 5,000 on B ·
/// Counter 2" (app 2.0.4) — on the home page, in the list, in the daily
/// summary. Pure: no widgets, no database.
String activityAlertText(
  AppLocalizations l10n,
  ActivityAlert alert, {
  required String locale,
  required String Function(int minor) money,
}) {
  String number(int n) => formatMinor(n, decimals: 0, locale: locale);
  String minutes(int n) {
    if (n < 120) return l10n.actMinutes(n, number(n));
    final hours = (n / 60).round();
    return l10n.actHours(hours, number(hours));
  }

  String percent(int bp) => l10n.actFactPercent(
        bp % 100 == 0
            ? number(bp ~/ 100)
            : formatMinor(bp, decimals: 2, locale: locale),
      );

  final n = alert.count;
  final amount = money((alert.amountMinor ?? 0).abs());
  final what = switch (alert.kind) {
    ActivityAlertKind.voids => l10n.actAlertVoids(n, number(n)),
    ActivityAlertKind.discount => l10n.actAlertDiscount(
        n,
        number(n),
        percent(alert.basisPoints ?? 0),
      ),
    ActivityAlertKind.belowCost =>
      l10n.actAlertBelowCost(n, number(n), amount),
    ActivityAlertKind.shortage => l10n.actAlertShortage(amount),
    ActivityAlertKind.priceBack => l10n.actAlertPriceBack(
        alert.productName ?? '',
        minutes(alert.minutes ?? 0),
      ),
    ActivityAlertKind.offline => l10n.actAlertOffline(
        n,
        number(n),
        minutes(alert.minutes ?? 0),
      ),
    ActivityAlertKind.pinFailed => l10n.actAlertPin(n, number(n)),
  };
  final who = alert.userName?.trim() ?? '';
  final name = alert.deviceName;
  final device = name == null
      ? ''
      : name.isNotEmpty
          ? name
          : alert.deviceNo == 0
              ? l10n.syncMainDevice
              : l10n.syncDeviceNo(alert.deviceNo);
  if (who.isEmpty && device.isEmpty) return what;
  if (who.isEmpty) return l10n.actAlertOn(what, device);
  if (device.isEmpty) return l10n.actAlertBy(what, who);
  return l10n.actAlertByOn(what, who, device);
}
