import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' show Locale;

import '../../core/l10n/languages.dart';
import '../../core/money/money_format.dart';
import '../../core/reports/xlsx_reader.dart';
import '../../core/reports/xlsx_writer.dart';
import '../../core/utils/bidi.dart';
import '../../core/utils/normalize.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/pricing.dart' show maxPackagesPerProduct;
import '../../domain/models/product_import.dart';
import '../../l10n/generated/app_localizations.dart';

/// THE WORDS OF THE EXCEL IMPORT (app 2.0.6, docs/inventory-design.md, Q20):
/// the names of the columns, what is wrong with a row, what it changes, and
/// the template.

/// What the signed-in person may fill in, and where the shop keeps goods.
class ImportScope {
  const ImportScope({
    required this.places,
    this.costs = true,
    this.suppliers = false,
    this.stock = true,
  });

  /// Id → name, the shop first.
  final Map<int, String> places;
  final bool costs;
  final bool suppliers;
  final bool stock;
}

/// How many packages the template has room for. (The import reads all a
/// product can have.)
const int _templatePackages = 2;

/// The columns [scope] allows, in the order of the template.
List<ImportColumn> importColumns(
  ImportScope scope, {
  int packages = maxPackagesPerProduct,
}) =>
    [
      importColumn(ImportField.name),
      importColumn(ImportField.barcode),
      importColumn(ImportField.code),
      importColumn(ImportField.unit),
      importColumn(ImportField.price),
      importColumn(ImportField.currency),
      if (scope.costs) ...[
        importColumn(ImportField.cost),
        importColumn(ImportField.costCurrency),
      ],
      importColumn(ImportField.group),
      if (scope.suppliers) importColumn(ImportField.supplier),
      if (scope.stock)
        for (final place in scope.places.keys)
          importColumn(ImportField.stock, place),
      for (var n = 1; n <= packages; n++) ...[
        importColumn(ImportField.packageUnit, n),
        importColumn(ImportField.packageFactor, n),
        importColumn(ImportField.packageBarcode, n),
        importColumn(ImportField.packagePrice, n),
      ],
    ];

/// The header of [column].
String importColumnName(
  AppLocalizations l10n,
  ImportColumn column,
  Map<int, String> places,
) {
  final n = '${column.index}';
  return switch (column.field) {
    ImportField.code => l10n.impColCode,
    ImportField.name => l10n.impColName,
    ImportField.barcode => l10n.impColBarcode,
    ImportField.unit => l10n.impColUnit,
    ImportField.price => l10n.impColPrice,
    ImportField.currency => l10n.impColCurrency,
    ImportField.cost => l10n.impColCost,
    ImportField.costCurrency => l10n.impColCostCurrency,
    ImportField.group => l10n.impColGroup,
    ImportField.supplier => l10n.impColSupplier,
    ImportField.packageUnit => l10n.impColPackageUnit(n),
    ImportField.packageFactor => l10n.impColPackageFactor(n),
    ImportField.packageBarcode => l10n.impColPackageBarcode(n),
    ImportField.packagePrice => l10n.impColPackagePrice(n),
    ImportField.stock => l10n.impColStock(places[column.index] ?? n),
  };
}

/// What a column may be called: the template's header in every language of
/// the app — whoever fills the file in may use another one than whoever
/// imports it — and the plain words of a list made by hand.
Map<String, ImportColumn> importHeaders(ImportScope scope) {
  final headers = <String, ImportColumn>{};
  for (final language in supportedLanguages) {
    final l10n = lookupAppLocalizations(Locale(language));
    for (final column in importColumns(scope)) {
      headers.putIfAbsent(
        normalizeName(importColumnName(l10n, column, scope.places)),
        () => column,
      );
    }
  }
  void also(ImportColumn column, List<String> names) {
    for (final name in names) {
      headers.putIfAbsent(normalizeName(name), () => column);
    }
  }

  also(importColumn(ImportField.name), const [
    'الاسم', 'المنتج', 'المادة', 'اسم المادة', 'الصنف', //
    'Name', 'Product', 'Item', 'Ad', 'Ürün',
  ]);
  also(importColumn(ImportField.barcode), const ['باركود', 'EAN']);
  also(importColumn(ImportField.price), const [
    'سعر البيع', 'Sale price', 'Selling price', 'Satış fiyatı', //
  ]);
  if (scope.costs) {
    also(importColumn(ImportField.cost), const [
      'الكلفة', 'سعر الشراء', 'Purchase price', 'Alış fiyatı', //
    ]);
  }
  // (With several places a bare "Stock" would not say which one.)
  if (scope.stock && scope.places.length == 1) {
    also(importColumn(ImportField.stock, scope.places.keys.first), const [
      'المخزون', 'الكمية', 'Stock', 'Quantity', 'Stok', 'Miktar', //
    ]);
  }
  return headers;
}

/// A typed text inside a sentence: it keeps its own direction.
String _apart(String text) => '\u2068$text\u2069';

/// What is wrong, in one line.
String importIssueText(
  AppLocalizations l10n,
  ImportIssue issue, {
  required Map<int, String> places,
  required String locale,
}) {
  final column = switch (issue.column) {
    null => '',
    final column => importColumnName(l10n, column, places),
  };
  final text = _apart(issue.text);
  final other = _apart(issue.otherName ?? '');
  String row() => formatMinor(issue.otherRow ?? 0, decimals: 0, locale: locale);
  return switch (issue.problem) {
    ImportProblem.nameMissing => l10n.impBadName,
    ImportProblem.priceMissing => l10n.impBadPrice,
    ImportProblem.badNumber => l10n.impBadNumber(column, text),
    ImportProblem.unknownUnit => l10n.impBadUnit(column, text),
    ImportProblem.unknownCurrency => l10n.impBadCurrency(column, text),
    ImportProblem.barcodeTwice =>
      l10n.impBarcodeTwice(ltrIsolate(issue.text), row()),
    ImportProblem.codeTwice => l10n.impCodeTwice(ltrIsolate(issue.text), row()),
    ImportProblem.nameTwice => l10n.impNameTwice(row()),
    ImportProblem.productTwice => l10n.impProductTwice(row()),
    ImportProblem.barcodeTaken =>
      l10n.impBarcodeTaken(ltrIsolate(issue.text), other),
    ImportProblem.codeTaken => l10n.impCodeTaken(ltrIsolate(issue.text), other),
    ImportProblem.barcodeDiffers =>
      l10n.impBarcodeDiffers(ltrIsolate(issue.otherName ?? '')),
    ImportProblem.nameAmbiguous => l10n.impNameAmbiguous,
    ImportProblem.unitDiffers => l10n.impUnitDiffers(other),
    ImportProblem.currencyDiffers => l10n.impCurrencyDiffers(column, other),
    ImportProblem.packageUnitMissing => l10n.impPackageUnitMissing(column),
    ImportProblem.packageUnitTwice => l10n.impPackageUnitTwice(column, text),
    ImportProblem.packageFactorMissing =>
      l10n.impPackageFactorMissing(column, text),
    ImportProblem.tooManyPackages => l10n.impTooManyPackages(
        formatMinor(maxPackagesPerProduct, decimals: 0, locale: locale),
      ),
    ImportProblem.notGoods => l10n.impNotGoods(column),
    // (Never of a check: [ImportRun.failed] counts these.)
    ImportProblem.changedSince => l10n.impFactFailed(row()),
  };
}

/// "Price: 1,200 → 1,350", the arrow pointing at what will be.
String importChangeText(
  AppLocalizations l10n,
  ImportRow row,
  ImportChange change, {
  required Map<int, String> places,
  required Map<String, Currency> currencies,
  required String locale,
}) {
  String amount(int minor, String code) {
    final currency = currencies[code];
    return formatMinor(
      minor,
      decimals: currency?.decimalPlaces ?? 2,
      locale: locale,
      symbol: currency == null || currency.symbol.isEmpty
          ? code
          : currency.symbol,
    );
  }

  String say(Object value) => switch (change.column.field) {
        ImportField.price || ImportField.packagePrice =>
          amount(value as int, row.priceCurrency),
        ImportField.cost => amount(value as int, row.costCurrency),
        ImportField.packageFactor || ImportField.stock =>
          formatQuantity(value as int, locale: locale),
        ImportField.code ||
        ImportField.barcode ||
        ImportField.packageBarcode =>
          ltrIsolate('$value'),
        _ => '$value',
      };
  final column = importColumnName(l10n, change.column, places);
  final to = _apart(say(change.to!));
  // (What it cost in another currency is not what it costs in this one.)
  final from = change.column.field == ImportField.cost &&
          row.changes.any((c) => c.column.field == ImportField.costCurrency)
      ? null
      : change.from;
  if (from == null) return '$column: $to';
  final arrow = isRtlLanguage(locale) ? '←' : '→';
  return '$column: ${_apart(say(from))} $arrow $to';
}

/// What a file that cannot be read says; null = nothing this knows.
String? importErrorText(
  AppLocalizations l10n,
  Object error, {
  required String locale,
}) =>
    switch (error) {
      XlsxReadException(problem: XlsxProblem.oldOrLocked) => l10n.impErrOld,
      XlsxReadException(problem: XlsxProblem.notAWorkbook) => l10n.impErrNot,
      XlsxReadException(problem: XlsxProblem.tooLarge) => l10n.impErrLarge,
      ImportHeaderException() => l10n.impErrHeader,
      ImportTooLongException(:final rows) => l10n.impErrRows(
          formatMinor(rows, decimals: 0, locale: locale),
          formatMinor(importMaxRows, decimals: 0, locale: locale),
        ),
      _ => null,
    };

/// The rules the page and the template's second sheet say alike.
List<String> importRules(
  AppLocalizations l10n,
  ImportScope scope, {
  required String unit,
  required String currency,
}) =>
    [
      l10n.impRuleMatch,
      l10n.impRuleEmpty,
      l10n.impRuleNew(unit, currency),
      l10n.impRulePackage,
      if (scope.stock) l10n.impRuleStock,
    ];

/// THE TEMPLATE: the headers in the language of the app and nothing under
/// them — an example would be imported —, and a sheet that explains them.
Uint8List importTemplate(
  AppLocalizations l10n,
  ImportScope scope, {
  required String language,
  required ImportBook book,
}) {
  final columns = importColumns(scope, packages: _templatePackages);
  final units = book.unitNames.values.toList();
  final currencies = book.decimals.keys.toList();
  final rtl = isRtlLanguage(language);
  return XlsxWorkbook(
    moneyDecimals: 0,
    sheets: [
      XlsxSheet(
        name: l10n.impSheet,
        rightToLeft: rtl,
        // A barcode typed into a plain cell loses its zeros, and a long one
        // its last digits.
        columnStyles: {
          for (final (at, column) in columns.indexed)
            if (column.field == ImportField.barcode ||
                column.field == ImportField.code ||
                column.field == ImportField.packageBarcode)
              at: XlsxStyle.text,
        },
        rows: [
          [
            for (final column in columns)
              XlsxText(
                importColumnName(l10n, column, scope.places),
                style: XlsxStyle.header,
              ),
          ],
          // (Something below the header, so that it stays in place.)
          [],
        ],
      ),
      XlsxSheet(
        name: l10n.impSheetHelp,
        rightToLeft: rtl,
        frozenRows: 0,
        rows: [
          [XlsxText(l10n.impTitle, style: XlsxStyle.title)],
          for (final rule in importRules(
            l10n,
            scope,
            unit: book.unitNames[book.defaultUnitId] ?? '',
            currency: book.baseCurrency,
          ))
            [XlsxText(rule)],
          [],
          [
            XlsxText(l10n.impHelpUnits, style: XlsxStyle.header),
            XlsxText(l10n.impHelpCurrencies, style: XlsxStyle.header),
          ],
          for (var i = 0; i < units.length || i < currencies.length; i++)
            [
              i < units.length ? XlsxText(units[i]) : null,
              i < currencies.length ? XlsxText(currencies[i]) : null,
            ],
        ],
      ),
    ],
  ).encode();
}
