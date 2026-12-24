import 'dart:convert';
import 'dart:math';

import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/vouchers/code_import.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/average_costs.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/data/sync/field_copy.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'place_sim.dart';
import 'purchase_sim.dart';
import 'stock_sim.dart';

/// A SHOP AT WORK, AT RANDOM: what the owner and the cashiers of a Hub do
/// in a day, one step at a time — every kind of row, every kind of change
/// the database allows (and attempts at some it refuses), chosen by a
/// seeded generator so that a failing run can be run again.
///
/// ON A CLIENT ([client]; app 1.4b) the steps are what the app lets a
/// counter do: sell (for cash and on credit), void and return its own
/// sales, take payments, record expenses, run its shift, add products and
/// customers and change prices — and (app 1.4.2) sell the card codes it was
/// handed. What only the main device does (deleting invoices, users, roles,
/// units, loading card codes, the shop's settings) is left to the Hub.
///
/// STOCK ([stock]; app 2.0.0): the owner switches inventory on (and now and
/// then off and on again), says what may be sold below zero and what is
/// little; everybody counts, throws away and takes a mistake back; and goods
/// come in with a cost. The sales, voids and returns of every other step move
/// their goods as the app's own do. And (app 2.0.1; [PurchaseOps]) everybody
/// receives deliveries, pays suppliers, corrects costs and makes groups.
/// SEVERAL PLACES ([places]; app 2.0.2, [PlaceOps]): the owner makes
/// warehouses and vans and says where each device sells from; everybody
/// sends goods between them and says what came; stocktakes are opened,
/// counted on every device and applied.
///
/// The steps write through plain SQL and, where the app's own rules make
/// the order of writes matter (a shift and its cash), through the app's
/// repositories.
class ShopOps {
  ShopOps(
    this.db,
    this.random, {
    this.client = false,
    this.name = '',
    this.cipher,
    this.stock = false,
    this.places = false,
  });

  /// The stock steps are part of the day.
  final bool stock;

  /// The steps of several places are part of it too (app 2.0.2; only with
  /// [stock]). Off, a seed is the day it was in 2.0.1.
  final bool places;

  late final PlaceOps _places = PlaceOps(db, random, _tag, client: client);

  /// The device's own key for card codes; without one it leaves cards alone.
  final CodeCipher? cipher;

  final Database db;
  final Random random;

  /// The device is a client of the shop.
  final bool client;

  /// For the tags of what it makes (two devices never make the same name).
  final String name;

  /// The uuids (text) of the invoices a step here deleted.
  final Set<String> deletedInvoices = {};

  /// The uuids (text) of the expenses a step here deleted (an expense is
  /// the one paper a counter may delete).
  final Set<String> deletedExpenses = {};

  /// The uuids (text) of the returns such a delete took along (the
  /// archive's delete takes an invoice's returns with it). Such a return
  /// stays deleted even when its invoice comes back (a reconcile after a
  /// promote deletes nothing, so an invoice another device held returns —
  /// "delete it again"); a return that was never deleted is not here.
  final Set<String> deletedReturns = {};

  /// THE PAPERS THE RAW STEPS LEAVE ALONE: a sale that renewed a customer's
  /// account. Voiding or deleting one moves the account's dates back, and
  /// only the app's own correction knows how (app 1.4.3: on any device,
  /// `Chaos14d` does it through the repository) — a plain UPDATE would
  /// leave the account paid for by a sale that is no more.
  static const String _noRenewal = 'account_id IS NULL';

  Future<void> _deleteExpense(int id) async {
    final uuid = (await db.query('expenses',
            columns: ['uuid'], where: 'id = ?', whereArgs: [id]))
        .first['uuid'];
    await db.delete('expenses', where: 'id = ?', whereArgs: [id]);
    deletedExpenses.add(SyncSchema.uuidText(uuid));
  }

  /// This device is a distributor's phone now (app 2.0.7): it buys nothing
  /// and enters no cost.
  bool _field = false;

  /// The day archives a real year (`ChaosVans`): the bare rows of
  /// [archiveRun] would be archives that never finish.
  static bool realArchives = false;

  int _serial = 0;

  /// What each step did, for the failure message of a chaos run.
  final List<String> journal = [];

  String _tag() =>
      '$name${_serial++}-${random.nextInt(1 << 20).toRadixString(36)}';

  int _now() => DateTime.now().toUtc().millisecondsSinceEpoch;

  Future<int?> _pick(String table, {String? where}) async {
    final rows = await db.rawQuery(
      'SELECT id FROM "$table" ${where == null ? '' : 'WHERE $where'} '
      'ORDER BY id',
    );
    if (rows.isEmpty) return null;
    return rows[random.nextInt(rows.length)]['id']! as int;
  }

  late final List<(String, int, Future<void> Function())> _steps = [
    ('product+', 10, addProduct),
    ('product~', 10, editProduct),
    ('product codes swap', 4, swapCodes),
    ('product-', 3, deleteProduct),
    ('package+', 4, addPackage),
    ('level price', 6, levelPrice),
    ('customer+', 5, addCustomer),
    ('customer~', 4, editCustomer),
    ('account+', 3, addAccount),
    ('special price', 4, specialPrice),
    ('invoice+', 12, addInvoice),
    ('invoice void', 3, voidInvoice),
    ('invoice-', 3, deleteInvoice),
    ('return+', 3, addReturn),
    ('expense', 4, expense),
    ('setting', 5, setting),
    ('user', 3, user),
    ('sign in', 3, signIn),
    ('shift', 8, shift),
    ('cards', 4, cards),
    ('currency rate', 2, currencyRate),
    ('unit', 3, unit),
    ('role', 2, role),
    ('archive run', 2, archiveRun),
    ('audit', 3, audit),
  ];

  /// What a counter does.
  late final List<(String, int, Future<void> Function())> _clientSteps = [
    ('product+', 6, addProduct),
    ('product~', 9, editProduct),
    ('product same code', 3, addProductWithCommonCode),
    ('product codes swap', 2, swapCodes),
    ('product- (unused)', 2, deleteUnusedProduct),
    ('package+', 3, addPackage),
    ('level price', 5, levelPrice),
    ('customer+', 4, addCustomer),
    ('customer~', 4, editCustomer),
    ('invoice+', 14, addInvoice),
    ('own invoice void', 3, voidOwnInvoice),
    ('own return+', 3, addOwnReturn),
    ('payment', 6, payment),
    ('expense', 4, clientExpense),
    ('local setting', 2, localSetting),
    ('sign in', 3, signIn),
    ('shift', 8, shift),
    ('card sale', 4, cards),
    ('audit', 3, audit),
  ];

  /// What a shop that keeps stock does besides: [_stockSteps] everybody,
  /// [_ownerStockSteps] the main device.
  late final List<(String, int, Future<void> Function())> _stockSteps = [
    ('stock count', 8, countStock),
    ('stock write-off', 4, writeOff),
    ('stock write-off undone', 2, undoWriteOff),
  ];

  late final PurchaseOps _purchases =
      PurchaseOps(db, random, _tag, client: client);

  late final List<(String, int, Future<void> Function())> _ownerStockSteps = [
    ('stock switch', 2, switchStock),
    ('stock rule', 2, stockRule),
    ('goods in', 4, goodsIn),
  ];

  /// One random step.
  Future<void> step() async {
    _field = client && await FieldPhone.isOne(db);
    final steps = client
        ? [
            ..._clientSteps,
            if (stock) ...[
              ..._stockSteps,
              if (!_field) ..._purchases.steps,
            ],
            if (stock && places) ..._places.steps,
          ]
        : [
            ..._steps,
            if (stock) ...[
              ..._stockSteps,
              ..._ownerStockSteps,
              ..._purchases.steps,
              if (places) ..._places.steps,
            ],
            ('payment', 4, payment),
            ('product same code', 2, addProductWithCommonCode),
          ];
    final total = steps.fold<int>(0, (sum, s) => sum + s.$2);
    var roll = random.nextInt(total);
    for (final (name, weight, run) in steps) {
      if (roll < weight) {
        try {
          await run();
          journal.add(name);
        } on DatabaseException catch (error) {
          // The database said no (a product still referenced, a number
          // taken): a shop meets that too, and nothing was written.
          journal.add('$name: refused '
              '(${'$error'.split('\n').first.substring(0, min(60, '$error'.split('\n').first.length))})');
        }
        return;
      }
      roll -= weight;
    }
  }

  // ---- Catalog -----------------------------------------------------------

  Future<void> addProduct() async {
    final tag = _tag();
    final now = _now();
    await db.insert('products', {
      'name': 'Product $tag',
      'name_norm': 'product $tag',
      'code': random.nextBool() ? 'C$tag' : null,
      'barcode': random.nextInt(3) == 0 ? '628$tag' : null,
      'kind': random.nextInt(5) == 0 ? 'SERVICE' : 'GOODS',
      'unit_id': random.nextBool() ? await _pick('units') : null,
      'price_minor': 100 * (1 + random.nextInt(500)),
      'currency_code': 'SYP',
      'created_at': now,
      'updated_at': now,
    });
  }

  /// A code out of a handful: sooner or later two devices give the same
  /// one to two products while they cannot see each other.
  Future<void> addProductWithCommonCode() async {
    final tag = _tag();
    final now = _now();
    final n = random.nextInt(6);
    await db.insert('products', {
      'name': 'Common $tag',
      'name_norm': 'common $tag',
      'code': random.nextBool() ? 'DUP$n' : null,
      'barcode': random.nextBool() ? '99000$n' : null,
      'kind': 'GOODS',
      'price_minor': 100 * (1 + random.nextInt(500)),
      'currency_code': 'SYP',
      'created_at': now,
      'updated_at': now,
    });
  }

  /// What the app does with "delete" (`ProductRepository.delete`): a
  /// product with a history is switched off, any other is deleted.
  Future<void> deleteUnusedProduct() async {
    final id = await _pick('products');
    if (id == null) return;
    final used = await db.rawQuery(
      'SELECT EXISTS(SELECT 1 FROM invoice_items WHERE product_id = ? '
      'UNION ALL SELECT 1 FROM voucher_batches WHERE product_id = ? '
      'UNION ALL SELECT 1 FROM customer_accounts '
      'WHERE default_product_id = ?) AS used',
      [id, id, id],
    );
    if (used.first['used'] == 1) {
      await db.update('products', {'is_active': 0},
          where: 'id = ?', whereArgs: [id]);
    } else {
      await db.delete('products', where: 'id = ?', whereArgs: [id]);
    }
  }

  Future<void> editProduct() async {
    final id = await _pick('products');
    if (id == null) return;
    final change = switch (random.nextInt(4)) {
      0 => {'price_minor': 100 * (1 + random.nextInt(500))},
      1 => {'is_favorite': random.nextInt(2)},
      2 when !_field => {'cost_minor': 50 * (1 + random.nextInt(100))},
      _ => {'name': 'Renamed ${_tag()}'},
    };
    await db.update('products', change, where: 'id = ?', whereArgs: [id]);
    // (As `ProductRepository.update` does: an average starts from this cost.)
    if (change.containsKey('cost_minor')) {
      await AverageCosts.ownCostChanged(db, id);
      await AverageCosts.refresh(db, productId: id);
    }
  }

  /// Two products trade their codes — three writes, the way the unique
  /// index forces it. Whatever order the rows travel in, a device that
  /// applies them meets a code another row still holds.
  Future<void> swapCodes() async {
    final rows = await db.rawQuery(
      'SELECT id, code FROM products WHERE code IS NOT NULL ORDER BY id',
    );
    if (rows.length < 2) return;
    final a = rows[random.nextInt(rows.length)];
    final b = rows[random.nextInt(rows.length)];
    if (a['id'] == b['id']) return;
    await db.transaction((txn) async {
      await txn.update('products', {'code': null},
          where: 'id = ?', whereArgs: [a['id']]);
      await txn.update('products', {'code': a['code']},
          where: 'id = ?', whereArgs: [b['id']]);
      await txn.update('products', {'code': b['code']},
          where: 'id = ?', whereArgs: [a['id']]);
    });
  }

  Future<void> deleteProduct() async {
    final id = await _pick('products');
    if (id == null) return;
    await db.delete('products', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> addPackage() async {
    final product = await _pick('products');
    final unit = await _pick('units');
    if (product == null || unit == null) return;
    await db.insert('product_packages', {
      'product_id': product,
      'unit_id': unit,
      'factor_thousandths': 1000 * (2 + random.nextInt(24)),
      'price_minor': random.nextBool() ? 5000 + random.nextInt(9000) : null,
      'round_price': 0,
      'sort_order': random.nextInt(4),
      'created_at': _now(),
    });
  }

  Future<void> levelPrice() async {
    final product = await _pick('products');
    if (product == null) return;
    final level = 2 + random.nextInt(4);
    final where = 'product_id = ? AND level_id = ?';
    final existing = await db.query('product_level_prices',
        where: where, whereArgs: [product, level]);
    if (existing.isEmpty) {
      await db.insert('product_level_prices', {
        'product_id': product,
        'level_id': level,
        'price_minor': 100 + random.nextInt(9000),
      });
    } else if (random.nextInt(3) == 0) {
      await db.delete('product_level_prices',
          where: where, whereArgs: [product, level]);
    } else {
      await db.update(
        'product_level_prices',
        {'price_minor': 100 + random.nextInt(9000)},
        where: where,
        whereArgs: [product, level],
      );
    }
  }

  // ---- Customers ---------------------------------------------------------

  Future<void> addCustomer() async {
    final tag = _tag();
    await db.insert('customers', {
      'name': 'Customer $tag',
      'name_norm': 'customer $tag',
      'phone': random.nextBool() ? '09$tag' : null,
      'created_at': _now(),
    });
  }

  Future<void> editCustomer() async {
    final id = await _pick('customers');
    if (id == null) return;
    await db.update(
      'customers',
      random.nextBool()
          ? {'notes': 'note ${_tag()}'}
          : {'price_level_id': random.nextBool() ? 2 + random.nextInt(4) : null},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// A customer the app still offers (app 1.4.3: one merged into another
  /// is switched off and no screen picks it; a device that has not heard
  /// of the merge yet still does — the main device moves what it brings).
  static const String _offered = 'is_active = 1';

  Future<void> addAccount() async {
    final customer = await _pick('customers', where: _offered);
    if (customer == null) return;
    final tag = _tag();
    await db.insert('customer_accounts', {
      'customer_id': customer,
      'account_number': 'A-$tag',
      'account_number_norm': 'a$tag',
      'default_product_id': random.nextBool() ? await _pick('products') : null,
      'created_at': _now(),
    });
  }

  Future<void> specialPrice() async {
    final customer = await _pick('customers', where: _offered);
    final product = await _pick('products');
    if (customer == null || product == null) return;
    final package = random.nextInt(3) == 0
        ? await _pick('product_packages', where: 'product_id = $product')
        : null;
    final where = 'customer_id = ? AND product_id = ? AND package_id = ?';
    final args = [customer, product, package ?? 0];
    final existing =
        await db.query('customer_prices', where: where, whereArgs: args);
    if (existing.isEmpty) {
      await db.insert('customer_prices', {
        'customer_id': customer,
        'product_id': product,
        'package_id': package ?? 0,
        'price_minor': 100 + random.nextInt(9000),
        'updated_at': _now(),
      });
    } else if (random.nextBool()) {
      await db.delete('customer_prices', where: where, whereArgs: args);
    } else {
      await db.update(
        'customer_prices',
        {'price_minor': 100 + random.nextInt(9000)},
        where: where,
        whereArgs: args,
      );
    }
  }

  // ---- Sales -------------------------------------------------------------

  Future<int> _next(Transaction txn, String counter) async {
    final updated = await txn.rawUpdate(
      'UPDATE counters SET value = value + 1 WHERE name = ?',
      [counter],
    );
    if (updated == 0) {
      await txn.insert('counters', {'name': counter, 'value': 1});
    }
    return (await txn.query('counters',
            columns: ['value'], where: 'name = ?', whereArgs: [counter]))
        .first['value']! as int;
  }

  Future<void> addInvoice() async {
    final customer = random.nextInt(3) == 0
        ? await _pick('customers', where: _offered)
        : null;
    final lines = 1 + random.nextInt(3);
    final products = [
      for (var i = 0; i < lines; i++)
        random.nextInt(4) == 0 ? null : await _pick('products'),
    ];
    await db.transaction((txn) async {
      final no = await _next(txn, 'invoice_no');
      final total = 1000 * lines;
      final invoice = await txn.insert('invoices', {
        'invoice_no': no,
        'created_at': _now(),
        'currency_code': 'SYP',
        'base_currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
        'subtotal_minor': total,
        'discount_minor': 0,
        'total_minor': total,
        'total_base_minor': total,
        'customer_id': customer,
        'customer_name': customer == null ? null : 'Customer',
      });
      for (var i = 0; i < lines; i++) {
        await txn.insert('invoice_items', {
          'invoice_id': invoice,
          'product_id': products[i],
          'sort_order': i,
          'product_name': 'Line $i',
          'product_name_norm': 'line $i',
          'kind': 'GOODS',
          'qty_thousandths': 1000,
          'orig_unit_price_minor': 1000,
          'orig_currency_code': 'SYP',
          'orig_rate_num': 1,
          'orig_rate_den': 1,
          'unit_price_minor': 1000,
          'line_total_minor': 1000,
        });
      }
      await SimStock.soldByHand(txn, invoice);
      // On credit now and then: a ledger entry linked to the invoice.
      if (customer != null && random.nextBool()) {
        await txn.insert('debt_transactions', {
          'customer_id': customer,
          'type': 'DEBT',
          'direction': 1,
          'amount_base_minor': total,
          'invoice_id': invoice,
          'invoice_no': no,
          'created_at': _now(),
          'recorded_at': _now(),
        });
      }
    });
  }

  Future<void> voidInvoice() async {
    final id =
        await _pick('invoices', where: 'voided_at IS NULL AND $_noRenewal');
    if (id == null) return;
    await _void(id);
  }

  Future<void> deleteInvoice() async {
    final id = await _pick('invoices', where: _noRenewal);
    if (id == null) return;
    final uuid =
        (await db.query('invoices', columns: ['uuid'], where: 'id = ?', whereArgs: [id]))
            .first['uuid'];
    final returns = await db.query('invoice_returns',
        columns: ['uuid'], where: 'invoice_id = ?', whereArgs: [id]);
    await db.delete('invoices', where: 'id = ?', whereArgs: [id]);
    deletedInvoices.add(SyncSchema.uuidText(uuid));
    deletedReturns.addAll([
      for (final row in returns) SyncSchema.uuidText(row['uuid']),
    ]);
  }

  /// This device's number in its shop.
  Future<int> _deviceNo() async =>
      ((await db.query('local_state', columns: ['device_no'])).first['device_no']
          as int?) ??
      0;

  /// Which invoices are this device's own (by their number).
  Future<String> _ownInvoices() async =>
      'invoice_no / ${SyncSchema.numberSpan} = ${await _deviceNo()}';

  Future<void> voidOwnInvoice() async {
    final id = await _pick(
      'invoices',
      where: 'voided_at IS NULL AND $_noRenewal AND ${await _ownInvoices()}',
    );
    if (id == null) return;
    await _void(id);
  }

  Future<void> _void(int id) => db.transaction((txn) async {
        await txn.update(
          'invoices',
          {'voided_at': _now(), 'void_reason': 'mistake ${_tag()}'},
          where: 'id = ?',
          whereArgs: [id],
        );
        final ledger = await StockLedger.open(txn);
        if (ledger != null) await ledger.settleAsMain(await ledger.voided(id));
        await txn.insert('audit_log', {
          'created_at': _now(),
          'action': 'INVOICE_VOID',
          'entity_type': 'invoice',
          'entity_id': id,
        });
      });

  Future<void> addOwnReturn() async => _return(await _ownInvoices());

  /// A customer pays something off: a receipt with this device's number.
  Future<void> payment() async {
    final customer = await _pick('customers', where: _offered);
    if (customer == null) return;
    await db.transaction((txn) async {
      final no = await _next(txn, 'receipt_no');
      await txn.insert('debt_transactions', {
        'customer_id': customer,
        'type': 'PAYMENT',
        'direction': -1,
        'amount_base_minor': 100 * (1 + random.nextInt(40)),
        'payment_method': 'CASH',
        'receipt_no': no,
        'created_at': _now(),
        'recorded_at': _now(),
      });
    });
  }

  Future<void> addReturn() => _return(null);

  Future<void> _return(String? whichInvoices) async {
    final item = await db.rawQuery(
      'SELECT i.id AS item, i.product_id, i.invoice_id, v.invoice_no FROM invoice_items i '
      'JOIN invoices v ON v.id = i.invoice_id '
      'WHERE v.$_noRenewal '
      '${whichInvoices == null ? '' : 'AND ${whichInvoices.replaceAll('invoice_no', 'v.invoice_no')}'} '
      'ORDER BY i.id',
    );
    if (item.isEmpty) return;
    final line = item[random.nextInt(item.length)];
    await db.transaction((txn) async {
      final no = await _next(txn, 'return_no');
      final doc = await txn.insert('invoice_returns', {
        'return_no': no,
        'invoice_id': line['invoice_id'],
        'invoice_no': line['invoice_no'],
        'created_at': _now(),
        'currency_code': 'SYP',
        'base_currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
        'refund_minor': 100,
        'refund_base_minor': 100,
        'refund_method': 'CASH',
        'cash_minor': 100,
      });
      await txn.insert('invoice_return_items', {
        'return_id': doc,
        'invoice_item_id': line['item'],
        'product_id': line['product_id'],
        'product_name': 'Line',
        'product_name_norm': 'line',
        'kind': 'GOODS',
        'qty_thousandths': 1000,
        'gross_minor': 100,
        'refund_minor': 100,
      });
      final ledger = await StockLedger.open(txn);
      if (ledger != null) {
        final bin = random.nextInt(4) == 0;
        await ledger.settleAsMain(await ledger.returned(
          doc,
          damaged: {if (bin) line['item']! as int},
        ));
      }
      // The app's own line for a return: what names a return a deleted
      // invoice lost on the review list.
      await txn.insert('audit_log', {
        'created_at': _now(),
        'action': 'INVOICE_RETURN',
        'entity_type': 'return',
        'entity_id': doc,
        'details': jsonEncode({
          'invoice_no': line['invoice_no'],
          'return_no': no,
          'amount': 100,
          'method': 'CASH',
        }),
      });
    });
  }

  // ---- Stock (app 2.0.0) ---------------------------------------------------

  Future<void> switchStock() async {
    final stock = StockRepository(db);
    if (await StockLedger.switchedOnAt(db) == null) {
      await stock.switchOn();
      await SimStock.noteSoldBefore(db);
      if (random.nextInt(4) > 0) await _purchases.flip();
    } else if (random.nextInt(4) == 0) {
      await stock.switchOff();
    }
  }

  Future<int?> _pickCounted() =>
      _pick('products', where: StockLedger.trackedSql('products'));

  /// A counted product and the place this device sells from; null while the
  /// shop keeps no stock.
  Future<({int product, int place})?> _shelf() async {
    final place = await (await StockLedger.open(db))?.sellsFrom();
    final product = place == null ? null : await _pickCounted();
    return product == null ? null : (product: product, place: place!);
  }

  Future<void> countStock() async {
    final shelf = await _shelf();
    if (shelf == null) return;
    await db.transaction((txn) async {
      await (await StockLedger.open(txn))!.count(
        productId: shelf.product,
        locationId: shelf.place,
        countedThousandths: 1000 * random.nextInt(40),
      );
    });
  }

  Future<void> writeOff() async {
    final shelf = await _shelf();
    if (shelf == null) return;
    await StockRepository(db).writeOff(
      productId: shelf.product,
      locationId: shelf.place,
      qtyThousandths: 500 * (1 + random.nextInt(6)),
      reason: WriteOffReason.chosen[random.nextInt(WriteOffReason.chosen.length)],
      note: random.nextBool() ? 'note ${_tag()}' : null,
    );
  }

  Future<void> undoWriteOff() async {
    if (await StockLedger.switchedOnAt(db) == null) return;
    final id = await _pick('stock_movements', where: "type = 'WRITE_OFF'");
    if (id != null) await StockRepository(db).cancelWriteOff(id);
  }

  Future<void> stockRule() async {
    final shelf = await _shelf();
    if (shelf == null) return;
    final stock = StockRepository(db);
    if (random.nextInt(3) == 0) {
      await stock.setBelowZero(shelf.place,
          BelowZero.values[random.nextInt(BelowZero.values.length)]);
    } else {
      await stock.setMinimum(
        productId: shelf.product,
        locationId: shelf.place,
        minThousandths: random.nextInt(4) == 0 ? null : 1000 * random.nextInt(9),
      );
    }
  }

  /// Goods with a cost and no paper, as the bare movement — what a purchase
  /// leaves behind once its year was archived.
  Future<void> goodsIn() async {
    final shelf = await _shelf();
    if (shelf == null) return;
    final qty = 1000 * (1 + random.nextInt(50));
    await db.transaction((txn) async {
      final ledger = (await StockLedger.open(txn))!;
      await txn.insert('stock_movements', {
        'type': StockMovementType.purchase.db,
        'moved_at': _now(),
        'location_id': shelf.place,
        'product_id': shelf.product,
        'qty_thousandths': qty,
        'unit_cost_e6': 1000000 * (1 + random.nextInt(900)),
        'cost_currency_code': 'SYP',
        'value_base_minor': qty ~/ 10,
      });
      await ledger.settleAsMain([StockKey(shelf.product, shelf.place)]);
    });
  }

  // ---- Money that is not a sale ------------------------------------------

  Future<void> expense() async {
    switch (random.nextInt(4)) {
      case 0:
        await db.insert('expense_categories',
            {'name': 'Category ${_tag()}', 'created_at': _now()});
      case 1:
        final id = await _pick('expenses');
        if (id == null) return;
        await db.update('expenses', {'note': 'note ${_tag()}'},
            where: 'id = ?', whereArgs: [id]);
      case 2:
        final id = await _pick('expenses');
        if (id == null) return;
        await _deleteExpense(id);
      default:
        final category = await _pick('expense_categories');
        if (category == null) return;
        final now = _now();
        await db.insert('expenses', {
          'category_id': category,
          'amount_minor': 300,
          'currency_code': 'SYP',
          'rate_num': 1,
          'rate_den': 1,
          'amount_base_minor': 300,
          'spent_at': now,
          'created_at': now,
          'updated_at': now,
        });
    }
  }

  /// A counter's expenses: in the categories the shop has.
  Future<void> clientExpense() async {
    switch (random.nextInt(4)) {
      case 0:
        final id = await _pick('expenses');
        if (id == null) return;
        await db.update('expenses', {'note': 'note ${_tag()}'},
            where: 'id = ?', whereArgs: [id]);
      case 1:
        final id = await _pick('expenses');
        if (id == null) return;
        await _deleteExpense(id);
      default:
        final category = await _pick('expense_categories');
        if (category == null) return;
        final now = _now();
        await db.insert('expenses', {
          'category_id': category,
          'amount_minor': 300,
          'currency_code': 'SYP',
          'rate_num': 1,
          'rate_den': 1,
          'amount_base_minor': 300,
          'spent_at': now,
          'created_at': now,
          'updated_at': now,
        });
    }
  }

  /// A setting of THIS DEVICE: must never reach another one.
  Future<void> localSetting() => SettingsRepository(db)
      .setString(SettingsKeys.printerName, 'Printer ${_tag()}');

  // ---- The shop itself ---------------------------------------------------

  Future<void> setting() async {
    final settings = SettingsRepository(db);
    switch (random.nextInt(4)) {
      case 0:
        await settings.setString(SettingsKeys.shopName, 'Shop ${_tag()}');
      case 1:
        await settings.setString(SettingsKeys.footerText, 'Thanks ${_tag()}');
      case 2:
        // A setting of THIS DEVICE: must never reach another one.
        await settings.setString(SettingsKeys.printerName, 'Printer ${_tag()}');
      default:
        await settings.setString(
            SettingsKeys.voidMaxAgeDays, '${1 + random.nextInt(60)}');
    }
  }

  Future<void> user() async {
    final role = await _pick('roles');
    if (role == null) return;
    final existing = await _pick('users', where: 'is_primary = 0');
    if (existing == null || random.nextBool()) {
      // The first user of a shop is its owner.
      final owner = (await db.query('roles',
              columns: ['id'], where: "preset_key = 'OWNER'"))
          .first['id']! as int;
      final any = await _pick('users');
      await db.insert('users', {
        'name': 'User ${_tag()}',
        'role_id': any == null ? owner : role,
        'is_primary': any == null ? 1 : 0,
      });
    } else {
      await db.update(
        'users',
        random.nextBool()
            ? {'initials': 'U${random.nextInt(9)}'}
            : {'is_active': random.nextInt(2)},
        where: 'id = ?',
        whereArgs: [existing],
      );
    }
  }

  /// Somebody else stands at the till: the rows written next are theirs.
  Future<void> signIn() async {
    final id = random.nextInt(3) == 0
        ? null
        : await _pick('users', where: 'is_active = 1');
    await SyncRepository(db).setCurrentUser(id);
  }

  Future<void> shift() async {
    final shifts = ShiftRepository(db);
    final current = await shifts.current();
    try {
      if (current == null) {
        await shifts.open(
          openingMinor: random.nextBool() ? {'SYP': 5000} : const {},
        );
        return;
      }
      switch (random.nextInt(3)) {
        case 0:
          await shifts.cashIn(
            shiftId: current.id,
            amountMinor: 100 * (1 + random.nextInt(50)),
            currencyCode: 'SYP',
            reason: 'change ${_tag()}',
          );
        case 1:
          await shifts.cashOut(
            shiftId: current.id,
            amountMinor: 100,
            currencyCode: 'SYP',
            reason: 'bread ${_tag()}',
          );
        default:
          final cash = await db.query('shift_cash',
              columns: ['currency_code'],
              where: 'shift_id = ?',
              whereArgs: [current.id]);
          await shifts.close(
            current.id,
            counts: [
              for (final code in {
                'SYP',
                for (final row in cash) row['currency_code']! as String,
              })
                ShiftCount(
                  currencyCode: code,
                  countedMinor: 1000 * random.nextInt(20),
                ),
            ],
            note: random.nextBool() ? 'note ${_tag()}' : null,
          );
      }
    } on DatabaseException {
      rethrow;
    } on Exception catch (error) {
      // A rule of the shifts themselves (not counted, already open…).
      journal.add('shift: $error'.split('\n').first);
    }
  }

  /// CARD CODES (app 1.4.2), with the device's own key ([cipher]; without
  /// one this step does nothing). The main device loads real codes through
  /// the app's own import and sells its own; a counter sells what it was
  /// handed and holds the secret of — nothing else is its to sell, and the
  /// database would say so.
  Future<void> cards() async {
    final cipher = this.cipher;
    if (cipher == null) return;
    if (!client && random.nextBool()) {
      final product = await _pick('products', where: "kind = 'SERVICE'");
      if (product == null) return;
      await db.update(
        'products',
        {'sold_from_code_stock': 1},
        where: 'id = ? AND sold_from_code_stock = 0',
        whereArgs: [product],
      );
      final codes = [
        for (var i = 3 + random.nextInt(6); i > 0; i--)
          'K${_tag().toUpperCase().replaceAll('-', 'X')}'
              '${random.nextInt(1 << 30).toRadixString(36).toUpperCase()}',
      ];
      await VoucherRepository(db, cipher).addBatch(
        productId: product,
        parsed: parseCodeList(codes.join('\n'), columns: CodeColumns.codeOnly),
      );
      return;
    }
    final me = await _deviceNo();
    final own = await db.rawQuery(
      "SELECT c.id FROM voucher_codes c WHERE c.status = 'AVAILABLE' "
      'AND c.reserved_device_id = ?'
      '${client ? ' AND ${CodeLeases.hasCipherSql}' : ''} ORDER BY c.id',
      ['$me'],
    );
    if (own.isEmpty) return;
    final code = own[random.nextInt(own.length)]['id']! as int;
    final invoice = await _pick('invoices', where: await _ownInvoices());
    final number = invoice == null
        ? null
        : (await db.query('invoices',
                columns: ['invoice_no'], where: 'id = ?', whereArgs: [invoice]))
            .first['invoice_no'];
    await db.update(
      'voucher_codes',
      {
        'status': 'SOLD',
        'sold_at': _now(),
        'status_changed_at': _now(),
        'invoice_id': invoice,
        'sold_invoice_no': number,
      },
      where: 'id = ?',
      whereArgs: [code],
    );
  }

  Future<void> currencyRate() async {
    await db.rawUpdate(
      "UPDATE currencies SET rate_num = ?, rate_updated_at = ? "
      "WHERE code = (SELECT code FROM currencies WHERE code != 'SYP' "
      'ORDER BY code LIMIT 1)',
      [1 + random.nextInt(20000), _now()],
    );
  }

  Future<void> unit() async {
    final id = await _pick('units', where: 'is_preset = 0');
    if (id == null || random.nextBool()) {
      final tag = _tag();
      await db.insert('units', {
        'name_ar': 'وحدة $tag',
        'name_en': 'unit $tag',
        'is_preset': 0,
        'is_active': 1,
        'sort_order': 50,
      });
    } else if (random.nextBool()) {
      await db.update('units', {'name_en': 'unit ${_tag()}'},
          where: 'id = ?', whereArgs: [id]);
    } else {
      await db.delete('units', where: 'id = ?', whereArgs: [id]);
    }
  }

  Future<void> role() async {
    final id = await _pick('roles', where: 'preset_key IS NULL');
    if (id == null || random.nextBool()) {
      await db.insert('roles', {'name': 'Role ${_tag()}'});
    } else if (random.nextBool()) {
      await db.update('roles', {'discount_max_bp': 100 * random.nextInt(50)},
          where: 'id = ?', whereArgs: [id]);
    } else {
      await db.delete('roles', where: 'id = ?', whereArgs: [id]);
    }
  }

  Future<void> archiveRun() async {
    if (realArchives) return;
    final id = await _pick('archive_runs');
    if (id == null || random.nextBool()) {
      final tag = _tag();
      final run = await db.insert('archive_runs', {
        'created_at': _now(),
        'range_from': 1,
        'range_to': 2,
        'label': tag,
        'file_name': '$tag.souqiarchive',
      });
      for (var day = 0; day < 2; day++) {
        await db.insert(
            'archived_days', {'archive_id': run, 'day_start': 86400000 * day});
      }
    } else {
      await db.delete('archive_runs', where: 'id = ?', whereArgs: [id]);
    }
  }

  Future<void> audit() async {
    const kinds = ['product', 'customer', 'invoice', 'user', 'settings'];
    final kind = kinds[random.nextInt(kinds.length)];
    final table = switch (kind) {
      'product' => 'products',
      'customer' => 'customers',
      'invoice' => 'invoices',
      'user' => 'users',
      _ => null,
    };
    await db.insert('audit_log', {
      'created_at': _now(),
      'action': 'ZZ_${kind.toUpperCase()}',
      'entity_type': kind,
      'entity_id': table == null ? 7 : await _pick(table),
      'product_id': random.nextBool() ? await _pick('products') : null,
      'details': '{"n":${random.nextInt(99)}}',
    });
  }
}
