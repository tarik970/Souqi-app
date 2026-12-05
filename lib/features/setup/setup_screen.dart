import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/wholesale.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/providers.dart';
import '../../domain/models/invoice_settings.dart';
import '../../l10n/generated/app_localizations.dart';
import '../invoice/invoice_providers.dart';
import '../settings/wholesale_settings.dart';
import '../../core/widgets/language_segments.dart';
import '../region/region_presets.dart';
import '../region/region_settings_screen.dart';

const shopTypeGrocery = 'GROCERY';
const shopTypeCards = 'CARDS';
const shopTypeBoth = 'BOTH';

/// First-launch screen: choose the app language, the shop type and whether
/// the shop has a receipt printer (which sets the invoice output mode:
/// Print, or Share for shops without one). All three can be changed later.
///
/// The shop type "Wholesale" also switches the three wholesale features on,
/// makes invoices and statements A4 and adds the carton and pack units
/// ([becomeWholesale]); the other types switch nothing on.
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key});

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  String _shopType = shopTypeGrocery;
  bool _hasPrinter = true;
  bool _saving = false;

  /// The country whose defaults the shop starts with (app 1.1.1). Syria is
  /// what a new shop always started as; any of the three can be chosen and
  /// everything it fills in can be changed afterwards.
  Country _country = Country.syria;

  /// Choosing a country switches the screen to its language at once — the
  /// owner sees what they chose — and the language selector above still
  /// changes it back.
  void _chooseCountry(Country country) {
    setState(() => _country = country);
    final language = RegionPreset.of(country).appLanguage;
    if (language != null) {
      ref.read(appLocaleProvider.notifier).set(Locale(language));
    }
  }

  Future<void> _start() async {
    setState(() => _saving = true);
    final settings = ref.read(settingsRepositoryProvider);
    // The three writes below finish even if this screen is gone meanwhile
    // (back button), so they go through the container, not through `ref`.
    final container = ProviderScope.containerOf(context, listen: false);
    await settings.setString(SettingsKeys.shopType, _shopType);
    await settings.setString(
      SettingsKeys.outputMode,
      (_hasPrinter ? OutputMode.print : OutputMode.share).db,
    );
    if (_shopType == shopTypeWholesale) await becomeWholesale(container);
    // The country's defaults: invoice language, base currency, date format,
    // first day of the week, phone country code. The app language is
    // already the one on the screen.
    await applyRegionPreset(container, _country, keepAppLanguage: true);
    // The invoice settings may already be loaded; make them re-read.
    container.invalidate(invoiceSettingsProvider);
    await settings.setBool(SettingsKeys.setupDone, true);
    container.read(setupDoneProvider.notifier).complete();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider);
    final theme = Theme.of(context);

    final shopTypes = <(String, String, IconData)>[
      (shopTypeGrocery, l10n.shopTypeGrocery, Icons.storefront),
      (shopTypeCards, l10n.shopTypeCards, Icons.sim_card),
      (shopTypeBoth, l10n.shopTypeBoth, Icons.all_inclusive),
      (shopTypeWholesale, l10n.shopTypeWholesale, Icons.warehouse_outlined),
    ];

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 24),
            // Brand rule: the logo appears on cream/white surfaces only.
            Image.asset('assets/branding/souqi_logo.png', height: 160),
            const SizedBox(height: 16),
            Text(
              l10n.setupWelcome,
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              l10n.setupIntro,
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 32),
            Text(l10n.setupLanguage, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            LanguageSegments(
              selected: locale.languageCode,
              onChanged: (code) =>
                  ref.read(appLocaleProvider.notifier).set(Locale(code)),
            ),
            const SizedBox(height: 24),
            Text(l10n.regionCountryLabel, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              l10n.regionPresetNote,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
            const SizedBox(height: 8),
            CountryCards(selected: _country, onSelected: _chooseCountry),
            const SizedBox(height: 24),
            Text(l10n.setupShopType, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final (value, label, icon) in shopTypes)
              Card(
                child: ListTile(
                  key: ValueKey('setup-shop-$value'),
                  leading: Icon(icon),
                  title: Text(label),
                  trailing: _shopType == value
                      ? Icon(Icons.check_circle,
                          color: theme.colorScheme.primary)
                      : null,
                  selected: _shopType == value,
                  onTap: () => setState(() => _shopType = value),
                ),
              ),
            const SizedBox(height: 24),
            Text(l10n.setupPrinterQuestion, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final (value, label, icon) in [
              (true, l10n.setupPrinterYes, Icons.print),
              (false, l10n.setupPrinterNo, Icons.share),
            ])
              Card(
                child: ListTile(
                  key: ValueKey('setup-printer-$value'),
                  leading: Icon(icon),
                  title: Text(label),
                  trailing: _hasPrinter == value
                      ? Icon(Icons.check_circle,
                          color: theme.colorScheme.primary)
                      : null,
                  selected: _hasPrinter == value,
                  onTap: () => setState(() => _hasPrinter = value),
                ),
              ),
            const SizedBox(height: 32),
            FilledButton(
              key: const ValueKey('setup-start'),
              onPressed: _saving ? null : _start,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(l10n.setupStart),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
