/// A PRODUCT GROUP ("Drinks", "Dairy") — app 2.0.1, the owner's decision on
/// Q14 of docs/inventory-design.md: how a long list is looked through, how a
/// part of the shop is counted, and what a report can be about. A product is
/// in one group or in none.
class ProductGroup {
  const ProductGroup({
    required this.id,
    required this.name,
    this.isActive = true,
    this.products = 0,
  });

  final int id;
  final String name;

  /// Switched off: not offered any more; its products keep it.
  final bool isActive;

  /// How many products that are on sale are in it.
  final int products;

  factory ProductGroup.fromMap(Map<String, Object?> map) => ProductGroup(
        id: map['id']! as int,
        name: map['name']! as String,
        isActive: map['is_active'] != 0,
        products: (map['products'] as int?) ?? 0,
      );
}

/// Another group is called so already ([name] as it is written there).
class ProductGroupTakenException implements Exception {
  const ProductGroupTakenException(this.name);

  final String name;

  @override
  String toString() => 'ProductGroupTakenException';
}
