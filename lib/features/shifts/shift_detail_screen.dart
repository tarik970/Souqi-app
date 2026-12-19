import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/hub_only_notice.dart';
import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/platform/native_bridge.dart';
import '../../core/widgets/load_error_view.dart';
import '../../data/sync/device_repository.dart';
import '../../domain/models/shift.dart';
import '../../domain/models/shift_z_report.dart';
import '../../l10n/generated/app_localizations.dart';
import '../a4/a4_output.dart';
import '../customers/customers_providers.dart';
import '../debts/debt_output.dart';
import '../invoice/invoice_providers.dart';
import '../invoice/output_messages.dart';
import '../reports/report_device.dart';
import '../sync/sync_providers.dart';
import '../users/user_session.dart';
import 'shift_paper.dart';
import 'shift_providers.dart';
import 'shift_screen.dart';
import 'shift_sheets.dart';
import 'shift_text.dart';
import 'shift_widgets.dart';

/// ONE SHIFT, everything about it: whose, when, each currency of its drawer
/// (what moved, expected, counted, over or short), its sales figures, the
/// cash movements with their reasons, the adjustments made since it was
/// closed, the note.
///
/// A CLOSED shift is never edited: "Adjustment" adds an entry beside it
/// (permission + audit). Its report — the Z-report — is printed and shared
/// from here: the receipt strip always, the A4 page too while the A4
/// feature is on.
///
/// An OPEN shift shows what moved so far (not under blind close) and can be
/// closed from here — somebody else's only by a user who manages shifts.
class ShiftDetailScreen extends ConsumerWidget {
  const ShiftDetailScreen({super.key, required this.shiftId});

  final int shiftId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    // Asked WITH the role's scope: a shift whoever is signed in may not see
    // does not come back at all — whichever way its number got here.
    final loaded = ref.watch(shiftByIdProvider(shiftId));
    final narrowed = !ref.watch(shiftReachProvider).isAll;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.shiftTitle)),
      body: loaded.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, stack) => LoadErrorView(e, stack),
        data: (shift) => shift == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    narrowed ? l10n.shxNotYours : l10n.shiftListEmpty,
                    key: const ValueKey('shift-detail-none'),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : _Detail(shift: shift),
      ),
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail({required this.shift});

  final Shift shift;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final words = screenWords(context, ref);
    final language = words.language;
    final currencies = ref.watch(shiftCurrencyTableProvider);
    final now = ref.watch(clockProvider)();
    final settings =
        ref.watch(shiftSettingsProvider).value ?? const ShiftSettings();
    final session = ref.watch(userSessionProvider);
    final names = {for (final user in session.users) user.id: user.name};
    final open = shift.isOpen;
    final hidden = open && expectedHidden(settings, session);
    final closedAt = shift.closedAt;
    final closedBy = shift.closedByName?.trim() ?? '';
    final summary = shift.summary;
    final note = shift.note?.trim() ?? '';
    final total = shift.differenceBaseMinor;
    final adjusted = shift.adjustedDifferenceBaseMinor;
    final movements = [
      for (final move in shift.movements)
        if (move.kind != CashMovementKind.adjustment) move,
    ];
    final adjustments = shift.adjustments.toList();
    final render = ref.watch(invoiceRenderContextProvider).value;
    final paper = open ? null : shiftReportPaper(shift, language: language);
    final muted = theme.textTheme.bodyMedium
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    // The main device of a shop with other devices says whose shift it is.
    final devices = DeviceGate.isHub
        ? ref.watch(shopDevicesProvider).value ?? const <ShopDevice>[]
        : const <ShopDevice>[];

    return ListView(
      key: const ValueKey('shift-detail'),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${words.number(shift)} · ${words.owner(shift)}',
                key: const ValueKey('shift-detail-title'),
                style: theme.textTheme.titleLarge,
              ),
              if (devices.length > 1)
                Text(
                  l10n.reportDeviceLine(
                    reportDeviceLabelOf(
                      l10n,
                      devices,
                      ZReport.deviceOf(shift),
                    ),
                  ),
                  key: const ValueKey('shift-detail-device'),
                  style: muted,
                ),
              Text(
                '${l10n.shiftReportOpened}: '
                '${shiftMoment(shift.openedAt, language)}',
                style: muted,
              ),
              if (closedAt != null)
                Text(
                  '${l10n.shiftReportClosed}: '
                  '${shiftMoment(closedAt, language)}',
                  style: muted,
                )
              else
                Text(l10n.shiftStatusOpen, style: muted),
              if (closedBy.isNotEmpty &&
                  closedBy != (shift.userName ?? '').trim())
                Text('${l10n.shiftReportClosedBy}: $closedBy', style: muted),
              if (shift.blindClose) Text(l10n.shiftReportBlind, style: muted),
            ],
          ),
        ),
        // The report is at the end of this page; nobody should have to look
        // for it (app 1.4.6).
        if (!open)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FilledButton.tonalIcon(
              key: const ValueKey('shift-detail-z'),
              onPressed: () => openShiftReport(context, shift.id),
              icon: const Icon(Icons.summarize_outlined),
              label: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(l10n.shxZTitle),
              ),
            ),
          ),
        if (total != null)
          ShiftBlock(
            key: const ValueKey('shift-detail-total'),
            children: [
              ShiftLineRow(
                (
                  label: l10n.shiftTotalDifference,
                  value: words.difference(total, shift.baseCurrencyCode),
                  strong: true,
                ),
                color: differenceColor(context, total),
              ),
              if (adjustments.isNotEmpty && adjusted != null)
                ShiftLineRow(
                  (
                    label: l10n.shiftAdjustedDifference,
                    value: words.difference(adjusted, shift.baseCurrencyCode),
                    strong: true,
                  ),
                  key: const ValueKey('shift-detail-adjusted'),
                  color: differenceColor(context, adjusted),
                ),
            ],
          ),
        for (final cash in shift.cash)
          ShiftCashCard(
            cash: cash,
            words: words,
            title: currencyTitle(currencies, cash.currencyCode, language),
            hideExpected: hidden,
          ),
        if (hidden)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Text(l10n.shiftBlindNote, style: theme.textTheme.bodySmall),
          ),
        if (summary != null)
          ShiftBlock(
            key: const ValueKey('shift-detail-summary'),
            children: [
              for (final line
                  in words.summary(summary, shift.baseCurrencyCode))
                ShiftLineRow(line),
            ],
          ),
        if (movements.isNotEmpty)
          ShiftBlock(
            key: const ValueKey('shift-detail-movements'),
            title: l10n.shiftReportMovements,
            children: [
              for (final move in movements)
                CashMovementTile(
                  move: move,
                  words: words,
                  now: now,
                  approvedByName: names[move.approvedByUserId],
                ),
            ],
          ),
        if (adjustments.isNotEmpty)
          ShiftBlock(
            key: const ValueKey('shift-detail-adjustments'),
            title: l10n.shiftReportAdjustments,
            children: [
              for (final move in adjustments)
                CashMovementTile(
                  move: move,
                  words: words,
                  now: now,
                  approvedByName: names[move.approvedByUserId],
                ),
            ],
          ),
        if (note.isNotEmpty)
          ShiftBlock(
            key: const ValueKey('shift-detail-note'),
            title: l10n.shiftNoteLabel,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(note),
              ),
            ],
          ),
        const SizedBox(height: 8),
        // SEVERAL DEVICES (app 1.4.1): a client opens, counts and corrects
        // ITS OWN shifts. One opened on another device is read here; it is
        // closed on that device and corrected on the main device — said
        // above the greyed button, never after the cash was counted.
        if (shiftOfAnotherDevice(shift))
          const HubOnlyBanner(
            key: ValueKey('shift-detail-hub-only'),
            margin: EdgeInsets.only(bottom: 8),
          ),
        if (open)
          FilledButton.icon(
            key: const ValueKey('shift-detail-close'),
            onPressed: shiftOfAnotherDevice(shift)
                ? null
                : () => closeShiftFlow(context, shift),
            icon: const Icon(Icons.lock_outline),
            label: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(l10n.shiftCloseAction),
            ),
          )
        else ...[
          OutlinedButton.icon(
            key: const ValueKey('shift-detail-adjust'),
            onPressed: shiftOfAnotherDevice(shift)
                ? null
                : () => cashMovementFlow(
                      context,
                      shift: shift,
                      kind: CashMovementKind.adjustment,
                    ),
            icon: const Icon(Icons.tune),
            label: Text(l10n.shiftAdjustAction),
          ),
          const SizedBox(height: 16),
          Text(l10n.shiftReportTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          PaperActions(paper: paper!),
          if (featureOn(Feature.a4)) ...[
            const SizedBox(height: 8),
            ShiftA4Actions(
              paper: shiftReportA4Paper(shift, language: language),
            ),
          ],
          const SizedBox(height: 16),
          if (render != null)
            LedgerPaperPreview(
              key: const ValueKey('shift-report-preview'),
              paper: paper,
              context_: render,
            ),
        ],
      ],
    );
  }
}

/// Opens the Z report of closed shift [shiftId].
void openShiftReport(BuildContext context, int shiftId) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ShiftReportScreen(shiftId: shiftId),
    ),
  );
}

/// THE Z REPORT OF ONE CLOSED SHIFT (app 1.4.6), straight away: print,
/// share — the strip and, with the A4 feature, the page — and the paper as
/// it comes out. The same report as at the end of [ShiftDetailScreen], and
/// with the same scope: a shift whoever is signed in may not see does not
/// come back.
class ShiftReportScreen extends ConsumerWidget {
  const ShiftReportScreen({super.key, required this.shiftId});

  final int shiftId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final loaded = ref.watch(shiftByIdProvider(shiftId));
    final narrowed = !ref.watch(shiftReachProvider).isAll;
    final words = screenWords(context, ref);
    final render = ref.watch(invoiceRenderContextProvider).value;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.shxZTitle)),
      body: loaded.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, stack) => LoadErrorView(e, stack),
        data: (shift) {
          if (shift == null || shift.isOpen) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  shift != null
                      ? l10n.shiftStatusOpen
                      : narrowed
                          ? l10n.shxNotYours
                          : l10n.shiftListEmpty,
                  key: const ValueKey('shift-report-none'),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final paper = shiftReportPaper(shift, language: words.language);
          return ListView(
            key: const ValueKey('shift-report'),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            children: [
              Text(
                '${words.number(shift)} · ${words.owner(shift)}',
                key: const ValueKey('shift-report-title'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              PaperActions(paper: paper),
              if (featureOn(Feature.a4)) ...[
                const SizedBox(height: 8),
                ShiftA4Actions(
                  paper: shiftReportA4Paper(shift, language: words.language),
                ),
              ],
              const SizedBox(height: 16),
              if (render != null)
                LedgerPaperPreview(
                  key: const ValueKey('shift-report-paper'),
                  paper: paper,
                  context_: render,
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The Z-report on A4: Print (the system print dialog) and Share as PDF.
/// Only while the A4 feature is on — beside the strip's own buttons, never
/// instead of them.
class ShiftA4Actions extends ConsumerStatefulWidget {
  const ShiftA4Actions({super.key, required this.paper});

  /// One shift's report, or the Z report of several.
  final A4Paper paper;

  @override
  ConsumerState<ShiftA4Actions> createState() => _ShiftA4ActionsState();
}

class _ShiftA4ActionsState extends ConsumerState<ShiftA4Actions> {
  bool _busy = false;

  Future<void> _run({required bool print}) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final output = ref.read(a4OutputProvider);
    final paper = widget.paper;
    setState(() => _busy = true);
    try {
      if (print) {
        if (!await output.printDocument(paper) && messenger.mounted) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(l10n.a4PrintUnavailable)));
        }
      } else {
        await output.sharePdf(paper);
      }
    } on OutputException catch (e) {
      if (mounted) showOutputError(context, ref, e);
    } catch (e) {
      // Anything unexpected (fonts, file system): never fail silently.
      if (mounted) {
        showOutputError(
          context,
          ref,
          OutputException(OutputFailure.unknown, '$e'),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('shift-a4-actions'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(l10n.shiftReportA4, style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        OutlinedButton.icon(
          key: const ValueKey('shift-a4-print'),
          onPressed: _busy ? null : () => _run(print: true),
          icon: const Icon(Icons.print_outlined),
          label: Text(l10n.a4Print),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const ValueKey('shift-a4-share'),
          onPressed: _busy ? null : () => _run(print: false),
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: Text(l10n.sharePdf),
        ),
      ],
    );
  }
}
