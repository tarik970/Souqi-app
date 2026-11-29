import 'package:material_ui/material_ui.dart';

import '../money/money_format.dart';

/// The on-screen number pad of the quantity sheet and of the return screen:
/// 1–9, the decimal separator, 0 and backspace (a long press clears).
///
/// It only reports keys; the screen that shows it owns the text being typed
/// and the "first key replaces" rule (a value a field opened with is
/// restated, not continued).
class NumberPad extends StatelessWidget {
  const NumberPad({
    super.key,
    required this.locale,
    required this.separatorEnabled,
    required this.onDigit,
    required this.onSeparator,
    required this.onBackspace,
    required this.onClear,
    this.keyHeight = idealKeyHeight,
    this.keyGap = idealKeyGap,
  });

  /// The app language: the digits and the separator are shown in its shapes.
  final String locale;

  /// False while the value being typed takes no decimals (whole cards).
  final bool separatorEnabled;
  final ValueChanged<String> onDigit;
  final VoidCallback onSeparator;
  final VoidCallback onBackspace;
  final VoidCallback onClear;

  /// The height of one key, and the space between two keys, where there is
  /// room for them.
  static const double idealKeyHeight = 54;
  static const double idealKeyGap = 8;

  /// The smallest a key gets where room is short: still a comfortable
  /// finger target (Android asks for 48 dp touch targets; 44 is the floor).
  static const double minKeyHeight = 44;
  static const double minKeyGap = 4;

  /// The height of the whole pad at the ideal size: four rows of keys with
  /// their padding.
  static const double height = 4 * (idealKeyHeight + idealKeyGap);

  /// The height of the whole pad at its smallest.
  static const double minHeight = 4 * (minKeyHeight + minKeyGap);

  /// The key height and gap for a pad [padHeight] tall (between [minHeight]
  /// and [height]): the gap shrinks with the keys, from 8 down to 4.
  static (double keyHeight, double gap) sizeFor(double padHeight) {
    final row = (padHeight / 4).clamp(
      minKeyHeight + minKeyGap,
      idealKeyHeight + idealKeyGap,
    );
    const span = (idealKeyHeight + idealKeyGap) - (minKeyHeight + minKeyGap);
    final gap = minKeyGap +
        (idealKeyGap - minKeyGap) * (row - minKeyHeight - minKeyGap) / span;
    return (row - gap, gap);
  }

  /// The height of each key.
  final double keyHeight;

  /// The space between two keys (half of it on each side of a key).
  final double keyGap;

  @override
  Widget build(BuildContext context) {
    Widget key(
      Widget child,
      VoidCallback? onTap, {
      VoidCallback? onLongPress,
      String? id,
    }) {
      return Expanded(
        child: Padding(
          padding: EdgeInsets.all(keyGap / 2),
          child: SizedBox(
            height: keyHeight,
            child: OutlinedButton(
              key: id == null ? null : ValueKey('keypad-$id'),
              onPressed: onTap,
              onLongPress: onLongPress,
              style: OutlinedButton.styleFrom(
                padding: EdgeInsets.zero,
                textStyle: Theme.of(context).textTheme.titleLarge,
              ),
              child: child,
            ),
          ),
        ),
      );
    }

    Widget digit(String d) => key(
          Text(localizeDigits(d, locale)),
          () => onDigit(d),
          id: d,
        );

    // A NUMBER PAD IS NEVER MIRRORED: 1 2 3 from left to right in Arabic
    // too, as on the phone's dialer and every calculator. Without this the
    // rows follow the app's direction and read 3 2 1.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          Row(children: [digit('1'), digit('2'), digit('3')]),
          Row(children: [digit('4'), digit('5'), digit('6')]),
          Row(children: [digit('7'), digit('8'), digit('9')]),
          Row(children: [
            key(
              Text(decimalSeparator(locale)),
              separatorEnabled ? onSeparator : null,
              id: 'separator',
            ),
            digit('0'),
            key(
              const Icon(Icons.backspace_outlined),
              onBackspace,
              onLongPress: onClear,
              id: 'backspace',
            ),
          ]),
        ],
      ),
    );
  }
}
