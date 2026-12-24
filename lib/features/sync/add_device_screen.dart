import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/providers.dart';
import '../../core/sync/pairing_code.dart';
import '../../data/sync/device_repository.dart';
import '../../data/sync/sync_protocol.dart';
import '../../data/sync/sync_runtime.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import '../invoice/payment_qr.dart';
import '../license/license_providers.dart';
import 'sync_providers.dart';
import 'sync_text.dart';

/// MAIN DEVICE → "ADD A DEVICE": the code the new phone scans (or types),
/// good for five minutes and for one phone, and the owner's "Add" when the
/// phone asks.
///
/// The code is open only while this page is: leaving it closes the code. A
/// phone that is already receiving the shop's data goes on receiving it.
///
/// HOW THE PAGE KNOWS HOW IT WENT. The running sync says that the device
/// list "may have changed", not what became of the phone that asked. So
/// the page reads the list: a phone the owner said yes to is IN once it is
/// in the list and has come back by itself (or its connection has ended
/// with the phone still in the list); it is NOT in when the list no longer
/// holds it — the main device takes a phone out again whose copy never
/// arrived.
class AddDeviceScreen extends ConsumerStatefulWidget {
  const AddDeviceScreen({super.key, this.replaces, this.title, this.note});

  /// The device the new phone takes the place of (its name, its numbers
  /// and its place in the list), or null for a phone added beside the
  /// others.
  final int? replaces;

  /// The page's title when it is not the ordinary "Add a device".
  final String? title;

  /// A line over the code saying what it is for (a replacement).
  final String? note;

  @override
  ConsumerState<AddDeviceScreen> createState() => _AddDeviceScreenState();
}

/// What became of the phone the owner said yes to.
enum _Asked { copying, notAdded }

class _AddDeviceScreenState extends ConsumerState<AddDeviceScreen> {
  HubRuntime? _hub;
  OpenPairing? _open;
  bool _opening = true;
  Timer? _tick;

  /// The phone whose question is on screen now.
  PairRequest? _asking;

  /// The phone the owner said yes to, and the list's revision at that
  /// moment.
  PairRequest? _approved;
  int _approvedAt = 0;
  _Asked _asked = _Asked.copying;

  /// The phone the owner said no to.
  String? _declined;

  /// The list's revision when the code was first seen used.
  int? _usedAt;
  bool _finished = false;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    // After the first frame: opening a code tells every listener of the
    // sync's state, which must not happen while the page is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_openCode());
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      // The countdown — and a look at what became of the phone.
      setState(_noteUsed);
      unawaited(_check());
    });
  }

  /// Remembers where the device list stood when a phone took the code: a
  /// revision after it without a question means that phone is gone again.
  void _noteUsed([SyncStatus? status]) {
    if (_usedAt != null || !(_open?.used ?? false)) return;
    _usedAt = (status ?? _hub?.status)?.revision;
  }

  @override
  void dispose() {
    _tick?.cancel();
    // The code is over with the page (and so is the question it asks).
    _hub?.closePairing();
    super.dispose();
  }

  String _nameOf(AppLocalizations l10n, PairRequest request) {
    final name = request.name.trim();
    if (name.isNotEmpty) return name;
    final model = request.model.trim();
    return model.isNotEmpty ? model : l10n.syncDeviceNoName;
  }

  /// A new code; the one before it is void.
  Future<void> _openCode() async {
    // Asked again each time: the running sync is only there a moment after
    // the app started.
    final hub = _hub = ref.refresh(hubRuntimeProvider);
    setState(() {
      _opening = true;
      _open = null;
      _asking = null;
      _approved = null;
      _declined = null;
      _usedAt = null;
      _asked = _Asked.copying;
    });
    OpenPairing? open;
    try {
      open = await hub?.openPairing(replaces: widget.replaces);
    } on Object {
      open = null;
    }
    if (!mounted) return;
    if (open != null) hub?.approver = _approve;
    setState(() {
      _open = open;
      _opening = false;
    });
  }

  /// The new phone asks to be let in: the owner answers here.
  Future<bool> _approve(PairRequest request) async {
    if (!mounted) return false;
    setState(() => _asking = request);
    final open = _open;
    // A phone that takes another's place is what that one was.
    var field = false;
    final yes = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ApproveDeviceDialog(
        request: request,
        onField: widget.replaces == null && featureOn(Feature.multiLocation)
            ? (value) => field = value
            : null,
      ),
    );
    if (!mounted) return false;
    if (yes == true && widget.replaces == null) open?.field = field;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _asking = null;
      if (yes == true) {
        _approved = request;
        _approvedAt = _hub?.status.revision ?? 0;
        _asked = _Asked.copying;
      } else {
        _declined = _nameOf(l10n, request);
      }
    });
    return yes == true;
  }

  /// Reads the device list and says what became of the phone the owner
  /// said yes to.
  Future<void> _check() async {
    final approved = _approved;
    final hub = _hub;
    if (approved == null || hub == null || _finished || _checking) return;
    _checking = true;
    try {
      // WHAT THE CONNECTION ITSELF SAID (`OpenPairing.added`) decides: the
      // phone confirmed its copy, or its connection ended without that.
      // Nothing is guessed from the device list — the shop's other phones
      // change it too, and a phone that is added AGAIN was seen before.
      final outcome = _open?.added;
      if (outcome == true) {
        _added(approved);
        return;
      }
      // The revision first: the list read after it is at least as new.
      final revision = hub.status.revision;
      final devices =
          await DeviceRepository(ref.read(databaseProvider).db).devices();
      if (!mounted || _finished || !identical(approved, _approved)) return;
      ShopDevice? device;
      for (final d in devices) {
        if (!d.isHub && d.installId == approved.installId) device = d;
      }
      // Not added: the connection said so — or the main device has already
      // taken the phone out again (the list was told, and it is not in it).
      final out = outcome == false ||
          ((device == null || !device.isActive) && revision > _approvedAt);
      final asked = out ? _Asked.notAdded : _Asked.copying;
      if (_asked != asked) setState(() => _asked = asked);
    } on Object {
      // The next look tries again.
    } finally {
      _checking = false;
    }
  }

  void _added(PairRequest request) {
    if (_finished) return;
    _finished = true;
    final l10n = AppLocalizations.of(context);
    ref.invalidate(shopDevicesProvider);
    // Said on the page below: this one is gone.
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(l10n.syncAddAdded(_nameOf(l10n, request)))),
      );
    // This page, also when something lies over it (the status sheet).
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    if (route == null || route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  /// "4:32".
  String _left(Duration left) {
    final seconds = left.inSeconds < 0 ? 0 : left.inSeconds;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // Every word of the sync's state is a reason to look again.
    ref.listen(syncStatusProvider, (_, next) {
      final status = next.value;
      if (status != null && _usedAt == null && (_open?.used ?? false)) {
        setState(() => _noteUsed(status));
      }
      unawaited(_check());
    });
    final revision = ref.watch(
      syncStatusProvider.select((s) => s.value?.revision ?? 0),
    );
    final devices = ref.watch(shopDevicesProvider).value ?? const [];
    final max = ref.watch(licenseProvider).maxDevices;
    final used = devices.where((d) => d.isActive).length;
    final now = ref.watch(clockProvider)();
    final open = _open;
    final approved = _approved;
    final declined = _declined;

    final List<Widget> body;
    if (_opening) {
      body = const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 48),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    } else if (open == null) {
      // No address on a Wi-Fi to be reached at (or the sharing is off).
      body = [
        _Notice(
          key: const ValueKey('sync-add-no-wifi'),
          icon: Icons.wifi_off,
          text: _hub == null ? l10n.syncNotRunning : l10n.syncAddNeedsWifi,
          action: l10n.retry,
          onAction: _openCode,
        ),
      ];
    } else if (approved != null) {
      final name = _nameOf(l10n, approved);
      body = [
        if (_asked == _Asked.copying)
          _Working(
            key: const ValueKey('sync-add-copying'),
            text: l10n.syncAddCopying(name),
          )
        else
          _Notice(
            key: const ValueKey('sync-add-not-added'),
            icon: Icons.error_outline,
            text: l10n.syncAddNotAdded(name),
            action: l10n.syncNewCode,
            onAction: _openCode,
          ),
      ];
    } else if (declined != null) {
      body = [
        _Notice(
          key: const ValueKey('sync-add-not-added'),
          icon: Icons.block,
          text: l10n.syncAddNotAdded(declined),
          action: l10n.syncNewCode,
          onAction: _openCode,
        ),
      ];
    } else if (open.used) {
      body = [
        // A phone took the code. Its question comes next — or its
        // connection ended without one, which the list's revision tells.
        if (_asking == null && revision > (_usedAt ?? revision))
          _Notice(
            key: const ValueKey('sync-add-used'),
            icon: Icons.error_outline,
            text: l10n.syncAddUsed,
            action: l10n.syncNewCode,
            onAction: _openCode,
          )
        else
          _Working(
            key: const ValueKey('sync-add-connecting'),
            text: l10n.syncAddConnecting,
          ),
      ];
    } else if (!now.isBefore(open.expiresAt)) {
      body = [
        _Notice(
          key: const ValueKey('sync-add-expired'),
          icon: Icons.timer_off_outlined,
          text: l10n.syncAddExpired,
          action: l10n.syncNewCode,
          onAction: _openCode,
        ),
      ];
    } else {
      body = [
        Text(l10n.syncAddScanHint, style: theme.textTheme.bodyLarge),
        const SizedBox(height: 16),
        Center(
          child: KeyedSubtree(
            key: const ValueKey('sync-add-qr'),
            child: PaymentQrSymbol(
              text: open.offer.toQrText(),
              picture: null,
              targetDots: 208,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          l10n.syncAddExpiresIn(_left(open.expiresAt.difference(now))),
          key: const ValueKey('sync-add-countdown'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 24),
        _TypedCode(offer: open.offer),
      ];
    }

    return Scaffold(
      appBar: AppBar(title: Text(widget.title ?? l10n.syncAddDevice)),
      body: SafeArea(
        child: ListView(
          key: const ValueKey('sync-add'),
          padding: const EdgeInsets.all(16),
          children: [
            if (widget.note != null) ...[
              Text(
                widget.note!,
                key: const ValueKey('sync-add-note'),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 16),
            ],
            ...body,
            const SizedBox(height: 24),
            Text(
              l10n.syncSeats(used, max),
              key: const ValueKey('sync-add-seats'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            const SyncLanOnlyNote(),
          ],
        ),
      ),
    );
  }
}

/// The same code for a phone whose camera cannot read it: where the main
/// device is, and the code in groups, large enough to read across a
/// counter.
class _TypedCode extends StatelessWidget {
  const _TypedCode({required this.offer});

  final PairingOffer offer;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final label = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final value = theme.textTheme.titleMedium;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.syncAddTypedTitle, style: theme.textTheme.titleSmall),
            const SizedBox(height: 12),
            Text(l10n.syncAddressLabel, style: label),
            // Addresses, the port and the code are Latin digits and letters
            // whatever the app's language: shown left to right.
            for (final address in offer.addresses)
              Text(
                address,
                key: ValueKey('sync-add-address-$address'),
                textDirection: TextDirection.ltr,
                style: value,
              ),
            if (offer.port != defaultSyncPort) ...[
              const SizedBox(height: 8),
              Text(l10n.syncPortLabel, style: label),
              Text(
                '${offer.port}',
                key: const ValueKey('sync-add-port'),
                textDirection: TextDirection.ltr,
                style: value,
              ),
            ],
            const SizedBox(height: 8),
            Text(l10n.syncCodeLabel, style: label),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                offer.typedCode,
                key: const ValueKey('sync-add-code'),
                textDirection: TextDirection.ltr,
                maxLines: 1,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Something is under way: a turning ring and what it is.
class _Working extends StatelessWidget {
  const _Working({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Row(
          children: [
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(text, style: Theme.of(context).textTheme.bodyLarge),
            ),
          ],
        ),
      );
}

/// The code is of no use any more (or cannot be made): why, and the one
/// thing to do.
class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.icon,
    required this.text,
    required this.action,
    required this.onAction,
  });

  final IconData icon;
  final String text;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Icon(icon, size: 40, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(height: 12),
        Text(
          text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge,
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey('sync-new-code'),
          onPressed: onAction,
          child: Text(action),
        ),
      ],
    );
  }
}

/// "Add «Counter 2» (Samsung SM-A145F) to this shop?" — the owner's answer
/// to a phone that took the code. Pops true for "Add"; anything else is no.
///
/// [onField] (a shop with several places, app 2.0.7): the dialog also asks
/// whether it is a distributor's phone, and says every change of the answer.
class ApproveDeviceDialog extends StatefulWidget {
  const ApproveDeviceDialog({super.key, required this.request, this.onField});

  final PairRequest request;
  final ValueChanged<bool>? onField;

  @override
  State<ApproveDeviceDialog> createState() => _ApproveDeviceDialogState();
}

class _ApproveDeviceDialogState extends State<ApproveDeviceDialog> {
  bool _field = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final name = widget.request.name.trim();
    final model = widget.request.model.trim();
    final onField = widget.onField;
    return AlertDialog(
      key: const ValueKey('sync-approve-dialog'),
      icon: const Icon(Icons.smartphone_outlined),
      title: Text(
        name.isEmpty
            ? l10n.syncApproveTitle(
                model.isEmpty ? l10n.syncDeviceNoName : model,
              )
            : model.isEmpty || model == name
                ? l10n.syncApproveTitle(name)
                : l10n.syncApproveTitleModel(name, model),
      ),
      scrollable: true,
      content: onField == null
          ? Text(l10n.syncApproveText)
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.syncApproveText),
                const SizedBox(height: 8),
                SwitchListTile(
                  key: const ValueKey('sync-approve-field'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.fieldOn),
                  subtitle: Text(l10n.fieldSwitchHint),
                  value: _field,
                  onChanged: (value) {
                    setState(() => _field = value);
                    onField(value);
                  },
                ),
              ],
            ),
      actions: [
        TextButton(
          key: const ValueKey('sync-approve-deny'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.syncApproveDeny),
        ),
        FilledButton(
          key: const ValueKey('sync-approve-add'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.syncApproveAdd),
        ),
      ],
    );
  }
}
