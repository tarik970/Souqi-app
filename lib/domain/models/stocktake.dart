/// A STOCKTAKE: many products, several people, a review (app 2.0.2,
/// docs/inventory-design.md §6.4). Plain Dart — no Flutter, no database.
///
/// Opened on any device, counted on any number of devices (also offline):
/// each line is a paper of its own, lines of one product are ADDED, and a
/// mistake is replaced by a new line, never edited. The main device reviews
/// and applies it in one transaction — after that it is never changed, and
/// a line that arrives later goes to the review list.
library;

/// Which products a stocktake is about (`stocktakes.scope`).
enum StocktakeScope {
  /// Every product whose stock is kept.
  all('ALL'),

  /// The products of one group.
  group('GROUP'),

  /// What one supplier delivers.
  supplier('SUPPLIER'),

  /// One shelf (whatever is found there: nothing is "not counted").
  shelf('SHELF'),

  /// A list of products.
  list('LIST');

  const StocktakeScope(this.db);

  final String db;

  static StocktakeScope fromDb(Object? value) {
    for (final scope in values) {
      if (scope.db == value) return scope;
    }
    return all;
  }
}

enum StocktakeStatus {
  open('OPEN'),
  applied('APPLIED'),
  cancelled('CANCELLED');

  const StocktakeStatus(this.db);

  final String db;

  static StocktakeStatus fromDb(Object? value) {
    for (final status in values) {
      if (status.db == value) return status;
    }
    return open;
  }
}

class Stocktake {
  const Stocktake({
    required this.id,
    required this.uuid,
    required this.name,
    required this.locationId,
    required this.scope,
    required this.openedAt,
    this.part = const [],
    this.shelf,
    this.hideExpected = true,
    this.status = StocktakeStatus.open,
    this.appliedAt,
    this.note,
    this.lineCount = 0,
  });

  final int id;
  final String uuid;
  final String name;
  final int locationId;
  final StocktakeScope scope;

  /// GROUP / SUPPLIER / LIST: the ids (uuids, hex) of what it is about.
  final List<String> part;

  /// SHELF: its name.
  final String? shelf;

  /// The people who count do not see what there should be.
  final bool hideExpected;
  final StocktakeStatus status;
  final DateTime openedAt;
  final DateTime? appliedAt;
  final String? note;

  /// Lines that stand (not replaced).
  final int lineCount;

  bool get isOpen => status == StocktakeStatus.open;
}

/// One counted line.
class StocktakeLine {
  const StocktakeLine({
    required this.id,
    required this.productName,
    required this.countedThousandths,
    required this.countedAt,
    this.productId,
    this.baseUnitName,
    this.place,
    this.replacesId,
    this.deviceNo = 0,
    this.userName,
    this.replaced = false,
    this.expiresAt,
  });

  /// The date on the packages (app 2.0.6).
  final DateTime? expiresAt;
  final int id;
  final int? productId;
  final String productName;
  final String? baseUnitName;
  final int countedThousandths;
  final DateTime countedAt;

  /// Where it was counted (fridge, back room).
  final String? place;
  final int? replacesId;
  final int deviceNo;
  final String? userName;

  /// A later line took its place.
  final bool replaced;
}

/// One product of the review.
class StocktakeItem {
  const StocktakeItem({
    required this.productId,
    required this.name,
    required this.countedThousandths,
    required this.expectedThousandths,
    required this.firstAt,
    required this.lastAt,
    this.unitName,
    this.valueBaseMinor,
    this.byDevice = const {},
    this.soldMeanwhileThousandths = 0,
  });

  final int productId;
  final String name;
  final String? unitName;

  /// The lines added up.
  final int countedThousandths;

  /// What the movements say there was at [lastAt].
  final int expectedThousandths;

  /// When its first and its last line was counted.
  final DateTime firstAt;
  final DateTime lastAt;

  /// What the difference is worth now; null = the cost is unknown.
  final int? valueBaseMinor;

  /// Device number → what its lines add up to (more than one: counted on
  /// two devices).
  final Map<int, int> byDevice;

  /// What left (or came) between the first and the last line: negative =
  /// sold meanwhile.
  final int soldMeanwhileThousandths;

  int get differenceThousandths => countedThousandths - expectedThousandths;
}

/// A product that is part of the stocktake and nobody counted.
class StocktakeMissing {
  const StocktakeMissing({
    required this.productId,
    required this.name,
    required this.expectedThousandths,
    this.unitName,
    this.counted = false,
  });

  final int productId;
  final String name;
  final String? unitName;
  final int expectedThousandths;

  /// Counted at this place before (a number to leave as it is).
  final bool counted;
}

/// A device that has not been heard from for a while.
class StocktakeQuietDevice {
  const StocktakeQuietDevice({
    required this.deviceNo,
    required this.name,
    this.lastHeard,
  });

  final int deviceNo;
  final String name;
  final DateTime? lastHeard;
}

/// THE REVIEW on the main device.
class StocktakeReview {
  const StocktakeReview({
    this.matches = const [],
    this.differences = const [],
    this.twice = const [],
    this.soldMeanwhile = const [],
    this.missing = const [],
    this.quietDevices = const [],
  });

  final List<StocktakeItem> matches;

  /// The largest value first.
  final List<StocktakeItem> differences;

  /// Counted on two or more devices.
  final List<StocktakeItem> twice;

  /// Sold (or came) while it was being counted.
  final List<StocktakeItem> soldMeanwhile;

  /// Of a stocktake of a known part, what nobody counted.
  final List<StocktakeMissing> missing;
  final List<StocktakeQuietDevice> quietDevices;

  int get counted => matches.length + differences.length;

  int get totalDifferenceBaseMinor => differences.fold(
        0,
        (sum, item) => sum + (item.valueBaseMinor ?? 0),
      );
}

/// What the owner chose in the review, product by product.
class StocktakeChoices {
  const StocktakeChoices({
    this.keepDevice = const {},
    this.countedBefore = const {},
    this.missingToZero = false,
  });

  /// Counted on two devices, "keep one": product → the device whose lines
  /// stand. Not in it = add them up.
  final Map<int, int> keepDevice;

  /// Sold while counting, "counted before": dated at its first line. Not in
  /// it = at its last line.
  final Set<int> countedBefore;

  /// What nobody counted becomes 0 (else it stays as it is).
  final bool missingToZero;
}

enum StocktakeRefusal {
  /// It was applied or cancelled: nothing more is counted in it.
  closed,

  /// No product of the stocktake was counted.
  empty,
}

class StocktakeException implements Exception {
  const StocktakeException(this.refusal);

  final StocktakeRefusal refusal;

  @override
  String toString() => 'StocktakeException(${refusal.name})';
}
