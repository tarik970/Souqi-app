import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/hub_only_notice.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/logging/error_log.dart';
import '../../core/l10n/languages.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/utils/normalize.dart';
import '../../core/widgets/language_segments.dart';
import '../../domain/models/legal_settings.dart';
import '../../domain/models/tax.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/audit_providers.dart';
import '../security/pin_dialogs.dart';
import 'invoice_providers.dart';
import 'invoice_text.dart';
import 'legal_text.dart';
import 'settings_parts.dart';

/// Whether [title] calls the paper an official invoice: it holds the word
/// "fatura" in any casing ("FATURA", "e-Fatura", "Satış Faturası"). Souqi
/// issues none — the owner who types it is told so, once.
bool mentionsFatura(String title) => normalizeName(title).contains('fatura');

/// Settings → Invoice → "Legal & tax" (app 1.1.1): the document titles, the
/// legal footer line, the shop's tax identity and the tax display. Nothing
/// here is forced on a shop and every text can be rewritten — per invoice
/// language, because a paper is printed in that language.
///
/// Everything saves at once, like the rest of the invoice settings. The
/// legal footer — the line that says what the paper is NOT — asks for the
/// PIN when one is set and is written to the audit log.
class LegalSettingsScreen extends ConsumerStatefulWidget {
  const LegalSettingsScreen({super.key});

  @override
  ConsumerState<LegalSettingsScreen> createState() =>
      _LegalSettingsScreenState();
}

class _LegalSettingsScreenState extends ConsumerState<LegalSettingsScreen> {
  /// The invoice language whose texts are being edited; null = the one the
  /// invoices are printed in now.
  String? _editing;

  void _change(LegalSettings Function(LegalSettings legal) update) {
    ref
        .read(invoiceSettingsProvider.notifier)
        .change((s) => s.copyWith(legal: update(s.legal)));
  }

  /// A change of the legal footer: PIN when one is set, then written
  /// together with its line in the audit log.
  Future<void> _changeFooter(
    LegalSettings Function(LegalSettings legal) update,
    Map<String, Object?> details,
  ) async {
    final l10n = AppLocalizations.of(context);
    // Taken before the first await: saved even if the page was left.
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (!await requirePinIfSet(context, reason: l10n.legalFooterPinReason, permission: Permission.settings)) {
      return;
    }
    try {
      await container.read(invoiceSettingsProvider.notifier).changeAudited(
            (s) => s.copyWith(legal: update(s.legal)),
            action: AuditAction.legalFooterChange,
            details: details,
          );
      container.invalidate(auditLogProvider);
    } on Object catch (error, stack) {
      reportError(error, stack, context: 'legal footer');
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.saveFailedGeneric)));
    }
  }

  Future<String?> _ask({
    required String title,
    required String initial,
    String? hint,
    int maxLength = 60,
    int maxLines = 1,
  }) =>
      showDialog<String>(
        context: context,
        builder: (_) => LegalTextDialog(
          title: title,
          initial: initial,
          hint: hint,
          maxLength: maxLength,
          maxLines: maxLines,
        ),
      );

  /// Rewrites one of the per-language texts.
  Future<void> _editText(
    LegalText text,
    String language, {
    required String title,
    required String current,
  }) async {
    final next = await _ask(title: title, initial: current);
    if (next == null || next == current || !mounted) return;
    if (text == LegalText.footer) {
      await _changeFooter(
        (legal) => legal.withText(text, language, next),
        {'field': 'text', 'language': language, 'text': next},
      );
      return;
    }
    _change((legal) => legal.withText(text, language, next));
    final isTitle =
        text == LegalText.titleThermal || text == LegalText.titleA4;
    if (isTitle && mentionsFatura(next)) await _warnFaturaOnce();
  }

  /// "Souqi does not issue official e-Fatura / e-Arşiv documents" — the
  /// first time a title says "Fatura", and never again.
  Future<void> _warnFaturaOnce() async {
    final settings = ref.read(settingsRepositoryProvider);
    if (await settings.getBool(SettingsKeys.faturaWarningShown)) return;
    await settings.setBool(SettingsKeys.faturaWarningShown, true);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => const FaturaWarningDialog(),
    );
  }

  Future<void> _editIdentity({
    required String title,
    required String current,
    required LegalSettings Function(LegalSettings legal, String value) apply,
    int maxLength = 40,
    int maxLines = 1,
  }) async {
    final next = await _ask(
      title: title,
      initial: current,
      maxLength: maxLength,
      maxLines: maxLines,
    );
    if (next == null || next == current) return;
    _change((legal) => apply(legal, next));
  }

  Future<void> _addRate(TaxConfig tax) async {
    final rate = await showDialog<int>(
      context: context,
      builder: (_) => const TaxRateDialog(),
    );
    if (rate == null) return;
    _change((legal) => legal.copyWith(
          tax: legal.tax.copyWith(
            ratesBp: ({...legal.tax.ratesBp, rate}.toList()..sort()),
          ),
        ));
  }

  void _removeRate(int rate) {
    _change((legal) {
      final rates = [...legal.tax.ratesBp]..remove(rate);
      return legal.copyWith(tax: legal.tax.copyWith(ratesBp: rates));
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final s = ref.watch(invoiceSettingsProvider).value;
    if (s == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.legalSettingsTitle)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final legal = s.legal;
    final tax = legal.tax;
    final language = _editing ?? s.language;
    // The texts as a paper in the language being edited prints them.
    final paper = s.copyWith(language: language);
    final paperL10n = lookupAppLocalizations(Locale(language));
    String shown(LegalText text) => legalText(paper, text, paperL10n);
    String rate(int bp) =>
        l10n.percentValue(formatBasisPoints(bp, locale: locale));

    Widget textTile(
      LegalText text, {
      required Key key,
      required String title,
      IconData icon = Icons.title,
    }) {
      final current = shown(text);
      return ListTile(
        key: key,
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(
          current.isEmpty ? l10n.legalTextNone : current,
          // The text is in the invoice language, whatever the app's is.
          textDirection:
              isRtlLanguage(language) ? TextDirection.rtl : TextDirection.ltr,
        ),
        trailing: const Icon(Icons.edit_outlined),
        onTap: () =>
            _editText(text, language, title: title, current: current),
      );
    }

    Widget identityTile({
      required Key key,
      required String title,
      required String value,
      required LegalSettings Function(LegalSettings legal, String value) apply,
      int maxLength = 40,
      int maxLines = 1,
    }) =>
        ListTile(
          key: key,
          title: Text(title),
          subtitle: Text(value.trim().isEmpty ? l10n.legalTextNone : value),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () => _editIdentity(
            title: title,
            current: value,
            apply: apply,
            maxLength: maxLength,
            maxLines: maxLines,
          ),
        );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.legalSettingsTitle)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        // (The shop's titles, footer and tax identity: read-only, under the
        // banner, on a client of a shop.)
        children: hubOnlyChildren([
          // What these papers are not — said first, and always.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Card(
              color: theme.colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        l10n.legalNotOfficialNote,
                        key: const ValueKey('legal-note'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SettingsSectionTitle(l10n.legalTextsLanguage),
          SettingsHint(l10n.legalTextsLanguageHint),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: LanguageSegments(
              key: const ValueKey('legal-language'),
              selected: language,
              onChanged: (code) => setState(() => _editing = code),
            ),
          ),
          SettingsSectionTitle(l10n.legalTitlesSection),
          textTile(
            LegalText.titleThermal,
            key: const ValueKey('legal-title-thermal'),
            title: l10n.legalTitleThermal,
            icon: Icons.receipt_long_outlined,
          ),
          textTile(
            LegalText.titleA4,
            key: const ValueKey('legal-title-a4'),
            title: l10n.legalTitleA4,
            icon: Icons.description_outlined,
          ),
          SettingsHint(l10n.legalTitlesHint),
          SettingsSectionTitle(l10n.legalFooterSection),
          SwitchListTile(
            key: const ValueKey('legal-footer-switch'),
            secondary: const Icon(Icons.gavel_outlined),
            title: Text(l10n.legalFooterSwitch),
            subtitle: Text(l10n.legalFooterSwitchHint),
            value: legal.footerOn(language),
            onChanged: (on) => _changeFooter(
              (legal) => legal.copyWith(footerEnabled: on),
              {'field': 'switch', 'on': on},
            ),
          ),
          textTile(
            LegalText.footer,
            key: const ValueKey('legal-footer-text'),
            title: l10n.legalFooterText,
            icon: Icons.short_text,
          ),
          SettingsSectionTitle(l10n.legalIdentitySection),
          SettingsHint(l10n.legalIdentityHint),
          identityTile(
            key: const ValueKey('legal-tax-number'),
            title: l10n.legalTaxNumberField,
            value: legal.taxNumber,
            apply: (legal, v) => legal.copyWith(taxNumber: v),
          ),
          identityTile(
            key: const ValueKey('legal-tax-office'),
            title: l10n.legalTaxOfficeLabel,
            value: legal.taxOffice,
            apply: (legal, v) => legal.copyWith(taxOffice: v),
          ),
          identityTile(
            key: const ValueKey('legal-mersis'),
            title: l10n.legalMersisLabel,
            value: legal.mersisNo,
            apply: (legal, v) => legal.copyWith(mersisNo: v),
          ),
          identityTile(
            key: const ValueKey('legal-trade-registry'),
            title: l10n.legalTradeRegistryLabel,
            value: legal.tradeRegistryNo,
            apply: (legal, v) => legal.copyWith(tradeRegistryNo: v),
          ),
          identityTile(
            key: const ValueKey('legal-address'),
            title: l10n.legalAddressLabel,
            value: legal.address,
            apply: (legal, v) => legal.copyWith(address: v),
            maxLength: 160,
            maxLines: 3,
          ),
          SettingsSectionTitle(l10n.taxSection),
          SwitchListTile(
            key: const ValueKey('tax-switch'),
            secondary: const Icon(Icons.percent),
            title: Text(l10n.taxSwitch),
            subtitle: Text(l10n.taxSwitchHint),
            value: tax.enabled,
            onChanged: (on) => _change(
              (legal) => legal.copyWith(tax: legal.tax.copyWith(enabled: on)),
            ),
          ),
          if (tax.enabled) ...[
            textTile(
              LegalText.taxName,
              key: const ValueKey('tax-name'),
              title: l10n.taxNameLabel,
              icon: Icons.label_outline,
            ),
            SwitchListTile(
              key: const ValueKey('tax-included'),
              secondary: const Icon(Icons.sell_outlined),
              title: Text(l10n.taxPricesInclude),
              subtitle: Text(
                tax.pricesIncludeTax
                    ? l10n.taxPricesIncludeOn
                    : l10n.taxPricesIncludeOff,
              ),
              value: tax.pricesIncludeTax,
              onChanged: (on) => _change(
                (legal) => legal.copyWith(
                  tax: legal.tax.copyWith(pricesIncludeTax: on),
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.star_outline),
              title: Text(l10n.taxDefaultRate),
              subtitle: DropdownButton<int>(
                key: const ValueKey('tax-default-rate'),
                value: tax.defaultRateBp,
                isExpanded: true,
                underline: const SizedBox.shrink(),
                items: [
                  for (final bp in tax.choices())
                    DropdownMenuItem(value: bp, child: Text(rate(bp))),
                ],
                onChanged: (bp) {
                  if (bp == null) return;
                  _change((legal) => legal.copyWith(
                        tax: legal.tax.copyWith(defaultRateBp: bp),
                      ));
                },
              ),
            ),
            SettingsHint(l10n.taxDefaultRateHint),
            SettingsSectionTitle(l10n.taxRatesLabel),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final bp in tax.ratesBp)
                    InputChip(
                      key: ValueKey('tax-rate-$bp'),
                      label: Text(rate(bp)),
                      // The last rate stays: a list with none offers
                      // nothing to choose.
                      onDeleted: tax.ratesBp.length > 1
                          ? () => _removeRate(bp)
                          : null,
                    ),
                  ActionChip(
                    key: const ValueKey('tax-rate-add'),
                    avatar: const Icon(Icons.add, size: 18),
                    label: Text(l10n.taxAddRate),
                    onPressed: () => _addRate(tax),
                  ),
                ],
              ),
            ),
            SettingsHint(l10n.taxRatesHint),
          ],
        ]),
      ),
    );
  }
}

/// One line (or a few) of text to rewrite: a title, the footer, a field of
/// the shop's identity. Pops the trimmed text; null when cancelled.
///
/// The dialog owns its controller (see the dialog rule of the project).
class LegalTextDialog extends StatefulWidget {
  const LegalTextDialog({
    super.key,
    required this.title,
    required this.initial,
    this.hint,
    this.maxLength = 60,
    this.maxLines = 1,
  });

  final String title;
  final String initial;
  final String? hint;
  final int maxLength;
  final int maxLines;

  @override
  State<LegalTextDialog> createState() => _LegalTextDialogState();
}

class _LegalTextDialogState extends State<LegalTextDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('legal-text-dialog'),
      scrollable: true,
      title: Text(widget.title),
      content: TextField(
        key: const ValueKey('legal-text-field'),
        controller: _controller,
        autofocus: true,
        maxLength: widget.maxLength,
        minLines: 1,
        maxLines: widget.maxLines,
        textInputAction: widget.maxLines == 1
            ? TextInputAction.done
            : TextInputAction.newline,
        decoration: InputDecoration(
          hintText: widget.hint,
          helperText: l10n.legalTextEmptyHint,
          helperMaxLines: 2,
        ),
        onSubmitted: widget.maxLines == 1 ? (_) => _save() : null,
      ),
      actions: [
        TextButton(
          key: const ValueKey('legal-text-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('legal-text-save'),
          onPressed: _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

/// Said once, when a document title holds the word "Fatura".
class FaturaWarningDialog extends StatelessWidget {
  const FaturaWarningDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('fatura-warning-dialog'),
      icon: const Icon(Icons.warning_amber_outlined),
      title: Text(l10n.faturaWarningTitle),
      content: SingleChildScrollView(child: Text(l10n.faturaWarningMessage)),
      actions: [
        FilledButton(
          key: const ValueKey('fatura-warning-ok'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.faturaWarningOk),
        ),
      ],
    );
  }
}

/// A new tax rate, typed as a percentage ("8", "8,5"). Pops it in basis
/// points; null when cancelled. Owns its controller.
class TaxRateDialog extends StatefulWidget {
  const TaxRateDialog({super.key});

  @override
  State<TaxRateDialog> createState() => _TaxRateDialogState();
}

class _TaxRateDialogState extends State<TaxRateDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    // A percentage with up to two decimals IS basis points.
    final bp = parseAmountMinor(_controller.text, decimals: 2);
    if (bp == null || !isValidTaxRate(bp)) {
      setState(() => _error = AppLocalizations.of(context).taxRateInvalid);
      return;
    }
    Navigator.of(context).pop(bp);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('tax-rate-dialog'),
      scrollable: true,
      title: Text(l10n.taxAddRate),
      content: TextField(
        key: const ValueKey('tax-rate-field'),
        controller: _controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [LengthLimitingTextInputFormatter(6)],
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: l10n.taxRateFieldLabel,
          suffixText: '%',
          errorText: _error,
        ),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          key: const ValueKey('tax-rate-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('tax-rate-save'),
          onPressed: _save,
          child: Text(l10n.add),
        ),
      ],
    );
  }
}

/// Settings → Invoice → "Legal & tax": the way to [LegalSettingsScreen].
class LegalSettingsTile extends StatelessWidget {
  const LegalSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListTile(
      key: const ValueKey('setting-legal'),
      leading: const Icon(Icons.gavel_outlined),
      title: Text(l10n.legalSettingsTitle),
      subtitle: Text(l10n.legalSettingsSubtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const LegalSettingsScreen()),
      ),
    );
  }
}
