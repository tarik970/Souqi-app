import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../config/wholesale.dart';
import '../../core/platform/native_bridge.dart';
import '../../core/providers.dart';
import '../../core/utils/normalize.dart';
import '../../core/widgets/sideways.dart';
import '../../domain/models/invoice.dart';
import '../../domain/models/invoice_settings.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../a4/a4_documents.dart';
import '../a4/a4_output.dart';
import '../customers/contact_actions.dart';
import '../security/audit_providers.dart';
import '../security/pin_dialogs.dart';
import '../vouchers/voucher_providers.dart';
import 'invoice_output.dart';
import 'invoice_providers.dart';
import 'output_messages.dart';

enum InvoiceAction {
  print,
  shareImage,
  sharePdf,
  whatsApp,
  saveImage,
  savePdf,
}

/// Everything that can be done with a saved invoice: Print, Share (image or
/// PDF), Send on WhatsApp, Save to phone.
///
/// The OUTPUT MODE setting decides which actions are the big primary
/// buttons (Print, Share, or both); every other action stays one tap away
/// under "More". A customer phone number adds a direct WhatsApp button.
///
/// Reusable: the post-sale screen shows it now, and the archive / reprint
/// screens of phase 4 drop in the same widget for any stored [Invoice].
///
/// WHEN INVOICES GO OUT AS A4 ([usesA4]) the same bar puts out the A4 PDF
/// instead: Print opens Android's print dialog, Share and WhatsApp carry
/// the PDF, Save writes it to the phone — and the two picture actions are
/// not offered. Everything else here (the card-code guard, the copy mark)
/// applies to both.
///
/// AN INVOICE THAT CARRIES CARD CODES is cash on paper, so putting it out a
/// second time is guarded: the PIN is asked for, the output is marked
/// "COPY / نسخة" and the action is written to the audit log. "A second time"
/// is every output from the archive ([copy]), and — on the screen right
/// after the sale — every output after the first one that succeeded.
class InvoiceActions extends ConsumerStatefulWidget {
  const InvoiceActions({
    super.key,
    required this.invoice,
    this.copy = false,
  });

  final Invoice invoice;

  /// Every output of this bar is a REPRINT from the archive and carries the
  /// "COPY / نسخة" mark. The screen right after a sale leaves it false.
  final bool copy;

  @override
  ConsumerState<InvoiceActions> createState() => _InvoiceActionsState();
}

class _InvoiceActionsState extends ConsumerState<InvoiceActions> {
  InvoiceAction? _running;

  /// Outputs that went through since this bar was built. Only matters for
  /// an invoice with card codes: its first output is the original, the rest
  /// are copies.
  int _outputs = 0;

  /// The codes [invoice] still carries (status SOLD), masked. Empty for an
  /// invoice without cards and when the feature is off.
  static Future<List<VoucherCodeView>> _soldCodes(
    ProviderContainer container,
    Invoice invoice,
  ) async {
    final id = invoice.id;
    if (!featureOn(Feature.vouchers) || id == null) return const [];
    final codes = await container.read(invoiceCodesProvider(id).future);
    return [
      for (final code in codes)
        if (code.status == VoucherStatus.sold) code,
    ];
  }

  Invoice get _invoice => widget.invoice;

  bool get copy => widget.copy;

  InvoiceOutput get _output => ref.read(invoiceOutputProvider);

  IconData _icon(InvoiceAction action) => switch (action) {
        InvoiceAction.print => Icons.print_outlined,
        InvoiceAction.shareImage => Icons.share_outlined,
        InvoiceAction.sharePdf => Icons.picture_as_pdf_outlined,
        InvoiceAction.whatsApp => Icons.chat_outlined,
        InvoiceAction.saveImage => Icons.download_outlined,
        InvoiceAction.savePdf => Icons.download_for_offline_outlined,
      };

  String _label(AppLocalizations l10n, InvoiceAction action,
          {bool primary = false, bool a4 = false}) =>
      switch (action) {
        InvoiceAction.print => a4 ? l10n.a4Print : l10n.printInvoice,
        InvoiceAction.shareImage =>
          primary ? l10n.shareInvoice : l10n.shareAsImage,
        InvoiceAction.sharePdf => l10n.sharePdf,
        InvoiceAction.whatsApp => l10n.sendOnWhatsApp,
        InvoiceAction.saveImage => l10n.saveImageToPhone,
        InvoiceAction.savePdf => l10n.savePdfToPhone,
      };

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _run(InvoiceAction action) async {
    if (_running != null) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _running = action);
    // Each branch reads `ref` / `widget` once, before its first await;
    // [_snack] checks `mounted` itself.
    final output = _output;
    final invoice = _invoice;
    final container = ProviderScope.containerOf(context, listen: false);
    // The A4 form of this invoice, when invoices go out as A4. Its card
    // codes are fetched when the page is made, like the thermal print's.
    final a4 = usesA4(
      ref.read(invoiceSettingsProvider).value,
      DocumentKind.invoice,
    )
        ? (
            output: ref.read(a4OutputProvider),
            paper: invoiceA4Paper(
              invoice,
              codes: () => output.codesOf(invoice),
            ),
          )
        : null;
    var isCopy = copy;
    try {
      final sold = await _soldCodes(container, invoice);
      if (sold.isNotEmpty) {
        isCopy = isCopy || _outputs > 0;
        if (isCopy) {
          if (!mounted) return;
          if (!await requirePin(context, reason: l10n.pinReasonReprint, permission: Permission.cardCodes)) {
            return;
          }
          final oneProduct =
              sold.every((code) => code.productId == sold.first.productId);
          await container.read(voucherRepositoryProvider).logReprint(
                invoiceNo: invoice.invoiceNo,
                codeCount: sold.length,
                output: action.name,
                productId: oneProduct ? sold.first.productId : null,
                productName: oneProduct ? sold.first.productName : null,
              );
          container.invalidate(auditLogProvider);
        }
      }
      var done = true;
      switch (action) {
        case InvoiceAction.print:
          if (a4 != null) {
            // The system print dialog: the seller picks the printer there.
            done = await a4.output.printDocument(a4.paper, copy: isCopy);
            if (!done) _snack(l10n.a4PrintUnavailable);
          } else {
            await output.printInvoice(invoice, copy: isCopy);
            _snack(l10n.printSent);
          }
        case InvoiceAction.shareImage:
          await output.shareImage(invoice, copy: isCopy);
        case InvoiceAction.sharePdf:
          if (a4 != null) {
            await a4.output.sharePdf(a4.paper, copy: isCopy);
          } else {
            await output.sharePdfFile(invoice, copy: isCopy);
          }
        case InvoiceAction.whatsApp:
          done = await _sendOnWhatsApp(l10n, isCopy, a4);
        case InvoiceAction.saveImage:
          _snack(l10n.savedToPhone(await output.saveImage(invoice, copy: isCopy)));
        case InvoiceAction.savePdf:
          _snack(l10n.savedToPhone(
            a4 != null
                ? await a4.output.savePdf(a4.paper, copy: isCopy)
                : await output.savePdf(invoice, copy: isCopy),
          ));
      }
      if (done) _outputs++;
    } on OutputException catch (e) {
      if (mounted) showOutputError(context, ref, e);
    } catch (e) {
      // Anything unexpected (rendering, file system): never fail silently.
      if (mounted) {
        showOutputError(
          context,
          ref,
          OutputException(OutputFailure.unknown, '$e'),
        );
      }
    } finally {
      if (mounted) setState(() => _running = null);
    }
  }

  /// The customer's number in international form, or null when the invoice
  /// has no usable phone.
  String? _customerPhone(InvoiceSettings? settings) {
    if (!featureOn(Feature.customers)) return null;
    final raw = _invoice.customerPhone;
    if (raw == null || raw.trim().isEmpty) return null;
    return toInternationalPhone(
      raw,
      defaultCountryCode: settings?.defaultCountryCode ?? '963',
    );
  }

  /// Returns whether the invoice left the app (to WhatsApp or, failing
  /// that, to the share sheet) — false when the user backed out.
  Future<bool> _sendOnWhatsApp(
    AppLocalizations l10n,
    bool isCopy,
    ({A4Output output, A4Paper paper})? a4,
  ) async {
    // Taken before the first await: the two dialogs below can outlive this
    // widget, and neither `ref` nor `widget` may be touched after that.
    final output = _output;
    final bridge = ref.read(nativeBridgeProvider);
    final invoice = _invoice;
    // The share sheet, with the picture — or the A4 PDF.
    Future<void> share() => a4 != null
        ? a4.output.sharePdf(a4.paper, copy: isCopy)
        : output.shareImage(invoice, copy: isCopy);
    final settings = await ref.read(invoiceSettingsProvider.future);
    if (!mounted) return false;
    // No customer phone on the invoice: ask for a number for this one send.
    final phone = _customerPhone(settings) ??
        await _askPhone(settings.defaultCountryCode);
    if (phone == null || !mounted) return false;

    List<String> packages;
    try {
      packages = await bridge.whatsAppPackages();
    } on OutputException {
      packages = const [];
    }
    if (!mounted) return false;
    if (packages.isEmpty) {
      _snack(l10n.whatsAppNotInstalled);
      await share();
      return true;
    }
    final package =
        packages.length == 1 ? packages.single : await _askPackage(packages);
    if (package == null || !mounted) return false;

    final opened = a4 != null
        ? await a4.output.sendToWhatsApp(
            a4.paper,
            package: package,
            internationalPhone: phone,
            copy: isCopy,
          )
        : await output.sendToWhatsApp(
            invoice,
            package: package,
            internationalPhone: phone,
            copy: isCopy,
          );
    if (!opened) {
      _snack(l10n.whatsAppUnsupported); // checks `mounted` itself
      await share();
    }
    return true;
  }

  Future<String?> _askPhone(String countryCode) {
    return showDialog<String>(
      context: context,
      builder: (_) => _PhoneDialog(
        initial: _invoice.customerPhone ?? '',
        countryCode: countryCode,
      ),
    );
  }

  /// Both WhatsApp and WhatsApp Business are installed: let the user pick.
  /// The same dialog the customer page and the renewal reminder use.
  Future<String?> _askPackage(List<String> packages) =>
      askWhatsAppPackage(context, packages);

  Future<void> _showMore(
    List<InvoiceAction> actions, {
    bool a4 = false,
  }) async {
    final l10n = AppLocalizations.of(context);
    final picked = await showModalBottomSheet<InvoiceAction>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final action in actions)
              ListTile(
                key: ValueKey('invoice-more-${action.name}'),
                leading: Icon(_icon(action)),
                title: Text(_label(l10n, action, a4: a4)),
                onTap: () => Navigator.of(context).pop(action),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) await _run(picked);
  }

  Widget _spinnerOr(InvoiceAction action) => _running == action
      ? const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        )
      : Icon(_icon(action));

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(invoiceSettingsProvider).value;
    final mode = settings?.outputMode ?? OutputMode.print;
    final busy = _running != null;
    // Invoices go out as A4: the PDF is what is printed, shared and saved.
    final a4 = usesA4(settings, DocumentKind.invoice);

    final primary = [
      if (mode.prints) InvoiceAction.print,
      if (mode.shares) a4 ? InvoiceAction.sharePdf : InvoiceAction.shareImage,
    ];
    final hasPhone = _customerPhone(settings) != null;
    final more = [
      for (final action in InvoiceAction.values)
        if (!primary.contains(action) &&
            !(action == InvoiceAction.whatsApp && hasPhone) &&
            !(a4 &&
                (action == InvoiceAction.shareImage ||
                    action == InvoiceAction.saveImage)))
          action,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (a4) const A4OutputNotice(),
        Row(
          children: [
            for (final (index, action) in primary.indexed) ...[
              if (index > 0) const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  key: ValueKey('invoice-primary-${action.name}'),
                  onPressed: busy ? null : () => _run(action),
                  icon: _spinnerOr(action),
                  label: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      _label(l10n, action, primary: true, a4: a4),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        if (hasPhone) ...[
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            key: const ValueKey('invoice-whatsapp'),
            onPressed: busy ? null : () => _run(InvoiceAction.whatsApp),
            icon: _spinnerOr(InvoiceAction.whatsApp),
            label: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(l10n.sendOnWhatsApp),
            ),
          ),
        ],
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const ValueKey('invoice-more'),
          onPressed: busy ? null : () => _showMore(more, a4: a4),
          icon: busy && !primary.contains(_running) &&
                  _running != InvoiceAction.whatsApp
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.more_horiz),
          label: Text(l10n.moreActions),
        ),
      ],
    );
  }
}

/// Asks for a WhatsApp number when the invoice has no customer phone.
/// Returns the number in international form.
class _PhoneDialog extends StatefulWidget {
  const _PhoneDialog({required this.initial, required this.countryCode});

  final String initial;
  final String countryCode;

  @override
  State<_PhoneDialog> createState() => _PhoneDialogState();
}

class _PhoneDialogState extends State<_PhoneDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final phone = toInternationalPhone(
      _controller.text,
      defaultCountryCode: widget.countryCode,
    );
    if (phone == null) {
      setState(() => _error = AppLocalizations.of(context).invalidPhone);
      return;
    }
    Navigator.of(context).pop(phone);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      // A phone held sideways with the keyboard up leaves a dialog 124 dp:
      // the title and the field scroll there, the buttons stay.
      scrollable: isSidewaysPhone(context),
      title: Text(l10n.whatsAppPhoneTitle),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.phone,
        textDirection: TextDirection.ltr,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          hintText: l10n.whatsAppPhoneHint,
          errorText: _error,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(l10n.send)),
      ],
    );
  }
}
