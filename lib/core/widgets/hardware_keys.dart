/// A KEYBOARD PLUGGED INTO (OR PAIRED WITH) THE PHONE, AND A BARCODE SCANNER
/// IN KEYBOARD MODE — which is one: it types the code and Enter.
///
/// A text field with the focus takes both by itself. This file is for the
/// pages where NOTHING has the focus: the ones with a number pad of their own
/// ([HardwareKeypad]) and the ones a scanner types into without anybody
/// tapping a field first ([HardwareSearch]).
///
/// TELLING A SCANNER FROM A PERSON: both send the same keys, a scanner sends
/// them a few milliseconds apart ([ScanBurst]). The key events carry the
/// phone's own time, so a page that is busy for a moment mistakes nobody.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/normalize.dart';

/// Overrides the time of a key event: the test binding gives every simulated
/// key the time zero (typed by a machine, all of them).
@visibleForTesting
Duration Function(KeyEvent event)? debugKeyTime;

/// Characters that came one after the other, and whether a machine typed
/// them. Pure but for the clock of the events.
class ScanBurst {
  /// A longer pause begins a new run of keys.
  static const Duration pause = Duration(milliseconds: 150);

  final StringBuffer _text = StringBuffer();
  Duration _first = Duration.zero;
  Duration _last = Duration.zero;

  String get text => _text.toString();

  /// Whether a key at [at] begins a new run.
  bool startsAt(Duration at) => _text.isEmpty || at - _last > pause;

  void add(String characters, Duration at) {
    if (startsAt(at)) {
      _text.clear();
      _first = at;
    }
    _text.write(characters);
    _last = at;
  }

  /// What Enter at [at] ends: the code, when a scanner typed it. Nobody
  /// types six keys 60 ms apart, or four of them 35.
  String? endedBy(Duration at) {
    final code = text;
    if (startsAt(at)) return null;
    final gap = (at - _first).inMicroseconds / code.length / 1000;
    return code.length >= 6 && gap <= 60 || code.length >= 4 && gap <= 35
        ? code
        : null;
  }

  void clear() => _text.clear();
}

/// Listens to the hardware keyboard while its page is on top. A key [onKey]
/// says it used goes no further: Enter does not ALSO press the button that
/// happens to have the focus.
class HardwareKeys {
  HardwareKeys({required this.context, required this.onKey});

  /// The page; null once it is gone.
  final BuildContext? Function() context;

  /// [field]: the text field that has the focus, if any. True = used.
  final bool Function(KeyEvent event, Duration at, EditableText? field) onKey;

  KeyEvent? _used;

  void attach() {
    HardwareKeyboard.instance.addHandler(_onEvent);
    FocusManager.instance.addEarlyKeyEventHandler(_early);
  }

  void detach() {
    HardwareKeyboard.instance.removeHandler(_onEvent);
    FocusManager.instance.removeEarlyKeyEventHandler(_early);
  }

  bool _onEvent(KeyEvent event) {
    if (event is KeyUpEvent) return false;
    final page = context();
    if (page == null || !(ModalRoute.of(page)?.isCurrent ?? false)) {
      return false;
    }
    // A shortcut is not typing.
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return false;
    }
    final focused = FocusManager.instance.primaryFocus?.context?.widget;
    final used = onKey(
      event,
      debugKeyTime?.call(event) ?? event.timeStamp,
      focused is EditableText ? focused : null,
    );
    if (used) _used = event;
    return used;
  }

  KeyEventResult _early(KeyEvent event) => identical(event, _used)
      ? KeyEventResult.handled
      : KeyEventResult.ignored;

  static bool isEnter(KeyEvent event) =>
      event.logicalKey == LogicalKeyboardKey.enter ||
      event.logicalKey == LogicalKeyboardKey.numpadEnter;

  /// What the key types; null = nothing (an arrow, a function key).
  static String? characterOf(KeyEvent event) {
    final character = event.character;
    if (character != null &&
        character.isNotEmpty &&
        character.codeUnitAt(0) >= 0x20 &&
        character.codeUnitAt(0) != 0x7F) {
      return character;
    }
    if (event.logicalKey == LogicalKeyboardKey.numpadDecimal) return '.';
    final digit = _numpad.indexOf(event.logicalKey);
    return digit < 0 ? null : '$digit';
  }

  /// Some keyboards name a key of the number block without its character.
  static const List<LogicalKeyboardKey> _numpad = [
    LogicalKeyboardKey.numpad0,
    LogicalKeyboardKey.numpad1,
    LogicalKeyboardKey.numpad2,
    LogicalKeyboardKey.numpad3,
    LogicalKeyboardKey.numpad4,
    LogicalKeyboardKey.numpad5,
    LogicalKeyboardKey.numpad6,
    LogicalKeyboardKey.numpad7,
    LogicalKeyboardKey.numpad8,
    LogicalKeyboardKey.numpad9,
  ];
}

/// Around a page (or sheet) with a `NumberPad`: the keys of a hardware
/// keyboard do what the keys on the screen do — while no text field has the
/// focus.
///
/// Digits in any shape, "." and "," and "٫" as the decimal separator,
/// Backspace, Delete (clears), and Enter = [onEnter], the page's main button.
///
/// A SCANNER types its code into the number like everything else; when its
/// Enter comes the number is put back as it was ([remember]) and the code
/// goes to [onScan] — or nowhere, on a page that has no use for one. A
/// quantity never becomes a barcode.
class HardwareKeypad extends StatefulWidget {
  const HardwareKeypad({
    super.key,
    this.enabled = true,
    required this.onDigit,
    required this.onSeparator,
    required this.onBackspace,
    required this.onClear,
    required this.onEnter,
    required this.remember,
    this.onScan,
    required this.child,
  });

  /// False while the page shows no number to type.
  final bool enabled;
  final ValueChanged<String> onDigit;
  final VoidCallback onSeparator;
  final VoidCallback onBackspace;
  final VoidCallback onClear;

  /// Null while the page's main button is greyed.
  final VoidCallback? onEnter;

  /// Takes down what is typed so far and returns what puts it back.
  final VoidCallback Function() remember;
  final ValueChanged<String>? onScan;
  final Widget child;

  @override
  State<HardwareKeypad> createState() => _HardwareKeypadState();
}

class _HardwareKeypadState extends State<HardwareKeypad> {
  final _burst = ScanBurst();
  VoidCallback? _putBack;
  bool _walked = false;
  bool _entering = false;
  late final _keys = HardwareKeys(
    context: () => mounted ? context : null,
    onKey: _onKey,
  );

  @override
  void initState() {
    super.initState();
    _keys.attach();
  }

  @override
  void dispose() {
    _keys.detach();
    super.dispose();
  }

  bool _onKey(KeyEvent event, Duration at, EditableText? field) {
    if (!widget.enabled || field != null) return false;
    if (HardwareKeys.isEnter(event)) {
      if (event is! KeyDownEvent) return true;
      final code = _burst.endedBy(at);
      _burst.clear();
      if (code != null) {
        _putBack?.call();
        _putBack = null;
        widget.onScan?.call(code);
        return true;
      }
      // Somebody walked to another button with Tab: Enter is that button's.
      if (_walked && FocusManager.instance.primaryFocus is! FocusScopeNode) {
        return false;
      }
      _enter();
      return true;
    }
    // (Between Enter and what it does there is one frame: nothing is typed.)
    if (_entering) return true;
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _burst.clear();
      widget.onBackspace();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.delete) {
      _burst.clear();
      widget.onClear();
      return true;
    }
    if (event is! KeyDownEvent) return false;
    if (_walk.contains(event.logicalKey)) _walked = true;
    final character = HardwareKeys.characterOf(event);
    if (character == null || character == ' ') return false;
    _walked = false;
    if (_burst.startsAt(at)) _putBack = widget.remember();
    _burst.add(character, at);
    final typed = normalizeDigits(character);
    if (RegExp(r'^[0-9]$').hasMatch(typed)) {
      widget.onDigit(typed);
    } else if (typed == '.' || typed == ',' || typed == '٫') {
      widget.onSeparator();
    }
    return true;
  }

  /// What Enter does is asked AFTER THE NEXT FRAME: [HardwareKeypad.onEnter]
  /// was made when the page was last built, and the last digit may be younger
  /// than that. Never twice: what it did may have closed the page.
  void _enter() {
    if (_entering) return;
    _entering = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _entering = false;
        if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
        widget.onEnter?.call();
      })
      ..ensureVisualUpdate();
  }

  static final Set<LogicalKeyboardKey> _walk = {
    LogicalKeyboardKey.tab,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  };

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A PAGE A SCANNER TYPES INTO WITHOUT ANYBODY TAPPING A FIELD: while no text
/// field has the focus, what is typed goes into the page's search box and
/// Enter submits it. Made in `initState`, [dispose]d with the page.
///
/// The box is NOT given the focus while the keys are coming: a field that has
/// just been focused is not connected to the keyboard yet, and a scanner is
/// fast enough to lose the middle of a barcode there.
class HardwareSearch {
  HardwareSearch({
    required State page,
    required this.controller,
    required this.onSubmit,
    this.onChanged,
    this.enabled,
  }) {
    _keys = HardwareKeys(
      context: () => page.mounted ? page.context : null,
      onKey: _onKey,
    )..attach();
  }

  final TextEditingController controller;
  final ValueChanged<String> onSubmit;
  final ValueChanged<String>? onChanged;

  /// Null = always.
  final bool Function()? enabled;

  late final HardwareKeys _keys;

  void dispose() => _keys.detach();

  bool _onKey(KeyEvent event, Duration at, EditableText? field) {
    if (field != null || !(enabled?.call() ?? true)) return false;
    if (HardwareKeys.isEnter(event)) {
      if (event is! KeyDownEvent || controller.text.trim().isEmpty) {
        return false;
      }
      onSubmit(controller.text);
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      final text = controller.text;
      if (text.isEmpty) return false;
      _set(text.characters.skipLast(1).toString());
      return true;
    }
    if (event is! KeyDownEvent) return false;
    final character = HardwareKeys.characterOf(event);
    if (character == null) return false;
    _set(controller.text + character);
    return true;
  }

  void _set(String text) {
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    onChanged?.call(text);
  }
}
