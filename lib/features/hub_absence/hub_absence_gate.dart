import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/format/region_format.dart';
import '../../core/logging/error_log.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../data/repositories/hub_absence_repository.dart';
import '../../domain/models/hub_absence.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/audit_providers.dart';
import '../security/pin_dialogs.dart';
import '../sync/sync_providers.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';

/// "STOP SELLING IF THE MAIN DEVICE HAS NOT BEEN SEEN" AS THE SCREENS SEE
/// IT (app 1.4.1; `HubAbsence`, `SellingGuard`).
///
/// The rule lives in the data layer — every sale, return, void and ledger
/// entry of a client asks it before anything is written. What is here is
/// what makes that refusal something nobody runs into by surprise:
///
/// - [HubAbsenceBanner]: from three days before, a line on the home screen
///   and on the sale screen counts down ("3 days left…", "today"); once the
///   device has stopped, the same place says so;
/// - [HubAbsentScaffold] / [HubAbsentBody]: what a screen that only writes
///   (the sale, a payment, a debt entry) shows in place of its form;
/// - [showHubAbsent]: the same words as a dialog, for what was refused at
///   the last moment or behind a button ([hubAbsenceBlocks]);
/// - [extendHubAbsence]: "Owner: allow N more days".
///
/// Nothing of this exists on the main device or on a device on its own.
///
/// WHEN IT IS READ AGAIN: whenever the sync changes its state (the main
/// device was met), when the app comes back to the front (it may be
/// another day), and after an extension. The repositories ask the database
/// themselves at every write, so a screen that is a moment behind refuses
/// nothing it should not and allows nothing it should not.
final hubAbsenceProvider = FutureProvider<HubAbsence>((ref) async {
  // No database read at all where the rule cannot apply.
  if (!DeviceGate.isClient) return HubAbsence.none;
  ref.watch(
    syncStatusProvider.select((s) => (s.value?.phase, s.value?.lastSyncAt)),
  );
  return ref.watch(hubAbsenceRepositoryProvider).status();
});

/// "HIDE FOR TODAY": the shop day the countdown line was put away for. The
/// next day the line is back — it can be put away for a day at most, and
/// never once the device has stopped.
///
/// KEPT ON THE DEVICE (app 1.4.2, `HubAbsenceRepository.hideForDay`): the
/// line stays away when the app is closed and opened again the same day.
/// This holds the answer of this run of the app, so that the line goes at
/// the tap; [hubAbsenceHiddenDayProvider] reads what was stored before.
class HubAbsenceDismissed extends Notifier<String?> {
  @override
  String? build() => null;

  void dismiss(String day) => state = day;
}

final hubAbsenceDismissedProvider =
    NotifierProvider<HubAbsenceDismissed, String?>(HubAbsenceDismissed.new);

/// The shop day the line was hidden for, as the device remembers it.
final hubAbsenceHiddenDayProvider = FutureProvider<String?>((ref) async {
  if (!DeviceGate.isClient) return null;
  return ref.watch(hubAbsenceRepositoryProvider).hiddenDay();
});

String _number(int value, String locale) =>
    formatMinor(value, decimals: 0, locale: locale);

/// "This device has not reached the main device for 31 days. Connect it to
/// the shop's Wi-Fi, or ask the owner."
String hubAbsentText(AppLocalizations l10n, HubAbsence absence) =>
    l10n.hubAbsenceBlocked(
      absence.daysAbsent,
      _number(absence.daysAbsent, l10n.localeName),
    );

/// "3 days left: connect this device to the main device" … "today".
String hubAbsenceCountdownText(AppLocalizations l10n, HubAbsence absence) {
  final left = absence.daysLeft ?? 0;
  return l10n.hubAbsenceCountdown(left, _number(left, l10n.localeName));
}

/// "Owner: allow 30 more days".
String hubAbsenceExtendLabel(AppLocalizations l10n, HubAbsence absence) =>
    l10n.hubAbsenceExtendAction(
      absence.limitDays,
      _number(absence.limitDays, l10n.localeName),
    );

/// True — after saying so ([showHubAbsent]) — when this device has stopped
/// selling. For a button that would start a return, a void, a payment: the
/// same place the license is asked (`licenseAllows`). A rule that has not
/// been read yet lets the button through; the repository refuses then.
bool hubAbsenceBlocks(BuildContext context) {
  if (!DeviceGate.isClient) return false;
  final container = ProviderScope.containerOf(context, listen: false);
  final absence = container.read(hubAbsenceProvider).value;
  if (absence == null || !absence.blocked) return false;
  showHubAbsent(context, absence: absence);
  return true;
}

/// Says that this device has stopped selling, and offers the Owner's way
/// on. [absence] null = read it now (a repository just refused).
Future<void> showHubAbsent(BuildContext context, {HubAbsence? absence}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  var known = absence;
  if (known == null) {
    // The screens behind are a moment behind too: they show it from now on.
    container.invalidate(hubAbsenceProvider);
    known = await container.read(hubAbsenceRepositoryProvider).status();
    if (!context.mounted || !known.blocked) return;
  }
  final current = known;
  await showDialog<void>(
    context: context,
    builder: (_) => HubAbsentDialog(absence: current),
  );
}

/// The dialog of [showHubAbsent].
class HubAbsentDialog extends StatelessWidget {
  const HubAbsentDialog({super.key, required this.absence});

  final HubAbsence absence;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('hub-absent-dialog'),
      icon: const Icon(Icons.phonelink_off_outlined),
      title: Text(l10n.hubAbsenceBlockedTitle),
      scrollable: true,
      content: Text(
        '${hubAbsentText(l10n, absence)}\n\n${l10n.hubAbsenceBlockedDetail}',
      ),
      actionsOverflowButtonSpacing: 4,
      actions: [
        TextButton(
          key: const ValueKey('hub-absent-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('hub-absent-dialog-extend'),
          onPressed: () async {
            // The dialog goes first: the PIN is asked over the screen, and
            // the screen is what changes when the Owner said yes.
            final navigator = Navigator.of(context);
            final below = navigator.context;
            navigator.pop();
            if (below.mounted) await extendHubAbsence(below);
          },
          child: Text(
            hubAbsenceExtendLabel(l10n, absence),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}

/// THE OWNER ALLOWS THIS DEVICE TO GO ON SELLING for the shop's limit
/// again. True when it was allowed.
///
/// WHO MAY: the Owner — asked the way every Owner-only action is asked.
/// - A shop with users: the signed-in Owner (who entered their PIN to sign
///   in) confirms; anybody else is told so and an Owner enters their own
///   PIN ("Ask a manager", `authorizeBy`).
/// - A shop without users but with the shop's PIN: that PIN.
/// - A shop with no PIN at all: there is nothing to ask for — and nowhere
///   to choose one, the PIN comes from the main device — so it is an
///   explicit confirmation.
/// Every one of them is written to the audit log (`HUB_ABSENCE_EXTEND`:
/// who, for how many days, until when, and whether a PIN was asked), and
/// that line goes up to the main device with the rest of this device's
/// work the next time the two meet.
Future<bool> extendHubAbsence(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final locale = container.read(appLocaleProvider).languageCode;
  final rule = container.read(hubAbsenceRepositoryProvider);
  final before = await rule.status();
  if (!before.applies || !context.mounted) return false;

  String? approvedBy;
  var pinTyped = false;
  if (container.read(multiUserProvider)) {
    final approval = await authorizeBy(
      context,
      null,
      detail: hubAbsenceExtendLabel(l10n, before),
    );
    if (approval == null) return false;
    approvedBy = approval.approvedByName;
    pinTyped = approval.byManager;
  } else if (await container.read(pinRepositoryProvider).isSet()) {
    if (!context.mounted) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => PinEntryDialog(reason: l10n.hubAbsenceExtendReason),
    );
    if (ok != true) return false;
    pinTyped = true;
  }
  if (!pinTyped) {
    // Nobody typed a PIN just now (the Owner is signed in, or the shop has
    // none): one deliberate "yes", so that it is never a slip of a finger.
    if (!context.mounted) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('hub-absent-confirm'),
        scrollable: true,
        title: Text(l10n.hubAbsenceExtendConfirmTitle),
        content: Text(
          l10n.hubAbsenceExtendConfirm(
            before.limitDays,
            _number(before.limitDays, locale),
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('hub-absent-confirm-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey('hub-absent-confirm-yes'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.hubAbsenceExtendConfirmYes),
          ),
        ],
      ),
    );
    if (ok != true) return false;
  }

  final after = await rule.extend(
    approvedBy: approvedBy,
    confirmedWithoutPin:
        !pinTyped && !container.read(multiUserProvider),
  );
  container
    ..invalidate(hubAbsenceProvider)
    ..invalidate(auditLogProvider);
  final until = after.extendedUntil;
  if (until != null) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            l10n.hubAbsenceExtendDone(
              shortDateFormat(locale).format(until.toLocal()),
            ),
          ),
        ),
      );
  }
  return true;
}

/// What a screen that only WRITES shows in place of its form while this
/// device has stopped selling: why, what to do, and the Owner's way on.
class HubAbsentBody extends ConsumerWidget {
  const HubAbsentBody({super.key, required this.absence});

  final HubAbsence absence;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Center(
      key: const ValueKey('hub-absent'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.phonelink_off_outlined,
              size: 56,
              color: theme.colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(
              l10n.hubAbsenceBlockedTitle,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              hubAbsentText(l10n, absence),
              key: const ValueKey('hub-absent-text'),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              l10n.hubAbsenceBlockedDetail,
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            OutlinedButton.icon(
              key: const ValueKey('hub-absent-extend'),
              onPressed: () => extendHubAbsence(context),
              icon: const Icon(Icons.more_time),
              label: Text(
                hubAbsenceExtendLabel(l10n, absence),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// For the build of a screen that only writes (a payment, a debt entry):
/// the screen to show INSTEAD while this device has stopped selling, null
/// while it has not — beside the license's own check:
///
/// ```dart
/// final absent = hubAbsentScreen(ref, title);
/// if (absent != null) return absent;
/// ```
Widget? hubAbsentScreen(WidgetRef ref, String title) {
  if (!DeviceGate.isClient) return null;
  final absence = ref.watch(hubAbsenceProvider).value;
  if (absence == null || !absence.blocked) return null;
  return HubAbsentScaffold(title: title, absence: absence);
}

/// A whole screen in that state: its title, and [HubAbsentBody].
class HubAbsentScaffold extends StatelessWidget {
  const HubAbsentScaffold({
    super.key,
    required this.title,
    required this.absence,
  });

  final String title;
  final HubAbsence absence;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: HubAbsentBody(absence: absence),
      );
}

/// THE LINE ON THE HOME SCREEN AND ON THE SALE SCREEN of a client:
///
/// - from [HubAbsence.warnDays] days before selling stops: "3 days left:
///   connect this device to the main device" (2, 1, "today"). It can be
///   closed — for that day; it never stands in the way of a sale;
/// - once the device has stopped: that it has, in the colour of an error;
///   a tap opens the full message with the Owner's way on. Not closable.
///
/// No height at all on any other device, and while there is nothing to say.
///
/// It also reads the rule again whenever the app comes back to the front:
/// the countdown is by the day, and a phone is opened in the morning.
class HubAbsenceBanner extends ConsumerStatefulWidget {
  const HubAbsenceBanner({
    super.key,
    this.padding = const EdgeInsets.fromLTRB(12, 8, 12, 0),
    this.flat = false,
    this.collapsed = false,
  });

  /// Around the card of the home screen (not used when [flat]).
  final EdgeInsetsGeometry padding;

  /// The sale screen's form: a strip across the screen, two lines at most —
  /// that screen has no room to give away.
  final bool flat;

  /// The keyboard is up (the sale screen says so): no height, typing a
  /// search needs the room.
  final bool collapsed;

  @override
  ConsumerState<HubAbsenceBanner> createState() => _HubAbsenceBannerState();
}

class _HubAbsenceBannerState extends ConsumerState<HubAbsenceBanner>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    if (DeviceGate.isClient) ref.invalidate(hubAbsenceProvider);
  }

  @override
  Widget build(BuildContext context) {
    if (!DeviceGate.isClient || widget.collapsed) {
      return const SizedBox.shrink();
    }
    final absence = ref.watch(hubAbsenceProvider).value;
    if (absence == null || !absence.applies) return const SizedBox.shrink();
    final blocked = absence.blocked;
    if (!blocked && !absence.warns) return const SizedBox.shrink();
    if (!blocked) {
      final stored = ref.watch(hubAbsenceHiddenDayProvider);
      // Not before the device has said whether it was hidden: a line that
      // shows for a moment and goes is worse than one that comes a moment
      // later.
      if (stored.isLoading) return const SizedBox.shrink();
      final hidden = ref.watch(hubAbsenceDismissedProvider) ?? stored.value;
      if (hidden == HubAbsenceRepository.dayOf(absence)) {
        return const SizedBox.shrink();
      }
    }
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final background =
        blocked ? scheme.errorContainer : scheme.tertiaryContainer;
    final foreground =
        blocked ? scheme.onErrorContainer : scheme.onTertiaryContainer;

    final flat = widget.flat;
    return Padding(
      padding: flat ? EdgeInsets.zero : widget.padding,
      child: Material(
        key: ValueKey(blocked ? 'hub-absent-banner' : 'hub-absence-countdown'),
        color: background,
        borderRadius: flat ? null : BorderRadius.circular(12),
        clipBehavior: flat ? Clip.none : Clip.antiAlias,
        child: InkWell(
          onTap: blocked
              ? () => showHubAbsent(context, absence: absence)
              : null,
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(12, flat ? 0 : 6, 4, flat ? 0 : 6),
            child: Row(
              children: [
                Icon(
                  blocked
                      ? Icons.phonelink_off_outlined
                      : Icons.wifi_tethering_error_rounded_outlined,
                  size: 20,
                  color: foreground,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      blocked
                          ? hubAbsentText(l10n, absence)
                          : hubAbsenceCountdownText(l10n, absence),
                      key: const ValueKey('hub-absence-banner-text'),
                      maxLines: flat ? 2 : null,
                      overflow: flat ? TextOverflow.ellipsis : null,
                      style: TextStyle(color: foreground),
                    ),
                  ),
                ),
                if (blocked)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: Icon(Icons.chevron_right, color: foreground),
                  )
                else
                  IconButton(
                    key: const ValueKey('hub-absence-dismiss'),
                    tooltip: l10n.hubAbsenceDismiss,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.close, size: 20, color: foreground),
                    onPressed: () {
                      final rules = ref.read(hubAbsenceRepositoryProvider);
                      final day = HubAbsenceRepository.dayOf(absence);
                      ref
                          .read(hubAbsenceDismissedProvider.notifier)
                          .dismiss(day);
                      // Remembered on the device: still hidden after the
                      // app was closed and opened again today.
                      unawaited(
                        rules.hideForDay(day).catchError(
                              (Object error, StackTrace stack) => reportError(
                                error,
                                stack,
                                context: 'hide stop-selling warning',
                              ),
                            ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
