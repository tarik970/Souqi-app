import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/providers.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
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
class HomeShiftCard extends ConsumerWidget {
  const HomeShiftCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!featureOn(Feature.shifts)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final language = ref.watch(appLocaleProvider).languageCode;
    final shift = ref.watch(currentShiftProvider).value;
    final now = ref.watch(clockProvider)();
    final words = screenWords(context, ref);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Card(
        key: const ValueKey('home-shift'),
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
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
                        shift == null ? l10n.shiftTitle : words.number(shift),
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
      ),
    );
  }
}
