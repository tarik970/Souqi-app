import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/voucher.dart';
import 'audit_repository.dart';
import 'average_costs.dart';
import 'settings_repository.dart';
import 'stock_ledger.dart';

/// "PURCHASES AND SUPPLIERS", ON AND OFF (app 2.0.1, docs/inventory-design.md
/// §4.4, §7.5, §8.1): the shop's choice, made on the main device.
class PurchaseSwitch {
  PurchaseSwitch(this._db);

  final Database _db;

  /// ON, from this moment: the built-in "cash purchase (no supplier)" is
  /// made, and from the first delivery on a product costs what was paid for
  /// it, on average. Nothing is asked of what is there already: the cost a
  /// product was given is where its average starts.
  Future<void> on({String? approvedBy}) => _db.transaction((txn) async {
        await _mainOnly(txn);
        if (await StockLedger.switchedOnAt(txn) == null) {
          throw StateError('purchases need stock');
        }
        await makeCashSupplier(txn);
        final settings = SettingsRepository(txn);
        await settings.setString(SettingsKeys.purchasesSince, '${_now()}');
        await settings.setString(SettingsKeys.purchasesEnabled, '1');
        await AverageCosts.forgetAll(txn);
        await AverageCosts.refresh(txn);
        await _log(txn, {'purchases': 1, 'approved_by': approvedBy});
      });

  /// OFF: everything is hidden and nothing is deleted. What every product
  /// costs on average now becomes its own cost again, so that the next sale
  /// costs what the last one did.
  Future<void> off({String? approvedBy}) => _db.transaction((txn) async {
        await _mainOnly(txn);
        final products = await AverageCosts.writeBack(txn);
        await SettingsRepository(txn)
            .setString(SettingsKeys.purchasesEnabled, '0');
        await AverageCosts.forgetAll(txn);
        await AverageCosts.refresh(txn);
        await _log(txn, {
          'purchases': 0,
          'products': products > 0 ? products : null,
          'approved_by': approvedBy,
        });
      });

  /// Stock itself is being switched off or on ([StockRepository]), inside
  /// its transaction: purchases go with it. Off: the averages become the
  /// products' own costs. On again: they start anew — nobody took the sales
  /// in between off the stock.
  static Future<void> stockSwitched(
    DatabaseExecutor txn, {
    required bool on,
  }) async {
    final settings = SettingsRepository(txn);
    if (!await settings.getBool(SettingsKeys.purchasesEnabled)) return;
    if (on) {
      await settings.setString(SettingsKeys.purchasesSince, '${_now()}');
    } else {
      await AverageCosts.writeBack(txn);
    }
  }

  /// "Tax is part of the cost" for the next purchases; every saved one keeps
  /// what it was entered with.
  Future<void> setTaxInCost(bool on) => _db.transaction((txn) async {
        await _mainOnly(txn);
        await SettingsRepository(txn)
            .setString(SettingsKeys.purchaseTaxInCost, on ? '1' : '0');
        await _log(txn, {'tax_in_cost': on ? 1 : 0});
      });

  /// Whether the tax on a purchase is part of what the goods cost: the
  /// shop's choice; not made yet = yes, except in Turkey (Q17).
  static Future<bool> taxInCost(DatabaseExecutor db) async {
    final settings = SettingsRepository(db);
    final stored = await settings.getString(SettingsKeys.purchaseTaxInCost);
    if (stored.isNotEmpty) return stored != '0';
    return await settings.getString(SettingsKeys.country) != 'TR';
  }

  /// Whether the shop's switch is on — its own setting, whatever the licence
  /// of this device.
  static Future<bool> isOn(DatabaseExecutor db) async =>
      await AverageCosts.since(db) != null;

  /// The built-in supplier, made when there is none; its id is calculated
  /// from the shop's, so two devices can never make two.
  static Future<int> makeCashSupplier(DatabaseExecutor db) async {
    final there = await db.query(
      'suppliers',
      columns: ['id'],
      where: 'is_cash = 1',
      orderBy: 'id',
      limit: 1,
    );
    if (there.isNotEmpty) return there.first['id']! as int;
    final state = await db.query('local_state', columns: ['shop_id'], limit: 1);
    return db.insert('suppliers', {
      'uuid': StockIds.cashSupplier(
        state.isEmpty ? null : state.first['shop_id'] as Uint8List?,
      ),
      'name': '',
      'name_norm': '',
      'is_cash': 1,
    });
  }

  static Future<void> _mainOnly(DatabaseExecutor db) async {
    if (!await StockLedger.isMain(db)) throw const HubOnlyException();
  }

  static int _now() => ShopClock.now().toUtc().millisecondsSinceEpoch;

  static Future<void> _log(
    DatabaseExecutor db,
    Map<String, Object?> details,
  ) =>
      AuditRepository(db).log(
        AuditAction.purchaseSettings,
        entityType: 'settings',
        details: details,
      );
}
