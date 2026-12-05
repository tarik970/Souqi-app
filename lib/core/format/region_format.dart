/// HOW NUMBERS AND DATES ARE WRITTEN, AND WHERE THE WEEK STARTS (app 1.1.1).
///
/// Three settings of the shop, each "automatic" until the owner — or the
/// country preset chosen at setup — says otherwise:
///
/// - the NUMBER format: automatic = by language (Arabic and English write
///   1,250.50, Turkish writes 1.250,50), or one of the two for everything;
/// - the DATE format: automatic = what each language always used (Arabic and
///   English as before 1.1.1, Turkish dd.MM.yyyy), or dd/MM/yyyy, or
///   dd.MM.yyyy for everything;
/// - the first day of the WEEK: automatic = Monday for a Turkish app,
///   Saturday otherwise (the working week of the shops Souqi started in), or
///   Saturday / Sunday / Monday.
///
/// "By language" means the language of the text the number sits in: the
/// APP language on a screen, the INVOICE language on a paper. So an Arabic
/// app that prints Turkish invoices shows 1,250.50 on the screen and prints
/// 1.250,50.
///
/// ONE QUESTION, EVERYWHERE — like `featureOn`: the formatters
/// (lib/core/money/money_format.dart, [shortDateFormat], [paperDate],
/// `startOfWeek`) ask [RegionFormats] instead of taking the three settings
/// as arguments through a hundred call sites. It is set when the app starts
/// (`AppStart.load`), when the background engine starts, and whenever the
/// settings change (`regionFormatProvider`). Tests that change it call
/// [RegionFormats.reset] in their tearDown.
///
/// Pure Dart (+ intl): no Flutter, no database.
library;

import 'package:intl/intl.dart';

import '../constants/settings_keys.dart';
import '../l10n/languages.dart';

/// How a number is written.
enum NumberStyle {
  /// By the language of the text: see [NumberStyle.forLanguage].
  auto('AUTO'),

  /// 1,250.50
  commaDot('COMMA_DOT'),

  /// 1.250,50
  dotComma('DOT_COMMA');

  const NumberStyle(this.db);

  final String db;

  static NumberStyle fromDb(String? value) =>
      values.firstWhere((v) => v.db == value, orElse: () => NumberStyle.auto);

  /// What "automatic" means in [languageCode]. Never [auto].
  static NumberStyle forLanguage(String languageCode) =>
      languageCode.startsWith('tr') ? dotComma : commaDot;
}

/// How a date is written.
enum DateStyle {
  /// By the language of the text.
  auto('AUTO'),

  /// 31/12/2026
  dmySlash('DMY_SLASH'),

  /// 31.12.2026
  dmyDot('DMY_DOT');

  const DateStyle(this.db);

  final String db;

  static DateStyle fromDb(String? value) =>
      values.firstWhere((v) => v.db == value, orElse: () => DateStyle.auto);
}

/// The first day of the week.
enum WeekStart {
  /// Monday for a Turkish app, Saturday otherwise.
  auto('AUTO'),
  saturday('SATURDAY'),
  sunday('SUNDAY'),
  monday('MONDAY');

  const WeekStart(this.db);

  final String db;

  static WeekStart fromDb(String? value) =>
      values.firstWhere((v) => v.db == value, orElse: () => WeekStart.auto);
}

/// The three settings as one value.
class RegionFormat {
  const RegionFormat({
    this.numberStyle = NumberStyle.auto,
    this.dateStyle = DateStyle.auto,
    this.weekStart = WeekStart.auto,
  });

  final NumberStyle numberStyle;
  final DateStyle dateStyle;
  final WeekStart weekStart;

  /// From stored settings rows; a missing row is "automatic".
  factory RegionFormat.fromMap(Map<String, String> stored) => RegionFormat(
        numberStyle: NumberStyle.fromDb(stored[SettingsKeys.numberFormat]),
        dateStyle: DateStyle.fromDb(stored[SettingsKeys.dateFormat]),
        weekStart: WeekStart.fromDb(stored[SettingsKeys.weekStart]),
      );

  Map<String, String> toMap() => {
        SettingsKeys.numberFormat: numberStyle.db,
        SettingsKeys.dateFormat: dateStyle.db,
        SettingsKeys.weekStart: weekStart.db,
      };

  RegionFormat copyWith({
    NumberStyle? numberStyle,
    DateStyle? dateStyle,
    WeekStart? weekStart,
  }) =>
      RegionFormat(
        numberStyle: numberStyle ?? this.numberStyle,
        dateStyle: dateStyle ?? this.dateStyle,
        weekStart: weekStart ?? this.weekStart,
      );

  @override
  bool operator ==(Object other) =>
      other is RegionFormat &&
      other.numberStyle == numberStyle &&
      other.dateStyle == dateStyle &&
      other.weekStart == weekStart;

  @override
  int get hashCode => Object.hash(numberStyle, dateStyle, weekStart);

  @override
  String toString() =>
      'RegionFormat(${numberStyle.db}, ${dateStyle.db}, ${weekStart.db})';
}

/// The separators and digit shapes a number is written with.
class NumberSymbols {
  const NumberSymbols({
    required this.group,
    required this.decimal,
    required this.zeroDigit,
    required this.minus,
  });

  /// Between thousands.
  final String group;

  /// Before the fraction.
  final String decimal;

  /// The code unit of the digit zero (0x30, or 0x660 for Arabic-Indic).
  final int zeroDigit;
  final String minus;
}

/// The format in force. See the library comment.
abstract final class RegionFormats {
  static RegionFormat _current = const RegionFormat();
  static String _appLanguage = defaultLanguage;
  static final Map<String, NumberSymbols> _symbols = {};

  static RegionFormat get current => _current;

  /// The language of the screens: what "automatic" means for what the
  /// seller TYPES ([inputStyle]) and for the week ([firstWeekday]).
  static String get appLanguage => _appLanguage;

  /// Sets the format in force. [appLanguage] is left as it is when null.
  static void apply(RegionFormat format, {String? appLanguage}) {
    _current = format;
    if (appLanguage != null) _appLanguage = normalizeLanguage(appLanguage);
    _symbols.clear();
  }

  static void setAppLanguage(String languageCode) {
    _appLanguage = normalizeLanguage(languageCode);
  }

  /// Back to "everything automatic, Arabic app" — for tests.
  static void reset() {
    _current = const RegionFormat();
    _appLanguage = defaultLanguage;
    _symbols.clear();
  }

  /// How a number is written inside text of [locale]. Never
  /// [NumberStyle.auto].
  static NumberStyle styleFor(String locale) =>
      _current.numberStyle == NumberStyle.auto
          ? NumberStyle.forLanguage(locale)
          : _current.numberStyle;

  /// How the seller's own typing is read: the style of the screens.
  static NumberStyle get inputStyle => styleFor(_appLanguage);

  /// The symbols numbers of [locale] are written with. The digit shapes and
  /// the minus sign are the language's own (intl's data); the two separators
  /// are the language's own too while the format is automatic, and the
  /// chosen ones otherwise.
  static NumberSymbols symbolsFor(String locale) =>
      _symbols[locale] ??= _resolve(locale);

  static NumberSymbols _resolve(String locale) {
    final own = NumberFormat.decimalPattern(locale).symbols;
    final zero = own.ZERO_DIGIT.codeUnitAt(0);
    switch (_current.numberStyle) {
      case NumberStyle.auto:
        return NumberSymbols(
          group: own.GROUP_SEP,
          decimal: own.DECIMAL_SEP,
          zeroDigit: zero,
          minus: own.MINUS_SIGN,
        );
      case NumberStyle.commaDot:
        return NumberSymbols(
          group: ',',
          decimal: '.',
          zeroDigit: zero,
          minus: own.MINUS_SIGN,
        );
      case NumberStyle.dotComma:
        return NumberSymbols(
          group: '.',
          decimal: ',',
          zeroDigit: zero,
          minus: own.MINUS_SIGN,
        );
    }
  }

  /// The first day of the week as a [DateTime.weekday] (Monday = 1 …
  /// Sunday = 7).
  static int get firstWeekday => switch (_current.weekStart) {
        WeekStart.saturday => DateTime.saturday,
        WeekStart.sunday => DateTime.sunday,
        WeekStart.monday => DateTime.monday,
        WeekStart.auto =>
          _appLanguage == 'tr' ? DateTime.monday : DateTime.saturday,
      };
}

/// The short date of a SCREEN in [locale] (the app language): "31.12.2026"
/// in Turkish, what `DateFormat.yMd` always gave in Arabic and English, or
/// the format the shop chose. A [DateFormat], so `.add_jm()` and
/// `.add_Hm()` go on working.
DateFormat shortDateFormat(String locale) => switch (RegionFormats.current.dateStyle) {
      DateStyle.dmySlash => DateFormat('dd/MM/yyyy', locale),
      DateStyle.dmyDot => DateFormat('dd.MM.yyyy', locale),
      DateStyle.auto => locale.startsWith('tr')
          ? DateFormat('dd.MM.yyyy', locale)
          : DateFormat.yMd(locale),
    };

String _two(int v) => v.toString().padLeft(2, '0');

/// The date on a PAPER in [language] (the invoice language), in ASCII
/// digits: "2026/12/31" in Arabic and English — the form every invoice
/// carried before 1.1.1 — "31.12.2026" in Turkish, or the format the shop
/// chose. Numeric on purpose: it needs no locale data, so the off-screen
/// capture and the background engine can use it.
String paperDate(DateTime day, {required String language}) {
  final y = '${day.year}';
  final m = _two(day.month);
  final d = _two(day.day);
  return switch (RegionFormats.current.dateStyle) {
    DateStyle.dmySlash => '$d/$m/$y',
    DateStyle.dmyDot => '$d.$m.$y',
    DateStyle.auto => language.startsWith('tr') ? '$d.$m.$y' : '$y/$m/$d',
  };
}

/// The format code of a DATE CELL of a spreadsheet in [language] (the daily
/// report's Excel file): the cell stays a real date — sortable, filterable —
/// and shows the way [paperDate] writes it. "yyyy-mm-dd" in Arabic and
/// English, as every report before 1.1.1.
String spreadsheetDateFormat(String language) =>
    switch (RegionFormats.current.dateStyle) {
      DateStyle.dmySlash => 'dd/mm/yyyy',
      DateStyle.dmyDot => 'dd.mm.yyyy',
      DateStyle.auto =>
        language.startsWith('tr') ? 'dd.mm.yyyy' : 'yyyy-mm-dd',
    };

/// [paperDate] with the time, 24-hour: "31.12.2026 14:35".
String paperDateTime(DateTime moment, {required String language}) =>
    '${paperDate(moment, language: language)} '
    '${_two(moment.hour)}:${_two(moment.minute)}';
