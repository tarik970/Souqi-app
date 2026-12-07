import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../core/providers.dart';
import '../../core/utils/bidi.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/save_guard.dart';
import '../../domain/models/price_change.dart';
import '../../domain/models/pricing.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/audit_providers.dart';
import '../security/pin_dialogs.dart';

/// What a product with no price of its own at [level] sells at, in words:
/// "Retail price", "Retail −10 %".
String priceLevelRuleText(
  AppLocalizations l10n,
  PriceLevel level,
  String retailName,
) {
  final rule = level.isRetail ? null : level.ruleBasisPoints;
  return rule == null
      ? l10n.priceLevelRuleSame(retailName)
      : '$retailName ${ltrIsolate(formatBasisPoints(rule))}';
}

/// Settings → Wholesale → "Price level settings": the five level slots —
/// their two names, which of them are on, and the rule of each level above
/// Retail ("Retail − 10 %") for a product that has no price of its own at
/// that level.
///
/// Every change asks for the PIN when one is set and is written to the
/// audit log in the same transaction as the level.
class PriceLevelsScreen extends ConsumerStatefulWidget {
  const PriceLevelsScreen({super.key});

  @override
  ConsumerState<PriceLevelsScreen> createState() => _PriceLevelsScreenState();
}

class _PriceLevelsScreenState extends ConsumerState<PriceLevelsScreen> {
  bool _busy = false;

  Future<void> _save(PriceLevel level) async {
    // Taken before the first await: a second tap on the switch while the
    // PIN check is still reading must not save twice.
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final repository = container.read(productCatalogRepositoryProvider);
    setState(() => _busy = true);
    try {
      if (!await requirePinIfSet(context, reason: l10n.priceLevelPinReason, permission: Permission.manageProducts)) {
        return;
      }
      if (!mounted) return;
      final saved = await runSave<bool>(
        context,
        () async {
          await repository.savePriceLevel(level);
          return true;
        },
        what: 'price level',
      );
      if (saved == true) {
        container
          ..invalidate(priceLevelsProvider)
          ..invalidate(auditLogProvider);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(PriceLevel level, String retailName) async {
    final edited = await showDialog<PriceLevel>(
      context: context,
      builder: (_) => PriceLevelEditDialog(level: level, retailName: retailName),
    );
    if (edited == null || !mounted) return;
    await _save(edited);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final levels = ref.watch(priceLevelsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.priceLevelsTitle)),
      // Price levels are the main device's on a client of a shop: listed
      // under the banner, with nothing to switch or edit.
      body: HubOnlyBody(
        child: levels.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, stack) => LoadErrorView(e, stack),
        data: (map) {
          final list = map.values.toList()
            ..sort((a, b) => a.sortOrder != b.sortOrder
                ? a.sortOrder.compareTo(b.sortOrder)
                : a.id.compareTo(b.id));
          final retailName =
              map[retailLevelId]?.nameFor(locale) ?? l10n.priceLevelEditTitle;
          return AbsorbPointer(
            absorbing: _busy,
            child: ListView(
              key: const ValueKey('price-levels'),
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text(
                    l10n.priceLevelsIntro(retailName),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                for (final level in list)
                  ListTile(
                    key: ValueKey('price-level-${level.id}'),
                    leading: CircleAvatar(
                      radius: 16,
                      child: Text('${level.id}'),
                    ),
                    title: Text(level.nameFor(locale)),
                    subtitle: Text(
                      [
                        level.nameFor(locale == 'ar' ? 'en' : 'ar'),
                        if (level.isRetail)
                          l10n.priceLevelAlwaysOn
                        else
                          l10n.priceLevelRuleSummary(
                            priceLevelRuleText(l10n, level, retailName),
                          ),
                      ].join('\n'),
                    ),
                    isThreeLine: true,
                    trailing: Switch(
                      key: ValueKey('price-level-on-${level.id}'),
                      value: level.isRetail || level.isActive,
                      // Retail is the price every product has: never off.
                      onChanged: level.isRetail || DeviceGate.isClient
                          ? null
                          : (on) => _save(level.copyWith(isActive: on)),
                    ),
                    onTap: DeviceGate.isClient
                        ? null
                        : () => _edit(level, retailName),
                  ),
              ],
            ),
          );
        },
      ),
      ),
    );
  }
}

enum _Rule { same, lower, higher }

/// Edits one level: its Arabic and English names and, above Retail, its
/// rule. Pops with the changed [PriceLevel], or with nothing when
/// cancelled. Owns its text controllers: they must outlive the dialog's
/// exit animation, so they are disposed with the dialog, not by the caller.
class PriceLevelEditDialog extends StatefulWidget {
  const PriceLevelEditDialog({
    super.key,
    required this.level,
    required this.retailName,
  });

  final PriceLevel level;

  /// What level 1 is called, for the rule's words ("Retail − %").
  final String retailName;

  @override
  State<PriceLevelEditDialog> createState() => _PriceLevelEditDialogState();
}

class _PriceLevelEditDialogState extends State<PriceLevelEditDialog> {
  late final _nameAr = TextEditingController(text: widget.level.nameAr);
  late final _nameEn = TextEditingController(text: widget.level.nameEn);
  late final _percent = TextEditingController(
    text: _percentText(widget.level.ruleBasisPoints),
  );
  late _Rule _rule = _ruleOf(widget.level.ruleBasisPoints);

  static _Rule _ruleOf(int? basisPoints) {
    if (basisPoints == null) return _Rule.same;
    return basisPoints < 0 ? _Rule.lower : _Rule.higher;
  }
  String? _nameArError;
  String? _nameEnError;
  String? _percentError;

  /// 1000 → "10", 750 → "7.5", 1025 → "10.25".
  static String _percentText(int? basisPoints) {
    if (basisPoints == null) return '';
    final abs = basisPoints.abs();
    final fraction = (abs % 100).toString().padLeft(2, '0');
    if (fraction == '00') return '${abs ~/ 100}';
    return '${abs ~/ 100}.${fraction.replaceAll(RegExp(r'0$'), '')}';
  }

  @override
  void dispose() {
    _nameAr.dispose();
    _nameEn.dispose();
    _percent.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = AppLocalizations.of(context);
    final nameAr = _nameAr.text.trim();
    final nameEn = _nameEn.text.trim();
    int? rule;
    String? percentError;
    if (!widget.level.isRetail && _rule != _Rule.same) {
      final typed = parsePercentBasisPoints(_percent.text)?.abs();
      // Lowering by 100 % or more would make every price zero.
      if (typed == null ||
          (_rule == _Rule.lower && typed > -minPercentBasisPoints)) {
        percentError = l10n.bulkPercentInvalid;
      } else {
        rule = _rule == _Rule.lower ? -typed : typed;
      }
    }
    setState(() {
      _nameArError = nameAr.isEmpty ? l10n.fieldRequired : null;
      _nameEnError = nameEn.isEmpty ? l10n.fieldRequired : null;
      _percentError = percentError;
    });
    if (nameAr.isEmpty || nameEn.isEmpty || percentError != null) return;
    Navigator.of(context).pop(
      widget.level.copyWith(
        nameAr: nameAr,
        nameEn: nameEn,
        ruleBasisPoints: () => rule,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final retail = widget.retailName;
    return AlertDialog(
      key: const ValueKey('price-level-dialog'),
      scrollable: true,
      title: Text(l10n.priceLevelEditTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const ValueKey('price-level-name-ar'),
            controller: _nameAr,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: l10n.priceLevelNameAr,
              errorText: _nameArError,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('price-level-name-en'),
            controller: _nameEn,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              labelText: l10n.priceLevelNameEn,
              errorText: _nameEnError,
            ),
          ),
          const SizedBox(height: 16),
          if (widget.level.isRetail)
            Text(l10n.priceLevelAlwaysOn, style: theme.textTheme.bodySmall)
          else ...[
            Text(l10n.priceLevelRuleLabel, style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final (rule, label) in [
                  (_Rule.same, l10n.priceLevelRuleSame(retail)),
                  (_Rule.lower, l10n.priceLevelRuleLower(retail)),
                  (_Rule.higher, l10n.priceLevelRuleHigher(retail)),
                ])
                  ChoiceChip(
                    key: ValueKey('price-level-rule-${rule.name}'),
                    label: Text(label),
                    selected: _rule == rule,
                    onSelected: (_) => setState(() {
                      _rule = rule;
                      _percentError = null;
                    }),
                  ),
              ],
            ),
            if (_rule != _Rule.same) ...[
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('price-level-percent'),
                controller: _percent,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: l10n.priceLevelRulePercent,
                  suffixText: '%',
                  errorText: _percentError,
                  errorMaxLines: 3,
                ),
              ),
            ],
          ],
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('price-level-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('price-level-save'),
          onPressed: _submit,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
