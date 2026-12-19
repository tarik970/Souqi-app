import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/invoice_repository.dart';
import 'package:souqi/data/repositories/profit_repository.dart';
import 'package:souqi/data/repositories/stats_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/features/demo/demo_catalog.dart';
import 'package:souqi/features/demo/demo_seeder.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';

/// THE DEMO SHOP (app 1.2.0): what `DemoSeeder` writes is a shop the app's
/// own repositories agree with — for every shop type in every language.
///
/// Nothing here trusts the seeder's own bookkeeping: every figure is read
/// back from the rows.
void main() {
  setUpAll(sqfliteFfiInit);

  // A Saturday afternoon: today has sales, and the year behind it is full.
  final now = DateTime(2026, 12, 5, 16, 40);

  Future<int> scalar(Database db, String sql, [List<Object?> args = const []]) =>
      db.rawQuery(sql, args).then((rows) => (rows.first.values.first as int?) ?? 0);

  for (final type in DemoShopType.values) {
    for (final language in demoLanguages) {
      group('${type.name} / $language', () {
        late AppDatabase database;
        late Database db;
        late CodeCipher cipher;
        late DemoSeedSummary summary;

        setUpAll(() async {
          database = await openTestDb();
          db = database.db;
          cipher = CodeCipher(InMemoryKeyStore());
          summary = await DemoSeeder(
            type: type,
            language: language,
            cipher: cipher,
            now: now,
          ).seed(db);
          // ignore: avoid_print
          print('demo seed ${type.name}/$language: $summary');
        });

        tearDownAll(() => database.close());

        // (A fact about a quiet machine: the slow suite measures it.)
        test('is fast', tags: 'slow', () {
          expect(summary.elapsed.inMilliseconds, lessThan(3000));
        });

        test('is a full year long', () async {
          expect(summary.invoices, greaterThan(1500));
          expect(summary.returns, greaterThan(10));
          expect(summary.expenses, greaterThan(60));
          final first = await scalar(db, 'SELECT MIN(created_at) FROM invoices');
          final last = await scalar(db, 'SELECT MAX(created_at) FROM invoices');
          final start = DateTime(now.year, now.month, now.day - 364);
          expect(first, greaterThanOrEqualTo(start.millisecondsSinceEpoch));
          expect(
            first,
            lessThan(start.add(const Duration(days: 1)).millisecondsSinceEpoch),
          );
          // Sales up to this minute — and none in the future.
          expect(last, lessThan(now.millisecondsSinceEpoch));
          final today = DateTime(now.year, now.month, now.day);
          expect(
            await scalar(
              db,
              'SELECT COUNT(*) FROM invoices WHERE created_at >= ?',
              [today.millisecondsSinceEpoch],
            ),
            greaterThanOrEqualTo(2),
          );
          for (final table in ['debt_transactions', 'expenses', 'invoice_returns']) {
            final column = table == 'expenses' ? 'spent_at' : 'created_at';
            expect(
              await scalar(db, 'SELECT COALESCE(MAX($column), 0) FROM $table'),
              lessThan(now.millisecondsSinceEpoch),
              reason: table,
            );
          }
        });

        test('the database is sound', () async {
          expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
          expect(
            (await db.rawQuery('PRAGMA integrity_check')).first.values.first,
            'ok',
          );
          final settings = {
            for (final row in await db.query('settings'))
              row['key'] as String: row['value'] as String,
          };
          expect(settings['shop_type'], type.db);
          expect(settings['setup_done'], '1');
          expect(settings['app_language'], language);
          expect(settings['invoice_language'], language);
          expect(settings['shop_name'], demoShopName(type, language));
          expect(settings['profit_enabled'], '1');
          expect(
            settings['base_currency_code'],
            {'ar': 'SYP', 'tr': 'TRY', 'en': 'USD'}[language],
          );
          // Nothing of licensing, backup or the daily jobs is ever written.
          for (final key in settings.keys) {
            expect(key, isNot(startsWith('license')));
            expect(key, isNot(startsWith('backup')));
            expect(key, isNot(startsWith('debt_report')));
            expect(key, isNot(startsWith('daily_summary')));
          }
          // Two currencies in use, both with a rate.
          final active = await db.query('currencies', where: 'is_active = 1');
          expect(active, hasLength(2));
          for (final row in active) {
            expect(row['rate_updated_at'], isNotNull);
          }
        });

        test('every invoice adds up, line by line', () async {
          // Totals against the lines.
          expect(
            await db.rawQuery(
              'SELECT i.id FROM invoices i WHERE i.subtotal_minor != '
              '(SELECT SUM(line_total_minor) FROM invoice_items '
              'WHERE invoice_id = i.id) LIMIT 5',
            ),
            isEmpty,
          );
          expect(
            await db.rawQuery(
              'SELECT id FROM invoices WHERE total_minor != '
              "subtotal_minor - discount_minor + CASE WHEN tax_mode = 'EXCLUDED' "
              'THEN tax_minor ELSE 0 END LIMIT 5',
            ),
            isEmpty,
          );
          // What the lines earned is the total without the tax, exactly.
          expect(
            await db.rawQuery(
              'SELECT i.id FROM invoices i WHERE '
              'i.total_base_minor - i.tax_base_minor != '
              '(SELECT SUM(net_base_minor) FROM invoice_items '
              'WHERE invoice_id = i.id) LIMIT 5',
            ),
            isEmpty,
          );
          expect(
            await scalar(
              db,
              'SELECT COUNT(*) FROM invoice_items WHERE net_base_minor IS NULL',
            ),
            0,
          );
          // An invoice in the base currency is worth its own total.
          expect(
            await scalar(
              db,
              'SELECT COUNT(*) FROM invoices WHERE '
              'currency_code = base_currency_code '
              'AND total_base_minor != total_minor',
            ),
            0,
          );
          // Some were made in the second currency, some with a discount.
          expect(
            await scalar(
              db,
              'SELECT COUNT(*) FROM invoices '
              'WHERE currency_code != base_currency_code',
            ),
            greaterThan(10),
          );
          expect(
            await scalar(
              db,
              'SELECT COUNT(*) FROM invoices WHERE discount_minor > 0',
            ),
            greaterThan(30),
          );
          // Ids and numbers in the order of time.
          expect(
            await scalar(
              db,
              'SELECT COUNT(*) FROM invoices a JOIN invoices b '
              'ON b.id = a.id + 1 WHERE b.created_at < a.created_at',
            ),
            0,
          );
        });

        test('costs: known where the product has one, unknown elsewhere',
            () async {
          // A line has a cost exactly when its product has (cards: always).
          expect(
            await scalar(
              db,
              'SELECT COUNT(*) FROM invoice_items it '
              'JOIN products p ON p.id = it.product_id '
              'WHERE (it.cost_base_minor IS NULL) != '
              '(p.cost_minor IS NULL AND p.sold_from_code_stock = 0)',
            ),
            0,
          );
          expect(
            await scalar(
              db,
              'SELECT COUNT(*) FROM products WHERE cost_minor IS NULL '
              'AND sold_from_code_stock = 0',
            ),
            greaterThanOrEqualTo(2),
          );
          // No product is priced under its cost.
          expect(
            await scalar(
              db,
              'SELECT COUNT(*) FROM products '
              'WHERE cost_minor IS NOT NULL AND cost_minor >= price_minor',
            ),
            0,
          );
          // A cost in the base currency is the unit cost times the quantity.
          expect(
            await scalar(
              db,
              'SELECT COUNT(*) FROM invoice_items it JOIN invoices i '
              'ON i.id = it.invoice_id '
              "WHERE it.cost_basis = 'UNIT' AND it.package_id IS NULL "
              'AND it.cost_currency_code = i.base_currency_code '
              'AND ABS(it.cost_base_minor - '
              'it.cost_unit_minor * it.qty_thousandths / 1000.0) > 0.5',
            ),
            0,
          );
        });

        test('the profit reports agree with the rows', () async {
          final from = DateTime(now.year - 2);
          final to = DateTime(now.year + 1);
          final figures =
              await ProfitRepository(db).summary(from: from, to: to);
          final sold = await scalar(
            db,
            'SELECT SUM(total_base_minor - tax_base_minor) FROM invoices',
          );
          // What a return took back is the net of its lines (1.2.0): every
          // return of the demo was saved with them.
          expect(
            await scalar(
              db,
              'SELECT COUNT(*) FROM invoice_return_items '
              'WHERE net_base_minor IS NULL',
            ),
            0,
          );
          final returned = await scalar(
            db,
            'SELECT SUM(net_base_minor) FROM invoice_return_items',
          );
          // The tax books say it by the return itself: its refund less its
          // tax (the invoice's blended rate). Without tax the two are one
          // number; with several KDV rates on an invoice they are not.
          final refunded = await scalar(
            db,
            'SELECT SUM(refund_base_minor - COALESCE(tax_base_minor, 0)) '
            'FROM invoice_returns',
          );
          if (language != 'tr') expect(returned, refunded);
          expect(figures.netSalesBaseMinor, sold - returned);
          expect(figures.includesArchived, isFalse);
          expect(figures.grossProfitBaseMinor, greaterThan(0));
          // Most of the sales have a cost, not all of them.
          expect(figures.coverageBp, inInclusiveRange(7000, 9990));
          expect(figures.marginBp, inInclusiveRange(300, 4500));
          // The shop earns: the expenses leave a net profit.
          final expenses = await ExpenseRepository(db).totals(from: from, to: to);
          expect(expenses.count, summary.expenses);
          expect(expenses.totalBaseMinor, greaterThan(0));
          expect(expenses.drawerBaseMinor, greaterThan(0));
          expect(
            figures.netProfitBaseMinor(expenses.totalBaseMinor),
            greaterThan(0),
          );
          expect(
            expenses.totalBaseMinor * 4,
            greaterThan(figures.grossProfitBaseMinor),
            reason: 'expenses are a visible part of the profit',
          );
          // The returns took back their share of cost and revenue.
          expect(
            await scalar(
              db,
              'SELECT COUNT(*) FROM invoice_return_items '
              'WHERE net_base_minor IS NULL',
            ),
            0,
          );

          // The statistics count the same invoices.
          final decimals = await scalar(
            db,
            'SELECT decimal_places FROM currencies WHERE code = '
            "(SELECT value FROM settings WHERE key = 'base_currency_code')",
          );
          final stats = await StatsRepository(db)
              .summary(from: from, to: to, baseDecimals: decimals);
          expect(stats.invoiceCount, summary.invoices);
          expect(
            stats.totalBaseMinor,
            await scalar(db, 'SELECT SUM(total_base_minor) FROM invoices'),
          );
          expect(stats.returnCount, summary.returns);
          expect(
            stats.totalBaseMinor - stats.taxBaseMinor - stats.returnsBaseMinor,
            sold - refunded,
          );
          // Today and this month are not empty.
          final today = DateTime(now.year, now.month, now.day);
          final day = await ProfitRepository(db).summary(
            from: today,
            to: today.add(const Duration(days: 1)),
          );
          expect(day.netSalesBaseMinor, greaterThan(0));
        });

        test('the ledger is one consistent story per customer', () async {
          final entries = await db.query(
            'debt_transactions',
            orderBy: 'created_at, id',
          );
          expect(entries, isNotEmpty);
          // The ids follow the time, so "id order" is "time order".
          var lastId = 0;
          for (final entry in entries) {
            expect(entry['id'] as int, greaterThan(lastId));
            lastId = entry['id'] as int;
          }
          final balances = <int, int>{};
          var receipt = 0;
          for (final entry in entries) {
            final customer = entry['customer_id'] as int;
            final before = balances[customer] ?? 0;
            final amount = entry['amount_base_minor'] as int;
            switch (entry['type']) {
              case 'DEBT':
                final invoice = (await db.query(
                  'invoices',
                  where: 'id = ?',
                  whereArgs: [entry['invoice_id']],
                ))
                    .single;
                expect(invoice['customer_id'], customer);
                expect(invoice['invoice_no'], entry['invoice_no']);
                expect(invoice['created_at'], entry['created_at']);
                expect(
                  (invoice['total_minor'] as int) -
                      (invoice['paid_minor'] as int),
                  amount,
                );
                expect(invoice['prev_balance_base_minor'], before);
                expect(invoice['new_balance_base_minor'], before + amount);
                expect(entry['due_at'], greaterThan(entry['created_at'] as int));
                balances[customer] = before + amount;
              case 'PAYMENT':
                expect(entry['balance_before_base_minor'], before);
                expect(amount, lessThanOrEqualTo(before));
                expect(entry['receipt_no'], ++receipt);
                expect(entry['payment_method'], isNotNull);
                balances[customer] = before - amount;
              default:
                fail('unexpected ledger entry ${entry['type']}');
            }
          }
          expect(receipt, summary.payments);
          // The repository reads the same balances.
          final ledger = DebtRepository(db);
          for (final MapEntry(key: customer, value: balance)
              in balances.entries) {
            expect(await ledger.balanceOf(customer), balance);
            expect(balance, greaterThanOrEqualTo(0));
          }
          // Someone owes, and someone is late.
          expect(balances.values.where((b) => b > 0), isNotEmpty);
          expect(
            await scalar(
              db,
              "SELECT COUNT(*) FROM debt_transactions WHERE type = 'DEBT' "
              'AND due_at < ? AND customer_id IN (9, 10)',
              [now.millisecondsSinceEpoch],
            ),
            greaterThan(0),
          );
          expect(balances[9] ?? 0, greaterThan(0));
          // A sale to a customer that was paid in full says so.
          expect(
            await scalar(
              db,
              'SELECT COUNT(*) FROM invoices WHERE paid_minor IS NULL '
              'OR paid_minor > total_minor OR paid_minor < 0',
            ),
            0,
          );
          expect(
            await scalar(
              db,
              'SELECT COUNT(*) FROM invoices WHERE customer_id IS NOT NULL '
              'AND (prev_balance_base_minor IS NULL '
              'OR new_balance_base_minor IS NULL)',
            ),
            0,
          );
          // A credit limit, where there is one, was never crossed.
          expect(
            await scalar(
              db,
              'SELECT COUNT(*) FROM invoices i JOIN customers c '
              'ON c.id = i.customer_id WHERE c.credit_limit_base_minor '
              'IS NOT NULL AND i.new_balance_base_minor > '
              'c.credit_limit_base_minor',
            ),
            0,
          );
        });

        test('the counters are ahead: the next sale gets the next number',
            () async {
          expect(
            await scalar(db, "SELECT value FROM counters WHERE name = 'invoice_no'"),
            await scalar(db, 'SELECT MAX(invoice_no) FROM invoices'),
          );
          expect(
            await scalar(db, "SELECT value FROM counters WHERE name = 'receipt_no'"),
            await scalar(db, 'SELECT MAX(receipt_no) FROM debt_transactions'),
          );
          expect(
            await scalar(db, "SELECT value FROM counters WHERE name = 'return_no'"),
            await scalar(db, 'SELECT MAX(return_no) FROM invoice_returns'),
          );
          expect(
            await scalar(db, 'SELECT COUNT(*) FROM invoice_returns'),
            summary.returns,
          );
        });

        if (type == DemoShopType.cards) {
          test('cards: every card sold is a real code of a batch', () async {
            final sold = await scalar(
              db,
              "SELECT COUNT(*) FROM voucher_codes WHERE status = 'SOLD'",
            );
            expect(
              sold,
              await scalar(
                db,
                'SELECT SUM(it.qty_thousandths) / 1000 FROM invoice_items it '
                'JOIN products p ON p.id = it.product_id '
                'WHERE p.sold_from_code_stock = 1',
              ),
            );
            expect(sold, greaterThan(1000));
            // A card line costs what its cards' batches cost.
            expect(
              await db.rawQuery(
                'SELECT it.id FROM invoice_items it '
                'JOIN products p ON p.id = it.product_id '
                'WHERE p.sold_from_code_stock = 1 AND '
                "(it.cost_basis != 'CODES' OR it.cost_base_minor != "
                '(SELECT SUM(sold_cost_base_minor) FROM voucher_codes '
                'WHERE invoice_item_id = it.id)) LIMIT 5',
              ),
              isEmpty,
            );
            // Batches hold what they say, and there is stock on the shelf —
            // of one card almost none.
            expect(
              await db.rawQuery(
                'SELECT b.id FROM voucher_batches b WHERE b.code_count != '
                '(SELECT COUNT(*) FROM voucher_codes WHERE batch_id = b.id)',
              ),
              isEmpty,
            );
            final stock = await db.rawQuery(
              'SELECT p.id, p.low_stock_threshold AS low, '
              "(SELECT COUNT(*) FROM voucher_codes c WHERE c.product_id = p.id "
              "AND c.status = 'AVAILABLE') AS n FROM products p "
              'WHERE p.sold_from_code_stock = 1',
            );
            expect(stock.length, greaterThanOrEqualTo(8));
            expect(stock.every((row) => (row['n'] as int) > 0), isTrue);
            expect(
              stock.where((row) => (row['n'] as int) < (row['low'] as int)),
              hasLength(1),
            );
            // The codes are readable with the demo's key, and each is its own.
            final sample = await db.query('voucher_codes', limit: 20);
            final plain = <String>{};
            for (final row in sample) {
              plain.add(await cipher.decrypt(row['code_cipher'] as List<int>));
            }
            expect(plain, hasLength(20));
            expect(plain.first, matches(RegExp(r'^\d{14}$')));
            // Accounts that renew — two of them long overdue, and now and
            // then one that is a day or two late.
            expect(await scalar(db, 'SELECT COUNT(*) FROM customer_accounts'), 8);
            expect(
              await scalar(
                db,
                'SELECT COUNT(*) FROM customer_accounts WHERE next_due_at < ?',
                [now.millisecondsSinceEpoch],
              ),
              inInclusiveRange(2, 4),
            );
            expect(
              await scalar(
                db,
                'SELECT COUNT(*) FROM customer_accounts WHERE next_due_at < ?',
                [now.subtract(const Duration(days: 10)).millisecondsSinceEpoch],
              ),
              2,
            );
            expect(
              await scalar(
                db,
                'SELECT COUNT(*) FROM invoices WHERE account_id IS NOT NULL '
                'AND renewal_prev_stored = 1',
              ),
              greaterThan(60),
            );
            // The account holds what its last renewal left.
            expect(
              await db.rawQuery(
                'SELECT a.id FROM customer_accounts a WHERE a.last_renewal_at '
                '!= (SELECT MAX(created_at) FROM invoices '
                'WHERE account_id = a.id)',
              ),
              isEmpty,
            );
          });
        }

        if (type == DemoShopType.wholesale) {
          test('wholesale: cartons, levels and A4', () async {
            expect(
              await scalar(db, 'SELECT COUNT(*) FROM product_packages'),
              greaterThan(15),
            );
            expect(
              await scalar(db, 'SELECT COUNT(*) FROM package_level_prices'),
              await scalar(db, 'SELECT COUNT(*) FROM product_packages'),
            );
            expect(
              await scalar(db, 'SELECT COUNT(*) FROM product_level_prices'),
              await scalar(db, 'SELECT COUNT(*) FROM products'),
            );
            // A carton line counts in base units.
            expect(
              await scalar(
                db,
                'SELECT COUNT(*) FROM invoice_items WHERE package_id IS NOT NULL',
              ),
              greaterThan(500),
            );
            expect(
              await scalar(
                db,
                'SELECT COUNT(*) FROM invoice_items WHERE package_id IS NOT NULL '
                'AND base_qty_thousandths != '
                'qty_thousandths * package_factor_thousandths / 1000',
              ),
              0,
            );
            // Every sale says its level; the wholesale customers buy at theirs.
            expect(
              await scalar(
                db,
                'SELECT COUNT(*) FROM invoices WHERE price_level_id IS NULL '
                'OR price_level_name IS NULL',
              ),
              0,
            );
            expect(
              await scalar(
                db,
                'SELECT COUNT(*) FROM invoices i JOIN customers c '
                'ON c.id = i.customer_id '
                'WHERE COALESCE(c.price_level_id, 1) != i.price_level_id',
              ),
              0,
            );
            expect(
              await scalar(
                db,
                'SELECT COUNT(*) FROM invoices WHERE price_level_id = 2',
              ),
              greaterThan(300),
            );
            // A carton with a cost of its own is counted by the carton.
            expect(
              await scalar(
                db,
                'SELECT COUNT(*) FROM invoice_items it JOIN product_packages k '
                'ON k.id = it.package_id WHERE '
                "(k.cost_minor IS NOT NULL) != (it.cost_basis = 'UNIT') "
                'AND it.cost_basis IS NOT NULL',
              ),
              0,
            );
            final settings = {
              for (final row in await db.query('settings'))
                row['key'] as String: row['value'] as String,
            };
            expect(settings['wholesale_price_levels'], '1');
            expect(settings['wholesale_packages'], '1');
            expect(settings['wholesale_a4'], '1');
            expect(settings['doc_format_invoice'], 'A4');
          });
        }

        if (language == 'tr') {
          test('Turkish: lira and KDV inside the prices', () async {
            expect(
              await scalar(
                db,
                "SELECT COUNT(*) FROM invoices WHERE tax_mode IS NOT 'INCLUDED' "
                'OR tax_breakdown IS NULL',
              ),
              0,
            );
            expect(
              await scalar(
                db,
                // (A few cents in the second currency can carry no tax.)
                'SELECT COUNT(*) FROM invoices WHERE tax_base_minor <= 0 '
                'AND total_minor > 0 AND currency_code = base_currency_code',
              ),
              0,
            );
            expect(
              await scalar(
                db,
                'SELECT COUNT(*) FROM invoice_items WHERE tax_rate_bp IS NULL',
              ),
              0,
            );
            final customer =
                (await db.query('customers', limit: 1)).single['name'] as String;
            expect(customer, matches(RegExp('[A-Za-zçğıöşüÇĞİÖŞÜ]')));
          });
        } else {
          test('no tax where the shop has none', () async {
            expect(
              await scalar(
                db,
                'SELECT COUNT(*) FROM invoices WHERE tax_mode IS NOT NULL '
                'OR tax_base_minor != 0',
              ),
              0,
            );
          });
        }

        test('the rent is a monthly expense, due again this month', () async {
          final repository = ExpenseRepository(db);
          final recurring = await repository.recurring();
          expect(recurring, hasLength(1));
          expect(recurring.single.categoryPresetKey, 'RENT');
          final due = await repository.dueRecurring(now: now);
          expect(due, hasLength(1));
          expect(due.single.month, '2026-12');
          // Every earlier month of the year has its rent.
          expect(
            await scalar(
              db,
              'SELECT COUNT(DISTINCT recurring_month) FROM expenses '
              'WHERE recurring_id = 1',
            ),
            11,
          );
        });
      });
    }
  }

  test('the same shop twice is the same shop', () async {
    Future<List<Map<String, Object?>>> run() async {
      // One after the other: an in-memory database is one per process.
      final database = await openTestDb();
      await DemoSeeder(
        type: DemoShopType.grocery,
        language: 'ar',
        cipher: CodeCipher(InMemoryKeyStore()),
        now: now,
      ).seed(database.db);
      final figures = [
        ...await database.db.rawQuery(
          'SELECT COUNT(*) AS n, SUM(total_base_minor) AS total, '
          'SUM(created_at % 100000) AS times FROM invoices',
        ),
        ...await database.db.rawQuery(
          'SELECT COUNT(*) AS n, SUM(cost_base_minor) AS cost, '
          'SUM(net_base_minor) AS net FROM invoice_items',
        ),
        ...await database.db.rawQuery(
          'SELECT COUNT(*) AS n, SUM(amount_base_minor * direction) AS owed '
          'FROM debt_transactions',
        ),
        ...await database.db.rawQuery(
          'SELECT COUNT(*) AS n, SUM(refund_base_minor) AS refund '
          'FROM invoice_returns',
        ),
        ...await database.db.rawQuery(
          'SELECT COUNT(*) AS n, SUM(amount_base_minor) AS spent FROM expenses',
        ),
      ];
      await database.close();
      return figures;
    }

    final first = await run();
    expect(first, await run());
  });

  test('a demo opened a minute after midnight is still a shop', () async {
    final database = await openTestDb();
    addTearDown(database.close);
    final night = DateTime(2026, 12, 5, 0, 1);
    final summary = await DemoSeeder(
      type: DemoShopType.cards,
      language: 'en',
      cipher: CodeCipher(InMemoryKeyStore()),
      now: night,
    ).seed(database.db);
    expect(summary.invoices, greaterThan(1500));
    expect(
      await scalar(database.db, 'SELECT MAX(created_at) FROM invoices'),
      lessThan(night.millisecondsSinceEpoch),
    );
    expect(await database.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('a sale made in the demo is saved like any other', () async {
    final database = await openTestDb();
    addTearDown(database.close);
    final db = database.db;
    final cipher = CodeCipher(InMemoryKeyStore());
    final summary = await DemoSeeder(
      type: DemoShopType.cards,
      language: 'ar',
      cipher: cipher,
      now: now,
    ).seed(db);
    // A card of the product that has stock, and a charger.
    final products = await db.query('products', orderBy: 'id');
    final card = products.firstWhere((p) => p['sold_from_code_stock'] == 1);
    final currencies = [
      for (final row in await db.query('currencies')) Currency.fromMap(row),
    ];
    final cart = const Cart().add(CartLine(
      productId: card['id'] as int,
      name: card['name'] as String,
      kind: ProductKind.service,
      unitPriceMinor: card['price_minor'] as int,
      priceCurrencyCode: card['currency_code'] as String,
      qtyThousandths: 1000,
      codeStock: true,
    ));
    final draft = Invoice.fromCart(
      cart: cart,
      ctx: CurrencyContext.of(currencies, baseCode: 'SYP'),
      createdAt: now,
    );
    final saved = await InvoiceRepository(db, codeCipher: cipher).save(
      draft,
      payment: SalePayment(paidMinor: draft.totalMinor),
    );
    expect(saved.invoiceNo, summary.invoices + 1);
    expect(saved.items.single.cost, isNotNull);
    expect(
      await scalar(
        db,
        'SELECT COUNT(*) FROM voucher_codes WHERE invoice_id = ?',
        [saved.id],
      ),
      1,
    );
  });
}
