import 'package:material_ui/material_ui.dart';

import '../../core/money/money_format.dart';
import '../../domain/models/profit.dart';
import '../../l10n/generated/app_localizations.dart';

/// A ratio in basis points as a percentage with ONE decimal, written the
/// way the language writes it: "23.5%", "٢٣٫٥%", "%23,5". Half-up, away
/// from zero for a negative margin.
String profitPercentText(AppLocalizations l10n, int basisPoints, String locale) {
  final tenths = (basisPoints.abs() + 5) ~/ 10;
  return l10n.percentValue(
    formatMinor(
      basisPoints < 0 ? -tenths : tenths,
      decimals: 1,
      locale: locale,
    ),
  );
}

/// The COVERAGE as a whole percentage, rounded DOWN: 99.6 % covered is
/// "99%" — "100%" is only ever said of sales that are covered entirely.
String coveragePercentText(
  AppLocalizations l10n,
  int basisPoints,
  String locale,
) =>
    l10n.percentValue(
      formatMinor(basisPoints ~/ 100, decimals: 0, locale: locale),
    );

/// "Margin 23.5%" of [figures], or null when nothing of it has a cost.
String? marginLine(AppLocalizations l10n, ProfitFigures figures, String locale) {
  final margin = figures.marginBp;
  if (margin == null || !figures.hasCost) return null;
  return l10n.profitMarginValue(profitPercentText(l10n, margin, locale));
}

/// The colour of a profit: the theme's primary, or its error colour for a
/// loss. Never the only signal — a loss also carries its minus sign.
Color profitColor(ThemeData theme, int amountMinor) =>
    amountMinor < 0 ? theme.colorScheme.error : theme.colorScheme.primary;

/// One figure of a profit card: its label (and a hint under it) at the
/// start, the amount at the end. The amount never takes more than half the
/// row and shrinks to fit, so a total in the billions at a large font is
/// still one line.
class ProfitFigureRow extends StatelessWidget {
  const ProfitFigureRow({
    super.key,
    required this.label,
    required this.value,
    this.hint,
    this.big = false,
    this.color,
    this.valueKey,
  });

  final String label;
  final String value;
  final String? hint;

  /// A headline figure (gross profit, net profit).
  final bool big;
  final Color? color;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: big
                      ? theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold)
                      : theme.textTheme.bodyMedium,
                ),
                if (hint != null)
                  Text(
                    hint!,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: Text(
                value,
                key: valueKey,
                maxLines: 1,
                style: (big
                        ? theme.textTheme.headlineSmall
                        : theme.textTheme.titleMedium)
                    ?.copyWith(fontWeight: FontWeight.bold, color: color),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One row of a profit table: a name, a line or two of facts under it, and
/// the figure the table is about at the end.
///
/// A row of its own rather than a `ListTile`: an amount in the millions as a
/// tile's `trailing` takes the whole tile and asserts.
class ProfitTableRow extends StatelessWidget {
  const ProfitTableRow({
    super.key,
    required this.title,
    required this.facts,
    required this.trailing,
    this.trailingColor,
    this.trailingMuted = false,
    this.onTap,
  });

  final String title;
  final String facts;
  final String trailing;
  final Color? trailingColor;

  /// The trailing text is a remark ("Cost unknown"), not an amount.
  final bool trailingMuted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                if (facts.isNotEmpty)
                  Text(
                    facts,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: Text(
                trailing,
                maxLines: 1,
                style: trailingMuted
                    ? theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline)
                    : theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: trailingColor,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
    return onTap == null ? row : InkWell(onTap: onTap, child: row);
  }
}

/// A titled card of rows.
class ProfitCard extends StatelessWidget {
  const ProfitCard({
    super.key,
    required this.title,
    required this.children,
    this.footer,
  });

  final String title;
  final List<Widget> children;

  /// A note under the rows.
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(title, style: theme.textTheme.titleSmall),
          ),
          ...children,
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                footer!,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
            )
          else
            const SizedBox(height: 4),
        ],
      ),
    );
  }
}

/// A small remark with an icon: the coverage, "includes archived days".
class ProfitNote extends StatelessWidget {
  const ProfitNote({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: theme.colorScheme.outline),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}
