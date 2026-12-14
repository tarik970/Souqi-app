import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/widgets/load_error_view.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/shift.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import 'close_shift_screen.dart';
import 'shift_list_screen.dart';
import 'shift_providers.dart';
import 'shift_sheets.dart';
import 'shift_text.dart';
import 'shift_widgets.dart';

/// Opens "Shift" — nothing at all while the feature is off.
Future<void> openShiftScreen(BuildContext context) async {
  if (!featureOn(Feature.shifts)) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const ShiftScreen()),
  );
}

/// CLOSING [shift]: one's own with the permission to close one's shift
/// (its own since app 1.4.5), somebody else's only with the one to manage
/// shifts (a user without it can ask a manager). Then the counting screen.
Future<void> closeShiftFlow(BuildContext context, Shift shift) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final navigator = Navigator.of(context);
  final session = container.read(userSessionProvider);
  final own = !session.multiUser || shift.userId == session.currentId;
  // (Whoever manages the shifts closes their own without a second
  // permission.)
  if (!await authorize(
    context,
    own && !session.allows(Permission.manageShifts)
        ? Permission.closeShift
        : Permission.manageShifts,
  )) {
    return;
  }
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => CloseShiftScreen(shiftId: shift.id),
    ),
  );
}

/// THE SHIFT of whoever is signed in: open one, or — while one is open —
/// what is in the drawer, cash in and cash out, and closing it. The way to
/// every past shift is in the app bar.
class ShiftScreen extends ConsumerStatefulWidget {
  const ShiftScreen({super.key});

  @override
  ConsumerState<ShiftScreen> createState() => _ShiftScreenState();
}

class _ShiftScreenState extends ConsumerState<ShiftScreen> {
  @override
  void initState() {
    super.initState();
    // The open shift is kept in memory for the sale screen, which only
    // needs to know that there is one; its figures move with every sale.
    // Opening this screen reads them again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(currentShiftProvider);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final current = ref.watch(currentShiftProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.shiftTitle),
        actions: [
          IconButton(
            key: const ValueKey('shift-history'),
            tooltip: l10n.shiftHistory,
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ShiftListScreen()),
            ),
          ),
        ],
      ),
      body: current.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, stack) => LoadErrorView(e, stack),
        data: (shift) =>
            shift == null ? const _NoShift() : _OpenShift(shift: shift),
      ),
    );
  }
}

class _NoShift extends StatelessWidget {
  const _NoShift();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return ListView(
      key: const ValueKey('shift-none'),
      padding: const EdgeInsets.all(16),
      children: [
        const SizedBox(height: 24),
        Icon(
          Icons.point_of_sale_outlined,
          size: 56,
          color: theme.colorScheme.outline,
        ),
        const SizedBox(height: 12),
        Text(
          l10n.shiftNone,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          key: const ValueKey('shift-open'),
          onPressed: () => openShiftFlow(context),
          icon: const Icon(Icons.play_arrow),
          label: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(l10n.shiftOpenAction),
          ),
        ),
      ],
    );
  }
}

class _OpenShift extends ConsumerWidget {
  const _OpenShift({required this.shift});

  final Shift shift;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final words = screenWords(context, ref);
    final currencies = ref.watch(shiftCurrencyTableProvider);
    final now = ref.watch(clockProvider)();
    final settings =
        ref.watch(shiftSettingsProvider).value ?? const ShiftSettings();
    final session = ref.watch(userSessionProvider);
    final hidden = expectedHidden(settings, session);
    final names = {for (final user in session.users) user.id: user.name};
    final moves = shift.movements.reversed.toList();

    return ListView(
      key: const ValueKey('shift-open-body'),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  words.number(shift),
                  if ((shift.userName ?? '').trim().isNotEmpty)
                    shift.userName!.trim(),
                ].join(' · '),
                key: const ValueKey('shift-open-title'),
                style: theme.textTheme.titleLarge,
              ),
              Text(
                l10n.shiftOpenSince(
                  shiftSince(shift.openedAt, now, words.language),
                ),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        for (final cash in shift.cash)
          ShiftCashCard(
            cash: cash,
            words: words,
            title: currencyTitle(currencies, cash.currencyCode, words.language),
            hideExpected: hidden,
          ),
        if (hidden)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Text(
              l10n.shiftBlindNote,
              key: const ValueKey('shift-blind-note'),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        const SizedBox(height: 8),
        // One under the other: two long words side by side do not fit a
        // small phone at a large font.
        OutlinedButton.icon(
          key: const ValueKey('shift-cash-in'),
          onPressed: () => cashMovementFlow(
            context,
            shift: shift,
            kind: CashMovementKind.cashIn,
          ),
          icon: const Icon(Icons.add),
          label: Text(l10n.shiftCashIn),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const ValueKey('shift-cash-out'),
          onPressed: () => cashMovementFlow(
            context,
            shift: shift,
            kind: CashMovementKind.cashOut,
          ),
          icon: const Icon(Icons.remove),
          label: Text(l10n.shiftCashOut),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const ValueKey('shift-close'),
          onPressed: () => closeShiftFlow(context, shift),
          icon: const Icon(Icons.lock_outline),
          label: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(l10n.shiftCloseAction),
          ),
        ),
        if (moves.isNotEmpty)
          ShiftBlock(
            key: const ValueKey('shift-movements'),
            title: l10n.shiftReportMovements,
            children: [
              for (final move in moves)
                CashMovementTile(
                  move: move,
                  words: words,
                  now: now,
                  approvedByName: names[move.approvedByUserId],
                ),
            ],
          ),
      ],
    );
  }
}
