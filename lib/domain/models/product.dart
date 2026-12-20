enum ProductKind {
  goods('GOODS'),
  service('SERVICE');

  const ProductKind(this.db);

  final String db;

  static ProductKind fromDb(String value) =>
      values.firstWhere((k) => k.db == value);
}

class Product {
  const Product({
    this.id,
    required this.name,
    this.code,
    this.barcode,
    required this.kind,
    this.unitId,
    required this.priceMinor,
    required this.currencyCode,
    this.isFavorite = false,
    this.isActive = true,
    this.requiresAccount = false,
    this.soldFromCodeStock = false,
    this.lowStockThreshold,
    this.taxRateBp,
    this.costMinor,
    this.costCurrencyCode,
    this.groupId,
  });

  /// The group it is in (app 2.0.1), as it was READ: `ProductGroupRepository
  /// .assign` is what changes it, saving a product does not.
  final int? groupId;

  /// COST (app 1.2.0, lib/domain/models/profit.dart): what one base unit
  /// costs the shop, in minor units of [costCurrencyCode]. Null = cost
  /// unknown — the product is then left out of every profit figure.
  final int? costMinor;

  /// The product's cost currency: of [costMinor] and of the costs of its
  /// packages. May be set while [costMinor] is null (only a package has a
  /// cost).
  final String? costCurrencyCode;

  /// The product's own tax rate in basis points (2000 = 20 %), or null for
  /// the shop's default rate. Only read while the tax display is on
  /// (app 1.1.1, lib/domain/models/tax.dart).
  final int? taxRateBp;

  final int? id;
  final String name;
  final String? code;
  final String? barcode;
  final ProductKind kind;
  final int? unitId; // GOODS only
  final int priceMinor;
  final String currencyCode;
  final bool isFavorite;
  final bool isActive;
  final bool requiresAccount; // SERVICE only
  final bool soldFromCodeStock; // SERVICE only
  final int? lowStockThreshold;

  Product copyWith({
    int? id,
    String? name,
    String? Function()? code,
    String? Function()? barcode,
    ProductKind? kind,
    int? Function()? unitId,
    int? priceMinor,
    String? currencyCode,
    bool? isFavorite,
    bool? isActive,
    bool? requiresAccount,
    bool? soldFromCodeStock,
    int? Function()? lowStockThreshold,
    int? Function()? taxRateBp,
    int? Function()? costMinor,
    String? Function()? costCurrencyCode,
  }) {
    return Product(
      id: id ?? this.id,
      name: name ?? this.name,
      code: code != null ? code() : this.code,
      barcode: barcode != null ? barcode() : this.barcode,
      kind: kind ?? this.kind,
      unitId: unitId != null ? unitId() : this.unitId,
      priceMinor: priceMinor ?? this.priceMinor,
      currencyCode: currencyCode ?? this.currencyCode,
      isFavorite: isFavorite ?? this.isFavorite,
      isActive: isActive ?? this.isActive,
      requiresAccount: requiresAccount ?? this.requiresAccount,
      soldFromCodeStock: soldFromCodeStock ?? this.soldFromCodeStock,
      lowStockThreshold: lowStockThreshold != null
          ? lowStockThreshold()
          : this.lowStockThreshold,
      taxRateBp: taxRateBp != null ? taxRateBp() : this.taxRateBp,
      costMinor: costMinor != null ? costMinor() : this.costMinor,
      costCurrencyCode: costCurrencyCode != null
          ? costCurrencyCode()
          : this.costCurrencyCode,
      groupId: groupId,
    );
  }

  static Product fromMap(Map<String, Object?> map) {
    return Product(
      id: map['id'] as int,
      name: map['name'] as String,
      code: map['code'] as String?,
      barcode: map['barcode'] as String?,
      kind: ProductKind.fromDb(map['kind'] as String),
      unitId: map['unit_id'] as int?,
      priceMinor: map['price_minor'] as int,
      currencyCode: map['currency_code'] as String,
      isFavorite: map['is_favorite'] == 1,
      isActive: map['is_active'] == 1,
      requiresAccount: map['requires_account'] == 1,
      soldFromCodeStock: map['sold_from_code_stock'] == 1,
      lowStockThreshold: map['low_stock_threshold'] as int?,
      taxRateBp: map['tax_rate_bp'] as int?,
      costMinor: map['cost_minor'] as int?,
      costCurrencyCode: map['cost_currency_code'] as String?,
      groupId: map['group_id'] as int?,
    );
  }
}
