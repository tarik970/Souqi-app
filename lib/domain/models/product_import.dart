/// PRODUCTS FROM AN EXCEL FILE (app 2.0.6, design Q20): what the columns
/// mean, what the shop has already, and what every row of the file would do.
/// Pure Dart: [checkImport] runs in a background isolate.
library;

import '../../core/money/money_format.dart';
import '../../core/reports/xlsx_reader.dart';
import '../../core/utils/barcode.dart';
import '../../core/utils/normalize.dart';
import 'pricing.dart' show maxPackagesPerProduct;

enum ImportField {
  code,
  name,
  barcode,
  unit,
  price,
  currency,
  cost,
  costCurrency,
  group,
  supplier,

  // Of package number `index` (1 …).
  packageUnit,
  packageFactor,
  packageBarcode,
  packagePrice,

  /// Counted at the place with the id `index`.
  stock,
}

/// A column of the file; [index]: which package, or which place.
typedef ImportColumn = ({ImportField field, int index});

ImportColumn importColumn(ImportField field, [int index = 0]) =>
    (field: field, index: index);

enum ImportProblem {
  nameMissing,
  priceMissing,

  /// No number, below zero, or finer than the currency (or a quantity) goes.
  badNumber,
  unknownUnit,
  unknownCurrency,

  /// Twice in the file: `otherRow`.
  barcodeTwice,
  codeTwice,
  nameTwice,
  productTwice,

  /// Another product of the shop has it: `otherName`.
  barcodeTaken,
  codeTaken,

  /// The product of this name has another barcode (`otherName`): it may be
  /// another product.
  barcodeDiffers,

  /// The shop has several products of this name.
  nameAmbiguous,

  /// The product is kept in another unit (`otherName`).
  unitDiffers,

  /// The product's prices — or the costs of its packages — are in another
  /// currency (`otherName`): all of them would have to change with it.
  currencyDiffers,
  packageUnitMissing,
  packageUnitTwice,
  packageFactorMissing,
  tooManyPackages,

  /// A service or a card product: no unit, no packages, no stock.
  notGoods,

  /// Only while importing: the shop changed since the file was checked.
  changedSince,
}

class ImportIssue {
  const ImportIssue(
    this.problem, {
    this.column,
    this.text = '',
    this.otherRow,
    this.otherName,
  });

  final ImportProblem problem;
  final ImportColumn? column;

  /// What the cell says.
  final String text;
  final int? otherRow;
  final String? otherName;
}

// ---- What the shop has -------------------------------------------------------

class BookPackage {
  const BookPackage({
    required this.id,
    required this.unitId,
    required this.factorThousandths,
    this.barcode,
    this.priceMinor,
  });

  final int id;
  final int unitId;
  final int factorThousandths;
  final String? barcode;
  final int? priceMinor;
}

class BookProduct {
  const BookProduct({
    required this.id,
    required this.name,
    required this.nameNorm,
    required this.priceMinor,
    required this.currencyCode,
    this.code,
    this.barcode,
    this.unitId,
    this.costMinor,
    this.costCurrencyCode,
    this.groupId,
    this.supplierId,
    this.isGoods = true,
    this.keepsStock = true,
    this.isActive = true,
    this.packages = const [],
    this.countedAt = const {},
    this.hasPackageCosts = false,
  });

  final int id;
  final String name;
  final String nameNorm;
  final String? code;
  final String? barcode;
  final int? unitId;
  final int priceMinor;
  final String currencyCode;

  /// What one costs now: the average, or the cost it was given.
  final int? costMinor;
  final String? costCurrencyCode;
  final int? groupId;
  final int? supplierId;
  final bool isGoods;
  final bool keepsStock;
  final bool isActive;
  final List<BookPackage> packages;

  /// The places where it was counted.
  final Set<int> countedAt;

  /// Its packages have costs of their own, in [costCurrencyCode].
  final bool hasPackageCosts;
}

class ImportBook {
  const ImportBook({
    required this.products,
    required this.units,
    required this.unitNames,
    required this.defaultUnitId,
    required this.currencies,
    required this.decimals,
    required this.baseCurrency,
    this.groups = const {},
    this.suppliers = const {},
  });

  final List<BookProduct> products;

  /// `normalizeName` of a unit, in every language → its id.
  final Map<String, int> units;
  final Map<int, String> unitNames;

  /// The unit of a new product whose cell is empty.
  final int? defaultUnitId;

  /// `normalizeName` of a code, a symbol or a name → the code.
  final Map<String, String> currencies;
  final Map<String, int> decimals;
  final String baseCurrency;
  final Map<String, int> groups;
  final Map<String, int> suppliers;
}

// ---- What the file says ------------------------------------------------------

class ImportPackage {
  const ImportPackage({
    required this.unitId,
    this.factorThousandths,
    this.barcode,
    this.priceMinor,
  });

  final int unitId;

  /// Null = as it is (of a package the product has already).
  final int? factorThousandths;
  final String? barcode;
  final int? priceMinor;

  Map<String, Object?> toJson() => {
        'u': unitId,
        if (factorThousandths != null) 'f': factorThousandths,
        if (barcode != null) 'b': barcode,
        if (priceMinor != null) 'p': priceMinor,
      };

  static ImportPackage fromJson(Map<String, Object?> json) => ImportPackage(
        unitId: json['u']! as int,
        factorThousandths: json['f'] as int?,
        barcode: json['b'] as String?,
        priceMinor: json['p'] as int?,
      );
}

/// A row that can be imported. Null = the cell is empty: a product the shop
/// has keeps what it has.
class ImportValues {
  const ImportValues({
    this.productId,
    this.name,
    this.code,
    this.barcode,
    this.unitId,
    this.priceMinor,
    this.currencyCode,
    this.costMinor,
    this.costCurrencyCode,
    this.group,
    this.supplier,
    this.packages = const [],
    this.stock = const {},
  });

  /// The product of the shop it is; null = a new one.
  final int? productId;
  final String? name;
  final String? code;
  final String? barcode;
  final int? unitId;
  final int? priceMinor;
  final String? currencyCode;
  final int? costMinor;
  final String? costCurrencyCode;
  final String? group;
  final String? supplier;
  final List<ImportPackage> packages;

  /// Place → counted there, in thousandths.
  final Map<int, int> stock;

  Map<String, Object?> toJson() => {
        if (productId != null) 'id': productId,
        if (name != null) 'name': name,
        if (code != null) 'code': code,
        if (barcode != null) 'barcode': barcode,
        if (unitId != null) 'unit': unitId,
        if (priceMinor != null) 'price': priceMinor,
        if (currencyCode != null) 'currency': currencyCode,
        if (costMinor != null) 'cost': costMinor,
        if (costCurrencyCode != null) 'cost_currency': costCurrencyCode,
        if (group != null) 'group': group,
        if (supplier != null) 'supplier': supplier,
        if (packages.isNotEmpty)
          'packages': [for (final package in packages) package.toJson()],
        if (stock.isNotEmpty)
          'stock': {for (final e in stock.entries) '${e.key}': e.value},
      };

  static ImportValues fromJson(Map<String, Object?> json) => ImportValues(
        productId: json['id'] as int?,
        name: json['name'] as String?,
        code: json['code'] as String?,
        barcode: json['barcode'] as String?,
        unitId: json['unit'] as int?,
        priceMinor: json['price'] as int?,
        currencyCode: json['currency'] as String?,
        costMinor: json['cost'] as int?,
        costCurrencyCode: json['cost_currency'] as String?,
        group: json['group'] as String?,
        supplier: json['supplier'] as String?,
        packages: [
          for (final package in (json['packages'] as List?) ?? const [])
            ImportPackage.fromJson((package as Map).cast<String, Object?>()),
        ],
        stock: {
          for (final e in ((json['stock'] as Map?) ?? const {}).entries)
            int.parse(e.key as String): e.value as int,
        },
      );
}

enum ImportKind {
  /// A product the shop does not have.
  fresh,

  /// One it has, with something different.
  update,

  /// One it has, just like that.
  same,

  /// Something is wrong: never imported.
  error,
}

/// One thing a row changes on a product the shop has; amounts and quantities
/// as integers.
class ImportChange {
  const ImportChange(this.column, this.from, this.to);

  final ImportColumn column;
  final Object? from;
  final Object? to;
}

class ImportRow {
  const ImportRow({
    required this.number,
    required this.kind,
    required this.name,
    required this.values,
    this.issues = const [],
    this.changes = const [],
    this.priceCurrency = '',
    this.costCurrency = '',
    this.switchesOn = false,
    this.stockKept = const [],
  });

  /// As Excel shows it.
  final int number;
  final ImportKind kind;

  /// The product's name, for the list — of the shop's product where the cell
  /// is empty.
  final String name;
  final ImportValues values;
  final List<ImportIssue> issues;
  final List<ImportChange> changes;
  final String priceCurrency;
  final String costCurrency;

  /// The product was switched off, and will be offered again.
  final bool switchesOn;

  /// Places where the product was counted before: what the file says of them
  /// is left out.
  final List<int> stockKept;
}

class ImportCheck {
  const ImportCheck({
    required this.columns,
    required this.ignoredColumns,
    required this.rows,
    this.newGroups = const [],
    this.newSuppliers = const [],
  });

  /// The columns that were recognised, by their place in the file.
  final Map<int, ImportColumn> columns;

  /// The headers of the others.
  final List<String> ignoredColumns;
  final List<ImportRow> rows;

  /// Groups and suppliers the shop does not have: they will be added.
  final List<String> newGroups;
  final List<String> newSuppliers;

  int count(ImportKind kind) {
    var n = 0;
    for (final row in rows) {
      if (row.kind == kind) n++;
    }
    return n;
  }
}

/// No row of the file is a header row this app knows.
class ImportHeaderException implements Exception {
  const ImportHeaderException();
}

/// The file has more rows than [importMaxRows].
class ImportTooLongException implements Exception {
  const ImportTooLongException(this.rows);

  final int rows;
}

const int importMaxRows = 20000;

/// Where a header may be: under a title, a date, the shop's name.
const int _headerWithin = 15;

/// Checks every row of the file [table] against the shop's [book].
/// [headers]: `normalizeName` of a header → the column it names.
ImportCheck checkImport(
  List<XlsxRow> table, {
  required Map<String, ImportColumn> headers,
  required ImportBook book,
}) {
  final columns = <int, ImportColumn>{};
  final ignored = <String>[];
  var first = -1;
  for (var i = 0; i < table.length && i < _headerWithin; i++) {
    columns.clear();
    ignored.clear();
    final cells = table[i].cells.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    for (final cell in cells) {
      final column = headers[normalizeName(cell.value.text)];
      // (The same header twice: the first one counts.)
      if (column == null || columns.containsValue(column)) {
        ignored.add(cell.value.text);
      } else {
        columns[cell.key] = column;
      }
    }
    final fields = {for (final column in columns.values) column.field};
    if (columns.length >= 2 &&
        (fields.contains(ImportField.name) ||
            fields.contains(ImportField.barcode) ||
            fields.contains(ImportField.code))) {
      first = i + 1;
      break;
    }
  }
  if (first < 0) throw const ImportHeaderException();
  if (table.length - first > importMaxRows) {
    throw ImportTooLongException(table.length - first);
  }
  final checker = _Checker(columns, book);
  final rows = <ImportRow>[
    for (var i = first; i < table.length; i++) ?checker.check(table[i]),
  ];
  return ImportCheck(
    columns: columns,
    ignoredColumns: ignored,
    rows: rows,
    newGroups: checker.newGroups.values.toList(),
    newSuppliers: checker.newSuppliers.values.toList(),
  );
}

class _Checker {
  _Checker(this._columns, this._book) {
    for (final product in _book.products) {
      if (product.barcode case final barcode?) _byBarcode[barcode] = product;
      if (product.code case final code?) _byCode[code] = product;
      (_byName[product.nameNorm] ??= []).add(product);
      for (final package in product.packages) {
        if (package.barcode case final barcode?) {
          _packageBarcodes[barcode] = (product, package);
        }
      }
    }
  }

  final Map<int, ImportColumn> _columns;
  final ImportBook _book;
  final _byBarcode = <String, BookProduct>{};
  final _byCode = <String, BookProduct>{};
  final _byName = <String, List<BookProduct>>{};
  final _packageBarcodes = <String, (BookProduct, BookPackage)>{};

  /// What the rows before this one said → their number.
  final _barcodesHere = <String, int>{};
  final _codesHere = <String, int>{};
  final _namesHere = <String, int>{};
  final _productsHere = <int, int>{};

  final newGroups = <String, String>{};
  final newSuppliers = <String, String>{};

  ImportRow? check(XlsxRow row) {
    final cells = <ImportColumn, XlsxValue>{
      for (final MapEntry(key: at, value: column) in _columns.entries)
        column: ?row.cells[at],
    };
    if (cells.isEmpty) return null;
    final issues = <ImportIssue>[];
    void wrong(
      ImportProblem problem,
      ImportColumn? column, {
      int? otherRow,
      String? otherName,
    }) =>
        issues.add(
          ImportIssue(
            problem,
            column: column,
            text: cells[column]?.text ?? '',
            otherRow: otherRow,
            otherName: otherName,
          ),
        );
    String? text(ImportField field) => cells[importColumn(field)]?.text;

    // WHICH PRODUCT IS IT: by the barcode, the code, the name.
    const nameColumn = (field: ImportField.name, index: 0);
    const barcodeColumn = (field: ImportField.barcode, index: 0);
    const codeColumn = (field: ImportField.code, index: 0);
    final name = _tidy(text(ImportField.name));
    final nameNorm = name == null ? '' : normalizeName(name);
    final barcode = normalizeBarcodeOrNull(text(ImportField.barcode));
    final keys = barcode == null ? const <String>[] : barcodeLookupKeys(barcode);
    final codeText = text(ImportField.code);
    final code = codeText == null || normalizeCode(codeText).isEmpty
        ? null
        : normalizeCode(codeText);
    BookProduct? byBarcode;
    BookProduct? packageOf;
    for (final key in keys) {
      byBarcode ??= _byBarcode[key];
      packageOf ??= _packageBarcodes[key]?.$1;
    }
    final byCode = code == null ? null : _byCode[code];
    var product = byBarcode ?? byCode;
    if (packageOf != null) {
      wrong(
        ImportProblem.barcodeTaken,
        barcodeColumn,
        otherName: packageOf.name,
      );
    }
    if (byBarcode != null && byCode != null && byCode.id != byBarcode.id) {
      wrong(ImportProblem.codeTaken, codeColumn, otherName: byCode.name);
    }
    if (product == null && nameNorm.isNotEmpty) {
      final named = _byName[nameNorm] ?? const [];
      final offered = [for (final p in named) if (p.isActive) p];
      if (offered.length > 1) {
        wrong(ImportProblem.nameAmbiguous, nameColumn);
      } else {
        product = offered.firstOrNull ?? named.firstOrNull;
      }
      final has = product?.barcode;
      if (barcode != null && has != null) {
        // (Not by the barcode, so it is another one.)
        wrong(
          ImportProblem.barcodeDiffers,
          barcodeColumn,
          otherName: has,
        );
      }
    }

    // TWICE IN THE FILE.
    void once<K>(Map<K, int> seen, Iterable<K> what, ImportProblem problem,
        ImportColumn? column) {
      int? other;
      for (final key in what) {
        other ??= seen[key];
      }
      if (other != null) {
        wrong(problem, column, otherRow: other);
      } else {
        for (final key in what) {
          seen[key] = row.number;
        }
      }
    }

    once(_barcodesHere, keys, ImportProblem.barcodeTwice, barcodeColumn);
    once(_codesHere, [?code], ImportProblem.codeTwice, codeColumn);
    if (issues.isEmpty) {
      if (product != null) {
        once(_productsHere, [product.id], ImportProblem.productTwice, null);
      } else if (nameNorm.isNotEmpty) {
        once(_namesHere, [nameNorm], ImportProblem.nameTwice, nameColumn);
      }
    }
    if (nameNorm.isEmpty && (product == null || name != null)) {
      wrong(ImportProblem.nameMissing, nameColumn);
    }

    // THE UNIT.
    int? unit(ImportColumn column) {
      final cell = cells[column];
      if (cell == null) return null;
      final id = _book.units[normalizeName(cell.text)];
      if (id == null) wrong(ImportProblem.unknownUnit, column);
      return id;
    }

    const unitColumn = (field: ImportField.unit, index: 0);
    var unitId = unit(unitColumn);
    if (product == null) {
      if (!cells.containsKey(unitColumn)) unitId = _book.defaultUnitId;
    } else if (product.isGoods) {
      if (unitId != null && unitId != product.unitId) {
        wrong(
          ImportProblem.unitDiffers,
          unitColumn,
          otherName: _book.unitNames[product.unitId] ?? '',
        );
      }
      unitId = null;
    } else {
      final about = [
        for (final column in cells.keys)
          if (column.field == ImportField.unit ||
              column.field == ImportField.stock ||
              column.field.index >= ImportField.packageUnit.index &&
                  column.field.index <= ImportField.packagePrice.index)
            column,
      ].firstOrNull;
      if (about != null) wrong(ImportProblem.notGoods, about);
      unitId = null;
    }
    final baseUnit = product?.unitId ?? unitId;

    // THE MONEY.
    String? currency(ImportField field) {
      final column = importColumn(field);
      final cell = cells[column];
      if (cell == null) return null;
      final found = _book.currencies[normalizeName(cell.text)];
      if (found == null) wrong(ImportProblem.unknownCurrency, column);
      return found;
    }

    /// [round]: a cost is often the result of a division; a price never is.
    int? amount(ImportColumn column, String code, {bool round = false}) {
      final cell = cells[column];
      if (cell == null) return null;
      final decimals = _book.decimals[code] ?? 2;
      final plain = cell.isNumber ? cell.text : typedNumberToPlain(cell.text);
      final minor = plain == null
          ? null
          : parsePlainAmountMinor(
              // (Only what Excel worked out: "1,500" typed as a text is
              // refused, not made 2.)
              round && cell.isNumber ? _roundedTo(plain, decimals) : plain,
              decimals: decimals,
            );
      if (minor == null) wrong(ImportProblem.badNumber, column);
      return minor;
    }

    int? quantity(ImportColumn column, {bool aboveZero = false}) {
      final cell = cells[column];
      if (cell == null) return null;
      final plain = cell.isNumber ? cell.text : typedNumberToPlain(cell.text);
      final parsed = plain == null ? null : parsePlainQuantityThousandths(plain);
      if (parsed == null || (aboveZero && parsed <= 0)) {
        wrong(ImportProblem.badNumber, column);
        return null;
      }
      return parsed;
    }

    final givenCurrency = currency(ImportField.currency);
    final priceCurrency =
        product?.currencyCode ?? givenCurrency ?? _book.baseCurrency;
    if (givenCurrency != null && givenCurrency != priceCurrency) {
      wrong(
        ImportProblem.currencyDiffers,
        importColumn(ImportField.currency),
        otherName: priceCurrency,
      );
    }
    const priceColumn = (field: ImportField.price, index: 0);
    final price = amount(priceColumn, priceCurrency);
    if (!cells.containsKey(priceColumn) && product == null) {
      wrong(ImportProblem.priceMissing, priceColumn);
    }
    const costColumn = (field: ImportField.cost, index: 0);
    final givenCostCurrency = currency(ImportField.costCurrency);
    final costCurrency = givenCostCurrency ??
        product?.costCurrencyCode ??
        (product == null ? priceCurrency : product.currencyCode);
    final cost = amount(costColumn, costCurrency, round: true);
    if (cost != null &&
        product != null &&
        product.hasPackageCosts &&
        costCurrency != product.costCurrencyCode) {
      wrong(
        ImportProblem.currencyDiffers,
        importColumn(ImportField.costCurrency),
        otherName: product.costCurrencyCode ?? '',
      );
    }

    // THE PACKAGES.
    final packages = <ImportPackage>[];
    final packageUnits = <int>{};
    final had = {
      for (final package in product?.packages ?? const <BookPackage>[])
        package.unitId: package,
    };
    for (var n = 1; n <= maxPackagesPerProduct; n++) {
      final of = (
        unit: importColumn(ImportField.packageUnit, n),
        factor: importColumn(ImportField.packageFactor, n),
        barcode: importColumn(ImportField.packageBarcode, n),
        price: importColumn(ImportField.packagePrice, n),
      );
      final given = [of.unit, of.factor, of.barcode, of.price]
          .where(cells.containsKey)
          .toList();
      if (given.isEmpty) continue;
      if (!cells.containsKey(of.unit)) {
        wrong(ImportProblem.packageUnitMissing, given.first);
        continue;
      }
      final packageUnit = unit(of.unit);
      if (packageUnit != null &&
          (packageUnit == baseUnit || !packageUnits.add(packageUnit))) {
        wrong(ImportProblem.packageUnitTwice, of.unit);
      }
      final factor = quantity(of.factor, aboveZero: true);
      if (!cells.containsKey(of.factor) &&
          packageUnit != null &&
          !had.containsKey(packageUnit)) {
        wrong(ImportProblem.packageFactorMissing, of.unit);
      }
      final own = normalizeBarcodeOrNull(cells[of.barcode]?.text);
      if (own != null) {
        final keys = barcodeLookupKeys(own);
        for (final key in keys) {
          final owner = _byBarcode[key]?.name ??
              switch (_packageBarcodes[key]) {
                (final holder, final package)
                    when holder.id != product?.id ||
                        package.unitId != packageUnit =>
                  holder.name,
                _ => null,
              };
          if (owner == null) continue;
          wrong(ImportProblem.barcodeTaken, of.barcode, otherName: owner);
          break;
        }
        once(_barcodesHere, keys, ImportProblem.barcodeTwice, of.barcode);
      }
      final packagePrice = amount(of.price, priceCurrency);
      if (packageUnit != null) {
        packages.add(
          ImportPackage(
            unitId: packageUnit,
            factorThousandths: factor,
            barcode: own,
            priceMinor: packagePrice,
          ),
        );
      }
    }
    if ({...had.keys, ...packageUnits}.length > maxPackagesPerProduct) {
      wrong(ImportProblem.tooManyPackages, null);
    }

    // WHAT THERE IS OF IT.
    final stock = <int, int>{};
    final kept = <int>[];
    for (final column in cells.keys) {
      if (column.field != ImportField.stock) continue;
      final counted = quantity(column);
      if (counted == null) continue;
      if (product != null && product.isGoods && !product.keepsStock) {
        wrong(ImportProblem.notGoods, column);
      } else if (product?.countedAt.contains(column.index) ?? false) {
        kept.add(column.index);
      } else {
        stock[column.index] = counted;
      }
    }

    final group = _tidy(text(ImportField.group));
    final supplier = _tidy(text(ImportField.supplier));
    final groupNorm = group == null ? '' : normalizeName(group);
    final supplierNorm = supplier == null ? '' : normalizeName(supplier);
    final groupId = _book.groups[groupNorm];
    final supplierId = _book.suppliers[supplierNorm];

    final changes = <ImportChange>[];
    if (product != null && issues.isEmpty) {
      void change(ImportColumn column, Object? from, Object? to) {
        if (to != null && to != from) {
          changes.add(ImportChange(column, from, to));
        }
      }

      change(nameColumn, product.name, name);
      change(codeColumn, product.code, code);
      change(
        barcodeColumn,
        product.barcode,
        keys.contains(product.barcode) ? null : barcode,
      );
      change(priceColumn, product.priceMinor, price);
      if (cost != null && costCurrency != product.costCurrencyCode) {
        change(
          importColumn(ImportField.costCurrency),
          product.costCurrencyCode,
          costCurrency,
        );
      }
      change(costColumn, product.costMinor, cost);
      if (groupNorm.isNotEmpty && (groupId == null || groupId != product.groupId)) {
        change(importColumn(ImportField.group), null, group);
      }
      if (supplierNorm.isNotEmpty &&
          (supplierId == null || supplierId != product.supplierId)) {
        change(importColumn(ImportField.supplier), null, supplier);
      }
      for (var i = 0; i < packages.length; i++) {
        final package = packages[i];
        final was = had[package.unitId];
        final n = i + 1;
        change(
          importColumn(ImportField.packageFactor, n),
          was?.factorThousandths,
          package.factorThousandths,
        );
        change(
          importColumn(ImportField.packageBarcode, n),
          was?.barcode,
          package.barcode,
        );
        change(
          importColumn(ImportField.packagePrice, n),
          was?.priceMinor,
          package.priceMinor,
        );
      }
      for (final e in stock.entries) {
        change(importColumn(ImportField.stock, e.key), null, e.value);
      }
    }
    if (issues.isEmpty) {
      if (groupNorm.isNotEmpty && groupId == null) {
        newGroups.putIfAbsent(groupNorm, () => group!);
      }
      if (supplierNorm.isNotEmpty && supplierId == null) {
        newSuppliers.putIfAbsent(supplierNorm, () => supplier!);
      }
    }

    final switchesOn = product != null && !product.isActive;
    return ImportRow(
      number: row.number,
      kind: issues.isNotEmpty
          ? ImportKind.error
          : product == null
              ? ImportKind.fresh
              : changes.isEmpty && !switchesOn
                  ? ImportKind.same
                  : ImportKind.update,
      name: name ?? product?.name ?? barcode ?? code ?? '',
      values: ImportValues(
        productId: product?.id,
        name: name,
        code: code,
        barcode: barcode,
        unitId: unitId,
        priceMinor: price,
        currencyCode: product == null ? priceCurrency : null,
        costMinor: cost,
        costCurrencyCode: cost == null ? null : costCurrency,
        group: groupNorm.isEmpty ? null : group,
        supplier: supplierNorm.isEmpty ? null : supplier,
        packages: packages,
        stock: stock,
      ),
      issues: issues,
      changes: changes,
      priceCurrency: priceCurrency,
      costCurrency: costCurrency,
      switchesOn: switchesOn,
      stockKept: kept,
    );
  }

  static final _spaces = RegExp(r'\s+');

  static String? _tidy(String? text) {
    final tidy = text?.replaceAll(_spaces, ' ').trim() ?? '';
    return tidy.isEmpty ? null : tidy;
  }

  /// [plain] with at most [decimals] places, half up.
  static String _roundedTo(String plain, int decimals) {
    final dot = plain.indexOf('.');
    if (dot < 0 || plain.startsWith('-') || plain.length - dot - 1 <= decimals) {
      return plain;
    }
    final digits =
        plain.substring(0, dot) + plain.substring(dot + 1, dot + 1 + decimals);
    var value = BigInt.tryParse(digits.isEmpty ? '0' : digits);
    if (value == null) return plain;
    if (plain.codeUnitAt(dot + 1 + decimals) >= 0x35) value += BigInt.one;
    final text = value.toString().padLeft(decimals + 1, '0');
    return decimals == 0
        ? text
        : '${text.substring(0, text.length - decimals)}.'
            '${text.substring(text.length - decimals)}';
  }
}

// ---- Importing ---------------------------------------------------------------

/// What the person chose: whether new products are added, and whether
/// products the shop has are changed.
class ImportOptions {
  const ImportOptions({this.create = true, this.update = true});

  final bool create;
  final bool update;

  bool takes(ImportKind kind) => switch (kind) {
        ImportKind.fresh => create,
        ImportKind.update => update,
        ImportKind.same || ImportKind.error => false,
      };
}

enum ImportStatus {
  /// Stopped half-way — the app was closed: to be continued or undone.
  running('RUNNING'),
  done('DONE'),

  /// The undo was stopped half-way: only the undo can go on.
  undoing('UNDOING'),
  undone('UNDONE');

  const ImportStatus(this.db);

  final String db;

  static ImportStatus fromDb(Object? value) =>
      values.firstWhere((s) => s.db == value, orElse: () => undone);
}

/// The last import, as this device remembers it.
class ImportRun {
  const ImportRun({
    required this.id,
    required this.fileName,
    required this.status,
    required this.rows,
    required this.done,
    required this.createdAt,
    this.created = 0,
    this.updated = 0,
    this.counted = 0,
    this.failed = 0,
  });

  final int id;
  final String fileName;
  final ImportStatus status;

  /// Rows to import, and how many are through.
  final int rows;
  final int done;
  final DateTime createdAt;
  final int created;
  final int updated;

  /// Opening counts written.
  final int counted;

  /// Rows the shop had no place for any more.
  final int failed;
}

class ImportUndoResult {
  const ImportUndoResult({
    this.deleted = 0,
    this.switchedOff = 0,
    this.restored = 0,
    this.kept = 0,
  });

  /// New products that are gone again.
  final int deleted;

  /// New products with stock or sales: switched off.
  final int switchedOff;

  /// Changed products put back as they were.
  final int restored;

  /// Products with something changed since the import: that is left.
  final int kept;
}
