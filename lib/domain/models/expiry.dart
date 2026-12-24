/// WHAT IS PROBABLY LEFT OF WHICH DATE (app 2.0.6,
/// docs/inventory-design.md §11.3). Plain Dart — no Flutter, no database.
library;

/// Goods that came with (or were counted with) one date.
class ExpiryLot {
  const ExpiryLot({
    required this.at,
    required this.qtyThousandths,
    this.expiresAt,
    this.isCount = false,
  });

  /// When they came, or were counted.
  final DateTime at;

  /// In base units.
  final int qtyThousandths;

  /// Null = nobody wrote a date.
  final DateTime? expiresAt;

  /// COUNTED, not delivered: the date on goods that were there already. It
  /// takes the place of what older deliveries say about as many of them.
  final bool isCount;
}

/// THE OLDEST GOODS ARE SOLD FIRST, so what is left ([stockThousandths], the
/// whole shop) is from the latest deliveries: [lots] are walked from the
/// newest back until they account for everything that is there. Returns how
/// much is left of each date, the earliest first; goods without a date are
/// not in it.
List<({DateTime expiresAt, int qtyThousandths})> leftByDate(
  int stockThousandths,
  List<ExpiryLot> lots,
) {
  final newest = [...lots]..sort((a, b) {
      final order = b.at.compareTo(a.at);
      if (order != 0) return order;
      // (Of one moment: the count saw the delivery.)
      if (a.isCount != b.isCount) return a.isCount ? -1 : 1;
      // Then the later date is the newer goods.
      final late = b.expiresAt?.millisecondsSinceEpoch ?? 0;
      return late.compareTo(a.expiresAt?.millisecondsSinceEpoch ?? 0);
    });
  final left = <int, int>{};
  var remaining = stockThousandths;
  var covered = 0; // counted goods that older deliveries brought
  for (final lot in newest) {
    if (remaining <= 0) break;
    var qty = lot.qtyThousandths;
    if (qty <= 0) continue;
    if (lot.isCount) {
      covered += qty;
    } else if (covered > 0) {
      final known = covered < qty ? covered : qty;
      covered -= known;
      qty -= known;
      if (qty == 0) continue;
    }
    final here = qty < remaining ? qty : remaining;
    remaining -= here;
    if (lot.expiresAt case final date?) {
      final key = date.millisecondsSinceEpoch;
      left[key] = (left[key] ?? 0) + here;
    }
  }
  return [
    for (final key in left.keys.toList()..sort())
      (
        expiresAt: DateTime.fromMillisecondsSinceEpoch(key, isUtc: true),
        qtyThousandths: left[key]!,
      ),
  ];
}

/// One line of "Expires soon".
class ExpiringLine {
  const ExpiringLine({
    required this.productId,
    required this.name,
    this.unitAr,
    this.unitEn,
    required this.expiresAt,
    required this.qtyThousandths,
    this.valueBaseMinor,
  });

  final int productId;
  final String name;
  final String? unitAr;
  final String? unitEn;
  final DateTime expiresAt;

  /// PROBABLY left: an estimate for the whole shop.
  final int qtyThousandths;

  /// Null = the cost is unknown.
  final int? valueBaseMinor;
}
