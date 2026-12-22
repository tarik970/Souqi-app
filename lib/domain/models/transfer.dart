/// TRANSFERS BETWEEN TWO PLACES (app 2.0.2, docs/inventory-design.md §10).
/// Plain Dart — no Flutter, no database.
///
/// A transfer is SENT (one paper: from, to, the goods) and what became of it
/// is a paper of its own (`transfer_receipts`): received, came later, never
/// left, lost, cancelled. Neither side changes the other's rows, and both
/// work offline. Where the goods are follows from the movements alone: what
/// is "on the way" of a line is what its movements left at the hidden place
/// "on the way".
library;

/// What a paper about a transfer says (`transfer_receipts.kind`).
enum ReceiptKind {
  /// What really came, line by line — the first word about a transfer.
  received('RECEIVED'),

  /// What was still on the way came after all.
  later('LATER'),

  /// What was still on the way never left: back to the sender.
  returned('RETURNED'),

  /// What was still on the way is lost: written off there.
  lost('LOST'),

  /// The whole transfer, before anything was received: back to the sender.
  cancelled('CANCELLED');

  const ReceiptKind(this.db);

  final String db;

  /// The first word about a transfer: only one of these stands.
  bool get opens => this == received || this == cancelled;

  static ReceiptKind fromDb(Object? value) {
    for (final kind in values) {
      if (kind.db == value) return kind;
    }
    return received;
  }
}

/// Where a transfer stands.
enum TransferStatus {
  /// Sent to a place that receives without confirmation: done at once.
  moved,

  /// Sent, nothing said about it yet.
  onTheWay,

  /// Received, and part of it is still on the way.
  short,

  /// Everything is where it ended up.
  received,

  /// Cancelled: everything went back.
  cancelled,
}

/// One line of a transfer, and what became of it (base units, thousandths).
class TransferLine {
  const TransferLine({
    required this.id,
    required this.productName,
    required this.qtyThousandths,
    required this.baseQtyThousandths,
    this.productId,
    this.unitName,
    this.baseUnitName,
    this.packageFactorThousandths,
    this.receivedThousandths = 0,
    this.onTheWayThousandths = 0,
    this.lostThousandths = 0,
    this.returnedThousandths = 0,
    this.extraThousandths = 0,
  });

  final int id;
  final int? productId;
  final String productName;

  /// As it was sent: [qtyThousandths] of [unitName] (a carton…).
  final int qtyThousandths;
  final String? unitName;
  final int? packageFactorThousandths;

  /// The same in the product's own unit.
  final int baseQtyThousandths;
  final String? baseUnitName;

  /// Taken in at the place it was sent to (more than was sent when more
  /// came).
  final int receivedThousandths;

  /// Still on the way.
  final int onTheWayThousandths;

  /// Written off on the way.
  final int lostThousandths;

  /// Back at the sender.
  final int returnedThousandths;

  /// More came than was sent: taken from the sender's stock.
  final int extraThousandths;
}

/// A paper that says what became of a transfer.
class TransferReceipt {
  const TransferReceipt({
    required this.id,
    required this.uuid,
    required this.receiptNo,
    required this.kind,
    required this.locationId,
    required this.receivedAt,
    this.seriesNo,
    this.seriesPrefix,
    this.userName,
    this.note,
    this.deviceNo = 0,
    this.deviceName,
    this.undone = false,
    this.lines = const {},
  });

  final int id;

  /// (Hex: what the main device is asked about.)
  final String uuid;
  final int receiptNo;
  final int? seriesNo;
  final String? seriesPrefix;
  final ReceiptKind kind;
  final int locationId;
  final DateTime receivedAt;
  final String? userName;
  final String? note;

  /// The device that wrote it (from its number), and its name when known.
  final int deviceNo;
  final String? deviceName;

  /// The main device took it back: another device had said the first word
  /// (received twice, cancelled at one end and received at the other), or
  /// it said more than was still on the way.
  final bool undone;

  /// Transfer line id → quantity in base units.
  final Map<int, int> lines;
}

/// A whole transfer.
class StockTransfer {
  const StockTransfer({
    required this.id,
    required this.uuid,
    required this.transferNo,
    required this.fromId,
    required this.toId,
    required this.needsReceipt,
    required this.sentAt,
    required this.status,
    this.seriesNo,
    this.seriesPrefix,
    this.userName,
    this.note,
    this.deviceNo = 0,
    this.lines = const [],
    this.receipts = const [],
  });

  final int id;
  final String uuid;
  final int transferNo;
  final int? seriesNo;
  final String? seriesPrefix;
  final int fromId;
  final int toId;

  /// Whether it went "on the way" (false: moved in one step).
  final bool needsReceipt;
  final DateTime sentAt;
  final String? userName;
  final String? note;
  final int deviceNo;
  final TransferStatus status;
  final List<TransferLine> lines;
  final List<TransferReceipt> receipts;

  /// The first word that stands: received or cancelled.
  TransferReceipt? get opening {
    for (final receipt in receipts) {
      if (!receipt.undone && receipt.kind.opens) return receipt;
    }
    return null;
  }

  int get onTheWayThousandths =>
      lines.fold(0, (sum, line) => sum + line.onTheWayThousandths);

  bool get isOpen =>
      status == TransferStatus.onTheWay || status == TransferStatus.short;
}

/// One transfer of the list.
class TransferSummary {
  const TransferSummary({
    required this.id,
    required this.transferNo,
    required this.fromId,
    required this.toId,
    required this.sentAt,
    required this.status,
    required this.lineCount,
    this.seriesNo,
    this.seriesPrefix,
    this.userName,
  });

  final int id;
  final int transferNo;
  final int? seriesNo;
  final String? seriesPrefix;
  final int fromId;
  final int toId;
  final DateTime sentAt;
  final TransferStatus status;
  final int lineCount;
  final String? userName;
}

/// A line to send: [qtyThousandths] of [unitName] — [baseQtyThousandths] of
/// the product's own unit.
class TransferDraftLine {
  const TransferDraftLine({
    required this.productId,
    required this.productName,
    required this.qtyThousandths,
    required this.baseQtyThousandths,
    this.unitName,
    this.baseUnitName,
    this.packageFactorThousandths,
  });

  final int productId;
  final String productName;
  final int qtyThousandths;
  final int baseQtyThousandths;
  final String? unitName;
  final String? baseUnitName;
  final int? packageFactorThousandths;
}

/// Why a transfer or a paper about it was refused.
enum TransferRefusal {
  /// From and to are the same place, or a place is switched off.
  places,

  /// Nothing to send.
  empty,

  /// The first word was said already (on this device, or — asked — on
  /// another one).
  alreadyDone,

  /// More than is still on the way.
  tooMuch,

  /// Received or cancelled already: nothing to cancel.
  notOpen,
}

class TransferException implements Exception {
  const TransferException(this.refusal, {this.receipt});

  final TransferRefusal refusal;

  /// [TransferRefusal.alreadyDone]: the paper that said it.
  final TransferReceipt? receipt;

  @override
  String toString() => 'TransferException(${refusal.name})';
}
