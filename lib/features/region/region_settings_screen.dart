import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/hub_only_notice.dart';
import '../../core/format/region_format.dart';
import '../../core/providers.dart';
import '../../l10n/generated/app_localizations.dart';
import '../invoice/settings_parts.dart';
import 'region_presets.dart';

// The two number formats, shown as what they are: a number.
const _commaDot = '1,250.50';
const _dotComma = '1.250,50';

/// A country's name in the app language.
String countryName(AppLocalizations l10n, Country country) => switch (country) {
      Country.syria => l10n.countrySyria,
      Country.turkey => l10n.countryTurkey,
      Country.other => l10n.countryOther,
    };

/// The three countries as cards with a check on the chosen one — the same
/// control in the setup screen and in Settings → Region.
class CountryCards extends StatelessWidget {
  const CountryCards({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final Country? selected;
  final ValueChanged<Country> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final country in Country.values)
          Card(
            child: ListTile(
              key: ValueKey('country-${country.db}'),
              leading: Icon(
                country == Country.other ? Icons.public : Icons.flag_outlined,
              ),
              title: Text(countryName(l10n, country)),
              trailing: selected == country
                  ? Icon(Icons.check_circle, color: theme.colorScheme.primary)
                  : null,
              selected: selected == country,
              onTap: () => onSelected(country),
            ),
          ),
      ],
    );
  }
}

/// Settings → Region: the shop's country (a preset of defaults, never
/// forced), and how numbers and dates are written and where the week
/// starts — each "automatic" or the owner's own choice.
class RegionSettingsScreen extends ConsumerStatefulWidget {
  const RegionSettingsScreen({super.key});

  @override
  ConsumerState<RegionSettingsScreen> createState() =>
      _RegionSettingsScreenState();
}

class _RegionSettingsScreenState extends ConsumerState<RegionSettingsScreen> {
  bool _busy = false;

  Future<void> _chooseCountry(Country country, Country? current) async {
    if (_busy || country == current) return;
    // Taken before the first await: a preset that changes the language
    // rebuilds this page, and `ref` must not be used after an await.
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    if (country != Country.other) {
      final name = countryName(AppLocalizations.of(context), country);
      final apply = await showDialog<bool>(
        context: context,
        builder: (_) => RegionPresetDialog(countryName: name),
      );
      if (apply != true) return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final outcome = await applyRegionPreset(container, country);
      if (outcome == PresetCurrencyOutcome.kept) {
        final code = await container.read(baseCurrencyCodeProvider.future);
        // In the language the preset has just switched to.
        final l10n = lookupAppLocalizations(container.read(appLocaleProvider));
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.regionCurrencyKept(code))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final format = ref.watch(regionFormatProvider);
    final country = ref.watch(countryProvider).value;
    final notifier = ref.read(regionFormatProvider.notifier);
    final today = DateTime.now();

    // What "automatic" gives on this screen, said next to the word.
    String auto(String sample) => l10n.regionAutomatic(sample);
    String dateSample(DateStyle style) => switch (style) {
          DateStyle.dmySlash => DateFormat('dd/MM/yyyy', locale).format(today),
          DateStyle.dmyDot => DateFormat('dd.MM.yyyy', locale).format(today),
          DateStyle.auto => shortDateFormat(locale).format(today),
        };
    // 3 January 2026 is a Saturday: the name of a weekday from its number.
    String weekday(int day) => DateFormat.EEEE(locale)
        .format(DateTime(2026, 1, 3 + (day - DateTime.saturday + 7) % 7));
    // What "automatic" means in this app language, whatever is chosen now.
    final autoNumber = NumberStyle.forLanguage(locale) == NumberStyle.dotComma
        ? _dotComma
        : _commaDot;
    final autoDate = locale == 'tr'
        ? dateSample(DateStyle.dmyDot)
        : DateFormat.yMd(locale).format(today);
    final autoWeek =
        weekday(locale == 'tr' ? DateTime.monday : DateTime.saturday);

    Widget choice<T>({
      required Key key,
      required IconData icon,
      required String title,
      required T value,
      required List<(T, String)> items,
      required ValueChanged<T> onChanged,
    }) =>
        ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: DropdownButton<T>(
            key: key,
            value: value,
            isExpanded: true,
            underline: const SizedBox.shrink(),
            items: [
              for (final (item, label) in items)
                DropdownMenuItem(
                  value: item,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (next) {
              if (next != null) onChanged(next);
            },
          ),
        );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.regionTitle)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        // (The shop's country and formats: read-only, under the banner, on
        // a client of a shop.)
        children: hubOnlyChildren([
          SettingsSectionTitle(l10n.regionCountryLabel),
          SettingsHint(l10n.regionPresetNote),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: IgnorePointer(
              ignoring: _busy,
              child: CountryCards(
                selected: country,
                onSelected: (next) => _chooseCountry(next, country),
              ),
            ),
          ),
          const Divider(),
          SettingsSectionTitle(l10n.regionFormatsSection),
          choice<NumberStyle>(
            key: const ValueKey('region-number-format'),
            icon: Icons.pin_outlined,
            title: l10n.regionNumberFormat,
            value: format.numberStyle,
            items: [
              (NumberStyle.auto, auto(autoNumber)),
              (NumberStyle.commaDot, _commaDot),
              (NumberStyle.dotComma, _dotComma),
            ],
            onChanged: (style) =>
                notifier.set(format.copyWith(numberStyle: style)),
          ),
          SettingsHint(l10n.regionNumberFormatHint),
          choice<DateStyle>(
            key: const ValueKey('region-date-format'),
            icon: Icons.calendar_today_outlined,
            title: l10n.regionDateFormat,
            value: format.dateStyle,
            items: [
              (DateStyle.auto, auto(autoDate)),
              (DateStyle.dmySlash, dateSample(DateStyle.dmySlash)),
              (DateStyle.dmyDot, dateSample(DateStyle.dmyDot)),
            ],
            onChanged: (style) =>
                notifier.set(format.copyWith(dateStyle: style)),
          ),
          choice<WeekStart>(
            key: const ValueKey('region-week-start'),
            icon: Icons.view_week_outlined,
            title: l10n.regionWeekStart,
            value: format.weekStart,
            items: [
              (WeekStart.auto, auto(autoWeek)),
              (WeekStart.saturday, weekday(DateTime.saturday)),
              (WeekStart.sunday, weekday(DateTime.sunday)),
              (WeekStart.monday, weekday(DateTime.monday)),
            ],
            onChanged: (start) =>
                notifier.set(format.copyWith(weekStart: start)),
          ),
          SettingsHint(l10n.regionWeekStartHint),
          const SizedBox(height: 24),
        ]),
      ),
    );
  }
}

/// "Use the defaults of Turkey?" — what a preset fills in, before it does.
/// Pops true to apply. Has no controller and nothing to dispose.
class RegionPresetDialog extends StatelessWidget {
  const RegionPresetDialog({super.key, required this.countryName});

  final String countryName;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.regionApplyTitle(countryName)),
      content: SingleChildScrollView(child: Text(l10n.regionApplyMessage)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('region-apply'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.regionApplyButton),
        ),
      ],
    );
  }
}

/// Settings → "Region": the way to [RegionSettingsScreen], with the country
/// under it once one is chosen.
class RegionSettingsTile extends ConsumerWidget {
  const RegionSettingsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final country = ref.watch(countryProvider).value;
    return ListTile(
      key: const ValueKey('setting-region'),
      leading: const Icon(Icons.public),
      title: Text(l10n.regionTitle),
      subtitle: Text(
        country == null ? l10n.regionSubtitle : countryName(l10n, country),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const RegionSettingsScreen()),
      ),
    );
  }
}
