import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/licensing/license_status.dart';
import '../../core/money/exchange.dart';
import '../../core/utils/due_dates.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/debt.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/invoice.dart';
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import '../sync/correction_claims.dart';
import '../sync/payment_intents.dart';
import '../sync/sync_outbox.dart';
import '../sync/sync_store.dart';
import 'audit_repository.dart';
import 'counter_repository.dart';
import 'customer_merge_repository.dart';
import 'customer_repository.dart';
import 'device_scope.dart';
import 'list_filter.dart';
import 'settings_repository.dart';
import 'sync_repository.dart';

/// What [DebtRepository.planSale] worked out for a sale, before anything is
/// written: the balances the invoice row snapshots and the debit to post
/// once the invoice has its id.
class SaleLedgerPlan {
  const SaleLedgerPlan({
    required this.customerId,
    required this.customerName,
    required this.prevBalanceBaseMinor,
    required this.debtBaseMinor,
    required this.origAmountMinor,
    required this.dueAt,
    required this.limitBaseMinor,
    required this.overLimit,
    this.offlineRule = false,
  });

  final int customerId;
  final String customerName;
  final int prevBalanceBaseMinor;

  /// The debit to post, in base minor units. 0 = nothing goes on the account.
  final int debtBaseMinor;

  /// The same amount in the invoice currency, when that is not the base.
  final int? origAmountMinor;
  final DateTime? dueAt;
  final int? limitBaseMinor;

  /// The sale goes over the credit limit and the seller overrode it.
  final bool overLimit;

  /// The sale was approved because the shop asks for an approval of credit
  /// sales on a device that is out of touch ([CreditOffline.approvalNeeded])
  /// — within the limit this device knows or not.
  final bool offlineRule;

  int get newBalanceBaseMinor => prevBalanceBaseMinor + debtBaseMinor;
}

/// The customer debt ledger.
///
/// THE RULES THIS CLASS KEEPS
/// - An entry is written once and never changed or removed (the database
///   itself refuses, see `MigrationV5`). A mistake is corrected with
///   [reverse], which writes a REVERSAL entry and a line in the audit log.
/// - A balance is never stored: it is `SUM(amount × direction)` every time.
/// - Everything that writes more than one row runs in one transaction.
///
/// SQL here sticks to what sqlite 3.9 (Android 7) understands: no window
/// functions, no row values, no FILTER. The running balance is accumulated
/// in Dart over one customer's rows; the accounts of ALL customers come out
/// of one grouped pass over the covering `idx_debt_fifo`, and the FIFO
/// allocation itself is [fifoUnpaid] — one definition for the single
/// account and for the whole list.
class DebtRepository {
  DebtRepository(this._db, {this.guard});

  final Database _db;

  /// The license check of a NEW ledger entry (phase 5b): a payment, a
  /// manual debt, an opening balance, an adjustment, a reversal. Without a
  /// valid license or a running trial they throw
  /// [LicenseRequiredException] and write nothing; reading — balances,
  /// statements, the debtors list — never asks. (A sale's own entry is
  /// covered by the invoice's check.) Null = no licensing (a test).
  final LicenseGuard? guard;

  static const _counters = CounterRepository();

  /// Rows of a customer's ledger loaded at a time.
  static const int ledgerPageSize = 200;

  /// The list of largest balances on the statistics screen.
  static const int topDebtorsLimit = 10;

  /// "This entry was not cancelled by a reversal." [alias] is the entry.
  static String _notReversed(String alias) =>
      'NOT EXISTS (SELECT 1 FROM debt_transactions rv '
      'WHERE rv.reverses_id = $alias.id)';

  static int _ms(DateTime moment) => moment.toUtc().millisecondsSinceEpoch;

  static String? _blankToNull(String? text) {
    final trimmed = text?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  // ---- Balances ----------------------------------------------------------

  static Future<int> _balance(
    DatabaseExecutor db,
    int customerId, {
    DateTime? before,
  }) async {
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(amount_base_minor * direction), 0) AS balance '
      'FROM debt_transactions WHERE customer_id = ?'
      '${before == null ? '' : ' AND created_at < ?'}',
      [customerId, if (before != null) _ms(before)],
    );
    return (rows.first['balance'] as int?) ?? 0;
  }

  /// What [customerId] owes (positive) or is owed (negative), in base minor
  /// units. With [before], the balance of the entries dated earlier.
  Future<int> balanceOf(int customerId, {DateTime? before}) =>
      _balance(_db, customerId, before: before);

  /// Days a new debt of [customerId] is given: the customer's own, else the
  /// shop's default.
  static Future<int> _dueDays(DatabaseExecutor db, int customerId) async {
    final rows = await db.query(
      'customers',
      columns: ['default_due_days'],
      where: 'id = ?',
      whereArgs: [customerId],
      limit: 1,
    );
    final own = rows.isEmpty ? null : rows.first['default_due_days'] as int?;
    if (own != null) return own;
    final setting = await db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [SettingsKeys.debtDefaultDueDays],
      limit: 1,
    );
    final raw = setting.isEmpty
        ? SettingsKeys.defaults[SettingsKeys.debtDefaultDueDays]
        : setting.first['value'] as String?;
    return int.tryParse(raw ?? '') ?? 30;
  }

  /// The due day [customerId] gets for a debt dated [at].
  Future<DateTime> defaultDueDate(int customerId, DateTime at) async =>
      nextDueAfter(at, await _dueDays(_db, customerId));

  // ---- Writing -----------------------------------------------------------

  static Future<int> _insert(
    DatabaseExecutor db, {
    required int customerId,
    required DebtEntryType type,
    required int direction,
    required int amountBaseMinor,
    int? origAmountMinor,
    String? origCurrencyCode,
    RateFraction? origRate,
    PaymentMethod? paymentMethod,
    DateTime? dueAt,
    int? receiptNo,
    int? balanceBeforeBaseMinor,
    int? invoiceId,
    int? invoiceNo,
    int? returnId,
    int? returnNo,
    int? reversesId,
    String? note,
    required DateTime createdAt,
    required DateTime recordedAt,
    bool settleMerged = true,
  }) async {
    if (amountBaseMinor <= 0) {
      throw ArgumentError.value(
          amountBaseMinor, 'amountBaseMinor', 'must be > 0');
    }
    final id = await db.insert('debt_transactions', {
      'customer_id': customerId,
      'type': type.db,
      'direction': direction,
      'amount_base_minor': amountBaseMinor,
      'orig_amount_minor': origAmountMinor,
      'orig_currency_code': origCurrencyCode,
      'orig_rate_num': origRate?.numerator,
      'orig_rate_den': origRate?.denominator,
      'payment_method': paymentMethod?.db,
      'due_at': dueAt == null ? null : _ms(dueAt),
      'receipt_no': receiptNo,
      'balance_before_base_minor': balanceBeforeBaseMinor,
      'invoice_id': invoiceId,
      'invoice_no': invoiceNo,
      'return_id': returnId,
      'return_no': returnNo,
      'reverses_id': reversesId,
      'note': _blankToNull(note),
      'created_at': _ms(createdAt),
      'recorded_at': _ms(recordedAt),
    });
    // MONEY NEVER STAYS ON A CUSTOMER THAT WAS MERGED INTO ANOTHER ONE (app
    // 1.4.3): an entry written on it afterwards — the void of a sale that
    // was its own, a payment taken on its page — goes on to the customer
    // that was kept (`CustomerMergeRepository`; one small read when this
    // customer was not merged, which is always but for a handful).
    if (settleMerged) await CustomerMergeRepository.afterEntry(db, customerId);
    return id;
  }

  /// An amount handed over in [currencyCode], in base minor units — one
  /// BigInt conversion, rounded half-up once. Throws when it rounds to
  /// nothing: an entry of zero is not an entry.
  static int _toBase({
    required int amountMinor,
    required String currencyCode,
    required int currencyDecimals,
    required RateFraction rate,
    required String baseCode,
    required int baseDecimals,
  }) {
    if (amountMinor <= 0) {
      throw ArgumentError.value(amountMinor, 'amountMinor', 'must be > 0');
    }
    final base = currencyCode == baseCode
        ? amountMinor
        : toBaseMinor(
            amountMinor: amountMinor,
            fromDecimals: currencyDecimals,
            fromRate: rate,
            baseDecimals: baseDecimals,
          );
    if (base <= 0) {
      throw ArgumentError.value(
          amountMinor, 'amountMinor', 'is worth nothing in the base currency');
    }
    return base;
  }

  /// Records a payment and returns it — with its receipt number, drawn from
  /// the persisted counter in the same transaction, so receipt numbers are
  /// sequential and never reused, and with the balance its receipt prints.
  ///
  /// [amountMinor] is in [currencyCode]. When that is not the base currency
  /// the amount is converted with [rate] (base units per 1 unit, exactly as
  /// entered) and both the original amount and the rate are stored.
  ///
  /// A payment larger than the debt is allowed: the customer then has a
  /// credit balance. But not by accident (app 1.4.6): with
  /// [refuseOverpayment] nothing is written and [OverpaymentException] says
  /// what the customer owes — decided inside the transaction, so that two
  /// payments saved in the same moment cannot both pass.
  ///
  /// [owesBaseMinor]: what the MAIN DEVICE has just said the customer owes
  /// (a connected counter asks: `ClientRuntime.askPayment`). It is what the
  /// receipt prints as the balance before, and what the amount is measured
  /// against. Null = this device's own books — on the main device without
  /// what counters have announced and not sent yet (`PaymentIntents`).
  Future<DebtEntry> recordPayment({
    required int customerId,
    required int amountMinor,
    required String currencyCode,
    required int currencyDecimals,
    RateFraction rate = RateFraction.one,
    required String baseCode,
    required int baseDecimals,
    PaymentMethod method = PaymentMethod.cash,
    String? note,
    DateTime? at,
    bool refuseOverpayment = false,
    int? owesBaseMinor,
  }) async {
    await guard?.ensureCanRecordDebt();
    final amountBase = _toBase(
      amountMinor: amountMinor,
      currencyCode: currencyCode,
      currencyDecimals: currencyDecimals,
      rate: rate,
      baseCode: baseCode,
      baseDecimals: baseDecimals,
    );
    final foreign = currencyCode != baseCode;
    final now = ShopClock.now();
    final id = await _db.transaction((txn) async {
      final before = owesBaseMinor ??
          await _balance(txn, customerId) -
              await PaymentIntents.announcedHere(
                txn,
                customerId,
                now: DateTime.now(),
              );
      if (refuseOverpayment && amountBase > (before > 0 ? before : 0)) {
        throw OverpaymentException(
          owesBaseMinor: before,
          amountBaseMinor: amountBase,
        );
      }
      final receiptNo = await _counters.next(txn, CounterRepository.receiptNo);
      final entryId = await _insert(
        txn,
        customerId: customerId,
        type: DebtEntryType.payment,
        direction: -1,
        amountBaseMinor: amountBase,
        origAmountMinor: foreign ? amountMinor : null,
        origCurrencyCode: foreign ? currencyCode : null,
        origRate: foreign ? rate : null,
        paymentMethod: method,
        receiptNo: receiptNo,
        balanceBeforeBaseMinor: before,
        note: note,
        createdAt: at ?? now,
        recordedAt: now,
      );
      await AuditRepository(txn).log(
        AuditAction.debtPayment,
        entityType: 'debt_entry',
        entityId: entryId,
        customerId: customerId,
        details: {
          'customer': await _customerName(txn, customerId),
          'receipt_no': receiptNo,
          'amount': amountBase,
          'method': method.db,
          if (foreign) ...{'paid': amountMinor, 'currency': currencyCode},
          'note': _blankToNull(note),
        },
      );
      return entryId;
    });
    return (await entryById(id))!;
  }

  /// A debt with no invoice behind it: a cash loan, an item from before the
  /// app. Due on [dueAt], or after the customer's default number of days.
  Future<DebtEntry> addManualDebt({
    required int customerId,
    required int amountBaseMinor,
    DateTime? dueAt,
    String? note,
    DateTime? at,
  }) =>
      _addDebitOrCredit(
        customerId: customerId,
        type: DebtEntryType.manualDebt,
        direction: 1,
        amountBaseMinor: amountBaseMinor,
        dueAt: dueAt,
        note: note,
        at: at,
      );

  /// What an existing customer owed ([customerOwes]) or was owed when the
  /// shop started using the ledger.
  Future<DebtEntry> addOpeningBalance({
    required int customerId,
    required int amountBaseMinor,
    bool customerOwes = true,
    DateTime? dueAt,
    String? note,
    DateTime? at,
  }) =>
      _addDebitOrCredit(
        customerId: customerId,
        type: DebtEntryType.openingBalance,
        direction: customerOwes ? 1 : -1,
        amountBaseMinor: amountBaseMinor,
        dueAt: dueAt,
        note: note,
        at: at,
      );

  Future<DebtEntry> _addDebitOrCredit({
    required int customerId,
    required DebtEntryType type,
    required int direction,
    required int amountBaseMinor,
    DateTime? dueAt,
    String? note,
    DateTime? at,
    Future<void> Function(Transaction txn, int entryId)? alsoInTransaction,
  }) async {
    await guard?.ensureCanRecordDebt();
    final now = ShopClock.now();
    final date = at ?? now;
    final id = await _db.transaction((txn) async {
      final entryId = await _insert(
        txn,
        customerId: customerId,
        type: type,
        direction: direction,
        amountBaseMinor: amountBaseMinor,
        // Only a debit can be late.
        dueAt: direction > 0
            ? dueAt ?? nextDueAfter(date, await _dueDays(txn, customerId))
            : null,
        note: note,
        createdAt: date,
        recordedAt: now,
      );
      if (alsoInTransaction == null) {
        await _saidAdded(txn, entryId, customerId, type, direction,
            amountBaseMinor, note: note);
      }
      await alsoInTransaction?.call(txn, entryId);
      return entryId;
    });
    return (await entryById(id))!;
  }

  /// A manual correction of the balance: [increasesDebt] true = the customer
  /// owes more. The [reason] is required, and the correction is written to
  /// the audit log in the same transaction. (The screen asks for the PIN
  /// first.)
  Future<DebtEntry> addAdjustment({
    required int customerId,
    required int amountBaseMinor,
    required bool increasesDebt,
    required String reason,
    DateTime? at,
  }) async {
    final why = reason.trim();
    if (why.isEmpty) {
      throw ArgumentError.value(reason, 'reason', 'a reason is required');
    }
    return _addDebitOrCredit(
      customerId: customerId,
      type: DebtEntryType.adjustment,
      direction: increasesDebt ? 1 : -1,
      amountBaseMinor: amountBaseMinor,
      note: why,
      at: at,
      alsoInTransaction: (txn, entryId) async {
        await AuditRepository(txn).log(
          AuditAction.debtAdjustment,
          entityType: 'debt_entry',
          entityId: entryId,
          details: {
            'customer': await _customerName(txn, customerId),
            'amount': increasesDebt ? amountBaseMinor : -amountBaseMinor,
            'reason': why,
          },
        );
      },
    );
  }

  /// A debt without an invoice, an opening balance: a line in the log.
  static Future<void> _saidAdded(
    Transaction txn,
    int entryId,
    int customerId,
    DebtEntryType type,
    int direction,
    int amountBaseMinor, {
    String? note,
  }) async =>
      AuditRepository(txn).log(
        AuditAction.debtAdd,
        entityType: 'debt_entry',
        entityId: entryId,
        customerId: customerId,
        details: {
          'customer': await _customerName(txn, customerId),
          'entry': type.db,
          'amount': direction * amountBaseMinor,
          'note': _blankToNull(note),
        },
      );

  static Future<String?> _customerName(
    DatabaseExecutor db,
    int customerId,
  ) async {
    final rows = await db.query(
      'customers',
      columns: ['name'],
      where: 'id = ?',
      whereArgs: [customerId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['name'] as String?;
  }

  /// One row of the bulk "opening balances" screen: finds the customer —
  /// the one picked, or the one the typed name (and phone) already belongs
  /// to — or creates them, and records the opening balance. One
  /// transaction: no customer is left behind without the balance that was
  /// typed for them.
  Future<OpeningBalanceResult> addOpeningBalanceFor(
    OpeningBalanceDraft draft,
  ) async {
    final name = draft.name.trim();
    if (draft.customerId == null && name.isEmpty) {
      throw ArgumentError.value(draft.name, 'name', 'a name is required');
    }
    await guard?.ensureCanRecordDebt();
    final now = ShopClock.now();
    final date = draft.date ?? now;
    final (entryId, customerId, customerName, created) =
        await _db.transaction((txn) async {
      final customers = CustomerRepository(txn);
      var created = false;
      Customer? customer;
      if (draft.customerId != null) {
        customer = await customers.getById(draft.customerId!);
        if (customer == null) {
          throw ArgumentError.value(
              draft.customerId, 'customerId', 'no such customer');
        }
      } else {
        customer = await customers.findByNameAndPhone(name, phone: draft.phone);
        if (customer == null) {
          final id = await customers
              .insert(Customer(name: name, phone: _blankToNull(draft.phone)));
          customer = (await customers.getById(id))!;
          created = true;
        }
      }
      // An opening balance for someone who was deactivated: they are a
      // customer again.
      if (!customer.isActive) await customers.setActive(customer.id!, true);
      final entryId = await _insert(
        txn,
        customerId: customer.id!,
        type: DebtEntryType.openingBalance,
        direction: draft.customerOwes ? 1 : -1,
        amountBaseMinor: draft.amountBaseMinor,
        dueAt: draft.customerOwes
            ? nextDueAfter(date, await _dueDays(txn, customer.id!))
            : null,
        createdAt: date,
        recordedAt: now,
      );
      await _saidAdded(txn, entryId, customer.id!, DebtEntryType.openingBalance,
          draft.customerOwes ? 1 : -1, draft.amountBaseMinor);
      return (entryId, customer.id!, customer.name, created);
    });
    return OpeningBalanceResult(
      entry: (await entryById(entryId))!,
      customerId: customerId,
      customerName: customerName,
      createdCustomer: created,
    );
  }

  /// Cancels entry [entryId] with a REVERSAL entry — the same amount in the
  /// opposite direction, pointing at it — and writes the [reason] to the
  /// audit log, all in one transaction. The cancelled entry itself is not
  /// touched. (The screen asks for the PIN first.)
  ///
  /// Throws [NotReversibleException] for a reversal or for an entry that was
  /// already reversed, and [ArgumentError] without a reason.
  Future<DebtEntry> reverse(int entryId, {required String reason}) async {
    final why = reason.trim();
    if (why.isEmpty) {
      throw ArgumentError.value(reason, 'reason', 'a reason is required');
    }
    await guard?.ensureCanRecordDebt();
    final now = ShopClock.now();
    final id = await _db.transaction((txn) async {
      final rows = await txn.rawQuery(
        'SELECT t.*, '
        '(SELECT rv.id FROM debt_transactions rv WHERE rv.reverses_id = t.id) '
        'AS reversed_by_id '
        'FROM debt_transactions t WHERE t.id = ?',
        [entryId],
      );
      if (rows.isEmpty) throw NotReversibleException(entryId);
      final entry = DebtEntry.fromMap(rows.first);
      if (!entry.canBeReversed) {
        throw NotReversibleException(
          entryId,
          by: await reversedOn(txn, entryId),
        );
      }
      final refusal = await _clientRefusal(
        txn,
        rows.first['uuid'],
        deciding: true,
      );
      if (refusal != null) throw HubOnlyException(refusal);
      final reversalId = await postReversal(txn, entry, reason: why, at: now);
      // The right to cancel it has done its work (a device of a shop) — on a
      // counter that was given it the main device keeps the entry for it
      // until this reversal has gone up (app 1.4.6: a greeting in between
      // freed the entry, and another device was told yes as well).
      await CorrectionClaims.used(
        txn,
        CorrectionClaims.debt,
        rows.first['uuid'],
      );
      await AuditRepository(txn).log(
        AuditAction.debtReversal,
        entityType: 'debt_entry',
        entityId: entry.id,
        details: {
          'customer': await _customerName(txn, entry.customerId),
          'entry': entry.type.db,
          'amount': entry.signedBaseMinor,
          'receipt_no': entry.receiptNo,
          'invoice_no': entry.invoiceNo,
          'reason': why,
        },
      );
      return reversalId;
    });
    return (await entryById(id))!;
  }

  /// The device on which entry [entryId] was reversed, by the name the shop
  /// gave it; null when it was not reversed or the device is not known (a
  /// shop of one device).
  static Future<String?> reversedOn(DatabaseExecutor db, int entryId) async {
    final rows = await db.rawQuery(
      'SELECT d.name FROM debt_transactions rv '
      'JOIN devices d ON d.device_no = CAST(rv.device_id AS INTEGER) '
      'WHERE rv.reverses_id = ? AND rv.device_id IS NOT NULL LIMIT 1',
      [entryId],
    );
    final name = rows.isEmpty ? null : (rows.first['name'] as String?)?.trim();
    return name == null || name.isEmpty ? null : name;
  }

  /// GIVES BACK WHAT A PAYMENT WAS TOO MUCH (app 1.4.6, the review list's
  /// "Refund"): payment [uuidHex] is reversed, and where only a part of it
  /// was too much the rest is recorded again as a payment of its own — the
  /// ledger is never edited, and the drawer gives out exactly
  /// [amountBaseMinor]. Never more than the customer's credit today.
  /// Returns what was given back; 0 = there is nothing to give back any more
  /// (it was reversed, or the credit has been used).
  static Future<int> refundPayment(
    Transaction txn, {
    required String uuidHex,
    required int amountBaseMinor,
    required String reason,
    String? approvedBy,
  }) async {
    final uuid = SyncSchema.uuidFromText(uuidHex);
    final rows = await txn.rawQuery(
      'SELECT t.*, '
      '(SELECT rv.id FROM debt_transactions rv WHERE rv.reverses_id = t.id) '
      'AS reversed_by_id '
      "FROM debt_transactions t WHERE t.uuid = ? AND t.type = 'PAYMENT'",
      [uuid],
    );
    if (rows.isEmpty) return 0;
    final payment = DebtEntry.fromMap(rows.first);
    if (!payment.canBeReversed) return 0;
    final credit = -await _balance(txn, payment.customerId);
    var give = amountBaseMinor;
    if (give > credit) give = credit;
    if (give > payment.amountBaseMinor) give = payment.amountBaseMinor;
    if (give <= 0) return 0;
    if (await CorrectionClaims.busy(txn, uuid)) {
      throw const HubOnlyException(HubOnlyReason.beingCorrected);
    }
    final now = ShopClock.now();
    await postReversal(txn, payment, reason: reason, at: now);
    final rest = payment.amountBaseMinor - give;
    if (rest > 0) {
      final before = await _balance(txn, payment.customerId);
      await _insert(
        txn,
        customerId: payment.customerId,
        type: DebtEntryType.payment,
        direction: -1,
        amountBaseMinor: rest,
        paymentMethod: payment.paymentMethod,
        receiptNo: await _counters.next(txn, CounterRepository.receiptNo),
        balanceBeforeBaseMinor: before,
        note: reason,
        createdAt: now,
        recordedAt: now,
      );
    }
    await AuditRepository(txn).log(
      AuditAction.debtReversal,
      entityType: 'debt_entry',
      entityId: payment.id,
      details: {
        'customer': await _customerName(txn, payment.customerId),
        'entry': payment.type.db,
        'amount': payment.signedBaseMinor,
        'receipt_no': payment.receiptNo,
        'refunded': give,
        'reason': reason,
        'approved_by': approvedBy,
      },
    );
    return give;
  }

  /// What is unpaid TODAY of the sale [invoiceId]; null when it left no debt
  /// that still counts (paid at once, voided), or when its customer was
  /// merged into another one — the debt is settled on that account.
  Future<InvoiceDebt?> invoiceDebt(int invoiceId) async {
    final entry = await saleEntryOf(_db, invoiceId);
    if (entry == null) return null;
    final customer = await _db.query(
      'customers',
      columns: ['uuid'],
      where: 'id = ?',
      whereArgs: [entry.customerId],
      limit: 1,
    );
    if (customer.isEmpty) return null;
    final own = SyncSchema.uuidText(customer.first['uuid']);
    if (await CustomerMergeRepository.keptOf(_db, own) != own) return null;
    final balance = await _balance(_db, entry.customerId);
    if (balance <= 0) {
      return InvoiceDebt(
        debtBaseMinor: entry.amountBaseMinor,
        leftBaseMinor: 0,
      );
    }
    final debits = await debitsIn(_db, entry.customerId);
    var total = 0;
    for (final debit in debits) {
      total += debit.amountBaseMinor;
    }
    var left = 0;
    for (final open
        in fifoUnpaid(debits, total > balance ? total - balance : 0)) {
      if (open.debit.entryId == entry.id) left = open.unpaidBaseMinor;
    }
    return InvoiceDebt(
      debtBaseMinor: entry.amountBaseMinor,
      leftBaseMinor: left,
    );
  }

  /// AN ENTRY IS CANCELLED ONCE, IN A SHOP WITH SEVERAL DEVICES TOO (app
  /// 1.4.2, `CorrectionClaims`).
  /// - A CLIENT takes back an entry the Hub has not seen freely, offline
  ///   too: it is this device's alone. One the Hub already has it takes
  ///   back only with the Hub's yes — asked for over the open connection
  ///   just before ([needsClaim]; the screen does that) — so that two
  ///   devices never cancel the same entry: without it,
  ///   [HubOnlyReason.needsHub]. A screen that asks BEFORE it has the yes
  ///   (not [deciding]) is only told whether the Hub can be asked at all.
  /// - THE HUB does not take back an entry a device is cancelling right
  ///   now ([HubOnlyReason.beingCorrected]).
  /// Null = allowed (always, on a device on its own).
  static Future<HubOnlyReason?> _clientRefusal(
    DatabaseExecutor db,
    Object? entryUuid, {
    bool deciding = false,
  }) async {
    final sync = SyncRepository(db);
    final role = await sync.role();
    if (role == DeviceRole.standalone) return null;
    if (role == DeviceRole.hub) {
      return await CorrectionClaims.busy(db, entryUuid)
          ? HubOnlyReason.beingCorrected
          : null;
    }
    if (await SyncOutbox.isPrivate(db, 'debt_transactions', entryUuid)) {
      return null;
    }
    if (deciding) {
      return await CorrectionClaims.holds(db, CorrectionClaims.debt, entryUuid)
          ? null
          : HubOnlyReason.needsHub;
    }
    return await sync.hubReachable() ? null : HubOnlyReason.needsHub;
  }

  /// The uuid (text) of customer [customerId]: what one device calls the
  /// customer when it asks another; null = no such customer.
  Future<String?> customerUuid(int customerId) async {
    final rows = await _db.query(
      'customers',
      columns: ['uuid'],
      where: 'id = ?',
      whereArgs: [customerId],
    );
    final uuid = rows.firstOrNull?['uuid'];
    return uuid == null ? null : SyncSchema.uuidText(uuid);
  }

  /// CLIENT: the uuid (text) of entry [entryId] when cancelling it needs
  /// the Hub's yes first — the Hub already has it; null when it does not
  /// (this device's own unsent entry, a device that is not a client).
  Future<String?> needsClaim(int entryId) async {
    if (await SyncRepository(_db).role() != DeviceRole.client) return null;
    final rows = await _db.query(
      'debt_transactions',
      columns: ['uuid'],
      where: 'id = ?',
      whereArgs: [entryId],
    );
    if (rows.isEmpty) return null;
    final uuid = rows.first['uuid'];
    if (await SyncOutbox.isPrivate(_db, 'debt_transactions', uuid)) return null;
    return SyncSchema.uuidText(uuid);
  }

  /// Why this device does not reverse entry [entryId] — for a screen, before
  /// it asks for a reason and the PIN; null = it does (always null on a
  /// device that is not a client, and for an entry that is not there).
  Future<HubOnlyReason?> clientRefusal(int entryId) async {
    final rows = await _db.query(
      'debt_transactions',
      columns: ['uuid'],
      where: 'id = ?',
      whereArgs: [entryId],
    );
    if (rows.isEmpty) return null;
    return _clientRefusal(_db, rows.first['uuid']);
  }

  /// Writes the REVERSAL of [entry] — the same amount the other way,
  /// pointing at it — and returns its id. The row only: the caller owns the
  /// transaction, has checked that [entry] is still effective, and writes
  /// the audit line that says why ([reverse] here; voiding an invoice in
  /// `InvoiceCorrectionRepository`).
  static Future<int> postReversal(
    DatabaseExecutor txn,
    DebtEntry entry, {
    required String reason,
    required DateTime at,
  }) =>
      _insert(
        txn,
        customerId: entry.customerId,
        type: DebtEntryType.reversal,
        direction: -entry.direction,
        amountBaseMinor: entry.amountBaseMinor,
        origAmountMinor: entry.origAmountMinor,
        origCurrencyCode: entry.origCurrencyCode,
        origRate: entry.origRate,
        reversesId: entry.id,
        note: reason,
        createdAt: at,
        recordedAt: at,
      );

  /// Writes an ADJUSTMENT entry of [amountBaseMinor] on [customerId] —
  /// [increasesDebt] true = the customer owes more — and returns its id.
  /// The row only: the caller owns the transaction and writes the audit
  /// line that says why (merging two customers moves a balance with a pair
  /// of these — `CustomerMergeRepository`; ledger rows are never pointed at
  /// another customer). A debit is due on [dueAt], else after the
  /// customer's default number of days.
  static Future<int> postAdjustment(
    DatabaseExecutor txn, {
    required int customerId,
    required int amountBaseMinor,
    required bool increasesDebt,
    required String note,
    required DateTime at,
    DateTime? dueAt,
    bool forMerge = false,
  }) async =>
      _insert(
        txn,
        customerId: customerId,
        type: DebtEntryType.adjustment,
        direction: increasesDebt ? 1 : -1,
        amountBaseMinor: amountBaseMinor,
        dueAt: increasesDebt
            ? dueAt ?? nextDueAfter(at, await _dueDays(txn, customerId))
            : null,
        note: note,
        createdAt: at,
        recordedAt: at,
        // (The merge's own entries are the settling.)
        settleMerged: !forMerge,
      );

  /// The DEBT entry the sale of [invoiceId] left on its customer's account,
  /// while it still counts; null when the sale left none, or when that
  /// entry was already cancelled by a reversal.
  static Future<DebtEntry?> saleEntryOf(
    DatabaseExecutor db,
    int invoiceId,
  ) async {
    final rows = await db.rawQuery(
      "SELECT t.* FROM debt_transactions t WHERE t.invoice_id = ? "
      "AND t.type = 'DEBT' AND ${_notReversed('t')} "
      'ORDER BY t.id ASC LIMIT 1',
      [invoiceId],
    );
    return rows.isEmpty ? null : DebtEntry.fromMap(rows.first);
  }

  /// What [customerId] owes (positive) or is owed, read on [db] — for a
  /// caller that is inside its own transaction.
  static Future<int> balanceIn(DatabaseExecutor db, int customerId) =>
      _balance(db, customerId);

  /// Writes the RETURN entry of a return document: the part of its refund
  /// that stays on the customer's account — a credit of [amountBaseMinor],
  /// linked to the document and to the invoice it returns from. The row
  /// only; the caller owns the transaction and the audit line.
  static Future<int> postReturn(
    DatabaseExecutor txn, {
    required int customerId,
    required int amountBaseMinor,
    int? origAmountMinor,
    String? origCurrencyCode,
    RateFraction? origRate,
    required int invoiceId,
    required int invoiceNo,
    required int returnId,
    required int returnNo,
    String? note,
    required DateTime at,
  }) =>
      _insert(
        txn,
        customerId: customerId,
        type: DebtEntryType.saleReturn,
        direction: -1,
        amountBaseMinor: amountBaseMinor,
        origAmountMinor: origAmountMinor,
        origCurrencyCode: origCurrencyCode,
        origRate: origRate,
        invoiceId: invoiceId,
        invoiceNo: invoiceNo,
        returnId: returnId,
        returnNo: returnNo,
        note: note,
        createdAt: at,
        recordedAt: at,
      );

  // ---- Sales -------------------------------------------------------------

  /// Works out what [payment] means for the account of the customer on
  /// [draft]: validates it, reads the balance, converts the unpaid part to
  /// the base currency and checks the credit limit. Writes nothing.
  ///
  /// Returns null when the sale has no customer (and so no account): it
  /// must then be paid in full.
  ///
  /// Throws [InvalidSalePaymentException], [DebtCustomerRequiredException]
  /// and [CreditLimitExceededException] — inside the invoice transaction,
  /// which rolls the whole sale back.
  static Future<SaleLedgerPlan?> planSale(
    Transaction txn, {
    required Invoice draft,
    required SalePayment payment,
  }) async {
    final total = draft.totalMinor;
    if (payment.paidMinor < 0 || payment.paidMinor > total) {
      throw InvalidSalePaymentException(
          'paid ${payment.paidMinor} of a total of $total');
    }
    final charged = total - payment.paidMinor;
    if (payment.creditUsedMinor < 0 || payment.creditUsedMinor > charged) {
      throw InvalidSalePaymentException(
          'credit used ${payment.creditUsedMinor} of $charged charged');
    }
    final customerId = draft.customerId;
    if (customerId == null) {
      if (charged > 0) throw const DebtCustomerRequiredException();
      return null;
    }
    final customers = await txn.query(
      'customers',
      columns: ['name', 'credit_limit_base_minor'],
      where: 'id = ?',
      whereArgs: [customerId],
      limit: 1,
    );
    if (customers.isEmpty) {
      if (charged > 0) throw const DebtCustomerRequiredException();
      return null;
    }
    final limit = customers.first['credit_limit_base_minor'] as int?;
    final prev = await _balance(txn, customerId);

    var debtBase = 0;
    int? origAmount;
    if (charged > 0) {
      if (draft.currencyCode == draft.baseCurrencyCode) {
        debtBase = charged;
      } else {
        final decimals = {
          for (final row in await txn.query(
            'currencies',
            columns: ['code', 'decimal_places'],
            where: 'code IN (?, ?)',
            whereArgs: [draft.currencyCode, draft.baseCurrencyCode],
          ))
            row['code'] as String: row['decimal_places'] as int,
        };
        debtBase = toBaseMinor(
          amountMinor: charged,
          fromDecimals: decimals[draft.currencyCode] ?? 0,
          fromRate: draft.rate,
          baseDecimals: decimals[draft.baseCurrencyCode] ?? 0,
        );
        origAmount = charged;
      }
    }

    // The limit only stops NEW debt: a customer already over it can still
    // buy for cash.
    final over = limit != null && debtBase > 0 && prev + debtBase > limit;
    if (over && !payment.overrideCreditLimit) {
      throw CreditLimitExceededException(
        balanceBaseMinor: prev,
        newBalanceBaseMinor: prev + debtBase,
        limitBaseMinor: limit,
      );
    }
    // SEVERAL DEVICES (app 1.4.1, "require manager approval"): on a client
    // that is out of touch, [prev] is only what THIS device knows. With the
    // shop's strict rule, new debt of a customer who has a limit then needs
    // the same override — whatever the numbers here say. Asked only for
    // such a sale: a cash sale and a customer without a limit never read
    // any of it.
    var offlineRule = false;
    if (limit != null && debtBase > 0) {
      final offline = await creditOfflineOf(txn);
      if (offline.approvalNeeded) {
        if (!payment.overrideCreditLimit) {
          throw CreditOfflineApprovalException(lastSyncAt: offline.lastSyncAt);
        }
        offlineRule = true;
      }
    }
    return SaleLedgerPlan(
      customerId: customerId,
      customerName: customers.first['name'] as String,
      prevBalanceBaseMinor: prev,
      debtBaseMinor: debtBase,
      origAmountMinor: debtBase > 0 ? origAmount : null,
      dueAt: debtBase > 0
          ? payment.dueAt ??
              nextDueAfter(draft.createdAt, await _dueDays(txn, customerId))
          : null,
      limitBaseMinor: limit,
      overLimit: over,
      offlineRule: offlineRule,
    );
  }

  /// How far this device is from the shop's books right now
  /// ([CreditOffline]): [CreditOffline.none] on a device that is not a
  /// client and on a client that is connected to the main device.
  ///
  /// "Out of touch" for the strict rule = not connected right now AND the
  /// last sync (`SyncStore.lastSyncAt`) is older than
  /// `SettingsKeys.creditOfflineStaleMinutes` — or unknown.
  static Future<CreditOffline> creditOfflineOf(
    DatabaseExecutor db, {
    DateTime? now,
  }) async {
    final sync = SyncRepository(db);
    if (await sync.role() != DeviceRole.client) return CreditOffline.none;
    final at = now ?? DateTime.now();
    if (await sync.hubReachable(now: at)) return CreditOffline.none;
    final last = await SyncStore(db).readInt(SyncStore.lastSyncAt);
    final strict = await SettingsRepository(db).getString(
          SettingsKeys.creditOfflineRule,
        ) ==
        SettingsKeys.creditOfflineStrict;
    final age = at.toUtc().millisecondsSinceEpoch - last;
    final stale = last <= 0 ||
        age > SettingsKeys.creditOfflineStaleMinutes * 60 * 1000;
    return CreditOffline(
      offline: true,
      lastSyncAt: last > 0
          ? DateTime.fromMillisecondsSinceEpoch(last, isUtc: true)
          : null,
      approvalNeeded: strict && stale,
    );
  }

  /// [creditOfflineOf] for this device — what the payment sheet shows.
  Future<CreditOffline> creditOffline({DateTime? now}) =>
      creditOfflineOf(_db, now: now);

  /// Posts what [plan] decided, once the invoice has its id and number: the
  /// DEBT entry, and the audit line of a credit-limit override.
  static Future<void> postSale(
    Transaction txn, {
    required SaleLedgerPlan plan,
    required Invoice draft,
    required int invoiceId,
    required int invoiceNo,
  }) async {
    if (plan.debtBaseMinor <= 0) return;
    final entryId = await _insert(
      txn,
      customerId: plan.customerId,
      type: DebtEntryType.debt,
      direction: 1,
      amountBaseMinor: plan.debtBaseMinor,
      origAmountMinor: plan.origAmountMinor,
      origCurrencyCode:
          plan.origAmountMinor == null ? null : draft.currencyCode,
      origRate: plan.origAmountMinor == null ? null : draft.rate,
      dueAt: plan.dueAt,
      invoiceId: invoiceId,
      invoiceNo: invoiceNo,
      createdAt: draft.createdAt,
      recordedAt: ShopClock.now(),
    );
    if (plan.overLimit || plan.offlineRule) {
      await AuditRepository(txn).log(
        AuditAction.creditLimitOverride,
        entityType: 'debt_entry',
        entityId: entryId,
        details: {
          'customer': plan.customerName,
          'invoice_no': invoiceNo,
          'balance': plan.prevBalanceBaseMinor,
          'new_balance': plan.newBalanceBaseMinor,
          'limit': plan.limitBaseMinor,
          // The approval was asked for because this device was out of
          // touch (the shop's "require manager approval"), over the limit
          // it knows or not. (The log drops what is null.)
          'offline': plan.offlineRule ? 1 : null,
        },
      );
    }
  }

  // ---- Reading one account -----------------------------------------------

  static const String _entrySelect =
      'SELECT t.*, r.id AS reversed_by_id, o.type AS rv_type, '
      'o.receipt_no AS rv_receipt_no, o.invoice_no AS rv_invoice_no '
      'FROM debt_transactions t '
      'LEFT JOIN debt_transactions r ON r.reverses_id = t.id '
      'LEFT JOIN debt_transactions o ON o.id = t.reverses_id ';

  /// [_entrySelect] with the name of whoever recorded each entry (app
  /// 1.4.5, `RowAuthor`): what a list in a shop with users reads.
  static final String _entrySelectNamed =
      'SELECT t.*, r.id AS reversed_by_id, o.type AS rv_type, '
      'o.receipt_no AS rv_receipt_no, o.invoice_no AS rv_invoice_no'
      '${RowAuthor.select('t.created_by_user_id')} '
      'FROM debt_transactions t '
      'LEFT JOIN debt_transactions r ON r.reverses_id = t.id '
      'LEFT JOIN debt_transactions o ON o.id = t.reverses_id ';

  Future<DebtEntry?> entryById(int id, {bool names = false}) async {
    final rows = await _db.rawQuery(
      '${names ? _entrySelectNamed : _entrySelect}WHERE t.id = ?',
      [id],
    );
    return rows.isEmpty ? null : DebtEntry.fromMap(rows.first);
  }

  /// WHETHER ENTRY [id] IS ONE [who] COVERS (app 1.4.5): what stands in
  /// front of opening a single receipt for a user who sees only the
  /// payments they took themselves, or only this device's. An entry that
  /// is not there at all is not refused here.
  Future<bool> entryCovered(int id, ListFilter who) async {
    if (who.isNone) return true;
    final rows = await _db.rawQuery(
      'SELECT 1 FROM debt_transactions t WHERE t.id = ?${who.ledger('t')} '
      'LIMIT 1',
      [id],
    );
    if (rows.isNotEmpty) return true;
    final there = await _db.rawQuery(
      'SELECT 1 FROM debt_transactions WHERE id = ? LIMIT 1',
      [id],
    );
    return there.isEmpty;
  }

  /// One entry with the balance right after it — for following the link
  /// between an entry and its reversal.
  Future<LedgerLine?> lineById(int id, {bool names = false}) async {
    final entry = await entryById(id, names: names);
    if (entry == null) return null;
    final at = _ms(entry.createdAt);
    final rows = await _db.rawQuery(
      'SELECT COALESCE(SUM(amount_base_minor * direction), 0) AS balance '
      'FROM debt_transactions WHERE customer_id = ? '
      'AND (created_at < ? OR (created_at = ? AND id <= ?))',
      [entry.customerId, at, at, entry.id],
    );
    return LedgerLine(
      entry: entry,
      balanceAfterBaseMinor: (rows.first['balance'] as int?) ?? 0,
    );
  }

  /// The payment with receipt number [receiptNo], or null.
  Future<DebtEntry?> entryByReceiptNo(int receiptNo) async {
    final rows = await _db
        .rawQuery('${_entrySelect}WHERE t.receipt_no = ?', [receiptNo]);
    return rows.isEmpty ? null : DebtEntry.fromMap(rows.first);
  }

  /// The ledger of [customerId], NEWEST FIRST, each entry with the balance
  /// right after it. [from] inclusive, [to] exclusive.
  ///
  /// The running balance is the true balance of the account — it counts
  /// every entry, whatever the caller then chooses to show. Pass [limit] to
  /// read only the newest rows; the balances are still right, because they
  /// are counted back from the balance at the end of the range.
  ///
  /// [who] (app 1.4.5): only the entries one device and / or one user
  /// RECORDED — the scope of whoever is signed in and what the filter bar
  /// chose (`ListFilter`; nothing = the query as it always was). THE
  /// BALANCE BESIDE EACH ENTRY STAYS THE ACCOUNT'S TRUE BALANCE: it counts
  /// the entries that are not listed too ([_balancesAfter]). [names]: each
  /// entry also says who recorded it (a shop with users).
  Future<List<LedgerLine>> ledger(
    int customerId, {
    DateTime? from,
    DateTime? to,
    int? limit,
    ListFilter who = ListFilter.none,
    bool names = false,
  }) async {
    final rows = await _db.rawQuery(
      '${names ? _entrySelectNamed : _entrySelect}WHERE t.customer_id = ?'
      '${from == null ? '' : ' AND t.created_at >= ?'}'
      '${to == null ? '' : ' AND t.created_at < ?'}${who.ledger('t')} '
      'ORDER BY t.created_at DESC, t.id DESC'
      '${limit == null ? '' : ' LIMIT ?'}',
      [
        customerId,
        if (from != null) _ms(from),
        if (to != null) _ms(to),
        ?limit,
      ],
    );
    if (!who.isNone) {
      final after = await _balancesAfter(customerId, rows, to: to);
      return [
        for (final row in rows)
          LedgerLine(
            entry: DebtEntry.fromMap(row),
            balanceAfterBaseMinor: after[row['id']] ?? 0,
          ),
      ];
    }
    var running = await _balance(_db, customerId, before: to);
    final lines = <LedgerLine>[];
    for (final row in rows) {
      final entry = DebtEntry.fromMap(row);
      lines.add(LedgerLine(entry: entry, balanceAfterBaseMinor: running));
      running -= entry.signedBaseMinor;
    }
    return lines;
  }

  /// THE SHOP'S PAYMENTS (app 1.4.6), of every customer: the payments of
  /// the period [from] (inclusive) – [to] (exclusive), newest first, each
  /// with its customer's name — and how many there are and what they come
  /// to. A reversed payment is listed (struck through) and not counted.
  /// Read along `idx_debt_created`.
  Future<ShopPayments> payments({
    DateTime? from,
    DateTime? to,
    required int limit,
    ListFilter who = ListFilter.none,
    bool names = false,
  }) async {
    final where = "t.type = 'PAYMENT'"
        '${from == null ? '' : ' AND t.created_at >= ?'}'
        '${to == null ? '' : ' AND t.created_at < ?'}${who.ledger('t')}';
    final args = [if (from != null) _ms(from), if (to != null) _ms(to)];
    final rows = await _db.rawQuery(
      'SELECT t.*, r.id AS reversed_by_id, c.name AS customer_name'
      '${names ? RowAuthor.select('t.created_by_user_id') : ''} '
      'FROM debt_transactions t '
      'LEFT JOIN debt_transactions r ON r.reverses_id = t.id '
      'LEFT JOIN customers c ON c.id = t.customer_id '
      'WHERE $where ORDER BY t.created_at DESC, t.id DESC LIMIT ?',
      [...args, limit + 1],
    );
    final total = await _db.rawQuery(
      'SELECT COUNT(*) AS n, COALESCE(SUM(t.amount_base_minor), 0) AS total '
      'FROM debt_transactions t WHERE $where AND ${_notReversed('t')}',
      args,
    );
    return ShopPayments(
      rows: [
        for (final row in rows.take(limit))
          ShopPayment(
            entry: DebtEntry.fromMap(row),
            customerName: (row['customer_name'] as String?) ?? '',
          ),
      ],
      hasMore: rows.length > limit,
      count: total.first['n']! as int,
      totalBaseMinor: total.first['total']! as int,
    );
  }

  /// THE ACCOUNT'S BALANCE RIGHT AFTER EACH OF [rows] — entries of
  /// [customerId], newest first, that are only A PART of the account (a
  /// list narrowed to one device or one user): counted back from the
  /// balance at the end of the range over EVERY entry down to the oldest
  /// one listed. One light pass (an id and a signed amount per entry,
  /// along `idx_debt_customer`) — never a sum per row.
  Future<Map<Object?, int>> _balancesAfter(
    int customerId,
    List<Map<String, Object?>> rows, {
    DateTime? to,
  }) async {
    if (rows.isEmpty) return const {};
    final oldestAt = rows.last['created_at']! as int;
    final oldestId = rows.last['id']! as int;
    final all = await _db.rawQuery(
      'SELECT id, amount_base_minor * direction AS signed '
      'FROM debt_transactions WHERE customer_id = ? '
      'AND (created_at > ? OR (created_at = ? AND id >= ?))'
      '${to == null ? '' : ' AND created_at < ?'} '
      'ORDER BY created_at DESC, id DESC',
      [customerId, oldestAt, oldestAt, oldestId, if (to != null) _ms(to)],
    );
    final listed = {for (final row in rows) row['id']};
    final after = <Object?, int>{};
    var running = await _balance(_db, customerId, before: to);
    for (final row in all) {
      if (listed.contains(row['id'])) after[row['id']] = running;
      running -= (row['signed'] as int?) ?? 0;
    }
    return after;
  }

  /// The account statement of [customerId] for a range: the balance brought
  /// forward, every entry OLDEST FIRST with its running balance, and (on the
  /// result) the totals and the closing balance.
  Future<AccountStatement> statement(
    int customerId, {
    DateTime? from,
    DateTime? to,
  }) async {
    final opening =
        from == null ? 0 : await _balance(_db, customerId, before: from);
    final rows = await _db.rawQuery(
      '${_entrySelect}WHERE t.customer_id = ?'
      '${from == null ? '' : ' AND t.created_at >= ?'}'
      '${to == null ? '' : ' AND t.created_at < ?'} '
      'ORDER BY t.created_at ASC, t.id ASC',
      [customerId, if (from != null) _ms(from), if (to != null) _ms(to)],
    );
    var running = opening;
    final lines = <LedgerLine>[];
    for (final row in rows) {
      final entry = DebtEntry.fromMap(row);
      running += entry.signedBaseMinor;
      lines.add(LedgerLine(entry: entry, balanceAfterBaseMinor: running));
    }
    return AccountStatement(
      from: from,
      to: to,
      openingBalanceBaseMinor: opening,
      lines: lines,
    );
  }

  /// Where the account of [customerId] stands at [now]: balance, last
  /// payment, and the FIFO view of what is unpaid (oldest unpaid debt,
  /// overdue amount, aging).
  Future<AccountSummary> accountSummary(
    int customerId, {
    required DateTime now,
  }) async {
    final balance = await _balance(_db, customerId);
    final last = await _db.rawQuery(
      'SELECT MAX(t.created_at) AS at FROM debt_transactions t '
      "WHERE t.customer_id = ? AND t.type = 'PAYMENT' "
      'AND ${_notReversed('t')}',
      [customerId],
    );
    final lastAt = last.first['at'] as int?;
    final lastPaymentAt = lastAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(lastAt, isUtc: true);
    if (balance <= 0) {
      return AccountSummary(
        balanceBaseMinor: balance,
        lastPaymentAt: lastPaymentAt,
      );
    }
    return summarizeAccount(
      balanceBaseMinor: balance,
      lastPaymentAt: lastPaymentAt,
      now: now,
      debits: await debitsIn(_db, customerId),
    );
  }

  /// THE ORDER DEBTS ARE PAID OFF IN (FIFO) IS THE SAME ON EVERY DEVICE
  /// (app 1.4.3): by date, and two entries of one moment by the device
  /// that made them, then by when each was written down there, then by
  /// their uuid. (The row id, which decided before, is each device's own:
  /// two devices would age the same account differently.)
  static String _fifoOrder(String t) => '$t.created_at ASC, '
      '(${DeviceScope.ledgerOriginSql(t)}) ASC, $t.recorded_at ASC, '
      '$t.uuid ASC';

  /// The debits of [customerId] that still count, in FIFO order — read on
  /// [db] (a caller inside its own transaction too).
  static Future<List<FifoDebit>> debitsIn(
    DatabaseExecutor db,
    int customerId,
  ) async {
    final rows = await db.rawQuery(
      'SELECT t.id, t.amount_base_minor, t.created_at, t.due_at '
      'FROM debt_transactions t '
      "WHERE t.customer_id = ? AND t.direction = 1 AND t.type != 'REVERSAL' "
      'AND ${_notReversed('t')} '
      'ORDER BY ${_fifoOrder('t')}',
      [customerId],
    );
    return [
      for (final row in rows)
        FifoDebit(
          entryId: row['id'] as int?,
          amountBaseMinor: row['amount_base_minor'] as int,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            row['created_at'] as int,
            isUtc: true,
          ),
          dueAt: row['due_at'] == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(
                  row['due_at'] as int,
                  isUtc: true,
                ),
        ),
    ];
  }

  // ---- All accounts ------------------------------------------------------

  /// Every customer with a non-zero balance, in ONE pass over the covering
  /// `idx_debt_fifo`, grouped by customer: the balance, the date of the last
  /// payment, and the customer's effective debits packed into one string
  /// (`created_at id amount due_at`, comma separated) for the FIFO
  /// allocation — which is inherently sequential, and which Dart then does
  /// with the same [fifoUnpaid] the single-account view uses.
  ///
  /// Why packed, and why not SQL all the way: the running sum FIFO needs is
  /// a window function (sqlite 3.25, Android 11 — too new), and the two ways
  /// around it were measured on 200,000 entries: a correlated sum per debit
  /// (2.3 s) and a recursive walk over the unpaid debits (0.6 s, one b-tree
  /// seek per step). This pass only ever reads the index forward (0.2 s),
  /// and hands over one row per customer instead of one per debit.
  ///
  /// "Effective": a cancelled entry and the reversal that cancelled it take
  /// no part in the allocation (the balance is unaffected either way — the
  /// pair nets to zero).
  ///
  /// Returned as text so a test can EXPLAIN exactly what runs.
  static const String accountsQuery =
      'SELECT c.id, c.name, c.name_norm, c.phone, c.phone_norm, c.is_active, '
      'c.credit_limit_base_minor, b.balance, b.last_payment_at, b.debits '
      'FROM (SELECT t.customer_id, '
      '  SUM(t.amount_base_minor * t.direction) AS balance, '
      "  MAX(CASE WHEN t.type = 'PAYMENT' AND NOT EXISTS ("
      '    SELECT 1 FROM debt_transactions rv WHERE rv.reverses_id = t.id) '
      '    THEN t.created_at END) AS last_payment_at, '
      "  group_concat(CASE WHEN t.direction = 1 AND t.type != 'REVERSAL' "
      '    AND NOT EXISTS ('
      '    SELECT 1 FROM debt_transactions rv WHERE rv.reverses_id = t.id) '
      "    THEN t.created_at || ' ' || t.id || ' ' || t.amount_base_minor "
      "      || ' ' || COALESCE(t.due_at, '') END) AS debits "
      '  FROM debt_transactions t GROUP BY t.customer_id) b '
      'JOIN customers c ON c.id = b.customer_id '
      'WHERE b.balance != 0';

  /// Unpacks the `debits` column of [accountsQuery] into ledger order.
  ///
  /// A hand-rolled scan rather than `split`: at 100,000 debits the
  /// substrings alone would be most of the work.
  static List<FifoDebit> unpackDebits(String? packed) =>
      unpackKeyed(packed).debits;

  /// [unpackDebits] with what a tie needs: the id of every debit, and the
  /// runs of debits of ONE MOMENT whose order matters (they differ in
  /// amount or due day) — the row id that ordered them here is this
  /// device's own, so [debtors] reads the columns that order them the same
  /// on every device for THOSE rows only. Almost always there is none.
  static PackedDebits unpackKeyed(String? packed) {
    if (packed == null || packed.isEmpty) return PackedDebits.empty;
    final debits = <FifoDebit>[];
    // (created_at, id) of each debit, to check — and if need be restore —
    // ledger order.
    final keys = <int>[];
    var sorted = true;
    final fields = [0, 0, 0, 0];
    var field = 0;
    var digits = 0;
    void flush() {
      final createdAt = fields[0];
      final id = fields[1];
      if (keys.isNotEmpty) {
        final lastAt = keys[keys.length - 2];
        if (createdAt < lastAt || (createdAt == lastAt && id < keys.last)) {
          sorted = false;
        }
      }
      keys
        ..add(createdAt)
        ..add(id);
      debits.add(FifoDebit(
        amountBaseMinor: fields[2],
        createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt, isUtc: true),
        // An empty last field is "no due date".
        dueAt: field == 3 && digits > 0
            ? DateTime.fromMillisecondsSinceEpoch(fields[3], isUtc: true)
            : null,
      ));
      fields.fillRange(0, 4, 0);
      field = 0;
      digits = 0;
    }

    for (var i = 0; i < packed.length; i++) {
      final unit = packed.codeUnitAt(i);
      if (unit == 0x2C) {
        flush(); // ','
      } else if (unit == 0x20) {
        field++; // ' '
        digits = 0;
      } else if (field < 4) {
        fields[field] = fields[field] * 10 + (unit - 0x30);
        digits++;
      }
    }
    flush();
    // group_concat hands the values over in the order the index was read,
    // which already is ledger order — sqlite does not promise that, so it is
    // checked, and put right in the case it ever is not.
    var ordered = debits;
    var ids = [for (var i = 1; i < keys.length; i += 2) keys[i]];
    if (!sorted) {
      final order = [for (var i = 0; i < debits.length; i++) i]
        ..sort((a, b) {
          final byDate = keys[a * 2].compareTo(keys[b * 2]);
          return byDate != 0
              ? byDate
              : keys[a * 2 + 1].compareTo(keys[b * 2 + 1]);
        });
      ordered = [for (final index in order) debits[index]];
      ids = [for (final index in order) keys[index * 2 + 1]];
    }
    // Debits of one moment: a tie only when their order changes anything.
    List<int>? ties;
    for (var start = 0; start < ordered.length;) {
      var end = start + 1;
      var differ = false;
      final first = ordered[start];
      while (end < ordered.length &&
          ordered[end].createdAt == first.createdAt) {
        differ = differ ||
            ordered[end].amountBaseMinor != first.amountBaseMinor ||
            ordered[end].dueAt != first.dueAt;
        end++;
      }
      if (differ) {
        (ties ??= [])
          ..add(start)
          ..add(end);
      }
      start = end;
    }
    return PackedDebits(ordered, ids, ties ?? const []);
  }

  /// Puts the tied runs of [accounts] into the order every device agrees
  /// on ([_fifoOrder]): one read of just those rows.
  static Future<void> _breakTies(
    DatabaseExecutor db,
    List<PackedDebits> accounts,
  ) async {
    final wanted = <int>[
      for (final account in accounts)
        for (var t = 0; t < account.ties.length; t += 2)
          ...account.ids.getRange(account.ties[t], account.ties[t + 1]),
    ];
    if (wanted.isEmpty) return;
    // id → its place among the tied rows, in the shared order.
    final place = <int, int>{};
    final keys = <List<Object?>>[];
    for (var i = 0; i < wanted.length; i += 500) {
      final part = wanted.sublist(
        i,
        i + 500 > wanted.length ? wanted.length : i + 500,
      );
      for (final row in await db.rawQuery(
        'SELECT t.id, (${DeviceScope.ledgerOriginSql('t')}) AS origin, '
        't.recorded_at, t.uuid FROM debt_transactions t '
        'WHERE t.id IN (${List.filled(part.length, '?').join(', ')})',
        part,
      )) {
        keys.add([
          row['id'],
          (row['origin'] as int?) ?? 0,
          (row['recorded_at'] as int?) ?? 0,
          SyncSchema.uuidText(row['uuid']),
        ]);
      }
    }
    keys.sort((a, b) {
      final byDevice = (a[1]! as int).compareTo(b[1]! as int);
      if (byDevice != 0) return byDevice;
      final byWritten = (a[2]! as int).compareTo(b[2]! as int);
      if (byWritten != 0) return byWritten;
      return (a[3]! as String).compareTo(b[3]! as String);
    });
    for (var i = 0; i < keys.length; i++) {
      place[keys[i][0]! as int] = i;
    }
    for (final account in accounts) {
      for (var t = 0; t < account.ties.length; t += 2) {
        final start = account.ties[t];
        final end = account.ties[t + 1];
        final run = [for (var i = start; i < end; i++) i]
          ..sort((a, b) => (place[account.ids[a]] ?? 0)
              .compareTo(place[account.ids[b]] ?? 0));
        final debits = [for (final index in run) account.debits[index]];
        final ids = [for (final index in run) account.ids[index]];
        account.debits.setRange(start, end, debits);
        account.ids.setRange(start, end, ids);
      }
    }
  }

  /// Every customer with a non-zero balance, each with their FIFO aging at
  /// [now] — the data behind the debtors list, the home card and the debt
  /// statistics. One aggregate ([accountsQuery]); the list is then sorted,
  /// filtered and searched in memory by whoever shows it.
  Future<DebtorsSnapshot> debtors({required DateTime now}) async {
    final rows = await _db.rawQuery(accountsQuery);
    if (rows.isEmpty) return DebtorsSnapshot.empty(now);
    DateTime? date(Object? ms) => ms == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(ms as int, isUtc: true);
    // "Today" is worked out once for all of them.
    final clock = AgingClock(now);
    // Only a customer who owes has anything to allocate.
    final packed = <PackedDebits>[
      for (final row in rows)
        (row['balance'] as int) > 0
            ? unpackKeyed(row['debits'] as String?)
            : PackedDebits.empty,
    ];
    await _breakTies(_db, packed);
    var index = 0;
    return DebtorsSnapshot(
      at: now,
      debtors: [
        for (final row in rows)
          Debtor(
            customerId: row['id'] as int,
            name: row['name'] as String,
            nameNorm: row['name_norm'] as String,
            phone: _blankToNull(row['phone'] as String?),
            phoneNorm: row['phone_norm'] as String?,
            isActive: row['is_active'] != 0,
            creditLimitBaseMinor: row['credit_limit_base_minor'] as int?,
            account: summarizeAccount(
              balanceBaseMinor: row['balance'] as int,
              lastPaymentAt: date(row['last_payment_at']),
              now: now,
              clock: clock,
              debits: packed[index++].debits,
            ),
          ),
      ],
    );
  }

  /// Debits and payments dated in a period, cancelled ones left out. A range
  /// read of the covering `idx_debt_created`.
  ///
  /// Returned as text so a test can EXPLAIN exactly what runs.
  static const String periodQuery =
      'SELECT '
      "COALESCE(SUM(CASE WHEN t.direction = 1 AND t.type != 'OPENING_BALANCE' "
      'THEN t.amount_base_minor END), 0) AS new_debt, '
      'COALESCE(SUM(CASE WHEN t.direction = 1 THEN t.amount_base_minor END), 0) '
      'AS debits, '
      "COALESCE(SUM(CASE WHEN t.type = 'PAYMENT' THEN t.amount_base_minor END), 0) "
      'AS collected '
      'FROM debt_transactions t '
      'WHERE t.created_at >= ? AND t.created_at < ? '
      "AND t.type != 'REVERSAL' "
      'AND NOT EXISTS (SELECT 1 FROM debt_transactions rv '
      '  WHERE rv.reverses_id = t.id)';

  /// [periodQuery] for ONE DEVICE's entries (app 1.4.1): the entries that
  /// come from that device (`DeviceScope.ledger`: the number of the entry's
  /// receipt, return or invoice, else its stamp). Null = the whole shop:
  /// [periodQuery] itself, character for character.
  ///
  /// Where an entry comes from is not in `idx_debt_created`: narrowed to
  /// a device the query still reads the period by that index and then looks
  /// each of its entries up in the table — a day or a month of entries,
  /// never the whole ledger.
  static String periodQueryFor(int? deviceNo) =>
      '$periodQuery${DeviceScope.ledger('t', deviceNo)}';

  /// The customers with at least one ledger entry from device [deviceNo]
  /// (`DeviceScope.ledger`) — what narrows the debtors list to "that device's
  /// customers". Their BALANCES are never narrowed: a customer owes the
  /// shop one amount, whichever device each entry was written on.
  ///
  /// One pass over the ledger (no index knows the device): about 70 ms on
  /// 200,000 entries, beside the 120 ms of the debtors snapshot it narrows
  /// (test/data/device_reports_performance_test.dart).
  Future<Set<int>> customersWithEntriesFrom(int deviceNo) async {
    final rows = await _db.rawQuery(
      'SELECT DISTINCT t.customer_id AS id FROM debt_transactions t '
      'WHERE (${DeviceScope.ledgerOriginSql('t')}) = ?',
      [deviceNo],
    );
    return {for (final row in rows) row['id']! as int};
  }

  /// The debt figures for [from]..[to] (inclusive start, exclusive end),
  /// with "now" figures measured at [now].
  ///
  /// [deviceNo] (app 1.4.1) narrows what HAPPENED in the period — new debt,
  /// debits, collected — to the entries that device wrote. What customers
  /// owe (now, and when the period began), the aging and the top debtors
  /// stay the whole shop's: a balance is never split by device.
  Future<DebtStats> stats({
    required DateTime from,
    required DateTime to,
    required DateTime now,
    int? deviceNo,
  }) async {
    final snapshot = await debtors(now: now);
    final period = (await _db.rawQuery(
      periodQueryFor(deviceNo),
      [_ms(from), _ms(to)],
    ))
        .first;
    // What customers owed when the period began: the positive balances of
    // everything dated before it.
    final start = await _db.rawQuery(
      'SELECT COALESCE(SUM(b.balance), 0) AS owed FROM ('
      'SELECT SUM(t.amount_base_minor * t.direction) AS balance '
      'FROM debt_transactions t WHERE t.created_at < ? '
      'GROUP BY t.customer_id) b WHERE b.balance > 0',
      [_ms(from)],
    );
    final top = [
      for (final debtor in snapshot.debtors)
        if (debtor.balanceBaseMinor > 0) debtor,
    ]..sort((a, b) {
        final byAmount = b.balanceBaseMinor.compareTo(a.balanceBaseMinor);
        return byAmount != 0 ? byAmount : a.nameNorm.compareTo(b.nameNorm);
      });
    return DebtStats(
      outstandingBaseMinor: snapshot.totalOutstandingBaseMinor,
      owedAtStartBaseMinor: (start.first['owed'] as int?) ?? 0,
      newDebtBaseMinor: (period['new_debt'] as int?) ?? 0,
      debitsBaseMinor: (period['debits'] as int?) ?? 0,
      collectedBaseMinor: (period['collected'] as int?) ?? 0,
      topDebtors: top.take(topDebtorsLimit).toList(),
      aging: snapshot.aging,
    );
  }

  /// True once the ledger holds anything at all.
  Future<bool> hasEntries() async {
    final rows =
        await _db.rawQuery('SELECT 1 FROM debt_transactions LIMIT 1');
    return rows.isNotEmpty;
  }
}

/// The debits of one customer out of `DebtRepository.accountsQuery`, in
/// ledger order, each with its row id, and the runs of one moment whose
/// order matters ([ties]: start and end of each, one after the other).
class PackedDebits {
  PackedDebits(this.debits, this.ids, this.ties);

  static final PackedDebits empty = PackedDebits(const [], const [], const []);

  final List<FifoDebit> debits;
  final List<int> ids;
  final List<int> ties;
}
