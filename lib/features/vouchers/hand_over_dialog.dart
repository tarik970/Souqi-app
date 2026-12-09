import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/utils/normalize.dart';
import '../../core/widgets/load_error_view.dart';
import '../../data/sync/code_leases.dart';
import '../../l10n/generated/app_localizations.dart';

/// What the owner chose in [HandOverDialog].
class HandOverChoice {
  const HandOverChoice({required this.productId, required this.count});

  final int productId;
  final int count;
}

/// "HAND IT CARDS…" (app 1.4.3, `CodeLeases.handOver`) — the main device's
/// card stock → "Cards on each device" → a device's menu: which card, how
/// many. Says how many the main device has of the chosen card, and never
/// lets more than that through.
///
/// Pops a [HandOverChoice]; null when it is closed. Nothing is written
/// here — the caller asks for the PIN and saves.
///
/// (Owns its text controller for its whole life: a dialog is still on the
/// screen while its route goes away.)
class HandOverDialog extends ConsumerStatefulWidget {
  const HandOverDialog({
    super.key,
    required this.deviceName,
    this.held = false,
  });

  final String deviceName;

  /// The owner took this device's cards back: handing it cards ends that.
  final bool held;

  @override
  ConsumerState<HandOverDialog> createState() => _HandOverDialogState();
}

class _HandOverDialogState extends ConsumerState<HandOverDialog> {
  final TextEditingController _count = TextEditingController();
  late final Future<List<HandableCards>> _cards =
      CodeLeases(ref.read(databaseProvider).db).handable();
  int? _productId;
  String? _error;

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  HandableCards? _chosen(List<HandableCards> cards) {
    for (final card in cards) {
      if (card.productId == _productId) return card;
    }
    return cards.isEmpty ? null : cards.first;
  }

  void _submit(List<HandableCards> cards, String Function(int) number) {
    final l10n = AppLocalizations.of(context);
    final card = _chosen(cards);
    if (card == null) return;
    final count = int.tryParse(normalizeDigits(_count.text.trim()));
    if (count == null || count <= 0) {
      setState(() => _error = l10n.prodHandEnterNumber);
      return;
    }
    if (count > card.count) {
      setState(() => _error = l10n.prodHandTooMany(number(card.count)));
      return;
    }
    Navigator.of(context).pop(
      HandOverChoice(productId: card.productId, count: count),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    String number(int value) => formatMinor(value, decimals: 0, locale: locale);
    final small = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    return FutureBuilder<List<HandableCards>>(
      future: _cards,
      builder: (context, snapshot) {
        final cards = snapshot.data;
        final card = cards == null ? null : _chosen(cards);
        final Widget content;
        if (snapshot.hasError) {
          content = LoadErrorView(snapshot.error!, snapshot.stackTrace);
        } else if (cards == null) {
          // One small query: no spinner flashes by.
          content = const SizedBox(height: 48);
        } else if (card == null) {
          content = Text(
            l10n.prodHandNone,
            key: const ValueKey('hand-none'),
          );
        } else {
          content = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (cards.length == 1)
                Text(
                  card.name,
                  key: const ValueKey('hand-product-name'),
                  style: theme.textTheme.titleMedium,
                )
              else
                DropdownButtonFormField<int>(
                  key: const ValueKey('hand-product'),
                  initialValue: card.productId,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: l10n.prodHandProduct),
                  items: [
                    for (final option in cards)
                      DropdownMenuItem(
                        key: ValueKey('hand-product-${option.productId}'),
                        value: option.productId,
                        child: Text(
                          option.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (id) => setState(() {
                    _productId = id;
                    _error = null;
                  }),
                ),
              const SizedBox(height: 8),
              Text(
                l10n.prodHandHas(number(card.count)),
                key: const ValueKey('hand-has'),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('hand-count'),
                controller: _count,
                autofocus: true,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp('[0-9٠-٩۰-۹]')),
                  LengthLimitingTextInputFormatter(6),
                ],
                decoration: InputDecoration(
                  labelText: l10n.prodHandCount,
                  errorText: _error,
                  errorMaxLines: 3,
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onSubmitted: (_) => _submit(cards, number),
              ),
              const SizedBox(height: 12),
              Text(l10n.prodHandHint, style: small),
              if (widget.held) ...[
                const SizedBox(height: 8),
                Text(
                  l10n.prodHandHeld,
                  key: const ValueKey('hand-held'),
                  style: small,
                ),
              ],
            ],
          );
        }
        return AlertDialog(
          title: Text(l10n.prodHandTitle(widget.deviceName)),
          scrollable: true,
          content: content,
          actions: [
            TextButton(
              key: const ValueKey('hand-cancel'),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.cancel),
            ),
            if (card != null)
              FilledButton(
                key: const ValueKey('hand-confirm'),
                onPressed: () => _submit(cards!, number),
                child: Text(l10n.prodHandConfirm),
              ),
          ],
        );
      },
    );
  }
}
