import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/languages.dart';
import '../../core/providers.dart';
import '../../core/widgets/language_segments.dart';
import '../../l10n/generated/app_localizations.dart';
import 'demo_catalog.dart';
import 'demo_mode.dart';

/// Settings → About → "Demo mode": opens the sheet that starts a demo — or,
/// inside a demo, leaves it. Nothing where the app has no root to start
/// over from.
class DemoModeTile extends ConsumerStatefulWidget {
  const DemoModeTile({super.key});

  @override
  ConsumerState<DemoModeTile> createState() => _DemoModeTileState();
}

class _DemoModeTileState extends ConsumerState<DemoModeTile> {
  bool _leaving = false;

  Future<void> _leave(DemoController controller) async {
    if (_leaving) return;
    setState(() => _leaving = true);
    try {
      await controller.leave();
    } finally {
      if (mounted) setState(() => _leaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(demoControllerProvider);
    if (controller == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    if (controller.active) {
      return ListTile(
        key: const ValueKey('demo-leave-tile'),
        leading: const Icon(Icons.logout),
        title: Text(l10n.demoTileLeave),
        subtitle: Text(l10n.demoTileLeaveHint),
        enabled: !_leaving,
        onTap: () => _leave(controller),
      );
    }
    return ListTile(
      key: const ValueKey('demo-tile'),
      leading: const Icon(Icons.science_outlined),
      title: Text(l10n.demoTileTitle),
      subtitle: Text(l10n.demoTileHint),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showDemoSheet(context),
    );
  }
}

/// The sheet that asks which demo shop to open, and opens it.
Future<void> showDemoSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const DemoSheet(),
    );

class DemoSheet extends ConsumerStatefulWidget {
  const DemoSheet({super.key});

  @override
  ConsumerState<DemoSheet> createState() => _DemoSheetState();
}

class _DemoSheetState extends ConsumerState<DemoSheet> {
  DemoShopType _type = DemoShopType.grocery;
  String? _language;
  bool _starting = false;
  bool _failed = false;

  Future<void> _start(String language) async {
    // Taken before the wait: once the demo is in, this sheet and its scope
    // are gone.
    final controller = ref.read(demoControllerProvider);
    if (controller == null || _starting) return;
    setState(() {
      _starting = true;
      _failed = false;
    });
    try {
      await controller.enter(DemoRequest(type: _type, language: language));
    } on Object {
      if (mounted) {
        setState(() {
          _starting = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final language = _language ??
        normalizeLanguage(ref.watch(appLocaleProvider).languageCode);
    final types = <(DemoShopType, String, IconData)>[
      (DemoShopType.grocery, l10n.shopTypeGrocery, Icons.storefront),
      (DemoShopType.cards, l10n.shopTypeCards, Icons.sim_card),
      (DemoShopType.wholesale, l10n.shopTypeWholesale, Icons.warehouse_outlined),
    ];
    return PopScope(
      // The demo is being made: the sheet stays until it is in (or failed).
      canPop: !_starting,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.demoTileTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(l10n.demoSheetIntro),
            const SizedBox(height: 16),
            Text(l10n.setupShopType, style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final (type, label, icon) in types)
                  ChoiceChip(
                    key: ValueKey('demo-type-${type.name}'),
                    avatar: Icon(icon, size: 18),
                    label: Text(label),
                    selected: _type == type,
                    onSelected: _starting
                        ? null
                        : (_) => setState(() => _type = type),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(l10n.setupLanguage, style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final code in demoLanguages)
                  ChoiceChip(
                    key: ValueKey('demo-language-$code'),
                    label: Text(languageName(l10n, code)),
                    selected: language == code,
                    onSelected: _starting
                        ? null
                        : (_) => setState(() => _language = code),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            if (_starting) ...[
              const LinearProgressIndicator(key: ValueKey('demo-progress')),
              const SizedBox(height: 8),
              Text(l10n.demoSheetPreparing, textAlign: TextAlign.center),
              const SizedBox(height: 8),
            ] else ...[
              if (_failed) ...[
                Text(
                  l10n.demoStartFailed,
                  key: const ValueKey('demo-failed'),
                  style: TextStyle(color: theme.colorScheme.error),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
              ],
              FilledButton.icon(
                key: const ValueKey('demo-start'),
                onPressed: () => _start(language),
                icon: const Icon(Icons.play_arrow),
                label: Text(l10n.demoSheetStart),
              ),
              TextButton(
                key: const ValueKey('demo-cancel'),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.cancel),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
