import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../domain/models/device_removed.dart';
import '../../domain/models/hub_absence.dart';
import '../../domain/models/hub_only.dart';
import '../../l10n/generated/app_localizations.dart';
import '../money/money_format.dart';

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
  // A client that has not met the main device for too long (app 1.4.1).
  if (refusal is HubAbsentException) {
    final days = refusal.absence.daysAbsent;
    return l10n.hubAbsenceBlocked(
      days,
      formatMinor(days, decimals: 0, locale: l10n.localeName),
    );
  }
  // A REMOVED DEVICE (app 1.4.3) changes nothing of the shop any more: its
  // own refusal, and the database's guard on such a device, say THAT — not
  // "changed on the main device only".
  if (refusal is DeviceRemovedException || DeviceGate.isRemoved) {
    // (App 1.4.4: a phone that was the main device and was replaced.)
    return DeviceGate.isFormerMain
        ? l10n.hubrRefusal
        : l10n.handinRemovedRefusal;
  }
  return switch (hubOnlyReasonOf(refusal)) {
    HubOnlyReason.credit => l10n.hubOnlyCredit,
    HubOnlyReason.renewal => l10n.hubOnlyRenewal,
    HubOnlyReason.cardStock => l10n.hubOnlyCardStock,
    HubOnlyReason.otherDevice => l10n.hubOnlyOtherDevice,
    HubOnlyReason.needsHub => l10n.hubOnlyNeedsHub,
    HubOnlyReason.beingCorrected => l10n.hubOnlyBeingCorrected,
    HubOnlyReason.deleteInvoices => l10n.hubOnlyDeleteInvoices,
    HubOnlyReason.fieldPhone => l10n.fieldNoFigures,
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

/// "CHANGED ON THE MAIN DEVICE ONLY" (app 1.4.1): the line a client shows
/// at the top of a page, a section or a form whose content only the main
/// device changes — BEFORE anybody tries. Nothing at all on the main device
/// and on a device that never paired.
///
/// The rule it stands for: what a client may not change is shown greyed and
/// does not react ([HubOnly]); a switch that moves and is then refused, or a
/// form that is filled in and refused on Save, is a bug.
class HubOnlyBanner extends StatelessWidget {
  const HubOnlyBanner({
    super.key,
    this.text,
    this.detail,
    this.margin = const EdgeInsets.fromLTRB(16, 8, 16, 8),
  });

  /// Another sentence in the same place ("Card codes are sold from the
  /// main device"); null = [AppLocalizations.hubOnlyBanner].
  final String? text;

  /// One more line under it, smaller (the Settings page: which settings are
  /// greyed and which are this device's own).
  final String? detail;

  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    if (!DeviceGate.isClient) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            Icons.phonelink_lock_outlined,
            size: 20,
            color: colors.onSecondaryContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  // On a removed device every such line says that.
                  DeviceGate.isRemoved
                      ? (DeviceGate.isFormerMain
                          ? AppLocalizations.of(context).hubrRefusal
                          : AppLocalizations.of(context).handinRemovedRefusal)
                      : text ?? AppLocalizations.of(context).hubOnlyBanner,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSecondaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (detail != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      detail!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSecondaryContainer,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Says the banner's sentence in a snack bar: what a tap on something greyed
/// answers with ([HubOnly]).
void showHubOnlyBanner(BuildContext context) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          DeviceGate.isRemoved
              ? (DeviceGate.isFormerMain
                  ? AppLocalizations.of(context).hubrRefusal
                  : AppLocalizations.of(context).handinRemovedRefusal)
              : AppLocalizations.of(context).hubOnlyBanner,
        ),
      ),
    );
}

/// SOMETHING ONLY THE MAIN DEVICE CHANGES, AS A CLIENT SHOWS IT (app 1.4.1):
/// [child] greyed, and nothing in it reacts — no switch moves, no field
/// takes the keyboard, no button fires. A tap on it says why
/// ([showHubOnlyBanner]). On the main device and on a device that never
/// paired it is [child] itself, untouched.
///
/// ```dart
/// HubOnly(child: SwitchListTile(…))          // one tile of a mixed page
/// HubOnly(banner: true, child: Column(…))    // a whole section or form
/// ```
///
/// Put it INSIDE a scroll view, around what scrolls, never around the scroll
/// view itself: a read-only form must still scroll.
///
/// The repositories and the database refuse the same underneath; this is
/// what makes that refusal something nobody meets.
class HubOnly extends StatelessWidget {
  const HubOnly({
    super.key,
    required this.child,
    this.banner = false,
    this.locked,
  });

  final Widget child;

  /// Puts [HubOnlyBanner] above [child] (in a `Column`).
  final bool banner;

  /// null = on a client ([DeviceGate.isClient]). A place that locks on a
  /// narrower rule (a card product inside the product form) says so.
  final bool? locked;

  /// Whether what is built at [context] sits inside a locked [HubOnly].
  static bool lockedAt(BuildContext context) =>
      context.findAncestorWidgetOfExactType<HubOnlyLocked>() != null;

  @override
  Widget build(BuildContext context) {
    if (!(locked ?? DeviceGate.isClient)) return child;
    // Already inside a locked one: greyed once is enough.
    if (lockedAt(context)) return child;
    final inert = HubOnlyLocked(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showHubOnlyBanner(context),
        child: IgnorePointer(
          child: ExcludeFocus(
            child: Opacity(opacity: 0.45, child: child),
          ),
        ),
      ),
    );
    if (!banner) return inert;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [const HubOnlyBanner(), inert],
    );
  }
}

/// The mark of a locked [HubOnly] in the tree ([HubOnly.lockedAt]; the tests
/// look for it above every control of a main-device-only page).
class HubOnlyLocked extends StatelessWidget {
  const HubOnlyLocked({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// THE BODY OF A PAGE THAT LISTS what only the main device changes (units,
/// currencies, users…): on a client the banner stays at the top and [child]
/// — the list, still readable and scrolling — fills the rest. The page
/// itself leaves out its "add" button and disables its row actions.
/// Elsewhere [child] itself.
class HubOnlyBody extends StatelessWidget {
  const HubOnlyBody({super.key, required this.child, this.text});

  final Widget child;

  /// See [HubOnlyBanner.text].
  final String? text;

  @override
  Widget build(BuildContext context) {
    if (!DeviceGate.isClient) return child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HubOnlyBanner(text: text),
        Expanded(child: child),
      ],
    );
  }
}

/// THE LABEL OF A MENU ENTRY that only the main device does (the entry
/// itself is `enabled: !DeviceGate.isClient`): on a client the label with
/// the banner's sentence under it, small — a greyed entry that says why.
/// Elsewhere the label alone.
class HubOnlyMenuLabel extends StatelessWidget {
  const HubOnlyMenuLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    if (!DeviceGate.isClient) return Text(label);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        Text(
          AppLocalizations.of(context).hubOnlyBanner,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// The children of a list (a `ListView`, a `Column`) whose every entry only
/// the main device changes: on a client the banner first, then each child
/// locked on its own — so the list still scrolls and every row is greyed.
/// Elsewhere [children] as they are.
List<Widget> hubOnlyChildren(List<Widget> children) => !DeviceGate.isClient
    ? children
    : [
        const HubOnlyBanner(),
        for (final child in children) HubOnly(child: child),
      ];

/// The same without the banner: the entries of ONE SECTION of a page that
/// also holds what a client may change (the invoice settings: the shop's
/// header is the main device's, the printer is this device's own). The page
/// shows the banner once, at its top.
List<Widget> hubOnlyEach(List<Widget> children) => !DeviceGate.isClient
    ? children
    : [for (final child in children) HubOnly(child: child)];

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
      refusal is HubOnlyException ||
      refusal is PairedDeviceException ||
      refusal is HubAbsentException ||
      refusal is DeviceRemovedException;

  @override
  Widget build(BuildContext context) => widget.child;
}
