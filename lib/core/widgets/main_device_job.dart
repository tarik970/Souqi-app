import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../l10n/generated/app_localizations.dart';
import 'hub_only_notice.dart';

/// A SETTING OF SOMETHING THAT RUNS ON THE MAIN DEVICE ONLY, AS A CLIENT
/// SHOWS IT (app 1.4.1) — the daily debt report: [child] greyed, and nothing
/// in it reacts; a tap says where it runs. On the main device and on a
/// device that never paired it is [child] itself.
///
/// Not `HubOnly`: that one stands for what the main device CHANGES for the
/// whole shop. These switches are the device's own and keep what they held —
/// they count again the day the device is on its own; while it is a client
/// the job simply does not run on it.
class MainDeviceJob extends StatelessWidget {
  const MainDeviceJob({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!DeviceGate.isClient) return child;
    // (The same mark as a locked `HubOnly`: nothing under it reacts.)
    return HubOnlyLocked(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _say(context),
        child: IgnorePointer(
          child: ExcludeFocus(
            child: Opacity(opacity: 0.45, child: child),
          ),
        ),
      ),
    );
  }

  static void _say(BuildContext context) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).clientJobsRunsOnMain),
        ),
      );
  }
}

/// The children of a page whose every entry belongs to a job of the main
/// device: on a client [note] first — said BEFORE anybody tries — then each
/// child greyed on its own, so the page still scrolls. Elsewhere [children]
/// as they are.
List<Widget> mainDeviceJobs(String note, List<Widget> children) =>
    !DeviceGate.isClient
        ? children
        : [
            HubOnlyBanner(text: note),
            for (final child in children) MainDeviceJob(child: child),
          ];
