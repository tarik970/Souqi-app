import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart' show invoiceCorrectionRepositoryProvider;
import '../../core/widgets/hub_only_notice.dart';
import '../../data/sync/correction_claims.dart';
import '../../data/sync/sync_runtime.dart'
    show ClaimAnswer, ClaimResult, ClientRuntime;
import '../../domain/models/hub_only.dart';
import '../../l10n/generated/app_localizations.dart';
import '../sync/sync_providers.dart' show clientRuntimeProvider;
import 'returns_providers.dart';

/// THIS DEVICE MAY VOID OR RETURN FROM AN INVOICE NOW ([claimInvoice]) —
/// and, on a counter that had to ask the main device for it, what lets go
/// of the invoice again when the cashier stops half-way.
class InvoiceClaim {
  const InvoiceClaim._(
    this._client,
    this._uuid, [
    this._kind = CorrectionClaims.invoice,
    this.waitingFor,
  ]);

  /// Nobody was asked: a shop of one device, the main device, or a counter
  /// with an invoice of its own that the main device has not seen.
  static const InvoiceClaim none = InvoiceClaim._(null, null);

  final ClientRuntime? _client;
  final String? _uuid;

  /// What is corrected: an invoice, or (app 2.0.1) a purchase.
  final String _kind;

  /// The main device has only a part of this purchase: the device the rest
  /// comes from (app 2.0.3).
  final String? waitingFor;

  /// THE CORRECTION WAS NOT MADE AFTER ALL: the invoice is free again —
  /// here at once, on the main device as soon as it can be told. (A
  /// correction that WAS made is not let go of: it keeps the invoice until
  /// it has gone up — `CorrectionClaims.made`.)
  Future<void> letGo() async {
    final uuid = _uuid;
    if (uuid != null) await _client?.release(_kind, uuid);
  }
}

/// AN INVOICE IS CORRECTED BY ONE DEVICE AT A TIME, WHOEVER MADE IT (app
/// 1.4.3). Asked BEFORE the reason, the PIN or the lines of a return, so
/// that nobody types for nothing; null = not now, and the cashier was told
/// why in a snack bar:
///
/// - THE MAIN DEVICE: a counter is not finished with this invoice (it
///   holds the main device's yes, or it made the invoice and may not know
///   yet that it has arrived) — said with the counter's name.
/// - A COUNTER, for an invoice the main device has (its own or anybody
///   else's): the main device is asked over the open connection — yes (and
///   with it the newest state of the invoice); "«Counter 3» is not
///   finished with it"; "it is void already"; or "connect to the main
///   device" when it cannot be asked.
///
/// Whoever gets the claim calls [InvoiceClaim.letGo] when the correction is
/// not made after all. Everything [context] gives is taken by the caller
/// before the first await ([container], [messenger], [l10n]).
Future<InvoiceClaim?> claimInvoice({
  required ProviderContainer container,
  required ScaffoldMessengerState messenger,
  required AppLocalizations l10n,
  required int invoiceId,
}) {
  final repository = container.read(invoiceCorrectionRepositoryProvider);
  return claimCorrection(
    container: container,
    messenger: messenger,
    l10n: l10n,
    kind: CorrectionClaims.invoice,
    refusal: () => repository.clientRefusal(invoiceId),
    correctingDevice: () => repository.correctingDevice(invoiceId),
    needsClaim: () => repository.needsClaim(invoiceId),
    onDone: () => refreshAfterCorrection(container),
    doneText: l10n.voidAlready,
  );
}

/// The same for any paper that is corrected by one device at a time: an
/// invoice, or (app 2.0.1) a purchase — [kind] of [CorrectionClaims], with
/// what its repository answers.
Future<InvoiceClaim?> claimCorrection({
  required ProviderContainer container,
  required ScaffoldMessengerState messenger,
  required AppLocalizations l10n,
  required String kind,
  required Future<HubOnlyReason?> Function() refusal,
  required Future<String?> Function() correctingDevice,
  required Future<String?> Function() needsClaim,
  required void Function() onDone,
  required String doneText,
}) async {
  void say(String message) {
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  final no = await refusal();
  if (no == HubOnlyReason.beingCorrected) {
    final by = await correctingDevice();
    say(by == null || by.isEmpty ? l10n.corrBusy : l10n.corrBusyBy(by));
    return null;
  }
  if (no != null) {
    say(deviceRefusalText(l10n, HubOnlyException(no)));
    return null;
  }
  final uuid = await needsClaim();
  if (uuid == null) return InvoiceClaim.none;
  final client = container.read(clientRuntimeProvider);
  final answer = client == null
      ? const ClaimAnswer(ClaimResult.unreachable)
      : await client.claim(kind, uuid);
  switch (answer.result) {
    case ClaimResult.granted:
      return InvoiceClaim._(client, uuid, kind, answer.waitingFor);
    case ClaimResult.held:
      say(
        answer.by.isEmpty
            ? l10n.corrHeldElsewhere
            : l10n.corrHeldBy(answer.by),
      );
      return null;
    case ClaimResult.done:
      // The screen is behind: it reloads and shows the invoice as void.
      onDone();
      say(doneText);
      return null;
    case ClaimResult.unreachable:
      say(
        deviceRefusalText(
          l10n,
          const HubOnlyException(HubOnlyReason.needsHub),
        ),
      );
      return null;
  }
}
