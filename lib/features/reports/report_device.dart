import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/providers.dart';
import '../../data/sync/device_repository.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart' show clockProvider;
import '../sync/sync_providers.dart';
import '../sync/sync_text.dart';

/// REPORTS ACROSS DEVICES (app 1.4.1, several devices in one shop).
///
/// THE MAIN DEVICE holds every device's work and its reports cover all of
/// it; each report screen has ONE control ([ReportDeviceBar]) to narrow it
/// to a single device — the main device itself, or one of the others,
/// removed ones included (what a removed device sold stays sold).
///
/// A CLIENT holds what the main device sent it plus its own work — never
/// the others' newest. Its reports therefore show ITS OWN figures, with no
/// control, and say that the shop's are on the main device. The one
/// exception is what customers OWE: a balance is the shop's, the
/// credit-limit check needs it, and a client shows it as it last received
/// it — and says so.
///
/// A device ON ITS OWN has neither: the reports are what they always were.
///
/// The area a control belongs to. The choice is kept per area, for as long
/// as the app runs — the statistics and the profit report, which show the
/// same period, also show the same device.
enum ReportArea { stats, dailySummary, debtors, shifts }

/// What the main device chose for an area: null = all devices.
class ReportDeviceChoice extends Notifier<int?> {
  ReportDeviceChoice(this.area);

  final ReportArea area;

  @override
  int? build() => null;

  void choose(int? deviceNo) => state = deviceNo;
}

final reportDeviceChoiceProvider =
    NotifierProvider.family<ReportDeviceChoice, int?, ReportArea>(
  ReportDeviceChoice.new,
);

/// THE DEVICE WHOSE RECORDS THE REPORTS OF AN AREA COVER — what every
/// report provider hands its repository as `deviceNo`: null = every device
/// (a device on its own; the main device with "All devices"), a client's
/// own number on a client, the chosen device on the main device.
final reportDeviceProvider = Provider.family<int?, ReportArea>((ref, area) {
  if (DeviceGate.isClient) return DeviceGate.deviceNo;
  if (!DeviceGate.isHub) return null;
  return ref.watch(reportDeviceChoiceProvider(area));
});

/// How a device is called in a report: "Main device", "B · Counter 2",
/// "Counter 3 (removed)".
String reportDeviceLabel(AppLocalizations l10n, ShopDevice device) {
  final name = device.isHub
      ? l10n.syncMainDevice
      : (device.name.trim().isEmpty
          ? l10n.syncDeviceNo(device.deviceNo)
          : device.name.trim());
  final label = device.prefix.isEmpty ? name : '${device.prefix} · $name';
  return device.isActive ? label : l10n.reportDeviceRemoved(label);
}

/// [reportDeviceLabel] of device [deviceNo] among [devices]; a number the
/// list does not know (it never should) is still told: "Device 4".
String reportDeviceLabelOf(
  AppLocalizations l10n,
  List<ShopDevice> devices,
  int deviceNo,
) {
  for (final device in devices) {
    if (device.deviceNo == deviceNo) return reportDeviceLabel(l10n, device);
  }
  return deviceNo == 0 ? l10n.syncMainDevice : l10n.syncDeviceNo(deviceNo);
}

/// THE HEADER LINE OF A NARROWED REPORT'S OUTPUT (a shared text, a PDF):
/// "Device: B · Counter 2" — null for a report of the whole shop on a
/// device that is on its own or on the main device, where nothing is said.
/// On a client it is always there: what it shares is its own figures.
final reportDeviceLineProvider =
    FutureProvider.family<String?, ReportArea>((ref, area) async {
  final deviceNo = ref.watch(reportDeviceProvider(area));
  if (deviceNo == null) return null;
  final l10n = lookupAppLocalizations(ref.watch(appLocaleProvider));
  final devices = await ref.watch(shopDevicesProvider.future);
  return l10n.reportDeviceLine(reportDeviceLabelOf(l10n, devices, deviceNo));
});

/// One small line of explanation under a report's filters.
class ReportNote extends StatelessWidget {
  const ReportNote(this.text, {super.key, this.icon = Icons.info_outline});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

/// THE DEVICE CONTROL OF A REPORT SCREEN — one widget, three faces:
///
/// - on the MAIN DEVICE of a shop that has (or had) another device: a row
///   of chips, "All devices", "Main device", then each device;
/// - on a CLIENT: no control, one line — its own figures, the shop's are
///   on the main device (for [ReportArea.debtors]: the balances are the
///   shop's, as last received);
/// - on a device ON ITS OWN, and on a main device nobody ever joined:
///   nothing at all, not even a pixel.
class ReportDeviceBar extends ConsumerWidget {
  const ReportDeviceBar({
    super.key,
    required this.area,
    this.padding = const EdgeInsets.fromLTRB(12, 8, 12, 0),
  });

  final ReportArea area;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    if (DeviceGate.isClient) {
      return Padding(
        padding: padding.copyWith(left: 16, right: 16),
        child: ReportClientNote(area: area),
      );
    }
    if (!DeviceGate.isHub) return const SizedBox.shrink();
    final devices = ref.watch(shopDevicesProvider).value ?? const [];
    // Only the main device itself: there is nothing to choose between.
    if (devices.length < 2) return const SizedBox.shrink();
    final chosen = ref.watch(reportDeviceChoiceProvider(area));
    void choose(int? deviceNo) =>
        ref.read(reportDeviceChoiceProvider(area).notifier).choose(deviceNo);

    // A chip is never wider than most of the screen, however long the
    // device's name: the name is cut, the prefix before it stays.
    final widest = MediaQuery.sizeOf(context).width * 0.62;
    Widget chip(String key, String label, int? deviceNo) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: ChoiceChip(
            key: ValueKey(key),
            label: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: widest),
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            selected: chosen == deviceNo,
            onSelected: (_) => choose(deviceNo),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Scrolls sideways: a shop with five devices and long names never
        // pushes a chip off a small screen.
        SingleChildScrollView(
          key: ValueKey('report-device-bar-${area.name}'),
          scrollDirection: Axis.horizontal,
          padding: padding,
          child: Row(
            children: [
              chip('report-device-all', l10n.reportDeviceAll, null),
              for (final device in devices)
                chip(
                  'report-device-${device.deviceNo}',
                  reportDeviceLabel(l10n, device),
                  device.deviceNo,
                ),
            ],
          ),
        ),
        if (chosen != null && area == ReportArea.debtors)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: ReportNote(
              l10n.reportDeviceDebtorsNote,
              key: const ValueKey('report-device-debtors-note'),
            ),
          ),
      ],
    );
  }
}

/// WHAT A CLIENT SAYS ABOUT ITS FIGURES: "this phone's only, the shop's are
/// on the main device" — or, for what customers owe ([ReportArea.debtors]),
/// "the shop's balances, as last received", with when that was.
class ReportClientNote extends ConsumerWidget {
  const ReportClientNote({super.key, required this.area});

  final ReportArea area;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    if (area != ReportArea.debtors) {
      return ReportNote(
        area == ReportArea.shifts
            ? l10n.reportDeviceShiftsNote
            : l10n.reportDeviceOwnNote,
        key: const ValueKey('report-own-device-note'),
        icon: Icons.smartphone_outlined,
      );
    }
    // What customers owe: the shop's, as this phone last received it.
    final status = ref.watch(syncStatusProvider).value;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ReportNote(
          l10n.reportDeviceBalancesNote,
          key: const ValueKey('report-balances-note'),
          icon: Icons.sync_outlined,
        ),
        if (status?.lastSyncAt != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 24, top: 2),
            child: Text(
              syncLastSyncedText(
                l10n,
                status!.lastSyncAt,
                now: ref.watch(clockProvider)(),
                locale: ref.watch(appLocaleProvider).languageCode,
              ),
              key: const ValueKey('report-balances-synced'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

/// "Archived days are not counted when one device is chosen" — shown by a
/// report whose period has archived days while it is narrowed to a device.
class ReportArchivedLeftOutNote extends StatelessWidget {
  const ReportArchivedLeftOutNote({super.key});

  @override
  Widget build(BuildContext context) => ReportNote(
        AppLocalizations.of(context).reportDeviceArchivedNote,
        key: const ValueKey('report-archived-left-out'),
        icon: Icons.inventory_2_outlined,
      );
}
