import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/l10n/languages.dart';
import 'package:souqi/l10n/translation_table.dart';

/// THE TEXT A TEST WRITTEN IN ENGLISH LOOKS FOR, IN ANOTHER LANGUAGE.
///
/// The widget tests name the buttons they tap by their English text
/// ("Cancel", "Add unit"). To run the same test in Turkish the English text
/// is looked up in the app's own messages (lib/l10n/translation_table.dart)
/// and the text of the other language is searched for instead — so a
/// Turkish run needs no second copy of the test, and a message that is
/// retranslated needs no change here.
///
///   * `tx('Cancel')` is `find.text('Cancel')` in [testLanguage]; the
///     language is read when the finder LOOKS, not when it is made, so a
///     list of finders built once serves every language.
///   * One English text can belong to several messages with different
///     translations ("Cancel" is "Vazgeç" on a button and "İptal" on a
///     stamp): the finders match ANY of them.
///   * A message with values in it ('Delete "Sugar"?') is recognised by its
///     English pattern and filled with the same values.
///   * Text that is not a message of the app — a product name, a number —
///     is searched for as it is; in a language that writes 1.250,50 a
///     number is also searched for written that way, and a unit, currency
///     or price level the app seeded by the name it has in that language.

/// The language the `tx…` finders look in. A test that changes it puts it
/// back: `addTearDown(() => testLanguage = 'en')`.
String testLanguage = 'en';

/// `find.text(english)` in [testLanguage].
Finder tx(String english) => _TranslatedFinder(english, contains: false);

/// `find.textContaining(english)` in [testLanguage].
Finder txContaining(String english) =>
    _TranslatedFinder(english, contains: true);

/// `find.widgetWithText(type, english)` in [testLanguage].
Finder txWidget(Type type, String english) =>
    find.ancestor(of: tx(english), matching: find.byType(type));

/// A button of one of Flutter's OWN dialogs (the date picker, the time
/// picker): they are labelled by the framework's translation, not the
/// app's — "İptal", where the app's Cancel is "Vazgeç".
Finder txMaterial(String english) => find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          widget.data == (_frameworkLabels[testLanguage]?[english] ?? english),
      description: 'the "$english" of the framework in $testLanguage',
    );

/// `find.text(english)` in [language].
Finder findTranslated(String english, String language) =>
    _TranslatedFinder(english, contains: false, language: language);

/// `find.widgetWithText(type, english)` in [language].
Finder findWidgetWithTranslated(Type type, String english, String language) =>
    find.ancestor(
      of: findTranslated(english, language),
      matching: find.byType(type),
    );

const _column = {'ar': 0, 'en': 1, 'tr': 2};

/// What Flutter's own dialogs call their buttons (see [txMaterial]).
const _frameworkLabels = {
  'tr': {'Cancel': 'İptal', 'OK': 'Tamam'},
};

/// The languages that write 1.250,50.
const _dotComma = {'tr'};

final Map<String, Map<String, Set<String>>> _cache = {};

/// Every way [english] is said in [language].
Set<String> translationsOf(String english, String language) {
  if (language == 'en') return {english};
  return _cache
      .putIfAbsent(language, () => {})
      .putIfAbsent(english, () => _translate(english, language));
}

Set<String> _translate(String english, String language) {
  final column = _column[language]!;
  final exact = <String>{};
  for (final texts in translationTable.values) {
    if (!texts[1].contains('{') && _unquote(texts[1]) == english) {
      exact.add(_unquote(texts[column]));
    }
  }
  // …or the English text itself (a product a test called "Sugar" is still
  // "Sugar", though a sample text of the app says "Şeker"), or the name of
  // a seeded row ("Retail" is a message AND the first price level).
  if (exact.isNotEmpty) {
    return {
      ...exact,
      english,
      localizedName(ar: english, en: english, languageCode: language),
    };
  }

  // A message with values: the pattern with the most fixed text wins.
  var best = 0;
  final filled = <String>{};
  for (final texts in translationTable.values) {
    if (!texts[1].contains('{')) continue;
    for (final variant in _variantsOf(texts[1])) {
      if (variant.fixedLength < 3 || variant.fixedLength < best) continue;
      final match = variant.pattern.firstMatch(english);
      if (match == null) continue;
      final values = <String, String>{...variant.choices};
      for (var i = 0; i < variant.names.length; i++) {
        values.putIfAbsent(variant.names[i], () => match.group(i + 1)!);
      }
      final text = _fill(_parse(texts[column]), values, variant, language);
      if (variant.fixedLength > best) {
        best = variant.fixedLength;
        filled.clear();
      }
      filled.add(text);
    }
  }
  if (filled.isNotEmpty) return filled;

  // Not a message: a name or a number. A row the app seeded (a unit, a
  // currency, a price level) has its own name in the language — alone or
  // before a code: "US Dollar (USD)".
  String seeded(String name) =>
      localizedName(ar: name, en: name, languageCode: language);
  final withCode = RegExp(r'^(.+?) \((.+)\)$').firstMatch(english);
  return {
    english,
    _regional(english, language),
    seeded(english),
    if (withCode != null) '${seeded(withCode[1]!)} (${withCode[2]})',
  };
}

/// Numbers the way [language] writes them: "13,000.5" → "13.000,5".
String _regional(String text, String language) {
  if (!_dotComma.contains(language)) return text;
  return text.replaceAllMapped(
    RegExp(r'\d[\d.,]*\d'),
    (m) => m[0]!.split('').map((c) {
      if (c == ',') return '.';
      if (c == '.') return ',';
      return c;
    }).join(),
  );
}

String _unquote(String text) => text.replaceAll("''", "'");

// --- ICU messages, as much of them as the ARB files use -------------------

sealed class _Node {}

class _Literal extends _Node {
  _Literal(this.text);
  final String text;
}

class _Argument extends _Node {
  _Argument(this.name);
  final String name;
}

/// `{name, plural|select, key{…} key{…}}`.
class _Choice extends _Node {
  _Choice(this.name, this.kind, this.branches);
  final String name;
  final String kind;
  final Map<String, List<_Node>> branches;
}

final Map<String, List<_Node>> _parsed = {};

List<_Node> _parse(String message) =>
    _parsed.putIfAbsent(message, () => _Parser(message).nodes(null));

class _Parser {
  _Parser(this.source);

  final String source;
  int at = 0;

  /// Reads up to the closing brace of the branch being read ([pluralOf]:
  /// the plural's variable, for `#`), or to the end.
  List<_Node> nodes(String? pluralOf, {bool inBranch = false}) {
    final result = <_Node>[];
    final text = StringBuffer();
    void flush() {
      if (text.isNotEmpty) result.add(_Literal('$text'));
      text.clear();
    }

    while (at < source.length) {
      final c = source[at];
      if (c == "'" && at + 1 < source.length && source[at + 1] == "'") {
        text.write("'");
        at += 2;
      } else if (c == '}' && inBranch) {
        break;
      } else if (c == '#' && pluralOf != null) {
        flush();
        result.add(_Argument(pluralOf));
        at++;
      } else if (c == '{') {
        flush();
        at++;
        result.add(_argument());
      } else {
        text.write(c);
        at++;
      }
    }
    flush();
    return result;
  }

  _Node _argument() {
    final end = source.indexOf(RegExp('[,}]'), at);
    final name = source.substring(at, end).trim();
    at = end + 1;
    if (source[end] == '}') return _Argument(name);
    final kindEnd = source.indexOf(',', at);
    final kind = source.substring(at, kindEnd).trim();
    at = kindEnd + 1;
    final branches = <String, List<_Node>>{};
    while (true) {
      while (source[at] == ' ' || source[at] == '\n') {
        at++;
      }
      if (source[at] == '}') {
        at++;
        break;
      }
      final open = source.indexOf('{', at);
      final key = source.substring(at, open).trim();
      at = open + 1;
      branches[key] = nodes(kind == 'plural' ? name : null, inBranch: true);
      at++; // the branch's closing brace
    }
    return _Choice(name, kind, branches);
  }
}

/// One way an English message can read: a choice made for every plural and
/// select in it.
class _Variant {
  _Variant(this.pattern, this.names, this.choices, this.fixedLength);

  /// Matches the whole text; one group per entry of [names].
  final RegExp pattern;
  final List<String> names;

  /// The branch taken per plural / select variable.
  final Map<String, String> choices;

  /// How many letters of the text are the message's own.
  final int fixedLength;
}

final Map<String, List<_Variant>> _variants = {};

List<_Variant> _variantsOf(String english) =>
    _variants.putIfAbsent(english, () {
      final result = <_Variant>[];
      void walk(
        List<_Node> todo,
        String pattern,
        List<String> names,
        Map<String, String> choices,
        int fixed,
      ) {
        if (todo.isEmpty) {
          result.add(_Variant(
            RegExp('^$pattern\$', dotAll: true),
            names,
            choices,
            fixed,
          ));
          return;
        }
        final node = todo.first;
        final rest = todo.sublist(1);
        switch (node) {
          case _Literal(:final text):
            walk(
              rest,
              pattern + RegExp.escape(text),
              names,
              choices,
              fixed + text.replaceAll(' ', '').length,
            );
          case _Argument(:final name):
            walk(rest, '$pattern(.+?)', [...names, name], choices, fixed);
          case _Choice(:final name, :final branches):
            for (final MapEntry(:key, :value) in branches.entries) {
              walk(
                [...value, ...rest],
                pattern,
                names,
                {...choices, '$name/choice': key},
                fixed,
              );
            }
        }
      }

      walk(_parse(english), '', const [], const {}, 0);
      return result;
    });

/// The message [nodes] of [language] with the [values] an English text had.
String _fill(
  List<_Node> nodes,
  Map<String, String> values,
  _Variant english,
  String language,
) {
  final out = StringBuffer();
  for (final node in nodes) {
    switch (node) {
      case _Literal(:final text):
        out.write(text);
      case _Argument(:final name):
        out.write(_regional(values[name] ?? '', language));
      case _Choice(:final name, :final kind, :final branches):
        final taken = values['$name/choice'] ?? 'other';
        var key = taken;
        if (kind == 'plural') {
          // The number: what the text showed, or what the branch says.
          final shown = values[name];
          final number = int.tryParse(shown ?? '') ??
              (taken.startsWith('=') ? int.tryParse(taken.substring(1)) : null) ??
              (taken == 'one' ? 1 : null);
          if (number != null && branches.containsKey('=$number')) {
            key = '=$number';
          } else if (number == 1 && branches.containsKey('one')) {
            key = 'one';
          } else if (number != null || !branches.containsKey(taken)) {
            key = 'other';
          }
          if (shown == null && number != null) {
            values = {...values, name: '$number'};
          }
        } else if (!branches.containsKey(taken)) {
          key = 'other';
        }
        out.write(_fill(branches[key] ?? const [], values, english, language));
    }
  }
  return '$out';
}

/// What `find.text` / `find.textContaining` match, in a language.
class _TranslatedFinder extends MatchFinder {
  _TranslatedFinder(this.english, {required this.contains, this.language});

  final String english;
  final bool contains;

  /// Null = [testLanguage] at the moment of looking.
  final String? language;

  Set<String> get _texts => translationsOf(english, language ?? testLanguage);

  @override
  String get description =>
      'text ${contains ? 'containing ' : ''}'
      '${_texts.map((t) => '"$t"').join(' or ')}';

  @override
  bool matches(Element candidate) {
    final widget = candidate.widget;
    final String? shown;
    if (widget is Text) {
      shown = widget.data ?? widget.textSpan?.toPlainText();
    } else if (widget is EditableText) {
      shown = widget.controller.text;
    } else {
      return false;
    }
    if (shown == null) return false;
    final texts = _texts;
    return contains ? texts.any(shown.contains) : texts.contains(shown);
  }
}

/// `find.byTooltip(english)` in [testLanguage].
Finder txTooltip(String english) => find.byWidgetPredicate(
      (widget) =>
          widget is Tooltip &&
          translationsOf(english, testLanguage).contains(widget.message),
      description: 'tooltip "$english" in $testLanguage',
    );
