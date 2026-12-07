import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../domain/models/hub_only.dart';
import '../../l10n/generated/app_localizations.dart';

/// What the seller is told when this device refused ([isDeviceRefusal]): a
/// client was asked for something only the Hub changes, or a paired device
/// for a restore / an archive. Never "save failed" — nothing failed.
String deviceRefusalText(AppLocalizations l10n, Object? refusal) {
  if (refusal is PairedDeviceException) {
    return switch (refusal.what) {
      PairedRefusal.restore => l10n.pairedNoRestore,
      PairedRefusal.archive => l10n.pairedNoArchive,
    };
  }
  return switch (hubOnlyReasonOf(refusal)) {
    HubOnlyReason.credit => l10n.hubOnlyCredit,
    HubOnlyReason.renewal => l10n.hubOnlyRenewal,
    HubOnlyReason.cardStock => l10n.hubOnlyCardStock,
    HubOnlyReason.otherDevice => l10n.hubOnlyOtherDevice,
    HubOnlyReason.deleteInvoices => l10n.hubOnlyDeleteInvoices,
    HubOnlyReason.generic => l10n.hubOnlyMessage,
  };
}

/// Says [refusal] in a snack bar (in place of the one on screen).
void showDeviceRefusal(BuildContext context, Object? refusal) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(deviceRefusalText(AppLocalizations.of(context), refusal)),
      ),
    );
}

/// FOR AN ENTRY POINT OF SOMETHING ONLY THE HUB CHANGES (an "add" button, a
/// form's Save): on a client it says so and returns true — the caller
/// stops; on every other device it does nothing and returns false.
///
/// ```dart
/// onPressed: () {
///   if (refusedOnClient(context)) return;
///   …open the form…
/// }
/// ```
bool refusedOnClient(
  BuildContext context, [
  HubOnlyReason reason = HubOnlyReason.generic,
]) {
  if (!DeviceGate.isClient) return false;
  showDeviceRefusal(context, HubOnlyException(reason));
  return true;
}

/// THE LAST NET, above every screen: a refusal that no screen caught — the
/// database's own guard reached through a Save that has no handler of its
/// own, or one a handler only reported (`reportError`) — is said out loud
/// here, in the seller's language, instead of ending in the error log (see
/// [DeviceRefusalNotice]).
///
/// Sits in `MaterialApp.builder` (below the app's `ScaffoldMessenger`).
class DeviceRefusalHost extends StatefulWidget {
  const DeviceRefusalHost({super.key, required this.child});

  final Widget child;

  @override
  State<DeviceRefusalHost> createState() => _DeviceRefusalHostState();
}

class _DeviceRefusalHostState extends State<DeviceRefusalHost> {
  void Function(Object refusal)? _before;
  bool _scheduled = false;
  Object? _pending;

  @override
  void initState() {
    super.initState();
    _before = DeviceRefusalNotice.listen(_onRefusal);
  }

  @override
  void dispose() {
    // Only when it is still ours: a newer host (a start-over builds the app
    // again before the old one is gone) keeps its own.
    if (DeviceRefusalNotice.listener == _onRefusal) {
      DeviceRefusalNotice.listen(_before);
    }
    super.dispose();
  }

  void _onRefusal(Object refusal) {
    // The more telling of several in one go wins: a typed refusal has a
    // reason, the database's guard has none.
    if (_pending == null || _isTyped(refusal)) {
      _pending = refusal;
    }
    if (_scheduled) return;
    _scheduled = true;
    // After the caller's own code: a screen that goes on to show its
    // generic "could not be saved" is corrected by this one, not the other
    // way round.
    Future<void>.microtask(() {
      _scheduled = false;
      final what = _pending;
      _pending = null;
      if (!mounted || what == null) return;
      showDeviceRefusal(context, what);
    });
  }

  static bool _isTyped(Object refusal) =>
      refusal is HubOnlyException || refusal is PairedDeviceException;

  @override
  Widget build(BuildContext context) => widget.child;
}
