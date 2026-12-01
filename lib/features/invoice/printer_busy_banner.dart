import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/printing/printer_link.dart';
import '../../l10n/generated/app_localizations.dart';
import 'invoice_providers.dart';

/// Above every screen: while a print waits for a busy printer (another
/// phone printing on it) a bar at the bottom says so — "The printer is busy
/// with another device — retrying…" — with Cancel. Whatever started the
/// print shows the outcome as usual: printed, or the error.
class PrinterBusyBanner extends ConsumerWidget {
  const PrinterBusyBanner({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final link = ref.watch(printerLinkProvider);
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        ValueListenableBuilder<PrinterLinkState>(
          valueListenable: link.state,
          builder: (context, state, _) {
            if (state.phase != PrinterLinkPhase.waitingForPrinter) {
              return const SizedBox.shrink();
            }
            return PositionedDirectional(
              start: 12,
              end: 12,
              bottom: 12 + MediaQuery.viewPaddingOf(context).bottom,
              child: _BusyBar(onCancel: link.cancel),
            );
          },
        ),
      ],
    );
  }
}

class _BusyBar extends StatelessWidget {
  const _BusyBar({required this.onCancel});

  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey('printer-busy-banner'),
      elevation: 6,
      color: scheme.inverseSurface,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: scheme.onInverseSurface,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                l10n.printerBusyRetrying,
                style: TextStyle(color: scheme.onInverseSurface),
              ),
            ),
            TextButton(
              key: const ValueKey('printer-busy-cancel'),
              onPressed: onCancel,
              style: TextButton.styleFrom(
                foregroundColor: scheme.inversePrimary,
              ),
              child: Text(l10n.cancel),
            ),
          ],
        ),
      ),
    );
  }
}
