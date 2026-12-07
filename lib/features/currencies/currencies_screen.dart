import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'rate_text.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../config/device_gate.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../data/repositories/currency_repository.dart';
import '../../domain/models/currency.dart';
import '../../l10n/generated/app_localizations.dart';
import 'currency_form_screen.dart';
import 'update_rate_dialog.dart';
import '../../core/format/region_format.dart';

class CurrenciesScreen extends ConsumerWidget {
  const CurrenciesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final currencies = ref.watch(currenciesProvider);
    final baseCode = ref.watch(baseCurrencyCodeProvider).value;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.currenciesTitle)),
      body: HubOnlyBody(
        child: currencies.when(
          data: (items) => ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, index) => _CurrencyTile(
              currency: items[index],
              baseCode: baseCode,
            ),
          ),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, stack) => LoadErrorView(e, stack),
        ),
      ),
      // Currencies and their rates are the main device's on a client of a
      // shop: nothing to add.
      floatingActionButton: DeviceGate.isClient ? null : FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const CurrencyFormScreen()),
        ),
        icon: const Icon(Icons.add),
        label: Text(l10n.addCurrency),
      ),
    );
  }
}

class _CurrencyTile extends ConsumerWidget {
  const _CurrencyTile({required this.currency, required this.baseCode});

  final Currency currency;
  final String? baseCode;

  bool get _isBase => currency.code == baseCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);

    final subtitleLines = <String>[];
    if (!_isBase && baseCode != null) {
      subtitleLines.add(rateLine(l10n, currency.code,
          formatRateValue(currency.rate, locale: locale), baseCode!));
      subtitleLines.add(currency.rateUpdatedAt == null
          ? l10n.rateNeverUpdated
          : l10n.rateUpdatedAt(shortDateFormat(locale)
              .add_jm()
              .format(currency.rateUpdatedAt!.toLocal())));
    }

    return ListTile(
      enabled: currency.isActive,
      leading: CircleAvatar(
        child: Text(
          currency.symbol.isEmpty ? currency.code : currency.symbol,
          style: const TextStyle(fontSize: 12),
        ),
      ),
      title: Row(
        children: [
          Flexible(child: Text('${currency.nameFor(locale)} (${currency.code})')),
          if (_isBase) ...[
            const SizedBox(width: 8),
            Chip(
              label: Text(l10n.baseBadge),
              visualDensity: VisualDensity.compact,
              backgroundColor: theme.colorScheme.secondaryContainer,
            ),
          ] else if (!currency.isActive) ...[
            const SizedBox(width: 8),
            Chip(
              label: Text(l10n.inactiveBadge),
              visualDensity: VisualDensity.compact,
            ),
          ],
          if (!_isBase && currency.rateUpdatedAt == null) ...[
            const SizedBox(width: 8),
            Icon(Icons.warning_amber,
                size: 18, color: theme.colorScheme.error),
          ],
        ],
      ),
      subtitle:
          subtitleLines.isEmpty ? null : Text(subtitleLines.join('\n')),
      isThreeLine: subtitleLines.length > 1,
      // A client only looks: the form opens read-only, and there is no menu
      // of things it could not do.
      onTap: !DeviceGate.isClient
          ? null
          : () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => CurrencyFormScreen(currency: currency),
                ),
              ),
      trailing: DeviceGate.isClient
          ? null
          : PopupMenuButton<void>(
        itemBuilder: (context) => [
          if (!_isBase)
            PopupMenuItem<void>(
              child: Text(l10n.updateRate),
              onTap: () => _updateRate(context),
            ),
          PopupMenuItem<void>(
            child: Text(l10n.edit),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => CurrencyFormScreen(currency: currency),
              ),
            ),
          ),
          if (!_isBase) ...[
            PopupMenuItem<void>(
              child: Text(l10n.setAsBase),
              onTap: () => _setAsBase(context, ref),
            ),
            PopupMenuItem<void>(
              child: Text(currency.isActive
                  ? l10n.inactiveBadge
                  : l10n.activeLabel),
              onTap: () => _toggleActive(context, ref),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _updateRate(BuildContext context) {
    return showUpdateRateDialog(
      context,
      currency: currency,
      baseCode: baseCode ?? '',
    );
  }

  // This tile is rebuilt, and can be replaced, while a dialog or a database
  // write is in flight. Everything needed after an await is therefore taken
  // up front: `ref` and `context` are not touched once the tile may be gone.
  Future<void> _setAsBase(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final repo = ref.read(currencyRepositoryProvider);
    if (!await repo.canChangeBase()) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.baseChangeLocked)));
      return;
    }
    if (!context.mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.baseChangeTitle),
        content: Text(l10n.baseChangeWarning(currency.code)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.setAsBase),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await repo.setBase(currency.code);
    } on BaseCurrencyLockedException {
      messenger.showSnackBar(SnackBar(content: Text(l10n.baseChangeLocked)));
    }
    container.invalidate(currenciesProvider);
    container.invalidate(baseCurrencyCodeProvider);
  }

  Future<void> _toggleActive(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await ref
          .read(currencyRepositoryProvider)
          .setActive(currency.code, !currency.isActive);
      container.invalidate(currenciesProvider);
    } on BaseCurrencyException {
      messenger
          .showSnackBar(SnackBar(content: Text(l10n.cannotDisableBase)));
    }
  }
}
