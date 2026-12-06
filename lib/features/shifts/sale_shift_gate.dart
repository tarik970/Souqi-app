import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../domain/models/shift.dart';
import '../../l10n/generated/app_localizations.dart';
import 'shift_providers.dart';
import 'shift_sheets.dart';

/// SELLING AND THE SHIFT (app 1.3.0) — everything the sale screen knows
/// about shifts is in this file; the screen itself has two lines.
///
/// THE RULE THAT COMES FIRST: A CASH SALE IS ONE TAP ON SAVE. With a shift
/// open — the normal state of a shop that uses shifts — nothing here shows
/// anything, asks anything or waits for the database: the open shift is
/// already in memory ([currentShiftProvider]) and [ensureShiftForSale]
/// answers at once. With shifts off (the license, or the shop's own switch)
/// nothing here even looks.
///
/// Only when shifts are on AND none is open:
/// - [SaleShiftBanner] says so on the sale screen, with "Open shift";
/// - Save asks, by the shop's setting:
///   - PROMPT: open one now, or sell without a shift. The question is asked
///     ONCE — "sell without" is remembered until a shift is opened or
///     closed, or somebody else signs in — and that sale belongs to no
///     shift;
///   - FORBID: the sale is not saved; the way on is "Open shift".
///   After a shift was opened from the question, the sale that was being
///   saved IS saved — the seller tapped Save once and is not asked to again.

/// What the seller answered.
enum NoShiftChoice { open, without }

/// "No shift is open" at Save. Pops a [NoShiftChoice], or null when closed.
class NoShiftDialog extends StatelessWidget {
  const NoShiftDialog({super.key, required this.rule});

  final NoShiftRule rule;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final forbid = rule == NoShiftRule.forbid;
    return AlertDialog(
      key: const ValueKey('no-shift-dialog'),
      scrollable: true,
      title: Text(l10n.shiftSaleBanner),
      content: Text(
        forbid ? l10n.shiftSaleForbidBody : l10n.shiftSalePromptBody,
        key: const ValueKey('no-shift-message'),
      ),
      // One under the other: three buttons with words this long never fit
      // one row of a phone.
      actionsOverflowButtonSpacing: 4,
      actions: [
        TextButton(
          key: const ValueKey('no-shift-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        if (!forbid)
          TextButton(
            key: const ValueKey('no-shift-without'),
            onPressed: () => Navigator.of(context).pop(NoShiftChoice.without),
            child: Text(l10n.shiftSaleWithout),
          ),
        FilledButton(
          key: const ValueKey('no-shift-open'),
          onPressed: () => Navigator.of(context).pop(NoShiftChoice.open),
          child: Text(l10n.shiftOpenAction),
        ),
      ],
    );
  }
}

/// Called by Save, before anything is written: true = go on and save.
///
/// The caller checks `featureOn(Feature.shifts)` first, so that a shop
/// without shifts does not even enter here.
Future<bool> ensureShiftForSale(BuildContext context) async {
  if (!featureOn(Feature.shifts)) return true;
  final container = ProviderScope.containerOf(context, listen: false);
  final Shift? shift;
  final ShiftSettings settings;
  try {
    // In memory while the sale screen is open (its banner watches it).
    shift = await container.read(currentShiftProvider.future);
    if (shift != null) return true;
    settings = await container.read(shiftSettingsProvider.future);
  } on Object {
    // The shift could not be read: the sale is not what pays for that.
    return true;
  }
  if (settings.noShiftRule == NoShiftRule.prompt &&
      container.read(noShiftAcceptedProvider)) {
    return true;
  }
  if (!context.mounted) return false;
  final choice = await showDialog<NoShiftChoice>(
    context: context,
    builder: (_) => NoShiftDialog(rule: settings.noShiftRule),
  );
  switch (choice) {
    case null:
      return false;
    case NoShiftChoice.without:
      container.read(noShiftAcceptedProvider.notifier).accept();
      return true;
    case NoShiftChoice.open:
      if (!context.mounted) return false;
      return await openShiftFlow(context, announce: false) != null;
  }
}

/// The line on the sale screen while shifts are on and none is open — and
/// nothing at all (no height) in every other case, and while the keyboard
/// is up: typing a search needs the room.
///
/// ALWAYS the same widget in the same place of the sale screen's column:
/// that column matches its children by position (see the note there).
class SaleShiftBanner extends ConsumerWidget {
  const SaleShiftBanner({super.key, this.collapsed = false});

  /// The keyboard is up: the banner gives its line to the search results.
  /// Told by the sale screen, which reads the inset ABOVE its Scaffold — the
  /// Scaffold hides it from its own body, where this banner lives.
  final bool collapsed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!featureOn(Feature.shifts)) return const SizedBox.shrink();
    final current = ref.watch(currentShiftProvider);
    final none = current.hasValue && current.value == null;
    if (!none || collapsed) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey('sale-shift-banner'),
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 2, 4, 2),
        child: Row(
          children: [
            Icon(
              Icons.point_of_sale_outlined,
              size: 20,
              color: scheme.onSecondaryContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l10n.shiftSaleBanner,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.onSecondaryContainer),
              ),
            ),
            TextButton(
              key: const ValueKey('sale-shift-open'),
              onPressed: () => openShiftFlow(context, announce: false),
              child: Text(l10n.shiftOpenAction),
            ),
          ],
        ),
      ),
    );
  }
}
