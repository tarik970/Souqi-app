/// VANS (app 2.0.7, docs/inventory-design.md §16): a van is a PLACE of kind
/// `VAN`, and the phone that sells from it is its distributor's. Plain Dart —
/// no Flutter, no database. Quantities are thousandths of the product's own
/// unit, money is minor units of the base currency.
library;

import 'profit.dart';
import 'stock.dart';

/// One van, and the phone that sells from it.
class Van {
  const Van({
    required this.place,
    this.deviceNo,
    this.deviceName = '',
    this.lastContactAt,
    this.pendingUploads,
    this.onTheWay = const [],
    this.comingBack = const [],
    this.products = 0,
    this.belowZero = 0,
  });

  final StockLocation place;

  /// The phone that sells from it; null = none does.
  final int? deviceNo;
  final String deviceName;

  /// When the main device last heard from that phone: everything said about
  /// the van is as of then. Null = never.
  final DateTime? lastContactAt;

  /// What that phone last said it had not sent; null = it never said.
  final int? pendingUploads;

  /// Transfers (their ids, the oldest first) sent to the van that nobody has
  /// received there, and those it sent back that the shop has not.
  final List<int> onTheWay;
  final List<int> comingBack;

  /// Products of which the van has some; and those the books say it has less
  /// than none of.
  final int products;
  final int belowZero;
}

/// What a van sold and earned in a period: by the place its invoices name
/// (`invoices.location_id`), whichever phone made them.
class VanFigures {
  const VanFigures({
    this.invoiceCount = 0,
    this.salesBaseMinor = 0,
    this.returnsBaseMinor = 0,
    this.profit,
    this.damagedLines = 0,
    this.missingLines = 0,
    this.lossBaseMinor,
  });

  /// Sales that were not voided, with their tax.
  final int invoiceCount;
  final int salesBaseMinor;

  /// Given back in the period on sales of the van.
  final int returnsBaseMinor;

  int get netSalesBaseMinor => salesBaseMinor - returnsBaseMinor;

  /// Null where nobody may see it.
  final ProfitFigures? profit;

  /// How often goods were written off at the van, and found missing (or too
  /// many) when it was counted; and what that cost — null where nobody may
  /// see it.
  final int damagedLines;
  final int missingLines;
  final int? lossBaseMinor;

  /// Gross profit less what was lost at the van.
  int? get netBaseMinor => profit == null
      ? null
      : profit!.grossProfitBaseMinor - (lossBaseMinor ?? 0);
}

/// One product a van sold on a day, or was loaded with.
class VanGoods {
  const VanGoods({
    required this.productId,
    required this.name,
    required this.qtyThousandths,
    this.unitId,
  });

  final int productId;
  final String name;

  /// The product's own unit, of which [qtyThousandths] are thousandths.
  final int? unitId;
  final int qtyThousandths;
}

/// One product on the "End of day" page: what became of it at the van today.
class VanDayLine {
  const VanDayLine({
    required this.productId,
    required this.name,
    required this.expectedThousandths,
    required this.isCounted,
    this.unitId,
    this.loadedThousandths = 0,
    this.soldThousandths = 0,
    this.damagedThousandths = 0,
    this.backThousandths = 0,
  });

  final int productId;
  final String name;
  final int? unitId;

  /// What the books say is in the van now.
  final int expectedThousandths;

  /// Its stock at the van is known (counted there once).
  final bool isCounted;

  /// Received at the van today; sold (less what customers brought back);
  /// written off; sent away again.
  final int loadedThousandths;
  final int soldThousandths;
  final int damagedThousandths;
  final int backThousandths;
}

/// What the distributor says about one product at the end of the day.
class VanCount {
  const VanCount({
    required this.productId,
    required this.name,
    required this.expectedThousandths,
    this.unitName,
    this.backThousandths = 0,
    this.damagedThousandths = 0,
    this.staysThousandths = 0,
  });

  final int productId;
  final String name;
  final String? unitName;

  /// What the page showed ([VanDayLine.expectedThousandths]).
  final int expectedThousandths;

  /// Goes back to the shop; is damaged; stays in the van for tomorrow.
  final int backThousandths;
  final int damagedThousandths;
  final int staysThousandths;

  /// What there really is.
  int get foundThousandths =>
      backThousandths + damagedThousandths + staysThousandths;

  /// More than 0 = missing; less = more than there should be.
  int get missingThousandths => expectedThousandths - foundThousandths;

  VanCount copyWith({int? back, int? damaged, int? stays}) => VanCount(
        productId: productId,
        name: name,
        unitName: unitName,
        expectedThousandths: expectedThousandths,
        backThousandths: back ?? backThousandths,
        damagedThousandths: damaged ?? damagedThousandths,
        staysThousandths: stays ?? staysThousandths,
      );
}
