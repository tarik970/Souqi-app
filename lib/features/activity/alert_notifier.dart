import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/l10n/languages.dart';
import '../../core/money/money_format.dart';
import '../../core/platform/report_platform.dart';
import '../../core/providers.dart';
import '../../data/repositories/audit_repository.dart';
import '../../domain/models/activity.dart';
import '../debts/report/report_providers.dart';

import '../security/audit_log_screen.dart';
import '../security/audit_providers.dart';
import '../security/pin_dialogs.dart';
import '../settings/storage_providers.dart' show housekeepingOnStartProvider;
import '../users/user_session.dart';
import 'activity_alerts_screen.dart';
import 'alert_text.dart';

/// THE ALERTS AS NOTIFICATIONS OF THE PHONE (app 2.0.5): what `ActivityAlerts`
/// reads out of the log is also said in the notification shade —
///
/// - on the MAIN DEVICE, whoever is signed in there: the owner's phone or the
///   till the owner comes back to;
/// - on a counter whose user may see the activity log, about what they may
///   see of it. (Every device has the log; a counter hears of the others'
///   work with its next connection.)
///
/// WHAT IS SAID WHERE OTHERS CAN READ IT: names and amounts only to whoever
/// is signed in and may see them; otherwise how many things there are. The
/// lock screen never shows more than that.
///
/// Nothing leaves the phone, and nothing is stored but how far it was told
/// (`alert_notified`, this device's own). Each device has its own switch.
final alertNotifierProvider = Provider<AlertNotifier>((ref) {
  final notifier = AlertNotifier(
    ref.container,
    // Only the real app has an Android side — and timers.
    enabled: ref.watch(housekeepingOnStartProvider) &&
        !ref.watch(demoModeProvider),
  );
  ref.onDispose(notifier.dispose);
  return notifier;
});

/// "Notify this phone" on this device.
final alertNotifyProvider = FutureProvider<bool>((ref) async =>
    await ref
        .watch(settingsRepositoryProvider)
        .getString(SettingsKeys.alertNotify) !=
    '0');

class AlertNotifier {
  AlertNotifier(this._container, {required this.enabled}) {
    if (!enabled) return;
    AuditRepository.onLine = poke;
    // On a counter that is locked the last user is still the one it is told
    // to: a phone in a pocket is locked.
    _session = _container.listen(userSessionProvider, (_, session) {
      if (session.currentId != null) {
        _last = _container.read(activityReaderProvider);
      }
    }, fireImmediately: true);
    unawaited(_begin());
    poke();
  }

  /// A DEMO IS BEING PREPARED OR RUNS: nothing is written to the shop's own
  /// database meanwhile, not even how far this phone was told. Set by
  /// `SouqiRoot`.
  static bool paused = false;

  final ProviderContainer _container;
  final bool enabled;

  /// More than this at once is said as one: "7 things to look at".
  static const int each = 3;

  /// A line is written inside the transaction of its action; and a whole
  /// day may arrive from a counter in pieces.
  static const Duration pause = Duration(seconds: 3);

  ProviderSubscription<UserSession>? _session;
  ActivityReader? _last;
  Timer? _timer;
  bool _running = false;
  bool _disposed = false;

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _session?.close();
    if (AuditRepository.onLine == poke) AuditRepository.onLine = null;
  }

  /// The first time ever (an update, a new shop): told from here on. At once,
  /// with everything else the app writes when it starts.
  Future<void> _begin() async {
    try {
      final settings = _container.read(settingsRepositoryProvider);
      final told = await settings.getString(SettingsKeys.alertNotified);
      if (int.tryParse(told) != null) return;
      final newest =
          await _container.read(activityAlertsRepositoryProvider).newestLine();
      if (_disposed || paused) return;
      await settings.setInt(SettingsKeys.alertNotified, newest);
    } on Object {
      // Closed underneath: [check] does the same.
    }
  }

  /// Something was written to the log, here or by another device. Costs
  /// nothing: the sale that wrote it goes on.
  void poke() {
    if (!enabled || _disposed) return;
    _timer?.cancel();
    _timer = Timer(pause, () => unawaited(_run()));
  }

  Future<void> _run() async {
    // (Still at it: what came meanwhile is looked at after another pause.)
    if (_running) return poke();
    _running = true;
    try {
      await check(lastReader: _last);
    } on Object {
      // Closed underneath (a start-over), or no Android side: the card on
      // the home page says it all the same.
    } finally {
      _running = false;
    }
  }

  /// Says what is new. [lastReader]: who was signed in here last.
  Future<void> check({ActivityReader? lastReader}) async {
    if (paused) return;
    final settings = _container.read(settingsRepositoryProvider);
    final repository = _container.read(activityAlertsRepositoryProvider);
    final told = int.tryParse(
      await settings.getString(SettingsKeys.alertNotified),
    );
    final newest = await repository.newestLine();
    Future<void> toldAll() async {
      if (paused) return;
      await settings.setInt(SettingsKeys.alertNotified, newest);
    }

    // The first time (an update, a shop just joined): from here on.
    if (told == null) return toldAll();
    if (newest <= told) return;
    if (await settings.getString(SettingsKeys.alertNotify) == '0') {
      return toldAll();
    }

    final session = _container.read(userSessionProvider);
    final signedIn = _container.read(activityReaderProvider);
    final main = !DeviceGate.isClient;
    final ActivityReader reader;
    final bool open;
    if (main) {
      reader = ActivityReader.everything;
      open = session.multiUser
          ? signedIn?.isWhole ?? false
          : !await _container.read(pinIsSetProvider.future);
    } else {
      // A counter of a shop without users is everybody's.
      if (!session.multiUser) return;
      final of = session.currentId == null ? lastReader : signedIn;
      if (of == null) return;
      reader = of;
      open = signedIn != null;
    }
    final reach = await _container
        .read(activityRepositoryProvider)
        .reach(reader.scope, reader: reader.userId);
    final seen = await settings.getInt(SettingsKeys.activitySeen);
    final fresh = [
      for (final alert in await repository.recent(reach: reach))
        if (alert.newestId > told && alert.newestId > seen)
          // Nobody is told of what they did themselves — but of wrong PINs
          // for their name.
          if (alert.kind == ActivityAlertKind.pinFailed ||
              alert.userId == null ||
              signedIn == null ||
              alert.userId != session.currentId)
            alert,
    ];
    if (fresh.isNotEmpty) await _say(fresh, open: open);
    await toldAll();
  }

  Future<void> _say(List<ActivityAlert> alerts, {required bool open}) async {
    final platform = _container.read(reportPlatformProvider);
    if (!await platform.notificationsAllowed()) return;
    final locale = _container.read(appLocaleProvider).languageCode;
    // (The words need the shop's currency.)
    if (!_container.read(baseCurrencyProvider).hasValue) {
      await _container.read(baseCurrencyProvider.future);
    }
    final text = _container.read(activityTextProvider);
    final l10n = text.l10n;
    String things(int n) => l10n.actAlertsHome(
          n,
          formatMinor(n, decimals: 0, locale: locale),
        );
    ReportNotice notice({
      required String title,
      required String text,
      required String tag,
      int? entry,
    }) =>
        ReportNotice(
          slot: ReportNoticeSlot.alert,
          channelName: l10n.actNotifyChannel,
          title: title,
          text: text,
          publicTitle: things(open ? 1 : alerts.length),
          tag: tag,
          entry: entry,
        );
    if (!open || alerts.length > each) {
      return platform.showNotice(
        notice(
          title: things(alerts.length),
          text: open
              ? [
                  for (final alert in alerts.take(each))
                    activityAlertText(
                      l10n,
                      alert,
                      locale: locale,
                      money: text.amount,
                    ),
                  '…',
                ].join('\n')
              : l10n.actNotifyOpen,
          tag: 'all',
        ),
      );
    }
    for (final alert in alerts.reversed) {
      await platform.showNotice(
        notice(
          title: things(1),
          text: capitalizeFirst(
            activityAlertText(l10n, alert, locale: locale, money: text.amount),
            locale,
          ),
          // The fourth void of the same person replaces the third.
          tag: '${alert.kind.name}-${alert.day.millisecondsSinceEpoch}-'
              '${alert.userId ?? 'd${alert.deviceNo}'}'
              '${alert.productId == null ? '' : '-${alert.productId}'}',
          entry: alert.newestId,
        ),
      );
    }
  }
}

/// A TAP on such a notification: the lines of the log it is about ([entry] =
/// the newest of them), behind the same door as the log; the list of the
/// alerts when it was about several, or is out of reach by now.
Future<void> openAlertNotice(BuildContext context, int? entry) async {
  final navigator = Navigator.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  if (!await requirePinIfSet(
        context,
        permission: Permission.viewActivityLog,
      ) ||
      !navigator.mounted) {
    return;
  }
  ActivityAlert? alert;
  final reader = container.read(activityReaderProvider);
  if (entry != null && reader != null) {
    final log = container.read(activityRepositoryProvider);
    final reach = await log.reach(reader.scope, reader: reader.userId);
    for (final one in await container
        .read(activityAlertsRepositoryProvider)
        .recent(reach: reach)) {
      // (More of the same may have been done since.)
      if (one.newestId < entry) continue;
      if (one.newestId == entry ||
          (await log.page(one.filter, reach: reach))
              .entries
              .any((line) => line.id == entry)) {
        alert = one;
        break;
      }
    }
  }
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => alert == null
          ? const ActivityAlertsScreen()
          : AuditLogScreen(filter: alert.filter),
    ),
  );
}

