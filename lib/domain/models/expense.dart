import '../../core/money/exchange.dart';

/// EXPENSES (app 1.2.0): what the shop pays that is not the cost of what it
/// sells — rent, electricity, salaries. Net profit of a period is its gross
/// profit less its expenses (lib/domain/models/profit.dart).

/// A category of expenses. The five presets carry a [presetKey] and no name
/// of their own until the shop renames one: their name is then the app's, in
/// the language of the screen (`expenseCategoryName`).
class ExpenseCategory {
  const ExpenseCategory({
    this.id,
    this.presetKey,
    this.name,
    this.isActive = true,
    this.sortOrder = 0,
  });

  final int? id;

  /// `RENT`, `ELECTRICITY`, `SALARIES`, `TRANSPORT`, `OTHER` — or null for a
  /// category the shop added.
  final String? presetKey;

  /// The shop's own name for it; null = the built-in name of [presetKey].
  final String? name;
  final bool isActive;
  final int sortOrder;

  bool get isPreset => presetKey != null;

  static ExpenseCategory fromMap(Map<String, Object?> map) => ExpenseCategory(
        id: map['id'] as int,
        presetKey: map['preset_key'] as String?,
        name: map['name'] as String?,
        isActive: map['is_active'] == 1,
        sortOrder: (map['sort_order'] as int?) ?? 0,
      );
}

/// What the form hands to the repository: an expense to record, or the new
/// content of one being edited.
class ExpenseDraft {
  const ExpenseDraft({
    required this.categoryId,
    required this.amountMinor,
    required this.currencyCode,
    required this.spentAt,
    this.note,
    this.fromDrawer = false,
  });

  final int categoryId;

  /// In minor units of [currencyCode]; more than zero.
  final int amountMinor;
  final String currencyCode;

  /// The day (and time) the expense counts on.
  final DateTime spentAt;
  final String? note;

  /// The money came out of the cash drawer: it is taken off the day's
  /// expected cash (the daily summary).
  final bool fromDrawer;
}

/// A recorded expense.
class Expense {
  const Expense({
    required this.id,
    required this.categoryId,
    this.categoryPresetKey,
    this.categoryName,
    required this.amountMinor,
    required this.currencyCode,
    required this.rate,
    required this.amountBaseMinor,
    required this.spentAt,
    this.note,
    this.fromDrawer = false,
    this.recurringId,
    this.recurringMonth,
    this.deviceNo,
    this.userName,
  });

  final int id;
  final int categoryId;

  /// WHO AND WHERE (app 1.4.5): the device the expense was recorded on (its
  /// `device_id` stamp — an edit on another device puts it back, so it
  /// stays its maker's), and today's name of the user who recorded it, read
  /// only when a list asks for it (`created_by_name`).
  final int? deviceNo;
  final String? userName;

  /// The category as it is NOW (joined in by the list queries).
  final String? categoryPresetKey;
  final String? categoryName;

  final int amountMinor;
  final String currencyCode;

  /// [currencyCode]'s rate to the base currency when it was recorded (or
  /// last edited).
  final RateFraction rate;

  /// The amount in the BASE currency, at [rate] — what every total sums.
  final int amountBaseMinor;
  final DateTime spentAt;
  final String? note;
  final bool fromDrawer;

  /// Recorded from a monthly recurring expense, and for which month
  /// ("2026-12").
  final int? recurringId;
  final String? recurringMonth;

  static Expense fromMap(Map<String, Object?> map) => Expense(
        id: map['id'] as int,
        categoryId: map['category_id'] as int,
        categoryPresetKey: map['category_preset_key'] as String?,
        categoryName: map['category_name'] as String?,
        amountMinor: map['amount_minor'] as int,
        currencyCode: map['currency_code'] as String,
        rate: RateFraction(map['rate_num'] as int, map['rate_den'] as int),
        amountBaseMinor: map['amount_base_minor'] as int,
        spentAt: DateTime.fromMillisecondsSinceEpoch(
          map['spent_at'] as int,
          isUtc: true,
        ).toLocal(),
        note: map['note'] as String?,
        fromDrawer: map['from_drawer'] == 1,
        recurringId: map['recurring_id'] as int?,
        recurringMonth: map['recurring_month'] as String?,
        deviceNo: int.tryParse('${map['device_id'] ?? ''}'),
        userName: map['created_by_name'] as String?,
      );
}

/// A MONTHLY RECURRING EXPENSE: a template the app reminds of once its day
/// of the month has come — it never records anything by itself.
class RecurringExpense {
  const RecurringExpense({
    this.id,
    required this.categoryId,
    this.categoryPresetKey,
    this.categoryName,
    required this.amountMinor,
    required this.currencyCode,
    this.note,
    this.fromDrawer = false,
    required this.dayOfMonth,
    this.isActive = true,
    required this.startMonth,
  });

  final int? id;
  final int categoryId;
  final String? categoryPresetKey;
  final String? categoryName;
  final int amountMinor;
  final String currencyCode;
  final String? note;
  final bool fromDrawer;

  /// 1…31; in a shorter month the last day stands in for it.
  final int dayOfMonth;
  final bool isActive;

  /// The first month it is due in ("2026-12"): the month it was created,
  /// so no reminder ever asks for a month before it existed.
  final String startMonth;

  static RecurringExpense fromMap(Map<String, Object?> map) =>
      RecurringExpense(
        id: map['id'] as int,
        categoryId: map['category_id'] as int,
        categoryPresetKey: map['category_preset_key'] as String?,
        categoryName: map['category_name'] as String?,
        amountMinor: map['amount_minor'] as int,
        currencyCode: map['currency_code'] as String,
        note: map['note'] as String?,
        fromDrawer: map['from_drawer'] == 1,
        dayOfMonth: map['day_of_month'] as int,
        isActive: map['is_active'] == 1,
        startMonth: map['start_month'] as String,
      );
}

/// A recurring expense whose day has come this month and that was not
/// recorded for it yet — what the reminder shows.
class RecurringDue {
  const RecurringDue({required this.recurring, required this.month});

  final RecurringExpense recurring;

  /// "2026-12".
  final String month;
}

/// Expenses of a period in the BASE currency.
class ExpenseTotals {
  const ExpenseTotals({
    this.count = 0,
    this.totalBaseMinor = 0,
    this.drawerBaseMinor = 0,
  });

  final int count;
  final int totalBaseMinor;

  /// The part paid out of the cash drawer.
  final int drawerBaseMinor;
}

/// One row of "expenses by category".
class ExpenseCategoryTotal {
  const ExpenseCategoryTotal({
    required this.categoryId,
    this.presetKey,
    this.name,
    required this.count,
    required this.totalBaseMinor,
  });

  final int categoryId;
  final String? presetKey;
  final String? name;
  final int count;
  final int totalBaseMinor;
}

/// The key of a month in the LOCAL calendar: "2026-12".
String expenseMonthKey(DateTime day) {
  final local = day.toLocal();
  return '${local.year.toString().padLeft(4, '0')}-'
      '${local.month.toString().padLeft(2, '0')}';
}

/// The day a recurring expense set on [dayOfMonth] falls on in the month of
/// [now]: the last day of a month that is shorter.
int recurringDayIn(DateTime now, int dayOfMonth) {
  final lastDay = DateTime(now.year, now.month + 1, 0).day;
  return dayOfMonth > lastDay ? lastDay : dayOfMonth;
}
