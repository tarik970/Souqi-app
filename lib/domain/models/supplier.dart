/// SUPPLIERS AND WHAT THE SHOP OWES THEM (app 2.0.1,
/// docs/inventory-design.md §8.1, §8.4). Plain Dart — no Flutter, no
/// database.
library;

import '../../core/format/series_number.dart';
import 'debt.dart';

/// Somebody the shop buys from. Never deleted, only switched off.
class Supplier {
  const Supplier({
    this.id = 0,
    required this.name,
    this.phone,
    this.address,
    this.notes,
    this.currencyCode,
    this.deliveryDays,
    this.isCash = false,
    this.isActive = true,
  });

  /// 0 = not saved yet.
  final int id;
  final String name;
  final String? phone;
  final String? address;
  final String? notes;

  /// The currency a new purchase from them starts in; null = the shop's.
  final String? currencyCode;

  /// How many days they usually take to deliver.
  final int? deliveryDays;

  /// THE BUILT-IN "CASH PURCHASE (NO SUPPLIER)": what is bought on the
  /// market is paid on the spot. One per shop, made with the switch; its
  /// name is the app's own words ([name] is empty).
  final bool isCash;
  final bool isActive;

  factory Supplier.fromMap(Map<String, Object?> map) => Supplier(
        id: map['id']! as int,
        name: (map['name'] as String?) ?? '',
        phone: map['phone'] as String?,
        address: map['address'] as String?,
        notes: map['notes'] as String?,
        currencyCode: map['currency_code'] as String?,
        deliveryDays: map['delivery_days'] as int?,
        isCash: map['is_cash'] == 1,
        isActive: map['is_active'] != 0,
      );

  Supplier copyWith({
    String? name,
    String? phone,
    String? address,
    String? notes,
    String? currencyCode,
    int? deliveryDays,
    bool? isActive,
  }) =>
      Supplier(
        id: id,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        address: address ?? this.address,
        notes: notes ?? this.notes,
        currencyCode: currencyCode ?? this.currencyCode,
        deliveryDays: deliveryDays ?? this.deliveryDays,
        isCash: isCash,
        isActive: isActive ?? this.isActive,
      );
}

/// An amount in one currency.
class MoneyOf {
  const MoneyOf(this.currencyCode, this.minor);

  final String currencyCode;
  final int minor;

  @override
  bool operator ==(Object other) =>
      other is MoneyOf &&
      other.currencyCode == currencyCode &&
      other.minor == minor;

  @override
  int get hashCode => Object.hash(currencyCode, minor);

  @override
  String toString() => '$minor $currencyCode';
}

/// A supplier with what the shop owes them.
class SupplierAccount {
  const SupplierAccount({
    required this.supplier,
    this.balances = const [],
    this.overdue = const [],
    this.lastPurchaseAt,
  });

  final Supplier supplier;

  /// ONE BALANCE PER CURRENCY, the ones that are zero left out: positive =
  /// the shop owes, negative = the supplier owes the shop. Never added up
  /// into one number in the books — the total a screen shows "about" is
  /// worked out from today's rates.
  final List<MoneyOf> balances;

  /// Of [balances]: what is past its due date (oldest paid first).
  final List<MoneyOf> overdue;
  final DateTime? lastPurchaseAt;
}

/// What an entry of a supplier's account is
/// (`supplier_transactions.type`).
enum SupplierEntryType {
  purchase('PURCHASE'),
  payment('PAYMENT'),

  /// Goods that went back: less is owed.
  purchaseReturn('RETURN'),

  /// What was owed when the shop began to write it down.
  opening('OPENING'),
  adjustment('ADJUSTMENT'),

  /// Cancels another entry. Entries are never edited or deleted.
  reversal('REVERSAL'),

  /// The supplier gave money back for goods that were returned.
  refund('REFUND');

  const SupplierEntryType(this.db);

  final String db;

  static SupplierEntryType? fromDb(Object? value) {
    for (final type in values) {
      if (type.db == value) return type;
    }
    return null;
  }
}

/// One entry of a supplier's account.
class SupplierEntry {
  const SupplierEntry({
    required this.id,
    required this.supplierId,
    required this.type,
    required this.direction,
    required this.amountMinor,
    required this.currencyCode,
    required this.datedAt,
    this.method,
    this.fromDrawer = false,
    this.paidMinor,
    this.paidCurrencyCode,
    this.receiptNo,
    this.seriesPrefix,
    this.docNo,
    this.purchaseId,
    this.purchaseReturnId,
    this.reversesId,
    this.reversed = false,
    this.dueAt,
    this.userName,
    this.note,
    this.balanceAfterMinor,
  });

  final int id;
  final int supplierId;

  /// Null = a type this version does not know.
  final SupplierEntryType? type;

  /// +1: the shop owes more; −1: it owes less.
  final int direction;

  /// More than 0, in [currencyCode]: what the debt changes by.
  final int amountMinor;
  final String currencyCode;
  final DateTime datedAt;
  final PaymentMethod? method;

  /// The money came out of (a refund: went into) the cash drawer.
  final bool fromDrawer;

  /// What was really handed over, where that was another currency.
  final int? paidMinor;
  final String? paidCurrencyCode;

  final int? receiptNo;
  final String? seriesPrefix;

  /// The number of the paper it belongs to, as it is read ("B-12").
  final String? docNo;
  final int? purchaseId;
  final int? purchaseReturnId;
  final int? reversesId;

  /// Another entry cancelled it.
  final bool reversed;
  final DateTime? dueAt;
  final String? userName;
  final String? note;

  /// What is owed in [currencyCode] after this entry; null where the list
  /// was not read in order.
  final int? balanceAfterMinor;

  int get signedMinor => direction * amountMinor;

  int? get receiptSeriesNo => seriesNumberOrNull(receiptNo);

  factory SupplierEntry.fromMap(
    Map<String, Object?> map, {
    int? balanceAfterMinor,
  }) =>
      SupplierEntry(
        id: map['id']! as int,
        supplierId: map['supplier_id']! as int,
        type: SupplierEntryType.fromDb(map['type']),
        direction: map['direction']! as int,
        amountMinor: map['amount_minor']! as int,
        currencyCode: map['currency_code']! as String,
        datedAt: DateTime.fromMillisecondsSinceEpoch(
          map['dated_at']! as int,
          isUtc: true,
        ),
        method: PaymentMethod.fromDb(map['payment_method'] as String?),
        fromDrawer: map['from_drawer'] == 1,
        paidMinor: map['paid_minor'] as int?,
        paidCurrencyCode: map['paid_currency_code'] as String?,
        receiptNo: map['receipt_no'] as int?,
        seriesPrefix: shownPrefixOf(
          map['series_prefix'] as String?,
          map['receipt_no'] as int?,
        ),
        docNo: map['doc_no'] as String?,
        purchaseId: map['purchase_id'] as int?,
        purchaseReturnId: map['purchase_return_id'] as int?,
        reversesId: map['reverses_id'] as int?,
        reversed: map['reversed'] == 1,
        dueAt: map['due_at'] is int
            ? DateTime.fromMillisecondsSinceEpoch(
                map['due_at']! as int,
                isUtc: true,
              )
            : null,
        userName: map['user_name'] as String?,
        note: map['note'] as String?,
        balanceAfterMinor: balanceAfterMinor,
      );
}

/// Something the shop still has to pay, in full or in part: one line of the
/// "To pay" list.
class ToPay {
  const ToPay({
    required this.supplier,
    required this.currencyCode,
    required this.amountMinor,
    required this.unpaidMinor,
    required this.datedAt,
    this.type = SupplierEntryType.purchase,
    this.dueAt,
    this.docNo,
    this.purchaseId,
  });

  /// A purchase, an opening balance or a correction.
  final SupplierEntryType? type;
  final Supplier supplier;
  final String currencyCode;

  /// The whole purchase (or opening balance)…
  final int amountMinor;

  /// …and what is left of it after the payments, which pay the oldest
  /// first.
  final int unpaidMinor;
  final DateTime datedAt;
  final DateTime? dueAt;
  final String? docNo;
  final int? purchaseId;

  bool isOverdue(AgingClock clock) => clock.isOverdue(dueAt);
}

/// A supplier's account over a period, for the screen and the paper: per
/// currency, the balance before, the entries, the balance after.
class SupplierStatement {
  const SupplierStatement({
    required this.supplier,
    required this.from,
    required this.to,
    required this.parts,
  });

  final Supplier supplier;

  /// Null = from the beginning / until now. [to] is exclusive.
  final DateTime? from;
  final DateTime? to;
  final List<SupplierStatementPart> parts;
}

class SupplierStatementPart {
  const SupplierStatementPart({
    required this.currencyCode,
    required this.openingMinor,
    required this.entries,
    required this.closingMinor,
  });

  final String currencyCode;
  final int openingMinor;

  /// Oldest first, each with its balance.
  final List<SupplierEntry> entries;
  final int closingMinor;
}

/// What is left unpaid of [debits] (oldest first) once [creditsMinor] paid
/// the oldest — `fifoUnpaid`, the rule of the customers' ledger, in one
/// currency.
List<({T debit, int unpaidMinor})> unpaidOf<T>(
  List<T> debits,
  int creditsMinor, {
  required int Function(T debit) amountOf,
}) {
  var credit = creditsMinor < 0 ? 0 : creditsMinor;
  final out = <({T debit, int unpaidMinor})>[];
  for (final debit in debits) {
    final amount = amountOf(debit);
    if (credit >= amount) {
      credit -= amount;
      continue;
    }
    out.add((debit: debit, unpaidMinor: amount - credit));
    credit = 0;
  }
  return out;
}
