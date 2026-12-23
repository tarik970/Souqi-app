import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/money/exchange.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/expense.dart';
import '../../domain/models/voucher.dart';
import 'activity_log.dart';
import 'audit_repository.dart';
import 'device_scope.dart';
import 'list_filter.dart';

/// The currency of an expense has no exchange rate yet: its amount in the
/// base currency cannot be worked out. The form asks for the rate first.
class ExpenseRateMissingException implements Exception {
  const ExpenseRateMissingException(this.currencyCode);
  final String currencyCode;

  @override
  String toString() => 'ExpenseRateMissingException($currencyCode)';
}

/// A category that still has expenses (or a recurring expense) cannot be
/// deleted — it is hidden instead (`setCategoryActive`).
class ExpenseCategoryInUseException implements Exception {
  const ExpenseCategoryInUseException();
}

/// EXPENSES (app 1.2.0) — see lib/domain/models/expense.dart.
///
/// NO SILENT DELETES: an edit and a delete write a line to the audit log in
/// the same transaction ([AuditAction.expenseEdit] /
/// [AuditAction.expenseDelete]) with the category, the amount and — for an
/// edit — what the amount was. The screens ask for the PIN first when one is
/// set (`requirePinIfSet`).
///
/// Every total is a SQL sum of `amount_base_minor`: the amount in the base
/// currency at the rate of the day the expense was recorded. Today's rate
/// never changes a past month.
class ExpenseRepository {
  ExpenseRepository(this._db);

  final Database _db;

  // ---- Categories --------------------------------------------------------

  /// The categories in their order; the hidden ones only when asked.
  Future<List<ExpenseCategory>> categories({
    bool includeInactive = false,
  }) async {
    final rows = await _db.query(
      'expense_categories',
      where: includeInactive ? null : 'is_active = 1',
      orderBy: 'sort_order ASC, id ASC',
    );
    return rows.map(ExpenseCategory.fromMap).toList();
  }

  /// Adds a category of the shop's own; returns its id.
  Future<int> addCategory(String name) async {
    final next = Sqflite.firstIntValue(await _db.rawQuery(
          'SELECT COALESCE(MAX(sort_order), -1) + 1 FROM expense_categories',
        )) ??
        0;
    return _db.insert('expense_categories', {
      'name': name.trim(),
      'sort_order': next,
      'created_at': ShopClock.now().toUtc().millisecondsSinceEpoch,
    });
  }

  /// Renames a category. An empty [name] gives a preset its built-in name
  /// back; a category of the shop's own keeps the name it had.
  Future<void> renameCategory(int id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      await _db.rawUpdate(
        'UPDATE expense_categories SET name = NULL '
        'WHERE id = ? AND preset_key IS NOT NULL',
        [id],
      );
      return;
    }
    await _db.update(
      'expense_categories',
      {'name': trimmed},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Hides a category from the form (its expenses keep it) or shows it again.
  Future<void> setCategoryActive(int id, bool active) => _db.update(
        'expense_categories',
        {'is_active': active ? 1 : 0},
        where: 'id = ?',
        whereArgs: [id],
      );

  Future<bool> categoryInUse(int id) async {
    final used = Sqflite.firstIntValue(await _db.rawQuery(
      'SELECT EXISTS(SELECT 1 FROM expenses WHERE category_id = ? '
      'UNION ALL SELECT 1 FROM recurring_expenses WHERE category_id = ?)',
      [id, id],
    ));
    return used == 1;
  }

  /// Deletes a category that nothing uses.
  Future<void> deleteCategory(int id) => _db.transaction((txn) async {
        final used = Sqflite.firstIntValue(await txn.rawQuery(
          'SELECT EXISTS(SELECT 1 FROM expenses WHERE category_id = ? '
          'UNION ALL SELECT 1 FROM recurring_expenses WHERE category_id = ?)',
          [id, id],
        ));
        if (used == 1) throw const ExpenseCategoryInUseException();
        final gone = await ActivityLog.row(txn, 'expense_categories', id);
        if (gone != null) {
          await ActivityLog.removed(
            txn,
            'expense_category',
            '${gone['name'] ?? gone['preset_key']}',
          );
        }
        await txn.delete(
          'expense_categories',
          where: 'id = ?',
          whereArgs: [id],
        );
      });

  // ---- Expenses ----------------------------------------------------------

  /// Records an expense; returns its id.
  Future<int> add(ExpenseDraft draft, {DateTime? now}) =>
      _db.transaction((txn) => _insert(txn, draft, now: now));

  static Future<int> _insert(
    DatabaseExecutor db,
    ExpenseDraft draft, {
    DateTime? now,
    int? recurringId,
    String? recurringMonth,
  }) async {
    final stamp = (now ?? ShopClock.now()).toUtc().millisecondsSinceEpoch;
    final amount = await _amountRow(db, draft);
    final id = await db.insert('expenses', {
      ...amount,
      'category_id': draft.categoryId,
      'spent_at': draft.spentAt.toUtc().millisecondsSinceEpoch,
      'note': _clean(draft.note),
      'from_drawer': draft.fromDrawer ? 1 : 0,
      'recurring_id': recurringId,
      'recurring_month': recurringMonth,
      'created_at': stamp,
      'updated_at': stamp,
    });
    await AuditRepository(db).log(
      AuditAction.expenseAdd,
      entityType: 'expense',
      entityId: id,
      details: {
        ...await _categoryOf(db, draft.categoryId),
        'amount': amount['amount_base_minor'],
        'note': _clean(draft.note),
      },
    );
    return id;
  }

  /// The name of a category for the log: its own, or the key of a preset.
  static Future<Map<String, Object?>> _categoryOf(
    DatabaseExecutor db,
    int id,
  ) async {
    final row = await ActivityLog.row(db, 'expense_categories', id);
    return {
      'category': row?['name'],
      if (row?['name'] == null) 'category_key': row?['preset_key'],
    };
  }

  static String? _clean(String? note) {
    final trimmed = note?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  /// The amount columns: the amount, its currency, that currency's rate now
  /// and the amount in the base currency (one rounding).
  static Future<Map<String, Object?>> _amountRow(
    DatabaseExecutor db,
    ExpenseDraft draft,
  ) async {
    if (draft.amountMinor <= 0) {
      throw ArgumentError.value(draft.amountMinor, 'amountMinor', 'must be > 0');
    }
    final baseCode = (await db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [SettingsKeys.baseCurrencyCode],
      limit: 1,
    ))
        .map((row) => row['value'] as String?)
        .firstOrNull;
    final currencies = {
      for (final row in await db.query('currencies')) row['code'] as String: row,
    };
    final currency = currencies[draft.currencyCode];
    final base = currencies[baseCode];
    final isBase = draft.currencyCode == baseCode;
    if (currency == null ||
        (!isBase && currency['rate_updated_at'] == null)) {
      throw ExpenseRateMissingException(draft.currencyCode);
    }
    final rate = isBase
        ? RateFraction.one
        : RateFraction(
            currency['rate_num'] as int,
            currency['rate_den'] as int,
          );
    return {
      'amount_minor': draft.amountMinor,
      'currency_code': draft.currencyCode,
      'rate_num': rate.numerator,
      'rate_den': rate.denominator,
      'amount_base_minor': toBaseMinor(
        amountMinor: draft.amountMinor,
        fromDecimals: currency['decimal_places'] as int,
        fromRate: rate,
        baseDecimals: (base?['decimal_places'] as int?) ?? 0,
      ),
    };
  }

  static const String _select =
      'SELECT e.*, c.preset_key AS category_preset_key, '
      'c.name AS category_name '
      'FROM expenses e JOIN expense_categories c ON c.id = e.category_id';

  /// [_select] with the name of whoever recorded each expense (app 1.4.5,
  /// `RowAuthor`).
  static final String _selectNamed =
      'SELECT e.*, c.preset_key AS category_preset_key, '
      'c.name AS category_name'
      '${RowAuthor.select('e.created_by_user_id')} '
      'FROM expenses e JOIN expense_categories c ON c.id = e.category_id';

  Future<Expense?> get(int id) async {
    final rows = await _db.rawQuery('$_select WHERE e.id = ?', [id]);
    return rows.isEmpty ? null : Expense.fromMap(rows.first);
  }

  /// The expenses of a period, the newest first. [from] inclusive, [to]
  /// exclusive.
  ///
  /// [deviceNo] (app 1.4.1), here and in [totals] and [byCategory]: only
  /// the expenses of that device — the device that wrote the row LAST
  /// (`DeviceScope`); null = every device's.
  ///
  /// [who] (app 1.4.5), in the same three: only the expenses one device
  /// and / or one user RECORDED — the scope of whoever is signed in and
  /// what the filter bar of the Expenses page chose (`ListFilter`; nothing
  /// = the query as it always was). [names]: each expense also says who
  /// recorded it (a shop with users).
  Future<List<Expense>> list({
    DateTime? from,
    DateTime? to,
    int? categoryId,
    int limit = 500,
    int? deviceNo,
    ListFilter who = ListFilter.none,
    bool names = false,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    final device = DeviceScope.stampWhere('e.device_id', deviceNo);
    if (device != null) where.add(device);
    final whose = ListFilter.condition(who.expenses('e'));
    if (whose != null) where.add(whose);
    if (from != null) {
      where.add('e.spent_at >= ?');
      args.add(from.toUtc().millisecondsSinceEpoch);
    }
    if (to != null) {
      where.add('e.spent_at < ?');
      args.add(to.toUtc().millisecondsSinceEpoch);
    }
    if (categoryId != null) {
      where.add('e.category_id = ?');
      args.add(categoryId);
    }
    final rows = await _db.rawQuery(
      '${names ? _selectNamed : _select} '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}'
      'ORDER BY e.spent_at DESC, e.id DESC LIMIT ?',
      [...args, limit],
    );
    return rows.map(Expense.fromMap).toList();
  }

  /// Replaces the content of expense [id] and logs the edit.
  /// [categoryLabel] is the category's name as the screen shows it — what
  /// the audit log keeps, so the line still reads after a rename.
  ///
  /// The amount in the base currency is worked out again with TODAY's rate
  /// only when the amount or the currency changed; a corrected note or date
  /// leaves the figure of the day it was recorded.
  Future<void> update(
    int id,
    ExpenseDraft draft, {
    required String categoryLabel,
    DateTime? now,
  }) =>
      _db.transaction((txn) async {
        final rows = await txn.query(
          'expenses',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (rows.isEmpty) return;
        final old = rows.first;
        final sameAmount = old['amount_minor'] == draft.amountMinor &&
            old['currency_code'] == draft.currencyCode;
        final amount = sameAmount
            ? const <String, Object?>{}
            : await _amountRow(txn, draft);
        final at = now ?? ShopClock.now();
        await txn.update(
          'expenses',
          {
            ...amount,
            'category_id': draft.categoryId,
            'spent_at': draft.spentAt.toUtc().millisecondsSinceEpoch,
            'note': _clean(draft.note),
            'from_drawer': draft.fromDrawer ? 1 : 0,
            'updated_at': at.toUtc().millisecondsSinceEpoch,
          },
          where: 'id = ?',
          whereArgs: [id],
        );
        // AN EXPENSE STAYS ITS MAKER'S (app 1.4.2). The row's stamp
        // (`device_id`) is all that says which device recorded an expense,
        // and the edit above has just moved it to this device — a report
        // "by device" would count Counter 2's expense with whoever
        // corrected it. It is put back: a change of the stamp alone is no
        // change of the row (no version, no line in the log — the stamp
        // travels with the edit's own line). WHO EDITED is what the audit
        // log is for: its line below is stamped with this device and says
        // whose expense it was.
        final maker = old['device_id'];
        final stamped = await txn.query(
          'expenses',
          columns: ['device_id'],
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        final editor = stamped.isEmpty ? null : stamped.first['device_id'];
        if (maker != null && editor != maker) {
          await txn.update(
            'expenses',
            {'device_id': maker},
            where: 'id = ?',
            whereArgs: [id],
          );
        }
        final wasBase = old['amount_base_minor'] as int;
        final nowBase = (amount['amount_base_minor'] as int?) ?? wasBase;
        await AuditRepository(txn).log(
          AuditAction.expenseEdit,
          entityType: 'expense',
          entityId: id,
          details: {
            'category': categoryLabel,
            'amount': nowBase,
            if (nowBase != wasBase) 'was': wasBase,
            // Another device's expense, corrected here.
            if (maker != null && editor != maker)
              'recorded_on': int.tryParse('$maker'),
          },
          at: at,
        );
      });

  /// Deletes expense [id] and logs what it was.
  Future<void> delete(
    int id, {
    required String categoryLabel,
    DateTime? now,
  }) =>
      _db.transaction((txn) async {
        final rows = await txn.query(
          'expenses',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (rows.isEmpty) return;
        await txn.delete('expenses', where: 'id = ?', whereArgs: [id]);
        await AuditRepository(txn).log(
          AuditAction.expenseDelete,
          entityType: 'expense',
          entityId: id,
          details: {
            'category': categoryLabel,
            'amount': rows.first['amount_base_minor'],
            'text': rows.first['note'],
          },
          at: now,
        );
      });

  // ---- Totals ------------------------------------------------------------

  /// What was spent from [from] (inclusive) to [to] (exclusive).
  Future<ExpenseTotals> totals({
    required DateTime from,
    required DateTime to,
    int? deviceNo,
    ListFilter who = ListFilter.none,
  }) async {
    final row = (await _db.rawQuery(
      'SELECT COUNT(*) AS n, COALESCE(SUM(amount_base_minor), 0) AS total, '
      'COALESCE(SUM(CASE WHEN from_drawer = 1 THEN amount_base_minor '
      'ELSE 0 END), 0) AS drawer '
      'FROM expenses WHERE spent_at >= ? AND spent_at < ?'
      '${DeviceScope.stamp('device_id', deviceNo)}${who.expenses()}',
      [from.toUtc().millisecondsSinceEpoch, to.toUtc().millisecondsSinceEpoch],
    ))
        .first;
    return ExpenseTotals(
      count: (row['n'] as int?) ?? 0,
      totalBaseMinor: (row['total'] as int?) ?? 0,
      drawerBaseMinor: (row['drawer'] as int?) ?? 0,
    );
  }

  /// The same period by category, the biggest first.
  Future<List<ExpenseCategoryTotal>> byCategory({
    required DateTime from,
    required DateTime to,
    int? deviceNo,
    ListFilter who = ListFilter.none,
  }) async {
    final rows = await _db.rawQuery(
      'SELECT c.id AS id, c.preset_key AS preset_key, c.name AS name, '
      'COUNT(*) AS n, COALESCE(SUM(e.amount_base_minor), 0) AS total '
      'FROM expenses e JOIN expense_categories c ON c.id = e.category_id '
      'WHERE e.spent_at >= ? AND e.spent_at < ?'
      '${DeviceScope.stamp('e.device_id', deviceNo)}${who.expenses('e')} '
      'GROUP BY c.id ORDER BY total DESC, c.sort_order ASC',
      [from.toUtc().millisecondsSinceEpoch, to.toUtc().millisecondsSinceEpoch],
    );
    return [
      for (final row in rows)
        ExpenseCategoryTotal(
          categoryId: row['id'] as int,
          presetKey: row['preset_key'] as String?,
          name: row['name'] as String?,
          count: (row['n'] as int?) ?? 0,
          totalBaseMinor: (row['total'] as int?) ?? 0,
        ),
    ];
  }

  // ---- Monthly recurring expenses ---------------------------------------

  static const String _selectRecurring =
      'SELECT r.*, c.preset_key AS category_preset_key, '
      'c.name AS category_name '
      'FROM recurring_expenses r '
      'JOIN expense_categories c ON c.id = r.category_id';

  Future<List<RecurringExpense>> recurring() async {
    final rows = await _db.rawQuery('$_selectRecurring ORDER BY r.id ASC');
    return rows.map(RecurringExpense.fromMap).toList();
  }

  /// Adds (no id) or changes a recurring expense; returns its id.
  Future<int> saveRecurring(RecurringExpense recurring) async {
    if (recurring.amountMinor <= 0) {
      throw ArgumentError.value(
          recurring.amountMinor, 'amountMinor', 'must be > 0');
    }
    final row = <String, Object?>{
      'category_id': recurring.categoryId,
      'amount_minor': recurring.amountMinor,
      'currency_code': recurring.currencyCode,
      'note': _clean(recurring.note),
      'from_drawer': recurring.fromDrawer ? 1 : 0,
      'day_of_month': recurring.dayOfMonth,
      'is_active': recurring.isActive ? 1 : 0,
    };
    final id = recurring.id;
    if (id == null) {
      return _db.insert('recurring_expenses', {
        ...row,
        'start_month': recurring.startMonth,
        'created_at': ShopClock.now().toUtc().millisecondsSinceEpoch,
      });
    }
    await _db.update(
      'recurring_expenses',
      row,
      where: 'id = ?',
      whereArgs: [id],
    );
    return id;
  }

  /// Removes the template. The expenses it recorded stay.
  Future<void> deleteRecurring(int id) => _db.transaction((txn) async {
        final gone = await ActivityLog.row(txn, 'recurring_expenses', id);
        if (gone == null) return;
        await txn
            .delete('recurring_expenses', where: 'id = ?', whereArgs: [id]);
        await ActivityLog.removed(
          txn,
          'recurring_expense',
          '${gone['note'] ?? (await _categoryOf(txn, gone['category_id']! as int)).values.nonNulls.firstOrNull ?? ''}',
        );
      });

  /// THE REMINDER: the active recurring expenses whose day of the month has
  /// come ([now], local time) and that have no expense for this month yet.
  Future<List<RecurringDue>> dueRecurring({DateTime? now}) async {
    final today = (now ?? ShopClock.now()).toLocal();
    final month = expenseMonthKey(today);
    final rows = await _db.rawQuery(
      '$_selectRecurring '
      'WHERE r.is_active = 1 AND r.start_month <= ? '
      'AND NOT EXISTS (SELECT 1 FROM expenses e '
      'WHERE e.recurring_id = r.id AND e.recurring_month = ?) '
      'ORDER BY r.day_of_month ASC, r.id ASC',
      [month, month],
    );
    return [
      for (final recurring in rows.map(RecurringExpense.fromMap))
        if (recurringDayIn(today, recurring.dayOfMonth) <= today.day)
          RecurringDue(recurring: recurring, month: month),
    ];
  }

  /// Records [due] as an expense of today — one tap on the reminder. Returns
  /// its id, or null when it was recorded already (a second tap).
  ///
  /// With [draft] the expense is what the form holds instead of the template
  /// as it is (this month's electricity bill is not last month's): still the
  /// one expense of [due] for its month.
  Future<int?> recordRecurring(
    RecurringDue due, {
    DateTime? now,
    ExpenseDraft? draft,
  }) =>
      _db.transaction((txn) async {
        final recurring = due.recurring;
        final exists = await txn.query(
          'expenses',
          columns: ['id'],
          where: 'recurring_id = ? AND recurring_month = ?',
          whereArgs: [recurring.id, due.month],
          limit: 1,
        );
        if (exists.isNotEmpty) return null;
        final at = now ?? ShopClock.now();
        return _insert(
          txn,
          draft ??
              ExpenseDraft(
                categoryId: recurring.categoryId,
                amountMinor: recurring.amountMinor,
                currencyCode: recurring.currencyCode,
                spentAt: at,
                note: recurring.note,
                fromDrawer: recurring.fromDrawer,
              ),
          now: at,
          recurringId: recurring.id,
          recurringMonth: due.month,
        );
      });
}
