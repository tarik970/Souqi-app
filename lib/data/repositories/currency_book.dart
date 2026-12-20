import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/money/exchange.dart';
import '../../domain/models/supplier.dart' show MoneyOf;
import 'settings_repository.dart';

/// THE SHOP'S CURRENCIES AT ONE MOMENT, read once for one piece of work (a
/// purchase, a payment to a supplier): decimals and rates, and what an
/// amount is worth in another of them — one rounding each.
class CurrencyBook {
  CurrencyBook._(this.baseCode, this._rows);

  final String baseCode;
  final Map<String, Map<String, Object?>> _rows;

  static Future<CurrencyBook> load(DatabaseExecutor db) async => CurrencyBook._(
        await SettingsRepository(db).getString(SettingsKeys.baseCurrencyCode),
        {
          for (final row in await db.query('currencies'))
            row['code']! as String: row,
        },
      );

  bool knows(String code) => _rows.containsKey(code);

  int decimals(String code) => (_rows[code]?['decimal_places'] as int?) ?? 0;

  int get baseDecimals => decimals(baseCode);

  /// The rate of [code] to the base currency; null = it has none yet (the
  /// base currency always has: 1).
  RateFraction? rate(String code) {
    if (code == baseCode) return RateFraction.one;
    final row = _rows[code];
    if (row == null || row['rate_updated_at'] == null) return null;
    return RateFraction(row['rate_num']! as int, row['rate_den']! as int);
  }

  /// [minor] (signed) of [code] in the base currency; null = no rate.
  int? toBase(int minor, String code) {
    if (code == baseCode) return minor;
    final rate = this.rate(code);
    return rate == null
        ? null
        : toBaseMinor(
            amountMinor: minor,
            fromDecimals: decimals(code),
            fromRate: rate,
            baseDecimals: baseDecimals,
          );
  }

  /// [minor] (signed) of [from] in [to]; null = one of them has no rate.
  int? convert(int minor, {required String from, required String to}) {
    if (from == to) return minor;
    final a = rate(from);
    final b = rate(to);
    return a == null || b == null
        ? null
        : convertMinor(
            amountMinor: minor,
            fromDecimals: decimals(from),
            fromRate: a,
            toDecimals: decimals(to),
            toRate: b,
          );
  }

  /// "About": [amounts] added up in the base currency at today's rates —
  /// for a screen to show, never for the books. Null when one of them has
  /// no rate.
  int? about(Iterable<MoneyOf> amounts) {
    var total = 0;
    for (final money in amounts) {
      final base = toBase(money.minor, money.currencyCode);
      if (base == null) return null;
      total += base;
    }
    return total;
  }
}
