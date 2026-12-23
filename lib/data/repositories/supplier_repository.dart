import 'package:sqflite/sqflite.dart';

import '../../core/format/document_number.dart';
import '../../core/licensing/license_status.dart';
import '../../core/utils/normalize.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/debt.dart';
import '../../domain/models/supplier.dart';
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import 'activity_log.dart';
import 'audit_repository.dart';
import 'counter_repository.dart';
import 'currency_book.dart';
import 'stock_ledger.dart';
import 'stock_repository.dart';
import 'supplier_merge_repository.dart';

/// An entry of a supplier's account that cannot be cancelled by itself: it
/// was cancelled already, is a cancellation, or belongs to a paper (a
/// purchase is voided, not its debt).
class SupplierEntryException implements Exception {
  const SupplierEntryException(this.entryId);

  final int entryId;

  @override
  String toString() => 'SupplierEntryException($entryId)';
}

/// SUPPLIERS AND WHAT THE SHOP OWES THEM (app 2.0.1,
/// docs/inventory-design.md §8.1, §8.4).
///
/// THE RULES OF THE DEBT LEDGER (`DebtRepository`) hold here too: an entry
/// is written once and never changed or removed — the database refuses —,
/// a mistake is cancelled with a REVERSAL, and a balance is never stored:
/// it is `SUM(amount × direction)` every time.
///
/// ONE BALANCE PER CURRENCY. "We owe 1,000 USD and 250,000 SYP": the two are
/// never added up in the books. A payment in another currency than the debt
/// stores both amounts — what was handed over, and how much debt it paid.
///
/// SEVERAL DEVICES. Every entry is a row of its own, so balances converge by
/// themselves. A reversal's id is CALCULATED from the entry it cancels: two
/// devices that cancel the same payment while apart wrote the same row, and
/// nothing has to be put right afterwards — which is why, unlike a
/// customer's payment, nobody has to be asked first.
class SupplierRepository {
  SupplierRepository(this._db, {this.guard});

  final Database _db;

  /// The licence, asked before an entry is written (as `DebtRepository`).
  final LicenseGuard? guard;

  static const _counters = CounterRepository();

  static int _ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

  static String? _blankToNull(String? text) {
    final trimmed = text?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  static String _like(String text) =>
      '%${text.replaceAll('!', '!!').replaceAll('%', '!%').replaceAll('_', '!_')}%';

  static const String _notReversed =
      'NOT EXISTS (SELECT 1 FROM supplier_transactions rv '
      'WHERE rv.reverses_id = t.id)';

  // ---- Suppliers -------------------------------------------------------------

  /// Adds [supplier] (id 0) or saves it; returns its id.
  Future<int> save(Supplier supplier) async {
    final name = supplier.name.trim();
    if (name.isEmpty) throw ArgumentError.value(supplier.name, 'name');
    final phone = _blankToNull(supplier.phone);
    final phoneNorm = phone == null ? '' : normalizePhone(phone);
    final row = {
      'name': name,
      'name_norm': normalizeName(name),
      'phone': phone,
      'phone_norm': phoneNorm.isEmpty ? null : phoneNorm,
      'address': _blankToNull(supplier.address),
      'notes': _blankToNull(supplier.notes),
      'currency_code': supplier.currencyCode,
      'delivery_days': supplier.deliveryDays,
      'is_active': supplier.isActive ? 1 : 0,
    };
    return _db.transaction((txn) async {
      await StockRepository.mayWrite(txn);
      if (await _mergedAway(txn, supplier.id)) row['is_active'] = 0;
      if (supplier.id == 0) {
        final id = await txn.insert('suppliers', row);
        await ActivityLog.supplierSaved(txn, id, null);
        return id;
      }
      final before = await ActivityLog.row(txn, 'suppliers', supplier.id);
      await txn.update(
        'suppliers',
        row,
        where: 'id = ? AND is_cash = 0',
        whereArgs: [supplier.id],
      );
      await ActivityLog.supplierSaved(txn, supplier.id, before);
      return supplier.id;
    });
  }

  /// Merged into another supplier (app 2.0.5): switched on again only by
  /// taking the merge back.
  static Future<bool> _mergedAway(DatabaseExecutor txn, int id) async {
    if (id == 0) return false;
    final rows = await txn.query(
      'suppliers',
      columns: ['uuid'],
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isNotEmpty &&
        await SupplierMergeRepository.isMergedAway(txn, rows.first['uuid']);
  }

  /// A supplier that is never deleted is switched off; the built-in one
  /// stays.
  Future<void> setActive(int id, {required bool active}) =>
      _db.transaction((txn) async {
        await StockRepository.mayWrite(txn);
        if (active && await _mergedAway(txn, id)) return;
        final before = await ActivityLog.row(txn, 'suppliers', id);
        await txn.update(
          'suppliers',
          {'is_active': active ? 1 : 0},
          where: 'id = ? AND is_cash = 0',
          whereArgs: [id],
        );
        if (before != null) {
          await ActivityLog.supplierSaved(txn, id, before);
        }
      });

  Future<Supplier?> byId(int id) async {
    final rows = await _db.query(
      'suppliers',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : Supplier.fromMap(rows.first);
  }

  /// The supplier somebody who types [name] and [phone] most likely means —
  /// the same phone, or the same name and no phone that says otherwise. For
  /// one that was merged into another supplier, that other one.
  Future<Supplier?> twinOf(String name, {String? phone, int? exceptId}) async {
    final nameNorm = normalizeName(name);
    final phoneNorm = normalizePhone(phone ?? '');
    if (nameNorm.isEmpty && phoneNorm.isEmpty) return null;
    final rows = await _db.query(
      'suppliers',
      where: 'is_cash = 0 AND id <> ? '
          "AND ((phone_norm = ? AND ? != '') OR (name_norm = ? AND "
          "(phone_norm IS NULL OR ? = '' OR phone_norm = ?)))",
      whereArgs: [
        exceptId ?? 0,
        phoneNorm,
        phoneNorm,
        nameNorm,
        phoneNorm,
        phoneNorm,
      ],
      orderBy: 'is_active DESC, id',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final own = SyncSchema.uuidText(rows.first['uuid']);
    final kept = await SupplierMergeRepository.keptOf(_db, own);
    if (kept == null || kept == own) return Supplier.fromMap(rows.first);
    final other = await _db.query(
      'suppliers',
      where: 'uuid = ?',
      whereArgs: [SyncSchema.uuidFromText(kept)],
      limit: 1,
    );
    // (The one that is being edited: nobody else.)
    if (other.isEmpty || other.first['id'] == exceptId) return null;
    return Supplier.fromMap(other.first);
  }

  /// The suppliers by name, the built-in one first, each with what is owed.
  Future<List<SupplierAccount>> list({
    String query = '',
    bool withInactive = false,
    bool withCash = true,
    DateTime? now,
  }) async {
    final name = normalizeName(query);
    final phone = normalizePhone(query);
    final rows = await _db.rawQuery(
      'SELECT s.*, (SELECT MAX(p.purchased_at) FROM purchases p '
      'WHERE p.supplier_id = s.id AND p.voided_at IS NULL) AS last_at '
      'FROM suppliers s WHERE 1 '
      '${withInactive ? '' : 'AND s.is_active = 1 '}'
      '${withCash ? '' : 'AND s.is_cash = 0 '}'
      '${query.trim().isEmpty ? '' : "AND (s.name_norm LIKE ? ESCAPE '!' "
          "${phone.isEmpty ? '' : "OR s.phone_norm LIKE ? ESCAPE '!' "}) "}'
      'ORDER BY s.is_cash DESC, s.is_active DESC, s.name_norm, s.id',
      [
        if (query.trim().isNotEmpty) _like(name),
        if (query.trim().isNotEmpty && phone.isNotEmpty) _like(phone),
      ],
    );
    final balances = await _balances();
    final late = <int, Map<String, int>>{};
    final clock = AgingClock(now ?? ShopClock.now());
    for (final open in await _toPay(balances)) {
      if (!open.isOverdue(clock)) continue;
      final of = late[open.supplier.id] ??= {};
      of[open.currencyCode] = (of[open.currencyCode] ?? 0) + open.unpaidMinor;
    }
    return [
      for (final row in rows)
        SupplierAccount(
          supplier: Supplier.fromMap(row),
          balances: _moneyList(balances[row['id']]),
          overdue: _moneyList(late[row['id']]),
          lastPurchaseAt: row['last_at'] is int
              ? DateTime.fromMillisecondsSinceEpoch(
                  row['last_at']! as int,
                  isUtc: true,
                )
              : null,
        ),
    ];
  }

  static List<MoneyOf> _moneyList(Map<String, int>? amounts) => [
        for (final MapEntry(key: code, value: minor)
            in (amounts ?? const <String, int>{}).entries)
          if (minor != 0) MoneyOf(code, minor),
      ];

  // ---- What is owed ------------------------------------------------------------

  /// supplier id → currency → balance (never 0), the currencies in order.
  Future<Map<int, Map<String, int>>> _balances({int? supplierId}) async {
    final out = <int, Map<String, int>>{};
    for (final row in await _db.rawQuery(
      'SELECT supplier_id, currency_code, SUM(amount_minor * direction) AS n '
      'FROM supplier_transactions '
      '${supplierId == null ? '' : 'WHERE supplier_id = ? '}'
      'GROUP BY supplier_id, currency_code HAVING n != 0 '
      'ORDER BY supplier_id, currency_code',
      [?supplierId],
    )) {
      (out[row['supplier_id']! as int] ??= {})[row['currency_code']! as String] =
          row['n']! as int;
    }
    return out;
  }

  /// What the shop owes [supplierId], one line per currency.
  Future<List<MoneyOf>> balancesOf(int supplierId) async =>
      _moneyList((await _balances(supplierId: supplierId))[supplierId]);

  /// What the shop owes all its suppliers, one line per currency — the ones
  /// who owe the shop left out, they pay nobody else's bill.
  Future<List<MoneyOf>> owed() async {
    final total = <String, int>{};
    for (final of in (await _balances()).values) {
      for (final MapEntry(key: code, value: minor) in of.entries) {
        if (minor > 0) total[code] = (total[code] ?? 0) + minor;
      }
    }
    return _moneyList(total);
  }

  /// "TO PAY": every purchase (opening balance, correction) that is not paid
  /// in full yet, the soonest due first — payments pay the OLDEST first, of
  /// one supplier in one currency.
  Future<List<ToPay>> toPay({int? supplierId}) async {
    final open = await _toPay(await _balances(supplierId: supplierId));
    return open
      ..sort((a, b) {
        final due = a.dueAt;
        final other = b.dueAt;
        if (due != null && other != null) {
          final order = due.compareTo(other);
          if (order != 0) return order;
        } else if (due != other) {
          return due == null ? 1 : -1;
        }
        return a.datedAt.compareTo(b.datedAt);
      });
  }

  /// WHAT IS UNPAID ARE THE NEWEST DEBITS that add up to the balance — the
  /// same answer as paying the oldest first from all credits
  /// (`unpaidOf`), read from the new end: a supplier of ten years costs a
  /// handful of rows.
  Future<List<ToPay>> _toPay(Map<int, Map<String, int>> balances) async {
    final out = <ToPay>[];
    for (final MapEntry(key: id, value: of) in balances.entries) {
      final owing = {
        for (final MapEntry(:key, :value) in of.entries)
          if (value > 0) key: value,
      };
      if (owing.isEmpty) continue;
      final supplier = await byId(id);
      if (supplier == null) continue;
      for (final MapEntry(key: code, value: balance) in owing.entries) {
        for (final (:row, :unpaidMinor)
            in await openDebits(_db, id, code, balance)) {
          final entry = SupplierEntry.fromMap(row);
          out.add(
            ToPay(
              supplier: supplier,
              currencyCode: code,
              amountMinor: entry.amountMinor,
              unpaidMinor: unpaidMinor,
              datedAt: entry.datedAt,
              type: entry.type,
              dueAt: entry.dueAt,
              docNo: entry.docNo,
              purchaseId: entry.purchaseId,
            ),
          );
        }
      }
    }
    return out;
  }

  /// The debits of [supplierId] in [code] that make up its [balance] (> 0),
  /// NEWEST first, each with what is unpaid of it.
  static Future<List<({Map<String, Object?> row, int unpaidMinor})>> openDebits(
    DatabaseExecutor db,
    int supplierId,
    String code,
    int balance,
  ) async {
    final out = <({Map<String, Object?> row, int unpaidMinor})>[];
    var left = balance;
    var offset = 0;
    while (left > 0) {
      const page = 50;
      final rows = await db.rawQuery(
        'SELECT t.* FROM supplier_transactions t '
        'WHERE t.supplier_id = ? AND t.currency_code = ? '
        "AND t.direction = 1 AND t.type NOT IN ('REFUND', 'REVERSAL') "
        'AND $_notReversed '
        'ORDER BY t.dated_at DESC, t.uuid DESC LIMIT $page OFFSET ?',
        [supplierId, code, offset],
      );
      for (final row in rows) {
        if (left <= 0) break;
        final amount = row['amount_minor']! as int;
        final unpaid = amount < left ? amount : left;
        left -= unpaid;
        out.add((row: row, unpaidMinor: unpaid));
      }
      if (rows.length < page) break;
      offset += page;
    }
    return out;
  }

  /// What is still unpaid of purchase [purchaseId] (oldest paid first); 0 =
  /// nothing.
  Future<int> unpaidOfPurchase(int purchaseId) async {
    final rows = await _db.query(
      'purchases',
      columns: ['supplier_id', 'purchase_no', 'series_prefix'],
      where: 'id = ?',
      whereArgs: [purchaseId],
    );
    if (rows.isEmpty) return 0;
    final number = rows.first['purchase_no']! as int;
    final docNo = documentFileNumber(
      seriesNumberOf(number),
      shownPrefixOf(rows.first['series_prefix'] as String?, number),
    );
    for (final open
        in await toPay(supplierId: rows.first['supplier_id']! as int)) {
      if (open.purchaseId == purchaseId ||
          // (Its supplier was merged into this one: what was open of it is
          // an entry of this account, with its number.)
          open.type == SupplierEntryType.adjustment && open.docNo == docNo) {
        return open.unpaidMinor;
      }
    }
    return 0;
  }

  // ---- The account -----------------------------------------------------------------

  static const String _entrySelect =
      'SELECT t.*, (SELECT 1 FROM supplier_transactions rv '
      'WHERE rv.reverses_id = t.id) AS reversed '
      'FROM supplier_transactions t ';

  /// The entries of [supplierId], newest first, each with what was owed in
  /// its currency after it.
  Future<List<SupplierEntry>> entries(int supplierId, {int limit = 100}) async {
    final rows = await _db.rawQuery(
      '$_entrySelect WHERE t.supplier_id = ? '
      'ORDER BY t.dated_at DESC, t.uuid DESC LIMIT ?',
      [supplierId, limit],
    );
    final after = {
      ...?(await _balances(supplierId: supplierId))[supplierId],
    };
    final out = <SupplierEntry>[];
    for (final row in rows) {
      final code = row['currency_code']! as String;
      final balance = after[code] ?? 0;
      out.add(SupplierEntry.fromMap(row, balanceAfterMinor: balance));
      after[code] =
          balance - (row['amount_minor']! as int) * (row['direction']! as int);
    }
    return out;
  }

  Future<SupplierEntry?> entryById(int id) async {
    final rows = await _db.rawQuery('$_entrySelect WHERE t.id = ?', [id]);
    return rows.isEmpty ? null : SupplierEntry.fromMap(rows.first);
  }

  /// What was owed in the currency of entry [id] just before and after it.
  Future<({int before, int after})> balanceAround(int id) async {
    final rows = await _db.rawQuery(
      'SELECT t.amount_minor * t.direction AS own, '
      '(SELECT COALESCE(SUM(o.amount_minor * o.direction), 0) '
      'FROM supplier_transactions o WHERE o.supplier_id = t.supplier_id '
      'AND o.currency_code = t.currency_code AND (o.dated_at < t.dated_at '
      'OR (o.dated_at = t.dated_at AND o.uuid <= t.uuid))) AS after '
      'FROM supplier_transactions t WHERE t.id = ?',
      [id],
    );
    if (rows.isEmpty) return (before: 0, after: 0);
    final after = rows.first['after']! as int;
    return (before: after - (rows.first['own']! as int), after: after);
  }

  /// THE STATEMENT of [supplierId] over [from, to), per currency. An entry
  /// that was cancelled and its cancellation are both left out: what a
  /// supplier is shown is what stands.
  Future<SupplierStatement> statement(
    int supplierId, {
    DateTime? from,
    DateTime? to,
  }) async {
    final supplier = (await byId(supplierId))!;
    final rows = await _db.rawQuery(
      '$_entrySelect WHERE t.supplier_id = ? AND t.reverses_id IS NULL '
      'AND $_notReversed ${to == null ? '' : 'AND t.dated_at < ? '}'
      'ORDER BY t.currency_code, t.dated_at, t.uuid',
      [supplierId, if (to != null) _ms(to)],
    );
    final parts = <SupplierStatementPart>[];
    String? code;
    var opening = 0;
    var balance = 0;
    var entries = <SupplierEntry>[];
    void close() {
      final currency = code;
      if (currency == null) return;
      if (entries.isEmpty && balance == 0) return;
      parts.add(
        SupplierStatementPart(
          currencyCode: currency,
          openingMinor: opening,
          entries: entries,
          closingMinor: balance,
        ),
      );
    }

    for (final row in rows) {
      if (row['currency_code'] != code) {
        close();
        code = row['currency_code']! as String;
        opening = 0;
        balance = 0;
        entries = [];
      }
      balance += (row['amount_minor']! as int) * (row['direction']! as int);
      if (from != null && (row['dated_at']! as int) < _ms(from)) {
        opening = balance;
      } else {
        entries.add(SupplierEntry.fromMap(row, balanceAfterMinor: balance));
      }
    }
    close();
    return SupplierStatement(
      supplier: supplier,
      from: from,
      to: to,
      parts: parts,
    );
  }

  // ---- Writing -----------------------------------------------------------------------

  /// ONE ENTRY, in the transaction of what it belongs to. [amountMinor] (> 0)
  /// of [currencyCode] is what the debt changes by; [paidMinor] of
  /// [paidCurrencyCode] what was handed over, where that was another
  /// currency. Only cash comes out of the drawer. [forMerge]: written by a
  /// merge itself.
  static Future<int> post(
    DatabaseExecutor txn, {
    required CurrencyBook book,
    required int supplierId,
    required SupplierEntryType type,
    required int direction,
    required int amountMinor,
    required String currencyCode,
    required DateTime datedAt,
    PaymentMethod? method,
    bool fromDrawer = false,
    int? paidMinor,
    String? paidCurrencyCode,
    int? receiptNo,
    String? docNo,
    int? purchaseId,
    int? purchaseReturnId,
    int? shiftId,
    DateTime? dueAt,
    String? note,
    bool forMerge = false,
  }) async {
    if (amountMinor <= 0) {
      throw ArgumentError.value(amountMinor, 'amountMinor', 'must be > 0');
    }
    final foreign = paidMinor != null &&
        paidCurrencyCode != null &&
        paidCurrencyCode != currencyCode;
    final money = type == SupplierEntryType.payment ||
        type == SupplierEntryType.refund;
    final id = await txn.insert('supplier_transactions', {
      'supplier_id': supplierId,
      'type': type.db,
      'direction': direction,
      'amount_minor': amountMinor,
      'currency_code': currencyCode,
      'dated_at': _ms(datedAt),
      'payment_method': money ? (method ?? PaymentMethod.cash).db : null,
      'from_drawer':
          money && fromDrawer && (method ?? PaymentMethod.cash) ==
                  PaymentMethod.cash
              ? 1
              : 0,
      'paid_minor': foreign ? paidMinor : null,
      'paid_currency_code': foreign ? paidCurrencyCode : null,
      'amount_base_minor': foreign
          ? book.toBase(paidMinor, paidCurrencyCode)
          : book.toBase(amountMinor, currencyCode),
      'receipt_no': receiptNo,
      'doc_no': docNo,
      'purchase_id': purchaseId,
      'purchase_return_id': purchaseReturnId,
      'shift_id': shiftId,
      'due_at': dueAt == null ? null : _ms(dueAt),
      'note': _blankToNull(note),
      // The moment it was written down: the day the drawer gave the money.
      'created_at': _ms(ShopClock.now()),
    });
    if (!forMerge) await SupplierMergeRepository.afterEntry(txn, supplierId);
    return id;
  }

  /// CANCELS entry [row] (its row) with the exact opposite, dated like it:
  /// the two stand side by side in the account. Nothing when it was
  /// cancelled already. Money comes back to the open shift of whoever
  /// cancels.
  static Future<int?> cancel(
    DatabaseExecutor txn,
    Map<String, Object?> row, {
    required String reason,
  }) async {
    final there = await txn.query(
      'supplier_transactions',
      columns: ['id'],
      where: 'reverses_id = ?',
      whereArgs: [row['id']],
      limit: 1,
    );
    if (there.isNotEmpty) return null;
    final id = await txn.insert('supplier_transactions', {
      'uuid': StockIds.of(row['uuid'], StockIds.cancelled),
      for (final column in const [
        'supplier_id',
        'amount_minor',
        'currency_code',
        'dated_at',
        'payment_method',
        'from_drawer',
        'paid_minor',
        'paid_currency_code',
        'amount_base_minor',
        'doc_no',
        'purchase_id',
        'purchase_return_id',
      ])
        column: row[column],
      'type': SupplierEntryType.reversal.db,
      'direction': -(row['direction']! as int),
      'reverses_id': row['id'],
      'note': reason,
      'created_at': _ms(ShopClock.now()),
    });
    await SupplierMergeRepository.afterEntry(txn, row['supplier_id']! as int);
    return id;
  }

  /// A PAYMENT to [supplierId]: [amountMinor] of their balance in
  /// [currencyCode] is paid — with [paidMinor] of [paidCurrencyCode], where
  /// that is another currency. More than is owed is allowed: it is then
  /// theirs to make good. Returns the entry, with its number.
  Future<SupplierEntry> pay({
    required int supplierId,
    required int amountMinor,
    required String currencyCode,
    int? paidMinor,
    String? paidCurrencyCode,
    PaymentMethod method = PaymentMethod.cash,
    bool fromDrawer = true,
    DateTime? at,
    String? note,
  }) async {
    await guard?.ensureCanRecordDebt();
    final id = await _db.transaction((txn) async {
      final name = await _notCash(txn, supplierId);
      final id = await post(
        txn,
        book: await CurrencyBook.load(txn),
        supplierId: supplierId,
        type: SupplierEntryType.payment,
        direction: -1,
        amountMinor: amountMinor,
        currencyCode: currencyCode,
        datedAt: at ?? ShopClock.now(),
        method: method,
        fromDrawer: fromDrawer,
        paidMinor: paidMinor,
        paidCurrencyCode: paidCurrencyCode,
        receiptNo:
            await _counters.next(txn, CounterRepository.supplierReceiptNo),
        note: note,
      );
      final row = (await ActivityLog.row(txn, 'supplier_transactions', id))!;
      final number = row['receipt_no'] as int?;
      await AuditRepository(txn).log(
        AuditAction.supplierPayment,
        entityType: 'supplier_entry',
        entityId: id,
        details: {
          'supplier': name,
          if (number != null)
            'doc': documentFileNumber(
              seriesNumberOf(number),
              shownPrefixOf(row['series_prefix'] as String?, number),
            ),
          'cash_amount': amountMinor,
          'currency': currencyCode,
          'method': method.db,
          'note': _blankToNull(note),
        },
      );
      return id;
    });
    return (await entryById(id))!;
  }

  /// What was owed when the shop began to write it down ([signedMinor] > 0 =
  /// the shop owes), or — with a [reason] — a correction of the balance.
  Future<SupplierEntry> adjust({
    required int supplierId,
    required int signedMinor,
    required String currencyCode,
    bool opening = false,
    String reason = '',
    DateTime? at,
    DateTime? dueAt,
    String? approvedBy,
  }) async {
    final why = reason.trim();
    if (!opening && why.isEmpty) {
      throw ArgumentError.value(reason, 'reason', 'a reason is required');
    }
    await guard?.ensureCanRecordDebt();
    final id = await _db.transaction((txn) async {
      final name = await _notCash(txn, supplierId);
      final type = opening
          ? SupplierEntryType.opening
          : SupplierEntryType.adjustment;
      final id = await post(
        txn,
        book: await CurrencyBook.load(txn),
        supplierId: supplierId,
        type: type,
        direction: signedMinor < 0 ? -1 : 1,
        amountMinor: signedMinor.abs(),
        currencyCode: currencyCode,
        datedAt: at ?? ShopClock.now(),
        dueAt: signedMinor > 0 ? dueAt : null,
        note: why,
      );
      await AuditRepository(txn).log(
        AuditAction.supplierAdjustment,
        entityType: 'supplier_entry',
        entityId: id,
        details: {
          'supplier': name,
          'entry': type.db,
          'cash_amount': signedMinor,
          'currency': currencyCode,
          'reason': why.isEmpty ? null : why,
          'approved_by': approvedBy,
        },
      );
      return id;
    });
    return (await entryById(id))!;
  }

  /// Whether [entry] can be cancelled by itself: what belongs to a purchase
  /// or a return goes with that paper. (The payment made with a purchase can
  /// be taken back alone: it turned out not to be paid.)
  static bool canCancel(SupplierEntry entry, {required bool cashSupplier}) =>
      !cashSupplier &&
      !entry.reversed &&
      switch (entry.type) {
        SupplierEntryType.payment ||
        SupplierEntryType.opening ||
        SupplierEntryType.adjustment =>
          true,
        _ => false,
      };

  /// Cancels entry [entryId], with a reason and a line in the log.
  Future<void> reverse(
    int entryId, {
    required String reason,
    String? approvedBy,
  }) async {
    final why = reason.trim();
    if (why.isEmpty) {
      throw ArgumentError.value(reason, 'reason', 'a reason is required');
    }
    await guard?.ensureCanRecordDebt();
    await _db.transaction((txn) async {
      final rows = await txn.rawQuery('$_entrySelect WHERE t.id = ?', [entryId]);
      if (rows.isEmpty) throw SupplierEntryException(entryId);
      final entry = SupplierEntry.fromMap(rows.first);
      final supplier = await txn.query(
        'suppliers',
        where: 'id = ?',
        whereArgs: [entry.supplierId],
      );
      if (!canCancel(entry, cashSupplier: supplier.first['is_cash'] == 1) ||
          await cancel(txn, rows.first, reason: why) == null) {
        throw SupplierEntryException(entryId);
      }
      await AuditRepository(txn).log(
        AuditAction.supplierReversal,
        entityType: 'supplier_entry',
        entityId: entryId,
        details: {
          'supplier': supplier.first['name'],
          'entry': entry.type?.db,
          'cash_amount': entry.signedMinor,
          'currency': entry.currencyCode,
          if (entry.receiptSeriesNo case final number?)
            'doc': documentFileNumber(number, entry.seriesPrefix),
          'reason': why,
          'approved_by': approvedBy,
        },
      );
    });
  }

  /// The built-in "cash purchase" has no account: what is bought there is
  /// paid there. Returns the supplier's name.
  static Future<String> _notCash(DatabaseExecutor txn, int supplierId) async {
    final rows = await txn.query(
      'suppliers',
      columns: ['name', 'is_cash'],
      where: 'id = ?',
      whereArgs: [supplierId],
      limit: 1,
    );
    if (rows.isEmpty || rows.first['is_cash'] == 1) {
      throw ArgumentError.value(supplierId, 'supplierId', 'has no account');
    }
    return rows.first['name']! as String;
  }

  /// The uuid (text) of a supplier: what one device calls it to another.
  Future<String?> uuidOf(int supplierId) async {
    final rows = await _db.query(
      'suppliers',
      columns: ['uuid'],
      where: 'id = ?',
      whereArgs: [supplierId],
    );
    return rows.isEmpty ? null : SyncSchema.uuidText(rows.first['uuid']);
  }
}
