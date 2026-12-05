import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../l10n/generated/app_localizations.dart';
import 'demo_mode.dart';

/// DEMO MODE: the strip that says so on EVERY screen — it sits above the
/// app's Navigator (`MaterialApp.builder`), so screens, dialogs and sheets
/// are all under it — and ONE TAP on it goes back to the shop's own data.
///
/// It takes its own room at the top (under the status bar, whose padding it
/// takes over from the screens below) instead of covering anything. Outside
/// a demo it is nothing at all: [child] as it is.
class DemoBanner extends ConsumerStatefulWidget {
  const DemoBanner({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<DemoBanner> createState() => _DemoBannerState();
}

class _DemoBannerState extends ConsumerState<DemoBanner> {
  bool _leaving = false;

  Future<void> _leave() async {
    final controller = ref.read(demoControllerProvider);
    if (controller == null || _leaving) return;
    setState(() => _leaving = true);
    try {
      // The app starts over on the real data: this widget is gone after it.
      await controller.leave();
    } finally {
      if (mounted) setState(() => _leaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(demoModeProvider)) return widget.child;
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(
      color: scheme.primary,
      fontWeight: FontWeight.bold,
      fontSize: 14,
      height: 1.2,
    );
    return Column(
      children: [
        Material(
          color: scheme.secondary,
          child: InkWell(
            key: const ValueKey('demo-banner'),
            onTap: _leaving ? null : _leave,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(
                  children: [
                    Icon(Icons.science_outlined, size: 18, color: scheme.primary),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        l10n.demoBanner,
                        key: const ValueKey('demo-banner-label'),
                        style: style,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            l10n.demoBannerLeave,
                            key: const ValueKey('demo-banner-leave'),
                            style: style.copyWith(
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.underline,
                            ),
                            maxLines: 1,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(Icons.logout, size: 18, color: scheme.primary),
                  ],
                ),
              ),
            ),
          ),
        ),
        // The banner used the status bar's room: the screens start under it.
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: widget.child,
          ),
        ),
      ],
    );
  }
}
