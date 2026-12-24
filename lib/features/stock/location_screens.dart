import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../config/wholesale.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/logging/error_log.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../data/repositories/location_repository.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/stock.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/audit_providers.dart';
import '../settings/wholesale_settings.dart';
import '../sync/hub_change_widgets.dart' show setFieldPhone;
import '../sync/sync_providers.dart';
import '../users/user_session.dart';
import 'location_providers.dart';
import 'stock_providers.dart';
import 'stock_settings.dart' show offerToManagers, StockRestZeroDialog;
import 'stock_text.dart';

/// What a refusal of [LocationRepository] says.
String locationRefusalText(AppLocalizations l10n, Object error) {
  if (error is! LocationException) return l10n.saveFailedGeneric;
  return switch (error.refusal) {
    LocationRefusal.nameTaken => l10n.locNameTaken,
    LocationRefusal.noName => l10n.locNoName,
    LocationRefusal.inUse => l10n.locInUse(error.devices.join(', ')),
    LocationRefusal.fixed => l10n.locFixed,
  };
}

IconData placeIcon(StockLocation place) => switch (place.kind) {
      StockLocation.shop => Icons.storefront_outlined,
      StockLocation.van => Icons.local_shipping_outlined,
      StockLocation.transit => Icons.moving_outlined,
      _ => Icons.warehouse_outlined,
    };

void _say(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

// ---- Settings ------------------------------------------------------------------

/// Settings → "Stock" → "Several locations" (app 2.0.2, design §3): the
/// shop's own switch and, while it is on, its places. Nothing for a licence
/// without the feature.
class MultiLocationTiles extends ConsumerStatefulWidget {
  const MultiLocationTiles({super.key});

  @override
  ConsumerState<MultiLocationTiles> createState() => _MultiLocationTilesState();
}

class _MultiLocationTilesState extends ConsumerState<MultiLocationTiles> {
  bool _busy = false;

  Future<void> _setFeature(bool on) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    // Taken before the first await: the app starts over.
    final container = ProviderScope.containerOf(context, listen: false);
    final restart = container.read(appRestartProvider);
    setState(() => _busy = true);
    try {
      final sure = await showDialog<bool>(
        context: context,
        builder: (_) => MultiLocationSwitchDialog(on: on),
      );
      if (sure != true || !mounted) return;
      if (on) {
        await offerToManagers(
          context,
          container,
          wanted: locationPermissions,
          askedKey: SettingsKeys.multiLocationRolesAsked,
          title: l10n.locAskRolesTitle,
          text: l10n.locAskRolesText,
        );
      }
      final places = container.read(locationRepositoryProvider);
      on ? await places.switchOn() : await places.switchOff();
      await loadFeatureSwitches(container.read(settingsRepositoryProvider));
      container.invalidate(wholesaleSwitchesProvider);
    } on Object catch (error, stack) {
      if (!isDeviceRefusal(error)) reportError(error, stack, context: 'places');
      if (mounted) _say(context, deviceRefusalText(l10n, error));
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await restart(container.read(databaseProvider), null);
  }

  @override
  Widget build(BuildContext context) {
    if (!FeatureGate.isAvailable(Feature.multiLocation)) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final stored =
        ref.watch(wholesaleSwitchesProvider).value?[Feature.multiLocation] ??
            false;
    return Column(
      key: const ValueKey('setting-places-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        HubOnly(
          child: SwitchListTile(
            key: const ValueKey('setting-places'),
            secondary: const Icon(Icons.warehouse_outlined),
            title: Text(l10n.locSettingsUse),
            subtitle: Text(l10n.locSettingsUseHint),
            value: stored,
            onChanged: _busy ? null : _setFeature,
          ),
        ),
        if (featureOn(Feature.multiLocation))
          ListTile(
            key: const ValueKey('setting-places-open'),
            leading: const Icon(Icons.store_mall_directory_outlined),
            title: Text(l10n.locPlacesTitle),
            subtitle: Text(l10n.locPlacesHint),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const LocationsScreen()),
            ),
          ),
      ],
    );
  }
}

/// What switching several locations on, or off, does. Pops true.
class MultiLocationSwitchDialog extends StatelessWidget {
  const MultiLocationSwitchDialog({super.key, required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('places-switch-dialog'),
      scrollable: true,
      title: Text(on ? l10n.locOnTitle : l10n.locOffTitle),
      content: Text(on ? l10n.locOnText : l10n.locOffText),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('places-switch-yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(on ? l10n.locSwitchOn : l10n.locSwitchOff),
        ),
      ],
    );
  }
}

// ---- The places ------------------------------------------------------------------

/// THE PLACES of the shop (main device): warehouses and vans, made here,
/// switched off never deleted; and where each device sells from.
class LocationsScreen extends ConsumerStatefulWidget {
  const LocationsScreen({super.key});

  @override
  ConsumerState<LocationsScreen> createState() => _LocationsScreenState();
}

final _everyPlaceProvider = FutureProvider.autoDispose<List<StockLocation>>(
  (ref) => ref.watch(locationRepositoryProvider).places(all: true),
);

final _deviceLocationsProvider = FutureProvider.autoDispose<Map<int, int?>>(
  (ref) => ref.watch(locationRepositoryProvider).deviceLocations(),
);

class _LocationsScreenState extends ConsumerState<LocationsScreen> {
  void _refresh() {
    final container = ProviderScope.containerOf(context, listen: false);
    container
      ..invalidate(_everyPlaceProvider)
      ..invalidate(_deviceLocationsProvider)
      ..invalidate(auditLogProvider);
    refreshPlaceData(container);
    refreshStockData(container);
  }

  Future<void> _run(Future<void> Function() job) async {
    final l10n = AppLocalizations.of(context);
    try {
      await job();
    } on LocationException catch (error) {
      if (mounted) _say(context, locationRefusalText(l10n, error));
    } on Object catch (error, stack) {
      if (isDeviceRefusal(error)) {
        if (mounted) _say(context, deviceRefusalText(l10n, error));
      } else {
        reportError(error, stack, context: 'places');
        if (mounted) _say(context, l10n.saveFailedGeneric);
      }
    } finally {
      if (mounted) _refresh();
    }
  }

  Future<void> _add() async {
    if (refusedOnClient(context)) return;
    final made = await showDialog<NewPlace>(
      context: context,
      builder: (_) => const LocationDialog(),
    );
    if (made == null || !mounted) return;
    final places = ref.read(locationRepositoryProvider);
    final stock = ref.read(stockRepositoryProvider);
    await _run(() async {
      final id = await places.add(
        name: made.name,
        kind: made.kind,
        needsReceipt: made.needsReceipt,
      );
      // "Empty now": nothing to count there — every product is 0.
      if (made.empty) await stock.restIsZero(locationId: id);
    });
  }

  Future<void> _open(StockLocation place) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LocationEditScreen(locationId: place.id),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _setDevice(int deviceNo, int? locationId) async {
    if (refusedOnClient(context)) return;
    final places = ref.read(locationRepositoryProvider);
    var done = false;
    await _run(() async {
      await places.setDeviceLocation(deviceNo, locationId);
      done = true;
    });
    // A PHONE THAT NOW SELLS FROM A VAN is a distributor's: the reduced copy
    // is offered here (app 2.0.7), where the owner thinks of it.
    final phone = (ref.read(shopDevicesProvider).value ?? const [])
        .where((device) => device.deviceNo == deviceNo)
        .firstOrNull;
    final van = (ref.read(_everyPlaceProvider).value ?? const [])
        .any((place) =>
            place.id == locationId && place.kind == StockLocation.van);
    if (!done || !van || phone == null || phone.isHub || phone.isField) return;
    if (!mounted) return;
    await setFieldPhone(context, deviceNo, phone.name, field: true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final places = ref.watch(_everyPlaceProvider).value;
    final devices = DeviceGate.isPaired
        ? (ref.watch(shopDevicesProvider).value ?? const [])
            .where((device) => device.isActive)
            .toList()
        : const [];
    final where = ref.watch(_deviceLocationsProvider).value ?? const {};
    final active = [
      for (final place in places ?? const <StockLocation>[])
        if (place.isActive) place,
    ];
    Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            text,
            style: theme.textTheme.titleSmall
                ?.copyWith(color: theme.colorScheme.primary),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: Text(l10n.locPlacesTitle)),
      floatingActionButton: DeviceGate.isClient
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey('places-add'),
              heroTag: null,
              onPressed: _add,
              icon: const Icon(Icons.add),
              label: Text(l10n.locAdd),
            ),
      body: places == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              key: const ValueKey('places-list'),
              padding: EdgeInsets.only(
                bottom: 88 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                for (final place in places)
                  ListTile(
                    key: ValueKey('place-${place.id}'),
                    leading: Icon(placeIcon(place)),
                    title: Text(
                      placeName(l10n, place),
                      style: place.isActive
                          ? null
                          : TextStyle(color: theme.colorScheme.outline),
                    ),
                    subtitle: Text(
                      [
                        placeKindText(l10n, place),
                        if (!place.isActive) l10n.locSwitchedOff,
                        if (!place.isShop)
                          place.needsReceipt
                              ? l10n.locNeedsReceiptShort
                              : l10n.locOneStepShort,
                      ].join(' · '),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _open(place),
                  ),
                if (devices.isNotEmpty) ...[
                  header(l10n.locDevicesTitle),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      l10n.locDevicesHint,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  for (final device in devices)
                    ListTile(
                      key: ValueKey('place-device-${device.deviceNo}'),
                      leading: const Icon(Icons.phone_android),
                      title: Text(device.name),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          DropdownButton<int>(
                            key: ValueKey(
                              'place-device-choice-${device.deviceNo}',
                            ),
                            isExpanded: true,
                            underline: const SizedBox.shrink(),
                            value: active.any(
                              (place) => place.id == where[device.deviceNo],
                            )
                                ? where[device.deviceNo]
                                : active.firstOrNull?.id,
                            items: [
                              for (final place in active)
                                DropdownMenuItem(
                                  value: place.id,
                                  child: Text(
                                    placeName(l10n, place),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: DeviceGate.isClient
                                ? null
                                : (id) {
                                    if (id == null) return;
                                    final shop = active.firstWhere(
                                      (place) => place.isShop,
                                      orElse: () => active.first,
                                    );
                                    _setDevice(
                                      device.deviceNo,
                                      id == shop.id ? null : id,
                                    );
                                  },
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
    );
  }
}

String placeKindText(AppLocalizations l10n, StockLocation place) =>
    switch (place.kind) {
      StockLocation.shop => l10n.locKindShop,
      StockLocation.van => l10n.locKindVan,
      StockLocation.transit => l10n.locOnTheWay,
      _ => l10n.locKindWarehouse,
    };

/// A new place, as [LocationDialog] pops it.
class NewPlace {
  const NewPlace({
    required this.name,
    required this.kind,
    required this.needsReceipt,
    required this.empty,
  });

  final String name;
  final String kind;
  final bool needsReceipt;

  /// Nothing is there yet: every product starts at 0.
  final bool empty;
}

/// "New place": name, warehouse or van, receive with confirmation (on for a
/// van, off for a warehouse beside the shop — Q18), empty now. Pops a
/// [NewPlace].
class LocationDialog extends StatefulWidget {
  const LocationDialog({super.key});

  @override
  State<LocationDialog> createState() => _LocationDialogState();
}

class _LocationDialogState extends State<LocationDialog> {
  // Owned by this dialog (dialogs own their controllers).
  final _name = TextEditingController();
  String _kind = StockLocation.warehouse;
  bool? _receipt;
  bool _empty = true;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(
      NewPlace(
        name: name,
        kind: _kind,
        needsReceipt: _receipt ?? _kind == StockLocation.van,
        empty: _empty,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final receipt = _receipt ?? _kind == StockLocation.van;
    return AlertDialog(
      key: const ValueKey('place-dialog'),
      scrollable: true,
      title: Text(l10n.locAdd),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('place-name'),
            controller: _name,
            autofocus: true,
            maxLength: 40,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _done(),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: l10n.locName),
          ),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            key: const ValueKey('place-kind'),
            segments: [
              ButtonSegment(
                value: StockLocation.warehouse,
                icon: const Icon(Icons.warehouse_outlined),
                label: Text(l10n.locKindWarehouse),
              ),
              ButtonSegment(
                value: StockLocation.van,
                icon: const Icon(Icons.local_shipping_outlined),
                label: Text(l10n.locKindVan),
              ),
            ],
            selected: {_kind},
            onSelectionChanged: (kind) => setState(() => _kind = kind.first),
          ),
          SwitchListTile(
            key: const ValueKey('place-receipt'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.locNeedsReceipt),
            subtitle: Text(l10n.locNeedsReceiptHint),
            value: receipt,
            onChanged: (on) => setState(() => _receipt = on),
          ),
          CheckboxListTile(
            key: const ValueKey('place-empty'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(l10n.locEmptyNow),
            subtitle: Text(l10n.locEmptyNowHint),
            value: _empty,
            onChanged: (on) => setState(() => _empty = on ?? false),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('place-save'),
          onPressed: _name.text.trim().isEmpty ? null : _done,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

/// "Name": pops the new name.
class LocationNameDialog extends StatefulWidget {
  const LocationNameDialog({super.key, required this.name});

  final String name;

  @override
  State<LocationNameDialog> createState() => _LocationNameDialogState();
}

class _LocationNameDialogState extends State<LocationNameDialog> {
  late final _name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('place-name-dialog'),
      scrollable: true,
      title: Text(l10n.locName),
      content: TextField(
        key: const ValueKey('place-rename'),
        controller: _name,
        autofocus: true,
        maxLength: 40,
        onSubmitted: (text) => Navigator.of(context).pop(text.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('place-rename-save'),
          onPressed: () => Navigator.of(context).pop(_name.text.trim()),
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

/// ONE PLACE: its name, how goods arrive there, what happens below zero,
/// "everything not counted is 0", switched off / on.
class LocationEditScreen extends ConsumerStatefulWidget {
  const LocationEditScreen({super.key, required this.locationId});

  final int locationId;

  @override
  ConsumerState<LocationEditScreen> createState() => _LocationEditScreenState();
}

final _placeProvider = FutureProvider.autoDispose.family<StockLocation?, int>(
  (ref, id) => ref.watch(stockRepositoryProvider).location(id),
);

class _LocationEditScreenState extends ConsumerState<LocationEditScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() job) async {
    if (refusedOnClient(context)) return;
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _busy = true);
    try {
      await job();
    } on LocationException catch (error) {
      if (mounted) _say(context, locationRefusalText(l10n, error));
    } on Object catch (error, stack) {
      if (isDeviceRefusal(error)) {
        if (mounted) _say(context, deviceRefusalText(l10n, error));
      } else {
        reportError(error, stack, context: 'place');
        if (mounted) _say(context, l10n.saveFailedGeneric);
      }
    } finally {
      container
        ..invalidate(_placeProvider(widget.locationId))
        ..invalidate(auditLogProvider);
      refreshPlaceData(container);
      refreshStockData(container);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename(StockLocation place) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => LocationNameDialog(name: place.name),
    );
    if (name == null || name == place.name || !mounted) return;
    final places = ref.read(locationRepositoryProvider);
    await _run(() => places.rename(place.id, name));
  }

  Future<void> _restIsZero(StockLocation place) async {
    final l10n = AppLocalizations.of(context);
    final locale = ref.read(appLocaleProvider).languageCode;
    final stock = ref.read(stockRepositoryProvider);
    final progress = await stock.progress(locationId: place.id);
    if (!mounted) return;
    final left = progress.products - progress.counted;
    if (left <= 0) {
      _say(context, l10n.stkRestZeroNone);
      return;
    }
    final sure = await showDialog<bool>(
      context: context,
      builder: (_) => StockRestZeroDialog(
        count: formatMinor(left, decimals: 0, locale: locale),
      ),
    );
    if (sure != true || !mounted) return;
    await _run(() => stock.restIsZero(locationId: place.id));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final place = ref.watch(_placeProvider(widget.locationId)).value;
    final places = ref.read(locationRepositoryProvider);
    final stock = ref.read(stockRepositoryProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(place == null ? l10n.locPlacesTitle : placeName(l10n, place)),
      ),
      body: place == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              key: const ValueKey('place-edit'),
              padding: EdgeInsets.only(
                bottom: 16 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                if (!place.isShop)
                  HubOnly(
                    child: ListTile(
                      key: const ValueKey('place-edit-name'),
                      leading: Icon(placeIcon(place)),
                      title: Text(placeName(l10n, place)),
                      subtitle: Text(placeKindText(l10n, place)),
                      trailing: const Icon(Icons.edit_outlined),
                      enabled: !_busy,
                      onTap: () => _rename(place),
                    ),
                  ),
                if (!place.isShop)
                  HubOnly(
                    child: SwitchListTile(
                      key: const ValueKey('place-edit-receipt'),
                      secondary: const Icon(Icons.fact_check_outlined),
                      title: Text(l10n.locNeedsReceipt),
                      subtitle: Text(l10n.locNeedsReceiptHint),
                      value: place.needsReceipt,
                      onChanged: _busy
                          ? null
                          : (on) =>
                              _run(() => places.setNeedsReceipt(place.id, on)),
                    ),
                  ),
                HubOnly(
                  child: ListTile(
                    leading: const Icon(Icons.exposure_neg_1),
                    title: Text(l10n.stkSettingsBelowZero),
                    subtitle: DropdownButton<BelowZero>(
                      key: const ValueKey('place-edit-below-zero'),
                      value: place.belowZero,
                      isExpanded: true,
                      underline: const SizedBox.shrink(),
                      items: [
                        for (final mode in BelowZero.values)
                          DropdownMenuItem(
                            value: mode,
                            child: Text(
                              belowZeroText(l10n, mode),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: _busy
                          ? null
                          : (mode) {
                              if (mode == null) return;
                              _run(() => stock.setBelowZero(place.id, mode));
                            },
                    ),
                  ),
                ),
                if (place.isActive)
                  HubOnly(
                    child: ListTile(
                      key: const ValueKey('place-edit-rest-zero'),
                      leading: const Icon(Icons.exposure_zero),
                      title: Text(l10n.stkRestZero),
                      subtitle: Text(l10n.stkRestZeroHint),
                      enabled: !_busy,
                      onTap: () => _restIsZero(place),
                    ),
                  ),
                if (!place.isShop)
                  HubOnly(
                    child: SwitchListTile(
                      key: const ValueKey('place-edit-active'),
                      secondary: const Icon(Icons.power_settings_new),
                      title: Text(l10n.locActive),
                      subtitle: Text(l10n.locActiveHint),
                      value: place.isActive,
                      onChanged: _busy
                          ? null
                          : (on) => _run(() => places.setActive(place.id, on)),
                    ),
                  ),
              ],
            ),
    );
  }
}

// ---- Choosing a place --------------------------------------------------------------

/// "TAKE FROM: Warehouse 2" on the sale screen (§3): for a seller who may
/// move stock, in a shop with more than one place. For the whole sale — a
/// line may say otherwise ([LineTakeFromChip]); put back after it. Never in
/// the way of the sale button: the chip reads nothing the sale waits for.
class TakeFromChip extends ConsumerWidget {
  const TakeFromChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!featureOn(Feature.multiLocation) ||
        !ref.watch(allowsProvider(Permission.transferStock))) {
      return const SizedBox.shrink();
    }
    final places = ref.watch(knownPlacesProvider).value ?? const [];
    if (places.length < 2) return const SizedBox.shrink();
    final here = ref.watch(stockPlaceProvider).value;
    return _TakeFromMenu(
      name: 'sale-take-from',
      places: places,
      usual: here?.id,
      chosen: ref.watch(saleTakeFromProvider),
      onChosen: ref.read(saleTakeFromProvider.notifier).choose,
    );
  }
}

/// "From: Warehouse 2" for ONE LINE of the sale (app 2.0.5), in its quantity
/// sheet: [chosen] null = where the sale takes its goods from. For the same
/// person, in the same shop as [TakeFromChip]; nothing for everybody else.
class LineTakeFromChip extends ConsumerWidget {
  const LineTakeFromChip({
    super.key,
    required this.chosen,
    required this.onChosen,
  });

  final int? chosen;
  final ValueChanged<int?> onChosen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!featureOn(Feature.multiLocation) ||
        !ref.watch(allowsProvider(Permission.transferStock))) {
      return const SizedBox.shrink();
    }
    final places = ref.watch(knownPlacesProvider).value ?? const [];
    if (places.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Center(
        child: _TakeFromMenu(
          name: 'line-take-from',
          places: places,
          usual: ref.watch(salePlaceProvider).value?.id,
          chosen: chosen,
          onChosen: onChosen,
        ),
      ),
    );
  }
}

/// The chip and its menu: [usual] is chosen by choosing nothing.
class _TakeFromMenu extends StatelessWidget {
  const _TakeFromMenu({
    required this.name,
    required this.places,
    required this.usual,
    required this.chosen,
    required this.onChosen,
  });

  final String name;
  final List<StockLocation> places;
  final int? usual;
  final int? chosen;
  final ValueChanged<int?> onChosen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final now = places.firstWhere(
      (place) => place.id == chosen,
      orElse: () => places.firstWhere(
        (place) => place.id == usual,
        orElse: () => places.first,
      ),
    );
    final moved = chosen != null && chosen != usual;
    return PopupMenuButton<int>(
      key: ValueKey(name),
      tooltip: l10n.locTakeFrom,
      onSelected: (id) => onChosen(id == usual ? null : id),
      itemBuilder: (_) => [
        for (final place in places)
          CheckedPopupMenuItem(
            key: ValueKey('$name-${place.id}'),
            value: place.id,
            checked: place.id == now.id,
            child: Text(placeName(l10n, place)),
          ),
      ],
      child: Chip(
        avatar: Icon(placeIcon(now), size: 18),
        label: Text(l10n.locTakeFromPlace(placeName(l10n, now))),
        backgroundColor:
            moved ? Theme.of(context).colorScheme.tertiaryContainer : null,
      ),
    );
  }
}

/// The places as chips above the stock list, for a person who sees every
/// place (scope `stock` = all). Nothing with one place.
class StockPlaceBar extends ConsumerWidget {
  const StockPlaceBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!featureOn(Feature.multiLocation) || !ref.watch(seesAllPlacesProvider)) {
      return const SizedBox.shrink();
    }
    final places = ref.watch(stockPlacesProvider).value ?? const [];
    if (places.length < 2) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final shown = ref.watch(stockViewPlaceProvider).value;
    return SizedBox(
      width: double.infinity,
      child: SingleChildScrollView(
        key: const ValueKey('stock-places'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: Row(
          children: [
            for (final place in places)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: ChoiceChip(
                  key: ValueKey('stock-place-${place.id}'),
                  avatar: Icon(placeIcon(place), size: 18),
                  label: Text(placeName(l10n, place)),
                  selected: shown?.id == place.id,
                  onSelected: (_) => ref
                      .read(stockPlaceChoiceProvider.notifier)
                      .choose(place.id),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A place to choose in a form (a purchase, a transfer): the active places,
/// [value] selected. Pops nothing: [onChanged] is told.
class PlaceDropdown extends ConsumerWidget {
  const PlaceDropdown({
    super.key,
    required this.value,
    required this.onChanged,
    this.label,
    this.except,
    this.known = false,
    this.enabled = true,
  });

  final int? value;
  final ValueChanged<int> onChanged;
  final String? label;

  /// A place that may not be chosen here (the other side of a transfer).
  final int? except;

  /// Only places whose stock this device knows ([knownPlacesProvider]): where
  /// goods are sent from, what is counted.
  final bool known;

  /// Off = the place is given and only shown (the van that is loaded).
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final places = [
      for (final place in ref
              .watch(known ? knownPlacesProvider : stockPlacesProvider)
              .value ??
          const <StockLocation>[])
        if (place.id != except) place,
    ];
    final shown =
        places.any((place) => place.id == value) ? value : null;
    Widget named(StockLocation place) => Row(
          children: [
            Icon(placeIcon(place), size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                placeName(l10n, place),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        );
    final decoration = InputDecoration(
      labelText: label,
      isDense: true,
      border: const OutlineInputBorder(),
    );
    if (!enabled) {
      return InputDecorator(
        decoration: decoration,
        isEmpty: shown == null,
        child: shown == null
            ? null
            : named(places.firstWhere((place) => place.id == shown)),
      );
    }
    return InputDecorator(
      decoration: decoration,
      child: DropdownButton<int>(
        value: shown,
        isExpanded: true,
        isDense: true,
        underline: const SizedBox.shrink(),
        hint: Text(l10n.locChoose),
        items: [
          for (final place in places)
            DropdownMenuItem(value: place.id, child: named(place)),
        ],
        onChanged: (id) {
          if (id != null) onChanged(id);
        },
      ),
    );
  }
}
