import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/numeric_input.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/repositories/shift_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/shift.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_widgets.dart';
import '../users/user_session.dart';
import 'shift_detail_screen.dart';
import 'shift_providers.dart';
import 'shift_text.dart';
import 'shift_widgets.dart';

/// What the cashier typed for one currency: the total, or the pieces of
/// each note. Owns its controllers; the screen disposes it.
class _Count {
  final amount = TextEditingController();
  final Map<int, TextEditingController> pieces = {};
  bool byNotes = false;
  String? error;

  TextEditingController piecesOf(int face) =>
      pieces.putIfAbsent(face, TextEditingController.new);

  void dispose() {
    amount.dispose();
    for (final controller in pieces.values) {
      controller.dispose();
    }
  }
}

/// "Close the shift?" — closing cannot be undone.
///
/// Pops true to close.
class CloseShiftConfirmDialog extends StatelessWidget {
  const CloseShiftConfirmDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('close-shift-confirm'),
      scrollable: true,
      title: Text(l10n.shiftCloseConfirmTitle),
      content: Text(l10n.shiftCloseConfirmBody),
      actions: [
        TextButton(
          key: const ValueKey('close-shift-confirm-cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('close-shift-confirm-ok'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.shiftCloseAction),
        ),
      ],
    );
  }
}

/// CLOSING A SHIFT: the cash counted in each currency of the drawer — one
/// amount, or note by note — beside what the drawer should hold and the
/// difference, live. With BLIND CLOSE on, nothing but the count is on the
/// screen: the expected cash and the difference are shown once the count is
/// confirmed, on the closed shift's page.
///
/// Whoever opens this page was asked already (`closeShiftFlow`).
class CloseShiftScreen extends ConsumerStatefulWidget {
  const CloseShiftScreen({super.key, required this.shiftId});

  final int shiftId;

  @override
  ConsumerState<CloseShiftScreen> createState() => _CloseShiftScreenState();
}

class _CloseShiftScreenState extends ConsumerState<CloseShiftScreen> {
  // Owned by this page for its whole life.
  final Map<String, _Count> _counts = {};
  final _note = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    for (final count in _counts.values) {
      count.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  _Count _countOf(String code) => _counts.putIfAbsent(code, _Count.new);

  /// What was counted in [code], or null while it is not a count yet.
  ShiftCount? _read(String code, Currency? currency, List<int> faces) {
    final count = _countOf(code);
    if (count.byNotes && faces.isNotEmpty) {
      final pieces = <int, int>{};
      for (final face in faces) {
        final text = count.piecesOf(face).text.trim();
        if (text.isEmpty) continue;
        final n = parseAmountMinor(text, decimals: 0);
        if (n == null || n < 0) return null;
        pieces[face] = n;
      }
      // Nothing typed at all is not "an empty drawer": that is a 0 in one
      // of the fields, as it is a 0 in the amount.
      if (pieces.isEmpty) return null;
      return ShiftCount.byDenomination(code, pieces);
    }
    final text = count.amount.text.trim();
    if (text.isEmpty) return null;
    final minor =
        parseAmountMinor(text, decimals: currency?.decimalPlaces ?? 0);
    if (minor == null || minor < 0) return null;
    return ShiftCount(currencyCode: code, countedMinor: minor);
  }

  Future<void> _close(
    Shift shift,
    ShiftSettings settings,
    Map<String, Currency> currencies, {
    required bool blind,
  }) async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    final counts = <ShiftCount>[];
    var missing = false;
    for (final cash in shift.cash) {
      final code = cash.currencyCode;
      final count = _read(code, currencies[code], settings.facesOf(code));
      _countOf(code).error = count == null ? l10n.shiftCountInvalid : null;
      if (count == null) {
        missing = true;
      } else {
        counts.add(count);
      }
    }
    setState(() {});
    if (missing) return;

    // Taken before the first await: the page may be gone when it ends.
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const CloseShiftConfirmDialog(),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    // The closed shift; a currency code = it moved meanwhile and was not
    // counted; false = somebody closed it already; null = the write failed.
    final result = await runSave<Object>(context, what: 'close shift', () async {
      try {
        return await container.read(shiftRepositoryProvider).close(
              shift.id,
              counts: counts,
              note: _note.text,
              blind: blind,
            );
      } on CurrencyNotCountedException catch (e) {
        return e.currencyCode;
      } on ShiftClosedException {
        return false;
      }
    });
    refreshShiftData(container);
    if (result is Shift || result == false) {
      // Whoever closed their own shift goes home: the next start of the app
      // asks who is selling (app 1.4.6).
      if (result is Shift) {
        final session = container.read(userSessionProvider);
        if (session.multiUser && session.currentId == result.userId) {
          unawaited(
            container.read(userSessionProvider.notifier).remember(false),
          );
        }
      }
      if (result is Shift && messenger.mounted) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.shiftClosedMessage)));
      }
      // The counting page gives way to the closed shift: its figures, and
      // its report to print.
      if (navigator.mounted) {
        await navigator.pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => ShiftDetailScreen(shiftId: shift.id),
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (result is String) {
        // A sale in another currency came in while the count was typed: its
        // line is on the page now (the shift was read again).
        _countOf(result).error = l10n.shiftCountRequired(result);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final loaded = ref.watch(shiftByIdProvider(widget.shiftId));
    final settings = ref.watch(shiftSettingsProvider).value;
    final currencies = ref.watch(shiftCurrencyTableProvider);
    final session = ref.watch(userSessionProvider);
    final words = screenWords(context, ref);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.shiftCloseTitle)),
      body: loaded.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, stack) => LoadErrorView(e, stack),
        data: (shift) {
          if (shift == null || settings == null) {
            return const SizedBox.shrink();
          }
          if (!shift.isOpen) {
            return Center(child: Text(l10n.shiftClosedMessage));
          }
          final blind = settings.blindClose;
          final hidden = expectedHidden(settings, session);
          final single = shift.cash.length == 1;
          return ListView(
            key: const ValueKey('close-shift-body'),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Text(
                  [
                    words.number(shift),
                    if ((shift.userName ?? '').trim().isNotEmpty)
                      shift.userName!.trim(),
                  ].join(' · '),
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (hidden)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  child: Text(
                    l10n.shiftBlindNote,
                    key: const ValueKey('close-shift-blind-note'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              for (final cash in shift.cash)
                _CountCard(
                  cash: cash,
                  count: _countOf(cash.currencyCode),
                  currency: currencies[cash.currencyCode],
                  faces: settings.facesOf(cash.currencyCode),
                  words: words,
                  title: currencyTitle(
                    currencies,
                    cash.currencyCode,
                    words.language,
                  ),
                  single: single,
                  hidden: hidden,
                  enabled: !_saving,
                  counted: _read(
                    cash.currencyCode,
                    currencies[cash.currencyCode],
                    settings.facesOf(cash.currencyCode),
                  ),
                  onChanged: () => setState(
                    () => _countOf(cash.currencyCode).error = null,
                  ),
                  onToggle: () => setState(() {
                    final count = _countOf(cash.currencyCode);
                    count
                      ..byNotes = !count.byNotes
                      ..error = null;
                  }),
                ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('close-shift-note'),
                controller: _note,
                enabled: !_saving,
                minLines: 1,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: l10n.noteOptional,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey('close-shift-save'),
                onPressed: _saving
                    ? null
                    : () => _close(shift, settings, currencies, blind: blind),
                icon: const Icon(Icons.lock_outline),
                label: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(l10n.shiftCloseAction),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CountCard extends StatelessWidget {
  const _CountCard({
    required this.cash,
    required this.count,
    required this.currency,
    required this.faces,
    required this.words,
    required this.title,
    required this.single,
    required this.hidden,
    required this.enabled,
    required this.counted,
    required this.onChanged,
    required this.onToggle,
  });

  final ShiftCash cash;
  final _Count count;
  final Currency? currency;
  final List<int> faces;
  final ShiftWords words;
  final String title;
  final bool single;
  final bool hidden;
  final bool enabled;

  /// What the fields say right now; null = not a count yet.
  final ShiftCount? counted;
  final VoidCallback onChanged;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final code = cash.currencyCode;
    final byNotes = count.byNotes && faces.isNotEmpty;
    final symbol = currency == null || currency!.symbol.isEmpty
        ? code
        : currency!.symbol;
    final counted = this.counted;
    final difference = counted == null
        ? null
        : overShortMinor(
            countedMinor: counted.countedMinor,
            expectedMinor: cash.expectedMinor,
          );

    return ShiftBlock(
      key: ValueKey('close-shift-$code'),
      title: title,
      children: [
        if (!hidden)
          for (final line in words.flow(cash.flow))
            ShiftLineRow(
              line,
              key: line.strong ? ValueKey('close-shift-expected-$code') : null,
            ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: byNotes
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final face in faces)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${words.money(face, code)} ×',
                                style: theme.textTheme.bodyLarge,
                              ),
                            ),
                            const SizedBox(width: 12),
                            SizedBox(
                              width: 96,
                              child: SelectAllOnFocus(
                                controller: count.piecesOf(face),
                                child: TextField(
                                  key: ValueKey('close-shift-$code-$face'),
                                  controller: count.piecesOf(face),
                                  enabled: enabled,
                                  keyboardType: TextInputType.number,
                                  textDirection: TextDirection.ltr,
                                  textAlign: TextAlign.center,
                                  textInputAction: TextInputAction.next,
                                  onChanged: (_) => onChanged(),
                                  decoration: const InputDecoration(
                                    hintText: '0',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (count.error != null)
                      Text(
                        count.error!,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.error),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        l10n.shiftCountTotal(
                          counted == null
                              ? '—'
                              : words.money(counted.countedMinor, code),
                        ),
                        key: ValueKey('close-shift-total-$code'),
                        textAlign: TextAlign.end,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                )
              : AmountField(
                  key: ValueKey('close-shift-amount-$code'),
                  controller: count.amount,
                  label:
                      single ? l10n.shiftCounted : l10n.shiftCountedIn(code),
                  currencyLabel: symbol,
                  errorText: count.error,
                  enabled: enabled,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => onChanged(),
                ),
        ),
        if (faces.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: TextButton.icon(
                key: ValueKey('close-shift-mode-$code'),
                onPressed: enabled ? onToggle : null,
                icon: Icon(byNotes ? Icons.dialpad : Icons.payments_outlined),
                label: Text(
                  byNotes ? l10n.shiftCountAsAmount : l10n.shiftCountByNotes,
                ),
              ),
            ),
          ),
        if (!hidden && difference != null)
          ShiftLineRow(
            (
              label: l10n.shiftDifference,
              value: words.difference(difference, code),
              strong: true,
            ),
            key: ValueKey('close-shift-difference-$code'),
            color: differenceColor(context, difference),
          ),
      ],
    );
  }
}
