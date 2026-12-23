import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/format/region_format.dart';
import '../../core/l10n/languages.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../core/widgets/load_error_view.dart';
import '../../data/repositories/activity_alerts.dart';
import '../../domain/models/activity.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/audit_log_screen.dart';
import '../security/audit_providers.dart';
import '../security/pin_dialogs.dart';
import '../security/pin_session.dart';
import '../debts/report/report_providers.dart'
    show reportNotificationsAllowedProvider;
import '../invoice/invoice_providers.dart' show nativeBridgeProvider;
import '../users/roles_screen.dart'
    show discountPercentText, parseDiscountPercent;
import '../users/user_session.dart';
import 'activity_text.dart';
import 'alert_notifier.dart' show alertNotifyProvider;
import 'alert_text.dart';

/// THE ALERTS (app 2.0.4): what the activity log says that an owner wants to
/// know without reading it. Worked out on the main device, which has the
/// work of all of them.

final activityAlertsRepositoryProvider = Provider<ActivityAlerts>(
  (ref) => ActivityAlerts(ref.watch(databaseProvider).db),
);

/// The alerts the home page tells of: the ones not looked at yet. None on a
/// counter, and none for who may not see the log.
final activityAlertsProvider = FutureProvider<List<ActivityAlert>>((ref) async {
  if (DeviceGate.isClient) return const [];
  final reader = ref.watch(activityReaderProvider);
  if (reader == null) return const [];
  final alerts = ref.watch(activityAlertsRepositoryProvider);
  final reach = await ref
      .watch(activityRepositoryProvider)
      .reach(reader.scope, reader: reader.userId);
  return alerts.unseen(reach: reach);
});

String _words(ActivityText text, ActivityAlert alert) => activityAlertText(
      text.l10n,
      alert,
      locale: text.locale,
      money: text.amount,
    );

IconData _icon(ActivityAlertKind kind) => switch (kind) {
      ActivityAlertKind.voids => Icons.block,
      ActivityAlertKind.discount => Icons.percent,
      ActivityAlertKind.belowCost => Icons.trending_down,
      ActivityAlertKind.shortage => Icons.money_off_outlined,
      ActivityAlertKind.priceBack => Icons.sell_outlined,
      ActivityAlertKind.offline => Icons.cloud_off_outlined,
      ActivityAlertKind.pinFailed => Icons.gpp_maybe_outlined,
    };

/// "3 things to look at" on the home page of the main device. No height while
/// there is nothing. In a shop without users the till is everybody's: how
/// many is said, what they are only behind the PIN.
class HomeAlertsCard extends ConsumerWidget {
  const HomeAlertsCard({super.key});

  Future<void> _open(BuildContext context) async {
    final navigator = Navigator.of(context);
    if (!await requirePinIfSet(
          context,
          permission: Permission.viewActivityLog,
        ) ||
        !navigator.mounted) {
      return;
    }
    await navigator.push(
      MaterialPageRoute<void>(builder: (_) => const ActivityAlertsScreen()),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alerts = ref.watch(activityAlertsProvider).value ?? const [];
    if (alerts.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final text = ref.watch(activityTextProvider);
    final count = formatMinor(alerts.length, decimals: 0, locale: text.locale);
    final said = ref.watch(multiUserProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Card(
        margin: EdgeInsets.zero,
        color: theme.colorScheme.errorContainer,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: const ValueKey('home-alerts'),
          textColor: theme.colorScheme.onErrorContainer,
          iconColor: theme.colorScheme.onErrorContainer,
          leading: Badge(
            key: const ValueKey('home-alerts-badge'),
            label: Text(count),
            child: const Icon(Icons.notifications_active_outlined),
          ),
          title: Text(l10n.actAlertsHome(alerts.length, count)),
          subtitle: said
              ? Text(
                  alerts.take(2).map((of) => _words(text, of)).join('\n'),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                )
              : null,
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _open(context),
        ),
      ),
    );
  }
}

/// The alerts of the last two weeks, newest first; opening the list is having
/// seen them. A tap opens the lines of the log an alert is about.
class ActivityAlertsScreen extends ConsumerStatefulWidget {
  const ActivityAlertsScreen({super.key});

  @override
  ConsumerState<ActivityAlertsScreen> createState() =>
      _ActivityAlertsScreenState();
}

class _ActivityAlertsScreenState extends ConsumerState<ActivityAlertsScreen> {
  late Future<({List<ActivityAlert> alerts, Set<int> fresh})> _alerts = _load();

  Future<({List<ActivityAlert> alerts, Set<int> fresh})> _load() async {
    final container = ProviderScope.containerOf(context, listen: false);
    final reader = container.read(activityReaderProvider);
    if (reader == null) return (alerts: const <ActivityAlert>[], fresh: <int>{});
    final repository = container.read(activityAlertsRepositoryProvider);
    final reach = await container
        .read(activityRepositoryProvider)
        .reach(reader.scope, reader: reader.userId);
    final fresh = await repository.unseen(reach: reach);
    final all = await repository.recent(reach: reach);
    // SEEN is for whoever sees everything: a manager with a part of the log
    // does not clear the owner's card.
    if (reader.isWhole) {
      await repository.markSeen();
      container.invalidate(activityAlertsProvider);
    }
    return (
      alerts: all,
      fresh: {for (final alert in fresh) alert.newestId},
    );
  }

  Future<void> _limits() async {
    final navigator = Navigator.of(context);
    if (!await requirePinIfSet(context, permission: Permission.settings) ||
        !navigator.mounted) {
      return;
    }
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const ActivityAlertSettingsScreen(),
      ),
    );
    if (mounted) setState(() => _alerts = _load());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PinGuardedRoute(
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.actAlertsTitle),
          actions: [
            IconButton(
              key: const ValueKey('alerts-settings'),
              tooltip: l10n.navSettings,
              icon: const Icon(Icons.tune),
              onPressed: _limits,
            ),
          ],
        ),
        body: Column(
          children: [
            const AlertNotifySwitch(),
            const Divider(height: 1),
            Expanded(child: _list(l10n)),
          ],
        ),
      ),
    );
  }

  Widget _list(AppLocalizations l10n) {
    final theme = Theme.of(context);
    final text = ref.watch(activityTextProvider);
    final date = shortDateFormat(text.locale);
    final days = formatMinor(
      ActivityAlerts.days,
      decimals: 0,
      locale: text.locale,
    );
    return FutureBuilder(
          future: _alerts,
          builder: (context, loaded) {
            if (loaded.hasError) {
              return LoadErrorView(
                loaded.error!,
                loaded.stackTrace ?? StackTrace.empty,
              );
            }
            final data = loaded.data;
            if (data == null) return const SizedBox.shrink();
            if (data.alerts.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    l10n.actAlertsNone(days),
                    key: const ValueKey('alerts-none'),
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            return ListView.separated(
              key: const ValueKey('alerts-list'),
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: data.alerts.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final alert = data.alerts[index];
                final fresh = data.fresh.contains(alert.newestId);
                return ListTile(
                  key: ValueKey('alert-$index'),
                  leading: Badge(
                    isLabelVisible: fresh,
                    child: Icon(_icon(alert.kind)),
                  ),
                  title: Text(
                    capitalizeFirst(_words(text, alert), text.locale),
                    style: fresh
                        ? const TextStyle(fontWeight: FontWeight.bold)
                        : null,
                  ),
                  subtitle: Text(
                    date.format(alert.day),
                    style: theme.textTheme.bodySmall,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AuditLogScreen(filter: alert.filter),
                    ),
                  ),
                );
              },
            );
          },
        );
  }
}

/// "Notify me on this phone" (app 2.0.5): each device's own switch, for
/// whoever reads the alerts there. Below it, when the phone itself says no:
/// why nothing comes, and the way to allow it.
class AlertNotifySwitch extends ConsumerStatefulWidget {
  const AlertNotifySwitch({super.key});

  @override
  ConsumerState<AlertNotifySwitch> createState() => _AlertNotifySwitchState();
}

class _AlertNotifySwitchState extends ConsumerState<AlertNotifySwitch> {
  bool _busy = false;

  Future<void> _set(bool on) async {
    if (_busy) return;
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _busy = true);
    try {
      await container
          .read(settingsRepositoryProvider)
          .setString(SettingsKeys.alertNotify, on ? '1' : '0');
      container
        ..invalidate(alertNotifyProvider)
        ..invalidate(auditLogProvider);
      if (on) await _allow();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _allow() async {
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await container.read(nativeBridgeProvider).requestNotificationPermission();
    } on Object {
      // Stays blocked; the line stays.
    }
    container.invalidate(reportNotificationsAllowedProvider);
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(demoModeProvider)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final on = ref.watch(alertNotifyProvider).value ?? true;
    final allowed =
        ref.watch(reportNotificationsAllowedProvider).value ?? true;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SwitchListTile(
          key: const ValueKey('alerts-notify'),
          title: Text(l10n.actNotifyTitle),
          subtitle: Text(l10n.actNotifyHint),
          value: on,
          onChanged: _busy ? null : _set,
        ),
        if (on && !allowed)
          ListTile(
            key: const ValueKey('alerts-notify-blocked'),
            dense: true,
            leading: Icon(
              Icons.notifications_off_outlined,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text(l10n.debtReportNotificationsBlocked),
            trailing: TextButton(
              key: const ValueKey('alerts-notify-allow'),
              onPressed: _allow,
              child: Text(l10n.debtReportAllowNotifications),
            ),
          ),
      ],
    );
  }
}

/// Settings → Security → "Alerts".
class ActivityAlertsTile extends StatelessWidget {
  const ActivityAlertsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListTile(
      key: const ValueKey('setting-alerts'),
      leading: const Icon(Icons.notifications_active_outlined),
      title: Text(l10n.actSetTitle),
      subtitle: Text(l10n.actSetHint),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const ActivityAlertSettingsScreen(),
        ),
      ),
    );
  }
}

/// One alert on the settings page: a switch, and — while it is on — its limit.
class _Limit {
  _Limit(this.key, {this.percent = false, this.money = false, this.least = 1});

  final String key;
  final bool percent;
  final bool money;
  final int least;
  final field = TextEditingController();
  bool on = false;
  bool wrong = false;
}

/// WHAT THE OWNER IS TOLD ABOUT, each switched off or given its limit. The
/// shop's own settings: on a counter they are read only.
class ActivityAlertSettingsScreen extends ConsumerStatefulWidget {
  const ActivityAlertSettingsScreen({super.key});

  @override
  ConsumerState<ActivityAlertSettingsScreen> createState() =>
      _ActivityAlertSettingsScreenState();
}

class _ActivityAlertSettingsScreenState
    extends ConsumerState<ActivityAlertSettingsScreen> {
  final _voids = _Limit(SettingsKeys.alertVoids);
  final _discount = _Limit(SettingsKeys.alertDiscountBp, percent: true);
  final _discountAmount = _Limit(SettingsKeys.alertDiscountAmount, money: true);
  final _belowCost = _Limit(SettingsKeys.alertBelowCost);
  final _shortage = _Limit(SettingsKeys.alertShortage, money: true, least: 0);
  final _priceBack = _Limit(SettingsKeys.alertPriceBack);
  final _offline = _Limit(SettingsKeys.alertOffline, least: 30);
  final _pin = _Limit(SettingsKeys.alertPin);
  bool _summary = true;
  bool _loaded = false;
  bool _saving = false;
  int _decimals = 0;

  late final List<_Limit> _fields = [
    _voids,
    _discount,
    _discountAmount,
    _shortage,
    _priceBack,
    _offline,
    _pin,
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final limit in [..._fields, _belowCost]) {
      limit.field.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final stored = await ref.read(settingsRepositoryProvider).getAll();
    final base = await ref.read(baseCurrencyProvider.future);
    if (!mounted) return;
    String read(String key) =>
        stored[key] ?? SettingsKeys.defaults[key] ?? '';
    setState(() {
      _decimals = base.decimalPlaces;
      for (final limit in _fields) {
        final value = int.tryParse(read(limit.key));
        limit.on = value != null;
        // (Off now: what it would start with.)
        final shown =
            value ?? int.tryParse(SettingsKeys.defaults[limit.key] ?? '');
        limit.field.text = shown == null ? '' : _text(limit, shown);
      }
      // One switch for the two limits of a discount.
      _discount.on = _discount.on || _discountAmount.on;
      if (int.tryParse(read(SettingsKeys.alertDiscountBp)) == null &&
          _discountAmount.on) {
        _discount.field.text = '';
      }
      _belowCost.on = read(SettingsKeys.alertBelowCost) == '1';
      _summary = read(SettingsKeys.alertInSummary) == '1';
      _loaded = true;
    });
  }

  String _text(_Limit limit, int value) => limit.percent
      ? discountPercentText(value)
      : limit.money
          ? minorToInputText(value, decimals: _decimals)
          : '$value';

  /// What was typed, as it is stored; null = not a number that will do.
  int? _parse(_Limit limit) {
    final text = limit.field.text.trim();
    final value = limit.percent
        ? parseDiscountPercent(text)
        : parseAmountMinor(text, decimals: limit.money ? _decimals : 0);
    return value == null || value < limit.least ? null : value;
  }

  Future<void> _save() async {
    if (_saving) return;
    final values = <String, String>{
      SettingsKeys.alertBelowCost: _belowCost.on ? '1' : '0',
      SettingsKeys.alertInSummary: _summary ? '1' : '0',
    };
    var wrong = false;
    final discount = _discount.on;
    for (final limit in _fields) {
      final on = limit == _discountAmount ? discount : limit.on;
      limit.wrong = false;
      if (!on) {
        values[limit.key] = '';
        continue;
      }
      // Either limit of a discount is enough.
      if (limit == _discount || limit == _discountAmount) {
        final other = limit == _discount ? _discountAmount : _discount;
        if (limit.field.text.trim().isEmpty &&
            other.field.text.trim().isNotEmpty) {
          values[limit.key] = '';
          continue;
        }
        if (limit == _discountAmount && limit.field.text.trim().isEmpty) {
          values[limit.key] = '';
          continue;
        }
      }
      final value = _parse(limit);
      if (value == null) {
        limit.wrong = true;
        wrong = true;
      } else {
        values[limit.key] = '$value';
      }
    }
    if (wrong) return setState(() {});
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    try {
      await container.read(settingsRepositoryProvider).setMany(values);
      container
        ..invalidate(activityAlertsProvider)
        ..invalidate(auditLogProvider);
      if (navigator.mounted) navigator.pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final still = DeviceGate.isClient || _saving;

    Widget toggle(_Limit limit, IconData icon, String title) => SwitchListTile(
          key: ValueKey('alert-switch-${limit.key}'),
          secondary: Icon(icon),
          title: Text(title),
          value: limit.on,
          onChanged: still ? null : (on) => setState(() => limit.on = on),
        );

    Widget field(_Limit limit, String label) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: TextField(
            key: ValueKey('alert-limit-${limit.key}'),
            controller: limit.field,
            enabled: !still,
            keyboardType: TextInputType.numberWithOptions(
              decimal: limit.percent || limit.money,
            ),
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: label,
              border: const OutlineInputBorder(),
              errorText: limit.wrong ? l10n.actSetInvalid : null,
            ),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.actSetTitle)),
      body: HubOnlyBody(
        child: !_loaded
            ? const SizedBox.shrink()
            : ListView(
                key: const ValueKey('alerts-settings-list'),
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  toggle(_voids, Icons.block, l10n.actSetVoids),
                  if (_voids.on) field(_voids, l10n.actSetVoidsLimit),
                  toggle(_discount, Icons.percent, l10n.actSetDiscount),
                  if (_discount.on) ...[
                    field(_discount, l10n.actSetDiscountPercent),
                    field(_discountAmount, l10n.actSetDiscountAmount),
                  ],
                  toggle(
                    _belowCost,
                    Icons.trending_down,
                    l10n.actSetBelowCost,
                  ),
                  toggle(
                    _shortage,
                    Icons.money_off_outlined,
                    l10n.actSetShortage,
                  ),
                  if (_shortage.on) field(_shortage, l10n.actSetShortageLimit),
                  toggle(
                    _priceBack,
                    Icons.sell_outlined,
                    l10n.actSetPriceBack,
                  ),
                  if (_priceBack.on)
                    field(_priceBack, l10n.actSetPriceBackLimit),
                  toggle(_offline, Icons.cloud_off_outlined, l10n.actSetOffline),
                  if (_offline.on) field(_offline, l10n.actSetOfflineLimit),
                  toggle(_pin, Icons.gpp_maybe_outlined, l10n.actSetPin),
                  if (_pin.on) field(_pin, l10n.actSetPinLimit),
                  const Divider(),
                  SwitchListTile(
                    key: const ValueKey('alert-switch-summary'),
                    secondary: const Icon(Icons.summarize_outlined),
                    title: Text(l10n.actSetSummary),
                    value: _summary,
                    onChanged: still
                        ? null
                        : (on) => setState(() => _summary = on),
                  ),
                  if (!DeviceGate.isClient)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: FilledButton(
                        key: const ValueKey('alerts-save'),
                        onPressed: _saving ? null : _save,
                        child: Text(l10n.save),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
