import 'package:material_ui/material_ui.dart';

/// One line of [style] text that is never cut: [child] — a number with its
/// currency, say — is drawn at full size when it fits the width, and scaled
/// down until it does when it does not. No ellipsis, no lost digits.
///
/// The box keeps the height of one unscaled line of [style] (plus
/// [padding]) whatever [child] holds, so a number that grows while it is
/// typed shrinks in place instead of making everything under it move.
///
/// Takes all the width it is given.
class FitOneLine extends StatelessWidget {
  const FitOneLine({
    super.key,
    required this.style,
    required this.child,
    this.alignment = AlignmentDirectional.centerStart,
    this.padding = EdgeInsets.zero,
  });

  /// The text style whose one line sets the height.
  final TextStyle? style;
  final AlignmentGeometry alignment;

  /// Around [child], counted into the height (a highlight's padding).
  final EdgeInsetsGeometry padding;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Stack(
        alignment: alignment,
        children: [
          // Only here for its height: never painted, never read out.
          ExcludeSemantics(
            child: Visibility(
              visible: false,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: Padding(
                padding: padding,
                child: Text('0', style: style, maxLines: 1),
              ),
            ),
          ),
          Positioned.fill(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: alignment,
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}
