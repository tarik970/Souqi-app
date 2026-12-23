import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/native_bridge.dart';
import '../../core/printing/print_job.dart';
import '../../core/providers.dart';
import '../../domain/models/invoice.dart';
import '../../domain/models/invoice_settings.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/audit_providers.dart';
import '../users/authorize.dart';
import 'drawer_text.dart';
import 'invoice_output.dart';
import 'invoice_providers.dart';
import 'output_messages.dart';

/// THE CASH DRAWER (app 2.0.5): it is plugged into the receipt printer and
/// opens on a command of the printer — with a sale, as the printer's settings
/// say, or by hand. EVERY opening is a line of the activity log: who, on
/// which device, with which sale or without one.

/// One line of the log, written once the command has reached the printer.
Future<void> _logOpening(
  ProviderContainer container, {
  Invoice? sale,
  String? approvedBy,
}) async {
  await container.read(auditRepositoryProvider).log(
    AuditAction.drawerOpen,
    entityType: sale == null ? null : 'invoice',
    entityId: sale?.id,
    details: {
      // (the log drops what is null)
      'invoice_no': sale?.invoiceNo,
      'by_hand': sale == null ? 1 : null,
      'approved_by': approvedBy,
    },
  );
  container.invalidate(auditLogProvider);
}

/// After [sale] was saved. Never awaited by the sale, and never throws: a
/// drawer that does not open is said, and the sale stands as it is.
Future<void> openDrawerAfterSale(
  ProviderContainer container,
  Invoice sale, {
  required bool paidNow,
  required ScaffoldMessengerState messenger,
  required AppLocalizations l10n,
}) async {
  String? printerName;
  try {
    final settings = await container.read(invoiceSettingsProvider.future);
    if (!settings.canOpenDrawer ||
        !settings.cashDrawer.opensFor(paidNow: paidNow)) {
      return;
    }
    printerName = settings.printerName;
    final opened = await container
        .read(invoiceOutputProvider)
        .openDrawer(askPermission: false);
    if (opened) await _logOpening(container, sale: sale);
  } on Object catch (error) {
    if (!messenger.mounted) return;
    final why = error is OutputException
        ? outputFailureMessage(l10n, error, printerName: printerName)
        : '';
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const ValueKey('drawer-not-opened'),
          content: Text('${l10n.drwNotOpened} $why'.trim()),
        ),
      );
  }
}

/// "Open the drawer", by hand: a permission of its own.
Future<void> openDrawerByHand(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final by = await authorizeBy(context, Permission.openDrawer);
  if (by == null) return;
  void say(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
  try {
    final opened = await container
        .read(invoiceOutputProvider)
        .openDrawer(askPermission: true);
    if (opened) await _logOpening(container, approvedBy: by.approvedByName);
    if (messenger.mounted) say(opened ? l10n.drwOpened : l10n.drwLabelMode);
  } on OutputException catch (error) {
    if (!messenger.mounted) return;
    say(
      outputFailureMessage(
        l10n,
        error,
        printerName: container.read(invoiceSettingsProvider).value?.printerName,
      ),
    );
  }
}

/// The drawer in the printer's settings: whether one is connected, when it
/// opens by itself, and a button that opens it now.
class CashDrawerSettings extends StatelessWidget {
  const CashDrawerSettings({
    super.key,
    required this.settings,
    required this.onChanged,
  });

  final InvoiceSettings settings;
  final ValueChanged<DrawerOpening> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // LABEL MODE (TSPL) HAS NO COMMAND FOR A DRAWER: said, not hidden.
    final labels = settings.printerLanguage == PrinterLanguage.tspl;
    final on = !labels && settings.cashDrawer != DrawerOpening.none;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: const ValueKey('cash-drawer'),
          title: Text(l10n.drwTitle),
          subtitle: Text(labels ? l10n.drwLabelMode : l10n.drwHint),
          value: on,
          onChanged: labels
              ? null
              : (value) =>
                  onChanged(value ? DrawerOpening.cash : DrawerOpening.none),
        ),
        if (on) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              l10n.drwWhen,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
          RadioGroup<DrawerOpening>(
            groupValue: settings.cashDrawer,
            onChanged: (value) {
              if (value != null) onChanged(value);
            },
            child: Column(
              children: [
                for (final opening in const [
                  DrawerOpening.never,
                  DrawerOpening.cash,
                  DrawerOpening.all,
                ])
                  RadioListTile<DrawerOpening>(
                    key: ValueKey('cash-drawer-${opening.name}'),
                    dense: true,
                    value: opening,
                    title: Text(drawerOpeningLabel(l10n, opening)),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.tonalIcon(
                key: const ValueKey('cash-drawer-open'),
                onPressed: () => openDrawerByHand(context),
                icon: const Icon(Icons.point_of_sale),
                label: Text(l10n.drwOpenNow),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
