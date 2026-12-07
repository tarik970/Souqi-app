/// DEMO MODE (app 1.2.0): fills a FRESH demo database with a believable shop
/// — products with costs, customers, a year of sales up to this minute,
/// debts and their payments, sold card codes, returns and expenses.
///
/// - DETERMINISTIC: one seeded [Random]; the same shop type, language and
///   day give the same shop.
/// - EXACT: every sale goes through the app's own money math — [Cart] and
///   [Invoice.fromCart] for the totals and the tax, [allocateNetBase] and
///   [snapshotCost] for what each line earned and cost — so the profit
///   reports, the statistics and the papers of the demo add up like those of
///   a real shop. The ledger is written in time order with running balances,
///   and the returns are made by the real `saveReturn`.
/// - FAST: everything is worked out in memory first and written in ONE
///   transaction, in batches.
///
/// It only ever writes to the database it is handed — the demo file.
library;

import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../../config/wholesale.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/format/region_format.dart';
import '../../core/money/exchange.dart';
import '../../core/security/code_cipher.dart';
import '../../core/utils/due_dates.dart';
import '../../core/utils/normalize.dart';
import '../../data/repositories/counter_repository.dart';
import '../../data/db/sync_schema.dart';
import '../../data/repositories/invoice_correction_repository.dart';
import '../../data/repositories/sync_repository.dart';
import '../../domain/models/cart.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/expense.dart';
import '../../domain/models/invoice.dart';
import '../../domain/models/invoice_return.dart';
import '../../domain/models/pricing.dart';
import '../../domain/models/product.dart';
import '../../domain/models/profit.dart';
import '../../domain/models/tax.dart';
import '../../domain/models/unit.dart';
import 'demo_catalog.dart';

/// What a seeding wrote.
class DemoSeedSummary {
  const DemoSeedSummary({
    required this.products,
    required this.customers,
    required this.invoices,
    required this.items,
    required this.ledgerEntries,
    required this.payments,
    required this.cardCodes,
    required this.expenses,
    required this.returns,
    required this.elapsed,
  });

  final int products;
  final int customers;
  final int invoices;
  final int items;
  final int ledgerEntries;
  final int payments;
  final int cardCodes;
  final int expenses;
  final int returns;
  final Duration elapsed;

  @override
  String toString() => 'DemoSeedSummary($products products, '
      '$customers customers, $invoices invoices, $items lines, '
      '$ledgerEntries ledger entries, $cardCodes codes, $expenses expenses, '
      '$returns returns, ${elapsed.inMilliseconds} ms)';
}

/// The days of sales a demo shop has behind it, today included.
const int demoDays = 365;

class _Cur {
  const _Cur(this.code, this.nameAr, this.nameEn, this.symbol, this.decimals,
      this.roundMinor);

  final String code;
  final String nameAr;
  final String nameEn;
  final String symbol;
  final int decimals;

  /// `currencies.price_round_minor`.
  final int roundMinor;
}

const _syp = _Cur('SYP', 'ليرة سورية', 'Syrian Pound', 'ل.س', 0, 100);
const _usd = _Cur('USD', 'دولار أمريكي', 'US Dollar', r'$', 2, 1);
const _try = _Cur('TRY', 'ليرة تركية', 'Turkish Lira', '₺', 2, 25);
const _eur = _Cur('EUR', 'يورو', 'Euro', '€', 2, 1);

/// A product of the demo shop, priced.
class _Prod {
  _Prod({
    required this.id,
    required this.def,
    required this.name,
    required this.code,
    required this.kind,
    required this.unitId,
    required this.unitName,
    required this.currency,
    required this.price,
    required this.level2,
    required this.cost,
    required this.card,
    required this.taxBp,
  });

  final int id;
  final DemoProduct def;
  final String name;
  final String code;
  final ProductKind kind;
  final int? unitId;
  final String? unitName;

  /// The currency of its price — and of its cost.
  final _Cur currency;
  final int price;
  final int? level2;
  final int? cost;

  /// Sold from code stock.
  final bool card;
  final int? taxBp;

  int? pkgId;
  int? pkgFactor;
  int? pkgPrice;
  int? pkgLevel2;
  int? pkgCost;

  /// The batch of its cards for each stretch of the year.
  final Map<int, _Batch> batches = {};
  int sold = 0;
}

class _Batch {
  _Batch({
    required this.id,
    required this.product,
    required this.createdAt,
    required this.costMinor,
    required this.costBaseMinor,
  });

  final int id;
  final _Prod product;
  final DateTime createdAt;
  final int costMinor;

  /// One card of it in the base currency, at the rate of its time.
  final int costBaseMinor;
  int count = 0;
}

class _Customer {
  _Customer({
    required this.id,
    required this.name,
    required this.phone,
    required this.address,
    required this.level2,
    required this.limit,
  });

  final int id;
  final String name;
  final String phone;
  final String? address;
  final bool level2;
  final int? limit;
  int balance = 0;
}

class _Account {
  _Account({
    required this.id,
    required this.customer,
    required this.number,
    required this.provider,
    required this.product,
  });

  final int id;
  final _Customer customer;
  final String number;
  final String provider;
  final _Prod product;
  int? lastRenewalAt;
  int? nextDueAt;
}

enum _EventKind { sale, payment, renewal, lastCredit }

class _Event {
  _Event(this.kind, this.minute, this.second, [this.index = 0]);

  final _EventKind kind;
  final int minute;
  final int second;

  /// The customer (a payment) or the account (a renewal).
  final int index;
}

class _ReturnPlan {
  _ReturnPlan({
    required this.invoiceId,
    required this.itemId,
    required this.qtyThousandths,
    required this.soldAt,
  });

  final int invoiceId;
  final int itemId;
  final int qtyThousandths;
  final DateTime soldAt;
  late DateTime at;
}

/// Seeds one demo shop. Use once, on a database that was just created.
class DemoSeeder {
  DemoSeeder({
    required this.type,
    required String language,
    this.cipher,
    DateTime? now,
    this.carried = const {},
  })  : language = demoLanguages.contains(language) ? language : 'en',
        now = (now ?? DateTime.now()).toLocal();

  final DemoShopType type;
  final String language;

  /// Encrypts the card codes of a cards shop — with the DEMO session's own
  /// key, never the shop's. Null = the card products sell without codes.
  final CodeCipher? cipher;

  /// "Now": the last sale of the demo is just before it.
  final DateTime now;

  /// Settings written as they are, over the demo's own (the real shop's
  /// printer, so the demo can print on it).
  final Map<String, String> carried;

  // ---- The shop ----------------------------------------------------------

  late final Random _rng =
      Random(20260105 + type.index * 7919 + demoLanguages.indexOf(language));

  _Cur get _base => switch (language) {
        'ar' => _syp,
        'tr' => _try,
        _ => _usd,
      };

  _Cur get _second => language == 'en' ? _eur : _usd;

  TaxConfig get _tax =>
      language == 'tr' ? const TaxConfig(enabled: true) : TaxConfig.off;

  /// The stretch of the year a day falls in: the second currency's rate —
  /// and the card batches — change from one to the next.
  static const int _steps = 12;

  int _stepOf(int day) => day * _steps ~/ demoDays;

  /// The second currency's rate to the base in [step]; the last one is
  /// what the currency table holds.
  RateFraction _secondRate(int step) => switch (language) {
        'ar' => RateFraction(10450 + 50 * step, 1),
        'tr' => RateFraction(3920 + 30 * step, 100),
        _ => RateFraction(1047 + 3 * step, 1000),
      };

  late final DateTime _today = DateTime(now.year, now.month, now.day);
  late final DateTime _start =
      DateTime(_today.year, _today.month, _today.day - (demoDays - 1));

  DateTime _dateOf(int day) =>
      DateTime(_start.year, _start.month, _start.day + day);

  static int _ms(DateTime moment) => moment.toUtc().millisecondsSinceEpoch;

  static int _roundTo(int value, int step) {
    final rounded = ((value + step ~/ 2) ~/ step) * step;
    return rounded < step ? step : rounded;
  }

  /// Two significant digits: 437 250 → 440 000.
  static int _nice(int value) {
    if (value < 100) return value < 1 ? 1 : value;
    var step = 1;
    while (value ~/ step >= 100) {
      step *= 10;
    }
    return _roundTo(value, step);
  }

  bool _isForeign(DemoProduct def) => def.foreign && language != 'en';

  int _retailPrice(DemoProduct def) {
    final local = def.local;
    if (local != null) {
      return switch (language) {
        'ar' => local.ar,
        'tr' => local.tr,
        _ => local.en,
      };
    }
    if (_isForeign(def)) return _roundTo(def.cents, 5);
    switch (language) {
      case 'ar':
        final value = def.cents * 110;
        return _roundTo(value, value < 50000 ? 500 : 1000);
      case 'tr':
        final value = def.cents * 425 ~/ 10;
        return _roundTo(value, value < 10000 ? 50 : 500);
      default:
        return _roundTo(def.cents, 5);
    }
  }

  /// The step a cost / a wholesale price / a carton price is rounded to.
  ({int cost, int level, int pack}) _stepsOf(_Cur currency) =>
      switch (currency.code) {
        'SYP' => (cost: 50, level: 100, pack: 500),
        'TRY' => (cost: 5, level: 10, pack: 50),
        _ => (cost: 1, level: 1, pack: 5),
      };

  /// What the shop pays for one unit: the price less its margin — and less
  /// the tax, where prices include it.
  int? _costOf(DemoProduct def, int price, _Cur currency) {
    if (!def.hasCost) return null;
    var numerator = price * (10000 - def.marginBp);
    var denominator = 10000;
    if (_tax.mode == TaxMode.included) {
      numerator *= 10000;
      denominator *= 10000 + _tax.rateFor(def.taxBp);
    }
    return _roundTo(numerator ~/ denominator, _stepsOf(currency).cost);
  }

  String _text(String ar, String en, String tr) => switch (language) {
        'ar' => ar,
        'tr' => tr,
        _ => en,
      };

  // ---- State of the run ---------------------------------------------------

  final List<_Prod> _products = [];
  final List<_Customer> _customers = [];
  final List<_Account> _accounts = [];
  final List<_Batch> _batches = [];
  final List<Map<String, Object?>> _invoiceRows = [];
  final List<Map<String, Object?>> _itemRows = [];
  final List<Map<String, Object?>> _ledgerRows = [];
  final List<Map<String, Object?>> _codeRows = [];
  final List<String> _codePlain = [];
  final List<_ReturnPlan> _returnCandidates = [];
  final Map<int, CurrencyContext> _contexts = {};
  late final List<int> _cumulativeWeights;
  late final Map<int, String> _unitNames;
  late final PriceLevel _retailLevel;
  late final PriceLevel _wholesaleLevel;
  int? _cartonUnitId;
  String? _cartonName;
  int _receiptNo = 0;
  int _payments = 0;
  int _grossProfitBase = 0;
  int _codeSeq = 0;

  /// The customers who buy on credit, and the two of them who stopped
  /// paying (their debts are overdue).
  static const int _debtors = 10;
  static const int _badPayersFrom = 8;
  static const int _badPayerCutoff = demoDays - 70;

  bool get _wholesale => type == DemoShopType.wholesale;

  CurrencyContext _contextOf(int step) => _contexts.putIfAbsent(step, () {
        final stamp = _dateOf(step * demoDays ~/ _steps);
        return CurrencyContext.of(
          [
            Currency(
              code: _base.code,
              nameAr: _base.nameAr,
              nameEn: _base.nameEn,
              symbol: _base.symbol,
              decimalPlaces: _base.decimals,
              rate: RateFraction.one,
              rateUpdatedAt: stamp,
            ),
            Currency(
              code: _second.code,
              nameAr: _second.nameAr,
              nameEn: _second.nameEn,
              symbol: _second.symbol,
              decimalPlaces: _second.decimals,
              rate: _secondRate(step),
              rateUpdatedAt: stamp,
              sortOrder: 1,
            ),
          ],
          baseCode: _base.code,
          // A pound shop shows the dollar total under its own.
          extraCodes: language == 'ar' ? [_second.code] : const [],
          tax: _tax,
        );
      });

  // ---- Seeding ------------------------------------------------------------

  Future<DemoSeedSummary> seed(Database db) async {
    final watch = Stopwatch()..start();
    final createdAt = _ms(DateTime(_start.year, _start.month, _start.day - 20));

    // What a fresh database already holds: the preset units and the
    // expense categories.
    final units = [
      for (final row in await db.query('units')) Unit.fromMap(row),
    ];
    _unitNames = {
      for (final unit in units) unit.id!: unit.nameFor(language),
    };
    final categories = {
      for (final row in await db.query('expense_categories'))
        if (row['preset_key'] != null)
          row['preset_key'] as String: row['id'] as int,
    };
    final levels = {
      for (final row in await db.query('price_levels')) row['id'] as int: row,
    };
    final extraUnits = <Map<String, Object?>>[];
    if (_wholesale) {
      var id = units.fold(0, (top, unit) => unit.id! > top ? unit.id! : top);
      // The two package units a wholesale shop starts with (a Turkish app
      // shows the seeded names in Turkish by itself).
      for (final (ar, en) in const [('كرتونة', 'carton'), ('شدّة', 'pack')]) {
        id++;
        final unit = Unit(id: id, nameAr: ar, nameEn: en, sortOrder: id);
        extraUnits.add({'id': id, ...unit.toMap()});
        _unitNames[id] = unit.nameFor(language);
        _cartonUnitId ??= id;
      }
      _cartonName = _unitNames[_cartonUnitId];
    }
    // The two price levels every database starts with.
    PriceLevel level(int id) => PriceLevel(
          id: id,
          nameAr: levels[id]?['name_ar'] as String? ?? '',
          nameEn: levels[id]?['name_en'] as String? ?? '',
        );
    _retailLevel = level(retailLevelId);
    _wholesaleLevel = level(2);

    _buildCatalog();
    _buildCustomers();
    _buildYear();
    final expenses = _buildExpenses(categories);
    _stockCards();

    // The card codes, encrypted with the demo's own key.
    final cipher = this.cipher;
    if (cipher != null && _codeRows.isNotEmpty) {
      final hash = await cipher.hasher();
      for (var i = 0; i < _codeRows.length; i++) {
        _codeRows[i]['code_cipher'] = await cipher.encrypt(_codePlain[i]);
        _codeRows[i]['code_hash'] = hash(_codePlain[i]);
      }
    }

    await db.transaction((txn) async {
      // A YEAR OF MADE-UP SALES IS NOT TWENTY THOUSAND CHANGES: the sync
      // triggers stand still while it is poured in. Every row is written
      // WITH its uuid, device and version (below) — once, at its final
      // size; whatever is left without one gets it at the end.
      final sync = SyncRepository(txn);
      final deviceNo = (await sync.identity())?.deviceNo;
      final stampedAt = DateTime.now().toUtc().millisecondsSinceEpoch;
      final uuidSource = Random();
      const syncTables = {...SyncSchema.tables};
      await txn.update('local_state', {'paused': 1}, where: 'id = 1');
      // Standing still is not enough for the big tables: every INSERT is
      // prepared with its table's insert trigger compiled in, used or not —
      // that alone doubled the time of the whole seed. They are taken away
      // for the load and put back as they were, inside this transaction.
      final setAside = await SyncSchema.setInsertTriggersAside(txn, const [
        'invoices',
        'invoice_items',
        'debt_transactions',
        'voucher_codes',
        'expenses',
      ]);
      var batch = txn.batch();
      var pending = 0;
      Future<void> flush() async {
        await batch.commit(noResult: true);
        batch = txn.batch();
        pending = 0;
      }

      // [replace]: a row a fresh database already has (its currencies, its
      // first settings, the invoice counter).
      Future<void> insert(
        String table,
        Map<String, Object?> row, {
        bool replace = false,
      }) async {
        if (syncTables.contains(table)) {
          row = {
            ...row,
            'uuid': SyncSchema.newUuid(
              at: DateTime.fromMillisecondsSinceEpoch(
                (row['created_at'] as int?) ?? stampedAt,
              ),
              random: uuidSource,
            ),
            'device_id': deviceNo?.toString(),
            'row_version': 1,
            'created_at': row['created_at'] ?? stampedAt,
            'updated_at': row['updated_at'] ?? stampedAt,
          };
        }
        batch.insert(
          table,
          row,
          conflictAlgorithm: replace ? ConflictAlgorithm.replace : null,
        );
        if (++pending >= 3000) await flush();
      }

      // -- Currencies: the base, the second one, and nothing else in use.
      final rateStamp = _ms(now);
      for (final (index, currency) in [_base, _second].indexed) {
        final rate =
            index == 0 ? RateFraction.one : _secondRate(_steps - 1);
        await insert('currencies', {
          'code': currency.code,
          'name_ar': currency.nameAr,
          'name_en': currency.nameEn,
          'symbol': currency.symbol,
          'decimal_places': currency.decimals,
          'rate_num': rate.numerator,
          'rate_den': rate.denominator,
          'rate_updated_at': rateStamp,
          'is_active': 1,
          'sort_order': index,
          'price_round_minor': currency.roundMinor,
        }, replace: true);
      }
      batch.rawUpdate(
        'UPDATE currencies SET is_active = 0, rate_updated_at = NULL, '
        'sort_order = 9 WHERE code NOT IN (?, ?)',
        [_base.code, _second.code],
      );

      // -- Settings.
      for (final MapEntry(:key, :value) in _settings().entries) {
        await insert('settings', {
          'key': key,
          'value': value,
          'updated_at': rateStamp,
        }, replace: true);
      }

      // -- Units.
      for (final row in extraUnits) {
        await insert('units', row);
      }

      // -- Products, their cartons and their wholesale prices.
      final favorites = ([..._products]
            ..sort((a, b) => b.def.weight.compareTo(a.def.weight)))
          .take(8)
          .map((product) => product.id)
          .toSet();
      for (final product in _products) {
        await insert('products', {
          'id': product.id,
          'name': product.name,
          'name_norm': normalizeName(product.name),
          'code': product.code,
          'barcode': product.kind == ProductKind.goods
              ? '8690000${product.id.toString().padLeft(6, '0')}'
              : null,
          'kind': product.kind.db,
          'unit_id': product.unitId,
          'price_minor': product.price,
          'currency_code': product.currency.code,
          'is_favorite': favorites.contains(product.id) ? 1 : 0,
          'is_active': 1,
          'requires_account': 0,
          'sold_from_code_stock': product.card ? 1 : 0,
          'low_stock_threshold': product.card ? 10 : null,
          'created_at': createdAt,
          'updated_at': createdAt,
          'tax_rate_bp': product.taxBp,
          'cost_minor': product.cost,
          'cost_currency_code':
              product.cost == null ? null : product.currency.code,
        });
      }
      for (final product in _products) {
        if (product.level2 != null) {
          await insert('product_level_prices', {
            'product_id': product.id,
            'level_id': _wholesaleLevel.id,
            'price_minor': product.level2,
          });
        }
        if (product.pkgId == null) continue;
        await insert('product_packages', {
          'id': product.pkgId,
          'product_id': product.id,
          'unit_id': _cartonUnitId,
          'factor_thousandths': product.pkgFactor,
          'barcode': null,
          'price_minor': product.pkgPrice,
          'round_price': 0,
          'sort_order': 0,
          'created_at': createdAt,
          'cost_minor': product.pkgCost,
        });
        await insert('package_level_prices', {
          'package_id': product.pkgId,
          'level_id': _wholesaleLevel.id,
          'price_minor': product.pkgLevel2,
        });
      }

      // -- Customers and their accounts.
      for (final customer in _customers) {
        await insert('customers', {
          'id': customer.id,
          'name': customer.name,
          'name_norm': normalizeName(customer.name),
          'phone': customer.phone,
          'phone_norm': normalizePhone(customer.phone),
          'notes': null,
          'is_active': 1,
          'created_at': createdAt,
          'credit_limit_base_minor': customer.limit,
          'default_due_days': null,
          'price_level_id': customer.level2 ? _wholesaleLevel.id : null,
          'address': customer.address,
        });
      }
      for (final account in _accounts) {
        await insert('customer_accounts', {
          'id': account.id,
          'customer_id': account.customer.id,
          'account_number': account.number,
          'account_number_norm': normalizeCode(account.number),
          'label': null,
          'provider': account.provider,
          'default_product_id': account.product.id,
          'renewal_days': 30,
          'last_renewal_at': account.lastRenewalAt,
          'next_due_at': account.nextDueAt,
          'notes': null,
          'is_active': 1,
          'created_at': createdAt,
        });
      }

      // -- The year: invoices, their lines, the cards they handed out, the
      // ledger.
      for (final row in _invoiceRows) {
        await insert('invoices', row);
      }
      for (final row in _itemRows) {
        await insert('invoice_items', row);
      }
      for (final cards in _batches) {
        await insert('voucher_batches', {
          'id': cards.id,
          'product_id': cards.product.id,
          'created_at': _ms(cards.createdAt),
          'code_count': cards.count,
          'cost_per_card_minor': cards.costMinor,
          'cost_currency_code': cards.product.currency.code,
          'note': null,
          'expiry_at': null,
        });
      }
      if (cipher != null) {
        for (final row in _codeRows) {
          await insert('voucher_codes', row);
        }
      }
      for (final row in _ledgerRows) {
        await insert('debt_transactions', row);
      }

      // -- Expenses.
      for (final row in expenses.recurring) {
        await insert('recurring_expenses', row);
      }
      for (final row in expenses.rows) {
        await insert('expenses', row);
      }

      // -- The counters, ahead of every number handed out.
      await insert('counters', {
        'name': CounterRepository.invoiceNo,
        'value': _invoiceRows.length,
      }, replace: true);
      await insert('counters', {
        'name': CounterRepository.receiptNo,
        'value': _receiptNo,
      }, replace: true);
      await flush();
      await SyncSchema.putInsertTriggersBack(txn, setAside);
      await sync.fillMissing();
      await txn.update('local_state', {'paused': 0}, where: 'id = 1');
    });

    // The returns, made the way the app makes them.
    final returns = await _makeReturns(db);

    watch.stop();
    return DemoSeedSummary(
      products: _products.length,
      customers: _customers.length,
      invoices: _invoiceRows.length,
      items: _itemRows.length,
      ledgerEntries: _ledgerRows.length,
      payments: _payments,
      cardCodes: cipher == null ? 0 : _codeRows.length,
      expenses: expenses.rows.length,
      returns: returns,
      elapsed: watch.elapsed,
    );
  }

  Map<String, String> _settings() {
    final format = switch (language) {
      'ar' => const RegionFormat(weekStart: WeekStart.saturday),
      'tr' => const RegionFormat(
          dateStyle: DateStyle.dmyDot,
          weekStart: WeekStart.monday,
        ),
      _ => const RegionFormat(),
    };
    return {
      SettingsKeys.baseCurrencyCode: _base.code,
      SettingsKeys.appLanguage: language,
      SettingsKeys.invoiceLanguage: language,
      SettingsKeys.shopType: type.db,
      SettingsKeys.setupDone: '1',
      SettingsKeys.shopName: demoShopName(type, language),
      SettingsKeys.headerText: demoShopHeader(language),
      SettingsKeys.footerText: demoShopFooter(language),
      SettingsKeys.country: _text('SY', 'OTHER', 'TR'),
      SettingsKeys.defaultCountryCode: demoCountryCode(language),
      ...format.toMap(),
      // Everything the demo is there to show.
      SettingsKeys.profitEnabled: '1',
      SettingsKeys.warnBelowCost: '1',
      SettingsKeys.priceCheckEnabled: '1',
      SettingsKeys.showPreviousBalance: '1',
      SettingsKeys.showNewBalance: '1',
      // No printer is set up in a demo: papers are shared.
      SettingsKeys.outputMode: 'SHARE',
      if (language == 'ar')
        SettingsKeys.extraTotalCurrencies: jsonEncode([_second.code]),
      if (language == 'tr') ...{
        ..._tax.toMap(),
        SettingsKeys.bizTaxNumber: '1234567890',
        SettingsKeys.bizTaxOffice: 'Çarşı V.D.',
        SettingsKeys.bizAddress: demoShopHeader(language),
      },
      if (_wholesale) ...{
        SettingsKeys.wholesalePriceLevels: '1',
        SettingsKeys.wholesalePackages: '1',
        SettingsKeys.wholesaleA4: '1',
        SettingsKeys.docFormatInvoice: DocumentFormat.a4.db,
        SettingsKeys.docFormatStatement: DocumentFormat.a4.db,
      },
      ...carried,
    };
  }

  // ---- Catalog ------------------------------------------------------------

  void _buildCatalog() {
    final defs = demoProducts(type);
    var packageId = 0;
    var total = 0;
    final cumulative = <int>[];
    for (final (index, def) in defs.indexed) {
      final currency = _isForeign(def) ? _second : _base;
      final steps = _stepsOf(currency);
      final price = _retailPrice(def);
      final cost = _costOf(def, price, currency);
      final goods = def.kind == DemoKind.goods;
      final product = _Prod(
        id: index + 1,
        def: def,
        name: def.name(language),
        code: '${101 + index}',
        kind: goods ? ProductKind.goods : ProductKind.service,
        unitId: goods ? def.unit.presetId : null,
        unitName: goods ? _unitNames[def.unit.presetId] : null,
        currency: currency,
        price: price,
        level2:
            _wholesale ? _roundTo(price * 96 ~/ 100, steps.level) : null,
        cost: cost,
        card: def.kind == DemoKind.card && cipher != null,
        taxBp: _tax.enabled ? def.taxBp : null,
      );
      final packOf = def.packOf;
      if (_wholesale && packOf != null) {
        product
          ..pkgId = ++packageId
          ..pkgFactor = packOf * 1000
          ..pkgPrice = _roundTo(price * packOf * 98 ~/ 100, steps.pack)
          ..pkgLevel2 = _roundTo(price * packOf * 955 ~/ 1000, steps.pack)
          ..pkgCost = def.packHasOwnCost && cost != null
              ? _roundTo(cost * packOf * 97 ~/ 100, steps.cost)
              : null;
      }
      _products.add(product);
      total += def.weight;
      cumulative.add(total);
    }
    _cumulativeWeights = cumulative;
  }

  void _buildCustomers() {
    final people = demoCustomers(language);
    for (final (index, (name, address)) in people.indexed) {
      _customers.add(_Customer(
        id: index + 1,
        name: name,
        phone: demoPhone(language, index),
        address: _wholesale || index.isEven ? address : null,
        level2: _wholesale && index < 14,
        // One customer has a credit limit: about 150 dollars.
        limit: index == 3 ? _nice(_fromCents(15000)) : null,
      ));
    }
    if (type != DemoShopType.cards) return;
    final packs = [
      for (final product in _products)
        if (product.card && product.name.contains('GB') ||
            product.card && product.name.contains('غيغا'))
          product,
    ];
    if (packs.isEmpty) return;
    for (var i = 0; i < 8; i++) {
      _accounts.add(_Account(
        id: i + 1,
        customer: _customers[i],
        number: '0011${(204817 + i * 37199) % 1000000}'.padRight(10, '0'),
        provider: i.isEven
            ? _text('نت بلس', 'FastNet', 'HızlıNet')
            : _text('سريع نت', 'CityLine', 'AnaNet'),
        product: packs[i % packs.length],
      ));
    }
  }

  /// An amount of US cents in minor units of the base currency, today.
  int _fromCents(int cents) => switch (language) {
        'ar' => cents * 110,
        'tr' => cents * 425 ~/ 10,
        _ => cents,
      };

  // ---- The year -----------------------------------------------------------

  void _buildYear() {
    // When each account is renewed: about every 30 days — and the last two
    // accounts stopped 45 days ago, so they are overdue.
    final renewals = <int, List<int>>{};
    for (final (index, account) in _accounts.indexed) {
      final last = index >= _accounts.length - 2 ? demoDays - 45 : demoDays;
      for (var day = (index * 4 + 2) % 30;
          day < last;
          day += 28 + _rng.nextInt(5)) {
        renewals.putIfAbsent(day, () => []).add(account.id - 1);
      }
    }

    final perDay = switch (type) {
      DemoShopType.grocery => 16.0,
      DemoShopType.cards => 11.0,
      DemoShopType.wholesale => 7.0,
    };
    const open = 7 * 60 + 30;
    const close = 21 * 60 + 30;
    final nowMinute = now.hour * 60 + now.minute;

    for (var day = 0; day < demoDays; day++) {
      final date = _dateOf(day);
      final isToday = day == demoDays - 1;
      var from = open;
      var until = close;
      var share = 1.0;
      if (isToday) {
        if (nowMinute <= open + 30) from = 0;
        if (nowMinute < until) until = nowMinute;
        if (until - from < 2) continue;
        share = (until - from) / (close - open);
        if (share > 1) share = 1;
      }
      int minute() {
        final spread = (_rng.nextDouble() + _rng.nextDouble()) / 2;
        return from + (spread * (until - from)).floor();
      }

      // The quiet day of the week, and a shop that grew over the year.
      final quiet = language == 'ar' ? DateTime.friday : DateTime.sunday;
      final busy = language == 'ar' ? DateTime.thursday : DateTime.saturday;
      final weekday = date.weekday == quiet
          ? 0.55
          : (date.weekday == busy ? 1.25 : 1.0);
      final trend = 0.85 + 0.3 * day / (demoDays - 1);
      final noise = 0.8 + 0.4 * _rng.nextDouble();
      var count = (perDay * weekday * trend * noise * share).round();
      if (isToday && count < 2) count = 2;

      final events = <_Event>[
        for (var i = 0; i < count; i++)
          _Event(_EventKind.sale, minute(), _rng.nextInt(60)),
      ];
      for (var i = 0; i < _debtors; i++) {
        if (i >= _badPayersFrom && day >= _badPayerCutoff) continue;
        if (_rng.nextDouble() < 0.09) {
          events.add(_Event(_EventKind.payment, minute(), _rng.nextInt(60), i));
        }
      }
      // The last thing the two who stopped paying did: buy on credit.
      if (day == _badPayerCutoff) {
        for (var i = _badPayersFrom; i < _debtors; i++) {
          events.add(
            _Event(_EventKind.lastCredit, minute(), _rng.nextInt(60), i),
          );
        }
      }
      for (final account in renewals[day] ?? const <int>[]) {
        events.add(
          _Event(_EventKind.renewal, minute(), _rng.nextInt(60), account),
        );
      }
      events.sort((a, b) {
        final byMinute = a.minute.compareTo(b.minute);
        return byMinute != 0 ? byMinute : a.second.compareTo(b.second);
      });

      for (final event in events) {
        final at = DateTime(
          date.year,
          date.month,
          date.day,
          0,
          event.minute,
          event.second,
        );
        switch (event.kind) {
          case _EventKind.sale:
            _sale(day, at);
          case _EventKind.renewal:
            _sale(day, at, account: _accounts[event.index]);
          case _EventKind.lastCredit:
            _sale(day, at, onCredit: _customers[event.index]);
          case _EventKind.payment:
            _payment(_customers[event.index], at);
        }
      }
    }
  }

  _Prod _pickProduct() {
    final roll = _rng.nextInt(_cumulativeWeights.last);
    for (var i = 0; i < _cumulativeWeights.length; i++) {
      if (roll < _cumulativeWeights[i]) return _products[i];
    }
    return _products.last;
  }

  int _pickCount(List<int> weights) {
    var roll = _rng.nextInt(weights.fold(0, (sum, w) => sum + w));
    for (var i = 0; i < weights.length; i++) {
      roll -= weights[i];
      if (roll < 0) return i;
    }
    return 0;
  }

  _Customer? _pickCustomer(int day) {
    final attach = switch (type) {
      DemoShopType.grocery => 0.22,
      DemoShopType.cards => 0.3,
      DemoShopType.wholesale => 0.8,
    };
    if (_rng.nextDouble() >= attach) return null;
    if (_rng.nextDouble() < 0.6) {
      final index = _rng.nextInt(_debtors);
      // The two who stopped paying stopped coming, too.
      if (index < _badPayersFrom || day <= _badPayerCutoff) {
        return _customers[index];
      }
    }
    return _customers[_debtors + _rng.nextInt(_customers.length - _debtors)];
  }

  /// One sale. [account]: a renewal of that account. [onCredit]: to that
  /// customer, with nothing paid.
  void _sale(int day, DateTime at, {_Account? account, _Customer? onCredit}) {
    final step = _stepOf(day);
    final ctx = _contextOf(step);
    final customer = onCredit ?? account?.customer ?? _pickCustomer(day);
    final level2 = customer != null && customer.level2;

    // -- What is sold.
    final picked = <_Prod>[];
    if (account != null) {
      picked.add(account.product);
    } else {
      final lines = switch (type) {
        DemoShopType.grocery => 1 + _pickCount(const [18, 26, 24, 16, 10, 6]),
        DemoShopType.cards => 1 + _pickCount(const [70, 24, 6]),
        DemoShopType.wholesale => 2 + _pickCount(const [10, 22, 26, 20, 14, 8]),
      };
      for (var tries = 0; picked.length < lines && tries < 40; tries++) {
        final product = _pickProduct();
        if (!picked.contains(product)) picked.add(product);
      }
    }
    var cart = Cart(priceLevelId: _wholesale && level2 ? 2 : null);
    final packaged = <bool>[];
    for (final product in picked) {
      final byPackage = product.pkgId != null &&
          _rng.nextDouble() < (level2 ? 0.8 : 0.35);
      packaged.add(byPackage);
      final int qty;
      if (byPackage) {
        qty = (level2 ? 2 + _rng.nextInt(9) : 1 + _rng.nextInt(4)) * 1000;
      } else if (product.card) {
        qty = (1 + _pickCount(const [85, 12, 3])) * 1000;
      } else if (product.kind == ProductKind.service) {
        qty = 1000;
      } else if (_wholesale) {
        qty = (product.def.unit == DemoUnit.kg
                ? 5 + _rng.nextInt(21)
                : 6 + _rng.nextInt(19)) *
            1000;
      } else if (product.def.unit == DemoUnit.kg) {
        qty = const [250, 500, 500, 1000, 1000, 1000, 1500, 2000, 3000][
            _rng.nextInt(9)];
      } else if (type == DemoShopType.cards) {
        qty = 1000;
      } else {
        qty = (1 + _pickCount(const [60, 28, 12])) * 1000;
      }
      final price = byPackage
          ? (level2 ? product.pkgLevel2! : product.pkgPrice!)
          : (level2 ? product.level2 ?? product.price : product.price);
      cart = cart.add(CartLine(
        productId: product.id,
        name: product.name,
        code: product.code,
        kind: product.kind,
        unitId: byPackage ? _cartonUnitId : product.unitId,
        unitName: byPackage ? _cartonName : product.unitName,
        unitPriceMinor: price,
        priceCurrencyCode: product.currency.code,
        qtyThousandths: qty,
        listPriceMinor: price,
        listCurrencyCode: product.currency.code,
        listUnitId: byPackage ? _cartonUnitId : product.unitId,
        codeStock: product.card,
        packageId: byPackage ? product.pkgId : null,
        packageFactorThousandths: byPackage ? product.pkgFactor : null,
        baseUnitName: byPackage ? product.unitName : null,
        taxRateBp: product.taxBp,
      ));
    }

    // -- How it is paid: on credit only by the customers who do that, and
    // only in the shop's own currency.
    final debtor = customer != null &&
        account == null &&
        customer.id <= _debtors &&
        (onCredit != null ||
            _rng.nextDouble() <
                switch (type) {
                  DemoShopType.grocery => 0.55,
                  DemoShopType.cards => 0.35,
                  DemoShopType.wholesale => 0.6,
                });
    if (!debtor && account == null && _rng.nextDouble() < 0.03) {
      cart = cart.withInvoiceCurrency(_second.code);
    }
    if (_rng.nextDouble() < 0.08) {
      if (_rng.nextDouble() < 0.6 || cart.invoiceCurrencyCode != null) {
        cart = cart.withDiscount(
          Discount.percent(_rng.nextBool() ? 500 : 1000),
        );
      } else {
        // Rounds the total down to a round figure.
        final subtotal = computeCartTotals(cart, ctx).subtotalMinor;
        final round = _stepsOf(_base).pack * 10;
        final off = subtotal % round;
        if (off > 0 && off * 12 < subtotal) {
          cart = cart.withDiscount(Discount.amount(off));
        }
      }
    }

    var invoice = Invoice.fromCart(
      cart: cart,
      ctx: ctx,
      createdAt: at,
      customerId: customer?.id,
      customerName: customer?.name,
      customerPhone: customer?.phone,
      accountId: account?.id,
      accountNumber: account?.number,
      accountProvider: account?.provider,
      priceLevel: _wholesale
          ? (level2 ? _wholesaleLevel : _retailLevel)
          : null,
      priceLevelName: _wholesale
          ? (level2 ? _wholesaleLevel : _retailLevel).nameFor(language)
          : null,
      customerAddress: _wholesale ? customer?.address : null,
    );

    final id = _invoiceRows.length + 1;
    var paid = invoice.totalMinor;
    final prev = customer?.balance;
    if (debtor && invoice.totalMinor > 0) {
      // Nothing down, or a round part of it.
      if (onCredit == null && _rng.nextDouble() < 0.3) {
        final part = invoice.totalMinor * (30 + _rng.nextInt(31)) ~/ 100;
        final step = _stepsOf(_base).pack;
        paid = part - part % step;
      } else {
        paid = 0;
      }
      final debt = invoice.totalMinor - paid;
      final limit = customer.limit;
      if (limit != null && customer.balance + debt > limit) {
        // Over the limit: this one is paid in cash.
        paid = invoice.totalMinor;
      } else {
        customer.balance += debt;
        _ledgerRows.add({
          'customer_id': customer.id,
          'type': 'DEBT',
          'direction': 1,
          'amount_base_minor': debt,
          'due_at': _ms(nextDueAfter(at, 30)),
          'invoice_id': id,
          'invoice_no': id,
          'created_at': _ms(at),
          'recorded_at': _ms(at),
        });
      }
    }
    invoice = invoice.copyWith(
      paidMinor: paid,
      creditUsedMinor: 0,
      prevBalanceBaseMinor: prev,
      newBalanceBaseMinor: customer?.balance,
    );

    final row = {'id': id, ...invoice.toRow(invoiceNo: id)};
    if (invoice.renewsAccount) {
      row['renewal_prev_stored'] = 1;
      row['prev_last_renewal_at'] = account!.lastRenewalAt;
      row['prev_next_due_at'] = account.nextDueAt;
      account
        ..lastRenewalAt = _ms(at)
        ..nextDueAt = _ms(nextDueAfter(at, 30));
    }
    _invoiceRows.add(row);

    // -- The lines, with what each earned and cost.
    final nets = allocateNetBase(
      lines: [
        for (final item in invoice.items)
          (item.lineTotalMinor, item.taxRateBp ?? 0),
      ],
      netBaseMinor: invoice.totalBaseMinor - invoice.taxBaseMinor,
      taxMode: invoice.tax?.mode,
    );
    final cashSale = paid == invoice.totalMinor &&
        (customer == null || customer.id > _debtors) &&
        invoice.currencyCode == invoice.baseCurrencyCode;
    for (var i = 0; i < invoice.items.length; i++) {
      final item = invoice.items[i];
      final product = picked[i];
      final itemId = _itemRows.length + 1;
      final CostSnapshot? cost;
      if (product.card) {
        final cards = item.qtyThousandths ~/ 1000;
        final batch = _batchOf(product, step);
        cost = CostSnapshot(
          currencyCode: _base.code,
          rate: RateFraction.one,
          basis: CostBasis.codes,
          baseMinor: batch.costBaseMinor * cards,
        );
        final priceBase = convertMinor(
          amountMinor: item.origUnitPriceMinor,
          fromDecimals: product.currency.decimals,
          fromRate: item.origRate,
          toDecimals: _base.decimals,
          toRate: RateFraction.one,
        );
        for (var card = 0; card < cards; card++) {
          _addCode(batch, {
            'status': 'SOLD',
            'status_changed_at': _ms(at),
            'sold_at': _ms(at),
            'invoice_id': id,
            'invoice_item_id': itemId,
            'sold_invoice_no': id,
            'sold_customer_id': customer?.id,
            'sold_customer_name': customer?.name,
            'sold_account_number': account?.number,
            'sold_price_base_minor': priceBase,
            'sold_cost_base_minor': batch.costBaseMinor,
          });
        }
        product.sold += cards;
      } else if (product.cost != null) {
        final own = product.pkgCost;
        cost = snapshotCost(
          cost: ProductCost(
            costMinor: product.cost,
            currencyCode: product.currency.code,
            packageCosts: {
              if (own != null && item.packageId != null) item.packageId!: own,
            },
          ),
          packageId: item.packageId,
          qtyThousandths: item.qtyThousandths,
          baseQtyThousandths: item.baseQtyThousandths,
          costDecimals: product.currency.decimals,
          costRate: product.currency.code == _base.code
              ? RateFraction.one
              : _secondRate(step),
          baseDecimals: _base.decimals,
        );
      } else {
        cost = null;
      }
      if (cost != null) _grossProfitBase += nets[i] - cost.baseMinor;
      _itemRows.add({
        'id': itemId,
        ...item
            .withProfit(cost: cost, netBaseMinor: nets[i])
            .toRow(invoiceId: id, sortOrder: i),
      });
      // Something that could come back: goods of a sale paid in cash.
      if (cashSale &&
          product.kind == ProductKind.goods &&
          _rng.nextDouble() < 0.04) {
        _returnCandidates.add(_ReturnPlan(
          invoiceId: id,
          itemId: itemId,
          qtyThousandths: item.qtyThousandths,
          soldAt: at,
        ));
      }
    }
  }

  void _payment(_Customer customer, DateTime at) {
    if (customer.balance <= 0) return;
    var amount = customer.balance;
    if (_rng.nextDouble() >= 0.45) {
      final part = _nice(customer.balance * (50 + _rng.nextInt(31)) ~/ 100);
      if (part > 0 && part < amount) amount = part;
    }
    final method = const ['CASH', 'CASH', 'CASH', 'CASH', 'TRANSFER', 'OTHER'][
        _pickCount(const [40, 20, 15, 5, 17, 3])];
    _ledgerRows.add({
      'customer_id': customer.id,
      'type': 'PAYMENT',
      'direction': -1,
      'amount_base_minor': amount,
      'payment_method': method,
      'receipt_no': ++_receiptNo,
      'balance_before_base_minor': customer.balance,
      'created_at': _ms(at),
      'recorded_at': _ms(at),
    });
    customer.balance -= amount;
    _payments++;
  }

  // ---- Cards --------------------------------------------------------------

  _Batch _batchOf(_Prod product, int step) =>
      product.batches.putIfAbsent(step, () {
        // The first batches of the year were a little cheaper.
        final full = product.cost ?? product.price;
        final cost = step < 4
            ? _roundTo(full * 98 ~/ 100, _stepsOf(product.currency).cost)
            : full;
        final batch = _Batch(
          id: _batches.length + 1,
          product: product,
          createdAt: DateTime(
            _start.year,
            _start.month,
            _start.day + step * demoDays ~/ _steps - 1,
            9,
          ),
          costMinor: cost,
          costBaseMinor: convertMinor(
            amountMinor: cost,
            fromDecimals: product.currency.decimals,
            fromRate: product.currency.code == _base.code
                ? RateFraction.one
                : _secondRate(step),
            toDecimals: _base.decimals,
            toRate: RateFraction.one,
          ),
        );
        _batches.add(batch);
        return batch;
      });

  void _addCode(_Batch batch, Map<String, Object?> state) {
    final seq = ++_codeSeq;
    batch.count++;
    _codePlain.add(
      ((seq * 982451653 + 7919) % 100000000000000).toString().padLeft(14, '0'),
    );
    _codeRows.add({
      'product_id': batch.product.id,
      'batch_id': batch.id,
      'serial': 'D${seq.toString().padLeft(6, '0')}',
      'expiry_at': null,
      'created_at': _ms(batch.createdAt),
      ...state,
    });
  }

  /// What is on the shelf today: cards of the latest batch — and one card
  /// that is nearly sold out, so the low-stock warning shows.
  void _stockCards() {
    var first = true;
    for (final product in _products) {
      if (!product.card) continue;
      final batch = _batchOf(product, _steps - 1);
      final count = first ? 3 : 14 + _rng.nextInt(40);
      first = false;
      for (var i = 0; i < count; i++) {
        _addCode(batch, {'status': 'AVAILABLE'});
      }
    }
  }

  // ---- Expenses -----------------------------------------------------------

  ({List<Map<String, Object?>> recurring, List<Map<String, Object?>> rows})
      _buildExpenses(Map<String, int> categories) {
    final rent = categories['RENT'];
    final electricity = categories['ELECTRICITY'];
    final salaries = categories['SALARIES'];
    final transport = categories['TRANSPORT'];
    final other = categories['OTHER'];
    if (rent == null ||
        electricity == null ||
        salaries == null ||
        transport == null ||
        other == null) {
      return (recurring: const [], rows: const []);
    }
    // A shop that earns: its expenses are a good half of its gross profit.
    final floor = _fromCents(20000);
    final monthly = _grossProfitBase ~/ 12 * 55 ~/ 100;
    final budget = monthly < floor ? floor : monthly;
    final rows = <Map<String, Object?>>[];

    void add(
      DateTime at,
      int category,
      int amountBase, {
      String? note,
      bool drawer = false,
      bool recurring = false,
      _Cur? currency,
    }) {
      if (at.isBefore(_start) || !at.isBefore(now)) return;
      final paidIn = currency ?? _base;
      var amount = _nice(amountBase);
      var rate = RateFraction.one;
      var base = amount;
      if (paidIn.code != _base.code) {
        // Paid in the second currency, at the rate of its day.
        final day = at.difference(_start).inDays;
        rate = _secondRate(_stepOf(day < 0 ? 0 : min(day, demoDays - 1)));
        amount = _roundTo(
          convertMinor(
            amountMinor: amountBase,
            fromDecimals: _base.decimals,
            fromRate: RateFraction.one,
            toDecimals: paidIn.decimals,
            toRate: rate,
          ),
          500,
        );
        base = toBaseMinor(
          amountMinor: amount,
          fromDecimals: paidIn.decimals,
          fromRate: rate,
          baseDecimals: _base.decimals,
        );
      }
      rows.add({
        'category_id': category,
        'amount_minor': amount,
        'currency_code': paidIn.code,
        'rate_num': rate.numerator,
        'rate_den': rate.denominator,
        'amount_base_minor': base,
        'spent_at': _ms(at),
        'note': note,
        'from_drawer': drawer ? 1 : 0,
        'recurring_id': recurring ? 1 : null,
        'recurring_month': recurring ? expenseMonthKey(at) : null,
        'created_at': _ms(at),
        'updated_at': _ms(at),
      });
    }

    // In a pound shop the rent is agreed in dollars.
    final rentCurrency = language == 'ar' ? _second : _base;
    final rentBase = budget * 38 ~/ 100;
    final rentNote = _text('إيجار المحل', 'Shop rent', 'Dükkân kirası');
    for (var month = DateTime(_start.year, _start.month);
        !month.isAfter(_today);
        month = DateTime(month.year, month.month + 1)) {
      double vary(double spread) => 1 - spread + 2 * spread * _rng.nextDouble();
      DateTime on(int day, int hour) =>
          DateTime(month.year, month.month, day, hour, _rng.nextInt(60));
      // This month's rent is left for the reminder to ask about.
      final thisMonth =
          month.year == _today.year && month.month == _today.month;
      if (!thisMonth) {
        add(
          on(1, 10),
          rent,
          rentBase,
          note: rentNote,
          recurring: true,
          currency: rentCurrency,
        );
      }
      add(on(12, 14), electricity, (budget * 12 / 100 * vary(0.2)).round());
      add(
        on(28, 18),
        salaries,
        budget * 34 ~/ 100,
        note: _text('راتب العامل', "Helper's wage", 'Çalışan maaşı'),
      );
      for (final day in const [4, 11, 18, 25]) {
        add(
          on(day, 11),
          transport,
          (budget * 9 / 400 * vary(0.3)).round(),
          note: _text('نقل بضاعة', 'Goods delivery', 'Mal nakliyesi'),
          drawer: true,
        );
      }
      for (final day in const [15, 22]) {
        add(
          on(day, 16),
          other,
          (budget * 7 / 200 * vary(0.4)).round(),
          note: _text(
            'أكياس ومواد تنظيف',
            'Bags and cleaning supplies',
            'Poşet ve temizlik malzemesi',
          ),
          drawer: true,
        );
      }
    }
    rows.sort(
      (a, b) => (a['spent_at'] as int).compareTo(b['spent_at'] as int),
    );

    // The template of the rent, in the currency it is paid in.
    var rentAmount = _nice(rentBase);
    if (rentCurrency.code != _base.code) {
      rentAmount = _roundTo(
        convertMinor(
          amountMinor: rentBase,
          fromDecimals: _base.decimals,
          fromRate: RateFraction.one,
          toDecimals: rentCurrency.decimals,
          toRate: _secondRate(_steps - 1),
        ),
        500,
      );
    }
    return (
      recurring: [
        {
          'id': 1,
          'category_id': rent,
          'amount_minor': rentAmount,
          'currency_code': rentCurrency.code,
          'note': rentNote,
          'from_drawer': 0,
          'day_of_month': 1,
          'is_active': 1,
          'start_month': expenseMonthKey(_start),
          'created_at': _ms(_start),
        },
      ],
      rows: rows,
    );
  }

  // ---- Returns ------------------------------------------------------------

  Future<int> _makeReturns(Database db) async {
    if (_returnCandidates.isEmpty) return 0;
    final plans = <_ReturnPlan>[];
    // The last candidates first — so the last days have a return to show —
    // then a spread over the year.
    final recent = _returnCandidates.reversed.take(2).toList();
    final rest = [..._returnCandidates]
      ..removeWhere(recent.contains)
      ..shuffle(_rng);
    for (final plan in [...recent, ...rest.take(34)]) {
      final later = recent.contains(plan)
          ? Duration(minutes: 20 + _rng.nextInt(60))
          : Duration(hours: 1 + _rng.nextInt(70), minutes: _rng.nextInt(60));
      var at = plan.soldAt.add(later);
      if (!at.isBefore(now)) {
        at = plan.soldAt.add(const Duration(minutes: 1));
        if (!at.isBefore(now)) continue;
      }
      plans.add(plan..at = at);
    }
    plans.sort((a, b) => a.at.compareTo(b.at));
    final reasons = [
      _text('تالف', 'Damaged', 'Hasarlı'),
      _text('منتهي الصلاحية', 'Expired', 'Son kullanma tarihi geçmiş'),
      _text('الزبون غيّر رأيه', 'Customer changed their mind',
          'Müşteri vazgeçti'),
    ];
    final repository = InvoiceCorrectionRepository(db, codeCipher: cipher);
    for (final plan in plans) {
      // Whole units of it, or the whole line.
      var qty = plan.qtyThousandths;
      if (qty >= 2000 && qty % 1000 == 0 && _rng.nextBool()) {
        qty = (1 + _rng.nextInt(qty ~/ 1000 - 1)) * 1000;
      }
      await repository.saveReturn(
        ReturnDraft(
          invoiceId: plan.invoiceId,
          lines: [
            ReturnLineRequest(invoiceItemId: plan.itemId, qtyThousandths: qty),
          ],
          method: RefundMethod.cash,
          reason: reasons[_rng.nextInt(reasons.length)],
        ),
        now: plan.at,
      );
    }
    return plans.length;
  }
}
