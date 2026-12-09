import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/sync/code_leases.dart';
import '../../data/sync/hub_change.dart' show HubChange;
import '../../l10n/generated/app_localizations.dart';
import '../security/pin_dialogs.dart';
import '../sync/review_list_screen.dart';
import '../sync/sync_dialogs.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import 'hand_over_dialog.dart';
import 'voucher_providers.dart';

/// THE CARD STOCK ACROSS THE SHOP'S DEVICES (app 1.4.2, `CodeLeases`), on
/// the main device's stock screens: for every device what it was handed,
/// what it sold and what it has left — and, on the overview
/// ([productId] null), what the owner does about it:
/// - how many cards a device is handed at a time;
/// - "Take its cards back" / "Give it cards again";
/// - the cards frozen with a device that was removed without being
///   reached: release them to this device ([decideFrozenCodes]).
///
/// No height at all in a shop of one device and on every other device.
class LeaseDevicesCard extends ConsumerStatefulWidget {
  const LeaseDevicesCard({super.key, this.productId});

  /// The product the counts are of; null = every product, with the
  /// controls.
  final int? productId;

  /// How many cards of a product a device can be handed at a time.
  static const List<int> sizes = [0, 5, 10, 20, 50, 100, 200];

  @override
  ConsumerState<LeaseDevicesCard> createState() => _LeaseDevicesCardState();
}

enum _DeviceAction { handOver, takeBack, giveAgain }

class _LeaseDevicesCardState extends ConsumerState<LeaseDevicesCard> {
  bool _busy = false;

  void _say(String message) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _setSize(int size) async {
    final settings = ref.read(settingsRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final done = await runSave<bool>(
      context,
      () async {
        await settings.setInt(SettingsKeys.codeLeaseSize, size);
        return true;
      },
      what: 'card block size',
    );
    if (done == true) container.invalidate(codeLeaseSizeProvider);
  }

  Future<void> _hold(DeviceCodes device, {required bool on}) async {
    final l10n = AppLocalizations.of(context);
    final db = ref.read(databaseProvider).db;
    final container = ProviderScope.containerOf(context, listen: false);
    if (on) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (_) => SyncConfirmDialog(
          key: const ValueKey('lease-takeback-dialog'),
          title: l10n.leaseTakeBackTitle(device.name),
          message: l10n.leaseTakeBackText,
          confirm: l10n.leaseTakeBack,
        ),
      );
      if (yes != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final done = await runSave<bool>(
        context,
        () async {
          await CodeLeases(db).setHold(device.deviceNo, on: on);
          return true;
        },
        what: 'card hold',
      );
      if (done != true) return;
      refreshVoucherData(container);
      if (mounted) {
        _say(on ? l10n.leaseTakeBackSnack : l10n.leaseGiveAgainSnack);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// "HAND IT CARDS…" (app 1.4.3): which card and how many, then the gate
  /// of every card action here (the PIN; in a shop with users the "card
  /// codes" permission, or a manager's PIN), then `CodeLeases.handOver` —
  /// and what really changed hands is said, when it is fewer than asked
  /// too.
  Future<void> _handOver(DeviceCodes device) async {
    final l10n = AppLocalizations.of(context);
    final db = ref.read(databaseProvider).db;
    final container = ProviderScope.containerOf(context, listen: false);
    final locale = ref.read(appLocaleProvider).languageCode;
    final choice = await showDialog<HandOverChoice>(
      context: context,
      builder: (_) => HandOverDialog(
        key: const ValueKey('lease-hand-dialog'),
        deviceName: device.name,
        held: device.held,
      ),
    );
    if (choice == null || !mounted) return;
    String? approvedBy;
    if (container.read(multiUserProvider)) {
      final approval = await authorizeBy(
        context,
        Permission.cardCodes,
        detail: l10n.prodHandTitle(device.name),
      );
      if (approval == null) return;
      approvedBy = approval.approvedByName;
    } else if (!await requirePin(context, reason: l10n.pinReasonCodes)) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final given = await runSave<int>(
        context,
        () async {
          // A card this main device cannot read is not handed out (it waits
          // for its key in the locked pool — app 1.4.3).
          await HubChange.lockUnreadable(db, container.read(codeCipherProvider));
          return CodeLeases(db).handOver(
            device.deviceNo,
            productId: choice.productId,
            count: choice.count,
            approvedBy: approvedBy,
          );
        },
        what: 'card hand-over',
      );
      if (given == null) return;
      refreshVoucherData(container);
      if (!mounted) return;
      String number(int value) =>
          formatMinor(value, decimals: 0, locale: locale);
      _say(
        given == 0
            ? l10n.prodHandNothing
            : given < choice.count
                ? l10n.prodHandShort(
                    device.name,
                    number(given),
                    number(choice.count),
                  )
                : l10n.prodHandDone(given, number(given), device.name),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _release(DeviceCodes device) async {
    setState(() => _busy = true);
    try {
      await decideFrozenCodes(
        context,
        deviceNo: device.deviceNo,
        deviceName: device.name,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!DeviceGate.isHub) return const SizedBox.shrink();
    final devices =
        ref.watch(deviceCodesProvider(widget.productId)).value ?? const [];
    // The main device alone: a shop of one device as far as cards go.
    if (!devices.any((d) => !d.isHub)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final controls = widget.productId == null;
    final size = ref.watch(codeLeaseSizeProvider).value;
    String count(int value) => formatMinor(value, decimals: 0, locale: locale);
    final small = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    return Card(
      key: const ValueKey('lease-devices'),
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.leaseDevicesTitle,
              style: theme.textTheme.titleSmall
                  ?.copyWith(color: theme.colorScheme.primary),
            ),
            for (final device in devices)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            device.isHub
                                ? l10n.leaseThisDevice
                                : device.removed
                                    ? '${device.name} · ${l10n.leaseRemovedTag}'
                                    : device.name,
                            style: theme.textTheme.bodyLarge,
                          ),
                          Text(
                            device.isHub
                                ? l10n.leaseCountsHub(
                                    count(device.sold),
                                    count(device.free),
                                  )
                                : l10n.leaseCounts(
                                    count(device.leased),
                                    count(device.sold),
                                    count(device.free),
                                  ),
                            key: ValueKey('lease-counts-${device.deviceNo}'),
                          ),
                          if (device.frozen > 0)
                            Text(
                              l10n.leaseFrozenCount(count(device.frozen)),
                              key: ValueKey('lease-frozen-${device.deviceNo}'),
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                          if (device.held && !device.removed)
                            Text(
                              l10n.leaseHeldNote,
                              key: ValueKey('lease-held-${device.deviceNo}'),
                              style: small,
                            ),
                          if (controls && device.frozen > 0)
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton(
                                key: ValueKey(
                                  'lease-release-${device.deviceNo}',
                                ),
                                onPressed:
                                    _busy ? null : () => _release(device),
                                // The question that follows has "Keep
                                // frozen" first and chosen (app 1.4.3).
                                child: Text(l10n.handinFrozenDecide),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (controls && !device.isHub && !device.removed)
                      PopupMenuButton<_DeviceAction>(
                        key: ValueKey('lease-menu-${device.deviceNo}'),
                        enabled: !_busy,
                        onSelected: (action) =>
                            action == _DeviceAction.handOver
                                ? _handOver(device)
                                : _hold(
                                    device,
                                    on: action == _DeviceAction.takeBack,
                                  ),
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            key: const ValueKey('lease-hand-over'),
                            value: _DeviceAction.handOver,
                            child: Text(l10n.prodHandMenu),
                          ),
                          if (device.held)
                            PopupMenuItem(
                              key: const ValueKey('lease-give-again'),
                              value: _DeviceAction.giveAgain,
                              child: Text(l10n.leaseGiveAgain),
                            )
                          else
                            PopupMenuItem(
                              key: const ValueKey('lease-take-back'),
                              value: _DeviceAction.takeBack,
                              child: Text(l10n.leaseTakeBack),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            if (controls && size != null) ...[
              const Divider(height: 24),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      size == 0
                          ? l10n.leaseSizeNone
                          : l10n.leaseSizeLabel(count(size)),
                      key: const ValueKey('lease-size-label'),
                    ),
                  ),
                  PopupMenuButton<int>(
                    key: const ValueKey('lease-size'),
                    tooltip: l10n.leaseSizeChange,
                    icon: const Icon(Icons.tune),
                    onSelected: _setSize,
                    itemBuilder: (_) => [
                      for (final option in LeaseDevicesCard.sizes)
                        CheckedPopupMenuItem(
                          key: ValueKey('lease-size-$option'),
                          value: option,
                          checked: option == size,
                          child: Text(
                            option == 0
                                ? l10n.leaseSizeOptionNone
                                : count(option),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8, bottom: 4),
                child: Text(l10n.leaseSizeHint, style: small),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A COUNTER'S OWN LINE under a card product's shop-wide counts: how many
/// of them this device can sell right now. Nothing on any other device.
class LeaseHereLine extends ConsumerWidget {
  const LeaseHereLine({super.key, required this.productId});

  final int productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!DeviceGate.isClient) return const SizedBox.shrink();
    final here = ref.watch(voucherAvailabilityProvider).value;
    if (here == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final count = here[productId] ?? 0;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        l10n.leaseHere(formatMinor(count, decimals: 0, locale: locale)),
        key: ValueKey('lease-here-$productId'),
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.bold,
          color:
              count == 0 ? theme.colorScheme.error : theme.colorScheme.primary,
        ),
      ),
    );
  }
}
