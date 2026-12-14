import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../domain/models/shift.dart';
import '../../domain/models/shift_z_report.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import '../reports/report_device.dart';
import '../sync/sync_providers.dart';
import 'shift_list_screen.dart';
import 'shift_providers.dart';
import 'shift_screen.dart';
import 'shift_text.dart';
import 'shift_widgets.dart';

/// The home screen's way into "Shift": whether one is open ("Shift 12 ·
/// open since 09:05") or not, and a tap opens the shift screen.
///
/// Nothing at all — no height — while the feature is off: a shop that does
/// not use shifts sees the home screen it always saw. A card of its own, not
/// a tile, so that no tile changes its place.
///
/// SEVERAL DEVICES (app 1.4.5): the first line stays the shift of whoever
/// is signed in on THIS device — the drawer in front of them. Under it, on
/// a device of a shop, the OTHER OPEN SHIFTS: on the main device every
/// other device's (and the other users' on this one), each with its device,
/// its user and since when; a tap opens the list of shifts on "Open". The
/// main device used to say "No shift open" while a counter was selling into
/// one. A user sees there what their role's scope for shifts allows
/// ([otherOpenShiftsProvider]). A device that never paired shows none of
/// it.
class HomeShiftCard extends ConsumerWidget {
  const HomeShiftCard({super.key});

  /// The other open shifts are named up to this many; then "More: 2".
  static const int namedOthers = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!featureOn(Feature.shifts)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final language = ref.watch(appLocaleProvider).languageCode;
    final shift = ref.watch(currentShiftProvider).value;
    final now = ref.watch(clockProvider)();
    final words = screenWords(context, ref);
    final others = DeviceGate.isPaired
        ? ref.watch(otherOpenShiftsProvider).value ?? const <Shift>[]
        : const <Shift>[];

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Card(
        key: const ValueKey('home-shift'),
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              key: const ValueKey('home-shift-own'),
              onTap: () => openShiftScreen(context),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(
                      Icons.point_of_sale_outlined,
                      size: 36,
                      color: shift != null
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outline,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            shift == null
                                ? l10n.shiftTitle
                                : words.number(shift),
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: theme.colorScheme.outline),
                          ),
                          Text(
                            shift == null
                                ? l10n.shiftNone
                                : l10n.shiftOpenSince(
                                    shiftSince(shift.openedAt, now, language),
                                  ),
                            key: const ValueKey('home-shift-state'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right),
                  ],
                ),
              ),
            ),
            if (others.isNotEmpty) ...[
              const Divider(height: 1),
              _OtherOpenShifts(shifts: others, now: now, language: language),
            ],
          ],
        ),
      ),
    );
  }
}

/// "Other open shifts: 2" and who they are; a tap opens the list of shifts
/// showing the open ones.
class _OtherOpenShifts extends ConsumerWidget {
  const _OtherOpenShifts({
    required this.shifts,
    required this.now,
    required this.language,
  });

  final List<Shift> shifts;
  final DateTime now;
  final String language;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // On the main device a line says where; a counter only lists its own.
    final devices = DeviceGate.isHub
        ? ref.watch(shopDevicesProvider).value ?? const []
        : null;
    String count(int value) =>
        formatMinor(value, decimals: 0, locale: language);
    String line(Shift shift) {
      final user = shift.userName?.trim() ?? '';
      return [
        if (devices != null)
          reportDeviceLabelOf(l10n, devices, ZReport.deviceOf(shift)),
        if (user.isNotEmpty) user,
        shiftSince(shift.openedAt, now, language),
      ].join(' · ');
    }

    final named = shifts.take(HomeShiftCard.namedOthers).toList();
    final muted = theme.textTheme.bodyMedium
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return InkWell(
      key: const ValueKey('home-shift-others'),
      onTap: () {
        // The list opens on what this card counted — every device's open
        // shifts — not on the one device somebody chose there earlier (the
        // choice lives as long as the app runs).
        if (DeviceGate.isHub) {
          ref
              .read(reportDeviceChoiceProvider(ReportArea.shifts).notifier)
              .choose(null);
        }
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const ShiftListScreen(initialOpen: true),
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.shxOtherOpen(count(shifts.length)),
                    key: const ValueKey('home-shift-others-count'),
                    style: theme.textTheme.titleSmall,
                  ),
                  for (final shift in named)
                    Text(
                      line(shift),
                      key: ValueKey('home-shift-other-${shift.id}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                  if (shifts.length > named.length)
                    Text(
                      l10n.shxOtherOpenMore(
                        count(shifts.length - named.length),
                      ),
                      key: const ValueKey('home-shift-others-more'),
                      style: muted,
                    ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}
