import '../../domain/models/cart.dart';
import '../../domain/models/permission.dart';

/// PERMISSIONS AT THE SALE (app 1.3.0) — the arithmetic, no widgets.
///
/// How large a discount is, in basis points of the subtotal — the unit a
/// role's maximum is kept in (`Role.discountMaxBp`).
///
/// - A PERCENT discount is its own basis points, whatever the cart holds.
/// - An AMOUNT discount is measured against the subtotal, ROUNDED UP: an
///   amount of exactly 10 % is 1000, anything above it is 1001 — "up to
///   10 %" never lets 10.001 % through. It grows when lines are removed
///   from the cart, which is why the sale checks it again on Save.
int discountBpOf(CartTotals totals, Discount? discount) {
  if (discount == null || discount.isZero) return 0;
  if (discount.type == DiscountType.percent) return discount.value;
  return amountDiscountBp(
    discountMinor: totals.discountMinor,
    subtotalMinor: totals.subtotalMinor,
  );
}

/// [discountMinor] off [subtotalMinor], in basis points, rounded up.
int amountDiscountBp({
  required int discountMinor,
  required int subtotalMinor,
}) {
  if (discountMinor <= 0) return 0;
  if (subtotalMinor <= 0 || discountMinor >= subtotalMinor) {
    return fullDiscountBp;
  }
  return (discountMinor * fullDiscountBp + subtotalMinor - 1) ~/ subtotalMinor;
}

/// A discount a manager allowed for this sale: which one, and how large it
/// was at that moment. Good for as long as the cart carries that very
/// discount and it has not grown past what was allowed.
class ApprovedDiscount {
  const ApprovedDiscount(this.discount, this.basisPoints);

  final Discount discount;
  final int basisPoints;

  bool covers(Discount? current, int basisPoints) =>
      current == discount && basisPoints <= this.basisPoints;
}
