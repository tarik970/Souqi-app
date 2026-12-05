import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../l10n/languages.dart';

/// A language's name as the selectors show it. A language is always called
/// by its own name ("العربية", "English", "Türkçe"), whatever the app
/// language is — the owner who cannot read the current one still finds
/// theirs.
String languageName(AppLocalizations l10n, String languageCode) =>
    switch (languageCode) {
      'ar' => l10n.languageArabic,
      'tr' => l10n.languageTurkish,
      _ => l10n.languageEnglish,
    };

/// The Arabic / English / Türkçe selector of the setup screen, the settings
/// and the invoice settings. As wide as it is given, three equal segments,
/// no check mark: three names with a check do not fit a 360 dp phone at a
/// large system font.
class LanguageSegments extends StatelessWidget {
  const LanguageSegments({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<String>(
        showSelectedIcon: false,
        style: const ButtonStyle(
          padding: WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 6),
          ),
        ),
        segments: [
          for (final code in supportedLanguages)
            ButtonSegment(
              value: code,
              label: Text(
                languageName(l10n, code),
                key: ValueKey('language-$code'),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.fade,
              ),
            ),
        ],
        selected: {normalizeLanguage(selected)},
        onSelectionChanged: (selection) => onChanged(selection.first),
      ),
    );
  }
}
