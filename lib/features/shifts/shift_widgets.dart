import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/providers.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/shift.dart';
import '../../l10n/generated/app_localizations.dart';
import '../reports/report_device.dart';
import '../users/user_session.dart';
import 'shift_providers.dart';
import 'shift_text.dart';

/// BLIND CLOSE: whether the expected cash of an OPEN shift stays off the
/// screen for whoever is signed in. With the setting on it does — but for a
/// user who may see and correct every shift (in a shop with users). Once a
/// shift is closed nothing of it is hidden.
bool expectedHidden(ShiftSettings settings, UserSession session) =>
    settings.blindClose &&
    !(session.multiUser && session.allows(Permission.manageShifts));

/// SEVERAL DEVICES (app 1.4.1): whether [shift] was opened on ANOTHER
/// device while this one is a client of the shop — it is read here, and
/// closed or corrected where it belongs. (`opened_device_id` is the
/// device's number as text.) False on the main device and on a device that
/// never paired.
bool shiftOfAnotherDevice(Shift shift) =>
    DeviceGate.isClient && shift.openedDeviceId != '${DeviceGate.deviceNo}';

/// THE DEVICE CONTROL OF THE SHIFT SCREENS — the list and the Z report —
/// AND WHAT A ROLE'S SCOPE LEAVES OF IT (app 1.4.5):
///
/// - the MAIN DEVICE, a user who sees every shift: the chips of the devices
///   ([ReportDeviceBar]; nothing while the shop has one device);
/// - a COUNTER: one line — this phone's shifts, every device's are on the
///   main device;
/// - a user whose role narrows the shifts: no chips, and one quiet line that
///   says so ("You see only what you recorded yourself." / "…on this
///   device.") — a short list is never mistaken for a quiet day.
///
/// A device on its own, a user who sees everything: nothing, not a pixel.
class ShiftReachBar extends ConsumerWidget {
  const ShiftReachBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final reach = ref.watch(shiftReachProvider);
    final note = reach.userId != null
        ? l10n.prmScopeNoteOwn
        // A counter already says "this phone's shifts only".
        : (reach.deviceNo != null && DeviceGate.isHub
            ? l10n.prmScopeNoteDevice
            : null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (DeviceGate.isClient || reach.isAll)
          const ReportDeviceBar(
            area: ReportArea.shifts,
            padding: EdgeInsets.fromLTRB(12, 4, 12, 0),
          ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: ReportNote(
              note,
              key: const ValueKey('shift-scope-note'),
              icon: Icons.visibility_outlined,
            ),
          ),
      ],
    );
  }
}

/// The words of the screens, in the app language.
ShiftWords screenWords(BuildContext context, WidgetRef ref) {
  final language = ref.watch(appLocaleProvider).languageCode;
  return ShiftWords(
    AppLocalizations.of(context),
    language: language,
    money: screenMoney(ref.watch(shiftCurrencyTableProvider), language),
  );
}

/// What a currency is called on a card: its name, or its code.
String currencyTitle(
  Map<String, Currency> currencies,
  String code,
  String language,
) {
  final name = currencies[code]?.nameFor(language).trim() ?? '';
  return name.isEmpty ? code : '$name · $code';
}

/// "label ........ value": the label takes what is left of the line and
/// wraps; the value keeps to the end edge and wraps only when it must.
class ShiftLineRow extends StatelessWidget {
  const ShiftLineRow(this.line, {super.key, this.small = false, this.color});

  final ShiftLine line;
  final bool small;

  /// The colour of the value (over / short).
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = small ? theme.textTheme.bodySmall : theme.textTheme.bodyLarge;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              line.label,
              style: line.strong
                  ? style?.copyWith(fontWeight: FontWeight.bold)
                  : style?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              line.value,
              textAlign: TextAlign.end,
              style: style?.copyWith(
                fontWeight: line.strong ? FontWeight.bold : FontWeight.w500,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A card with a title over its lines.
class ShiftBlock extends StatelessWidget {
  const ShiftBlock({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Over is the primary colour, short the error colour, exact the default.
Color? differenceColor(BuildContext context, int? differenceMinor) {
  if (differenceMinor == null || differenceMinor == 0) return null;
  final scheme = Theme.of(context).colorScheme;
  return differenceMinor > 0 ? scheme.primary : scheme.error;
}

/// One currency of a shift: what moved, what is expected — and, closed,
/// what was counted and the difference.
class ShiftCashCard extends StatelessWidget {
  const ShiftCashCard({
    super.key,
    required this.cash,
    required this.words,
    required this.title,
    this.hideExpected = false,
  });

  final ShiftCash cash;
  final ShiftWords words;
  final String title;

  /// Blind close: only the opening cash is shown.
  final bool hideExpected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final flow = words.flow(cash.flow);
    return ShiftBlock(
      key: ValueKey('shift-cash-${cash.currencyCode}'),
      title: title,
      children: [
        if (hideExpected)
          ShiftLineRow(flow.first)
        else ...[
          for (final line in flow)
            ShiftLineRow(
              line,
              key: line.strong
                  ? ValueKey('shift-expected-${cash.currencyCode}')
                  : null,
            ),
          for (final line in words.counted(cash))
            ShiftLineRow(
              line,
              key: ValueKey(
                line.label == l10n.shiftCounted
                    ? 'shift-counted-${cash.currencyCode}'
                    : 'shift-difference-${cash.currencyCode}',
              ),
              color: line.strong
                  ? differenceColor(context, cash.differenceMinor)
                  : null,
            ),
          for (final line in words.denominations(cash))
            ShiftLineRow(line, small: true),
        ],
      ],
    );
  }
}

/// A cash movement as a list line: what, when, why, how much — and who
/// allowed it.
class CashMovementTile extends StatelessWidget {
  const CashMovementTile({
    super.key,
    required this.move,
    required this.words,
    required this.now,
    this.approvedByName,
  });

  final CashMovement move;
  final ShiftWords words;
  final DateTime now;
  final String? approvedByName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final approved = approvedByName?.trim() ?? '';
    final who = move.userName?.trim() ?? '';
    return Padding(
      key: ValueKey('cash-move-${move.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  words.movementKind(move.kind),
                  style: theme.textTheme.bodyLarge,
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  words.movementAmount(move),
                  textAlign: TextAlign.end,
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          Text(move.reason, style: theme.textTheme.bodyMedium),
          Text(
            [
              shiftSince(move.createdAt, now, words.language),
              if (who.isNotEmpty) who,
              if (approved.isNotEmpty) l10n.shiftApprovedBy(approved),
            ].join(' · '),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
