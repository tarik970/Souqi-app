import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/document_number.dart';
import '../../core/licensing/license_status.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../data/sync/correction_claims.dart';
import '../../data/sync/sync_runtime.dart' show ClaimAnswer, ClaimResult;
import '../../domain/models/debt.dart';
import '../../domain/models/hub_only.dart';
import '../../l10n/generated/app_localizations.dart';
import '../archive/invoice_detail_screen.dart';
import '../customers/contact_actions.dart';
import '../invoice/invoice_providers.dart';
import '../license/license_gate.dart';
import '../reports/list_filter_bar.dart';
import '../returns/return_screen.dart';
import '../security/pin_dialogs.dart';
import '../sync/sync_providers.dart' show clientRuntimeProvider;
import '../users/user_session.dart' show multiUserProvider;
import 'debt_providers.dart';
import 'debt_text.dart';
import 'debt_widgets.dart';
import 'receipt_screen.dart';
import '../../core/format/region_format.dart';

/// Opens the customer's WhatsApp chat with the debt reminder typed in — the
/// shop's own text or the default in the invoice language, filled in for
/// this customer. Nothing is sent by the app: the seller reads the message,
/// edits it if needed and presses send in WhatsApp.
Future<void> sendDebtReminder(BuildContext context, int customerId) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final customer =
      await container.read(customerRepositoryProvider).getById(customerId);
  final phone = customer?.phone;
  if (customer == null || phone == null || phone.trim().isEmpty) {
    if (messenger.mounted) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.debtReminderNoPhone)));
    }
    return;
  }
  final summary = await container
      .read(debtRepositoryProvider)
      .accountSummary(customerId, now: DateTime.now());
  final settings = await container.read(invoiceSettingsProvider.future);
  final template = await container.read(debtReminderTemplateProvider.future);
  final base = await container.read(baseCurrencyProvider.future);
  if (!context.mounted) return;
  await openCustomerChat(
    context,
    phone: phone,
    text: buildDebtReminderText(
      template: template,
      name: customer.name,
      // The message is read by the customer: the invoice language, like the
      // invoice itself.
      balance: formatMinor(
        summary.balanceBaseMinor.abs(),
        decimals: base.decimalPlaces,
        locale: settings.language,
        symbol: base.symbol.isEmpty ? base.code : base.symbol,
      ),
      language: settings.language,
      shopName: settings.shopName,
      lastPaymentAt: summary.lastPaymentAt,
    ),
  );
}

/// Asks why an entry is being reversed. Owns its controller for its whole
/// life and returns the reason through [Navigator.pop]; nothing when
/// cancelled.
class ReverseEntryDialog extends StatefulWidget {
  const ReverseEntryDialog({super.key, required this.description});

  /// What is being reversed ("Receipt 37 · 5,000 SYP").
  final String description;

  @override
  State<ReverseEntryDialog> createState() => _ReverseEntryDialogState();
}

class _ReverseEntryDialogState extends State<ReverseEntryDialog> {
  final _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final reason = _reason.text.trim();
    if (reason.isEmpty) {
      setState(() => _error = AppLocalizations.of(context).reasonRequired);
      return;
    }
    Navigator.of(context).pop(reason);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('reverse-entry-dialog'),
      // Scrolls: with the keyboard up on a small phone there is room for
      // the field or for the buttons, not both.
      scrollable: true,
      title: Text(l10n.reverseTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.description,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          Text(l10n.reverseMessage),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('reverse-reason'),
            controller: _reason,
            autofocus: true,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: l10n.reasonLabel,
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('reverse-confirm'),
          onPressed: _submit,
          child: Text(l10n.reverseEntry),
        ),
      ],
    );
  }
}

/// A client does not reverse an entry: said in the ledger's own words —
/// "this ENTRY is already on the main device…" where the general sentence
/// of that refusal speaks of a sale.
void _sayReversalRefused(
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  HubOnlyException refusal,
) {
  if (!messenger.mounted) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          refusal.reason == HubOnlyReason.needsHub
              ? l10n.syncUpEntryNeedsHub
              : deviceRefusalText(l10n, refusal),
        ),
      ),
    );
}

void _say(ScaffoldMessengerState messenger, String message) {
  if (!messenger.mounted) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// "This payment was already reversed on «Counter 2»" ([by] '' = on which
/// device is not known).
void _sayReversed(
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  DebtEntry entry,
  String by,
) =>
    _say(
      messenger,
      by.isEmpty
          ? l10n.reverseAlreadyDone
          : entry.type == DebtEntryType.payment
              ? l10n.fixPaymentReversedOn(by)
              : l10n.fixEntryReversedOn(by),
    );

/// Reverses [entry]: the reason, then the PIN, then the REVERSAL entry and
/// its line in the audit log (one transaction). Returns whether it was done.
Future<bool> reverseEntryFlow(BuildContext context, DebtEntry entry) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  // Taken before the first await: a reversal the user confirmed is written
  // and shown everywhere even if the screen is closed meanwhile.
  final container = ProviderScope.containerOf(context, listen: false);
  final locale = container.read(appLocaleProvider).languageCode;
  final money = container.read(baseMoneyProvider);
  // A reversal is a new ledger entry: not without a license.
  if (!licenseAllows(context, LicensedAction.recordDebt)) return false;
  // A counter of a shop, about an entry the main device already has, with
  // the main device out of reach: said now, before a reason and a PIN.
  final refusal =
      await container.read(debtRepositoryProvider).clientRefusal(entry.id);
  if (!context.mounted) return false;
  if (refusal != null) {
    _sayReversalRefused(messenger, l10n, HubOnlyException(refusal));
    return false;
  }
  // AN ENTRY IS CANCELLED ONCE (app 1.4.2). A counter asks the main device
  // for an entry it already has: yes — and from then on nobody else is at
  // it; "Counter 2 is cancelling it right now"; or "it is cancelled
  // already". Asked before the reason and the PIN, so nobody types for
  // nothing; let go of again when the cashier stops half-way.
  final debts = container.read(debtRepositoryProvider);
  final claimed = await debts.needsClaim(entry.id);
  if (!context.mounted) return false;
  final client = claimed == null ? null : container.read(clientRuntimeProvider);
  if (claimed != null) {
    final answer = client == null
        ? const ClaimAnswer(ClaimResult.unreachable)
        : await client.claim(CorrectionClaims.debt, claimed);
    switch (answer.result) {
      case ClaimResult.granted:
        break;
      case ClaimResult.held:
        _say(
          messenger,
          answer.by.isEmpty
              ? l10n.reverseHeldElsewhere
              : l10n.reverseHeldBy(answer.by),
        );
        return false;
      case ClaimResult.done:
        // The list is behind: it reloads and shows the entry as cancelled.
        refreshDebtData(container);
        _sayReversed(messenger, l10n, entry, answer.by);
        return false;
      case ClaimResult.unreachable:
        _sayReversalRefused(
          messenger,
          l10n,
          const HubOnlyException(HubOnlyReason.needsHub),
        );
        return false;
    }
    if (!context.mounted) {
      unawaited(client?.release(CorrectionClaims.debt, claimed));
      return false;
    }
  }
  Future<void> letGo() async {
    if (claimed != null) await client?.release(CorrectionClaims.debt, claimed);
  }

  final reason = await showDialog<String>(
    context: context,
    builder: (_) => ClosesWithDebtSession(
      child: ReverseEntryDialog(
      description: '${describeEntry(l10n, entry, locale: locale)} · '
          '${money(entry.amountBaseMinor)}',
      ),
    ),
  );
  if (reason == null || !context.mounted) {
    await letGo();
    return false;
  }
  if (!await requirePin(context, reason: l10n.pinReasonReverse, permission: Permission.debtAdjust)) {
    await letGo();
    return false;
  }
  try {
    await debts.reverse(entry.id, reason: reason);
  } on NotReversibleException catch (refused) {
    // SOMEBODY ELSE WAS FASTER — another device, or another screen: said, and
    // never in silence (app 1.4.6: the list reloaded and showed the entry as
    // reversed, which read like "done" on both phones).
    await letGo();
    refreshDebtData(container);
    _sayReversed(messenger, l10n, entry, refused.by ?? '');
    return false;
  } on HubOnlyException catch (refusal) {
    await letGo();
    // The main device went out of reach between the question and the PIN.
    _sayReversalRefused(messenger, l10n, refusal);
    return false;
  }
  // The other devices hear of it now, not at the next look.
  client?.pushNow();
  refreshDebtData(container);
  if (messenger.mounted) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.entryReversedSnack)));
  }
  return true;
}

/// One ledger entry in full, with what can be done with it: open its
/// invoice (or read that the invoice is gone and the debt is not), open its
/// receipt, follow the link between an entry and its reversal — and
/// reverse it.
Future<void> showEntrySheet(BuildContext context, LedgerLine line) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => ClosesWithDebtSession(child: _EntrySheet(line: line)),
  );
}

class _EntrySheet extends ConsumerWidget {
  const _EntrySheet({required this.line});

  final LedgerLine line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = ref.watch(baseMoneyProvider);
    final currencies = ref.watch(currenciesProvider).value ?? const [];
    final entry = line.entry;
    final method = entry.paymentMethod;
    final origCode = entry.origCurrencyCode;
    final origAmount = entry.origAmountMinor;
    final note = entry.note?.trim() ?? '';
    // As it is shown: the invoice's number in its device's own series.
    final invoiceNo = entry.invoiceSeriesNo;
    final navigator = Navigator.of(context);
    // Who recorded the entry and on which device (app 1.4.5): nothing in a
    // shop with one device and no users.
    final whoWhere = ref.watch(whoWhereProvider);
    final device = whoWhere.deviceInFull(l10n, entry.deviceNo);
    final recordedBy = whoWhere.user(entry.userName);

    Widget fact(String label, String value, {Key? key}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$label: ',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
              Expanded(child: Text(value, key: key)),
            ],
          ),
        );

    String origText() {
      final currency =
          currencies.where((c) => c.code == origCode).firstOrNull;
      return formatMinor(
        origAmount!,
        decimals: currency?.decimalPlaces ?? 0,
        locale: locale,
        symbol: currency == null || currency.symbol.isEmpty
            ? origCode!
            : currency.symbol,
      );
    }

    return SingleChildScrollView(
      key: const ValueKey('entry-sheet'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            describeEntry(l10n, entry, locale: locale),
            style: theme.textTheme.titleLarge?.copyWith(
              decoration:
                  entry.isReversed ? TextDecoration.lineThrough : null,
            ),
          ),
          if (entry.isReversed)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: DebtBadge(l10n.entryReversed),
              ),
            ),
          const SizedBox(height: 8),
          fact(
            entry.isDebit ? l10n.ledgerDebit : l10n.ledgerCredit,
            money(entry.amountBaseMinor),
          ),
          fact(
            l10n.dateLabel,
            shortDateFormat(locale).add_jm().format(entry.createdAt.toLocal()),
          ),
          if (recordedBy != null)
            fact(
              l10n.lstFactUser,
              recordedBy,
              key: const ValueKey('entry-user'),
            ),
          if (device != null)
            fact(
              l10n.lstFactDevice,
              device,
              key: const ValueKey('entry-device'),
            ),
          if (origCode != null && origAmount != null)
            fact(
              l10n.receiptPaidAs,
              entry.origRate == null
                  ? origText()
                  : '${origText()}  ·  1 $origCode = '
                      '${formatRateValue(entry.origRate!, locale: locale)} '
                      '${money.label}',
            ),
          if (method != null)
            fact(l10n.paymentMethodLabel, paymentMethodLabel(l10n, method)),
          if (entry.dueAt != null && entry.isEffective)
            fact(l10n.dueDateLabel, formatDay(entry.dueAt!, locale)),
          if (note.isNotEmpty)
            fact(
              entry.isReversal || entry.type == DebtEntryType.adjustment
                  ? l10n.reasonLabel
                  : l10n.receiptNoteLabel,
              note,
            ),
          fact(
            l10n.balanceLabel,
            balanceInWords(l10n, line.balanceAfterBaseMinor, money.call),
          ),
          if (entry.type == DebtEntryType.debt &&
              entry.invoiceId == null &&
              invoiceNo != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                l10n.invoiceDeletedNote(
                  documentNumber(
                    localizeDigits('$invoiceNo', locale),
                    entry.seriesPrefix,
                  ),
                ),
                key: const ValueKey('entry-invoice-deleted'),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
            ),
          const SizedBox(height: 12),
          if (entry.invoiceId != null)
            OutlinedButton.icon(
              key: const ValueKey('entry-open-invoice'),
              onPressed: () {
                navigator.pop();
                navigator.push(MaterialPageRoute<void>(
                  builder: (_) =>
                      InvoiceDetailScreen(invoiceId: entry.invoiceId!),
                ));
              },
              icon: const Icon(Icons.receipt_long_outlined),
              label: Text(l10n.openInvoice),
            ),
          // A refund kept on the account: its return document, while the
          // invoice it came from is still in the archive.
          if (entry.type == DebtEntryType.saleReturn && entry.returnId != null)
            OutlinedButton.icon(
              key: const ValueKey('entry-open-return'),
              onPressed: () {
                navigator.pop();
                navigator.push(MaterialPageRoute<void>(
                  // Opened again from the ledger: every output is a copy.
                  builder: (_) =>
                      ReturnScreen(returnId: entry.returnId!, copy: true),
                ));
              },
              icon: const Icon(Icons.assignment_return_outlined),
              label: Text(l10n.viewReturn),
            ),
          if (entry.type == DebtEntryType.payment)
            OutlinedButton.icon(
              key: const ValueKey('entry-open-receipt'),
              onPressed: () {
                navigator.pop();
                navigator.push(MaterialPageRoute<void>(
                  // Opened again from the ledger: every output is a copy.
                  builder: (_) => ReceiptScreen(entryId: entry.id, copy: true),
                ));
              },
              icon: const Icon(Icons.receipt_outlined),
              label: Text(l10n.viewReceipt),
            ),
          // The link between a cancelled entry and its reversal, both ways.
          if (entry.reversedById != null || entry.reversesId != null)
            OutlinedButton.icon(
              key: const ValueKey('entry-linked'),
              onPressed: () async {
                final page = navigator.context;
                final other = await ref.read(debtRepositoryProvider).lineById(
                      entry.reversedById ?? entry.reversesId!,
                      names: ref.read(multiUserProvider),
                    );
                navigator.pop();
                if (other != null && page.mounted) {
                  await showEntrySheet(page, other);
                }
              },
              icon: const Icon(Icons.link),
              label: Text(
                entry.isReversal
                    ? describeReversedOriginal(l10n, entry, locale: locale)
                    : l10n.entryReversalOf(
                        describeEntry(l10n, entry, locale: locale),
                      ),
                textAlign: TextAlign.center,
              ),
            ),
          if (entry.canBeReversed)
            TextButton.icon(
              key: const ValueKey('entry-reverse'),
              style: TextButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
              ),
              onPressed: () async {
                // The sheet closes first; the dialogs open over the page.
                final page = navigator.context;
                navigator.pop();
                if (page.mounted) await reverseEntryFlow(page, entry);
              },
              icon: const Icon(Icons.undo),
              label: Text(l10n.reverseEntry),
            ),
        ],
      ),
    );
  }
}
