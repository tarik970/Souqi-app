import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../domain/models/invoice.dart';
import '../../domain/models/voucher.dart';
import '../sync/sync_store.dart';
import 'audit_repository.dart';
import 'stock_ledger.dart';
import 'sync_repository.dart';

/// WHAT THE REPOSITORIES WRITE TO THE ACTIVITY LOG (app 2.0.4) — the lines
/// that need more than one call of `AuditRepository.log`: a sale, a row that
/// was changed, a setting.
///
/// ALWAYS IN THE TRANSACTION OF THE ACTION ITSELF: what is not saved is not
/// said, and what is saved cannot lose its line.
abstract final class ActivityLog {
  /// Runs [body] in one transaction — the caller's own, where there is one.
  static Future<T> atomic<T>(
    DatabaseExecutor db,
    Future<T> Function(DatabaseExecutor db) body,
  ) =>
      db is Database ? db.transaction(body) : body(db);

  static Future<Map<String, Object?>?> row(
    DatabaseExecutor db,
    String table,
    int? id,
  ) async {
    if (id == null) return null;
    final rows =
        await db.query(table, where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  /// The fields of [names] that differ: field → [what it was, what it is].
  static Map<String, List<Object?>> changes(
    Map<String, Object?> before,
    Map<String, Object?> after,
    Iterable<String> names,
  ) =>
      {
        for (final name in names)
          if (before[name] != after[name] &&
              '${before[name] ?? ''}' != '${after[name] ?? ''}')
            name: [before[name], after[name]],
      };

  // ---- Products -----------------------------------------------------------------

  /// The fields of a product a person changes. (Its price and its cost have
  /// lines of their own; a star on the sale screen is nobody's business.)
  static const List<String> _productFields = [
    'name',
    'code',
    'barcode',
    'kind',
    'tax_rate_bp',
    'low_stock_threshold',
    'requires_account',
    'sold_from_code_stock',
    'track_stock',
  ];

  static Future<void> productMade(DatabaseExecutor db, int id) async {
    final now = await row(db, 'products', id);
    if (now == null) return;
    await AuditRepository(db).log(
      AuditAction.productCreate,
      entityType: 'product',
      entityId: id,
      productName: now['name'] as String?,
      details: {
        'to': now['price_minor'],
        'currency': now['currency_code'],
        'barcode': now['barcode'],
      },
    );
  }

  /// Product [id] was saved; [before] is its row as it was. One line per
  /// price and cost that changed, one for everything else, one when it was
  /// switched off or on. Nothing when nothing changed.
  static Future<void> productChanged(
    DatabaseExecutor db,
    int id,
    Map<String, Object?>? before, {
    int? invoiceNo,
  }) async {
    final now = await row(db, 'products', id);
    if (now == null || before == null) return;
    final audit = AuditRepository(db);
    final name = now['name'] as String?;
    if (before['price_minor'] != now['price_minor'] ||
        before['currency_code'] != now['currency_code']) {
      await price(
        db,
        productId: id,
        productName: name,
        from: before['price_minor'] as int?,
        to: now['price_minor'] as int?,
        currency: now['currency_code'] as String?,
        currencyBefore: before['currency_code'] as String?,
        invoiceNo: invoiceNo,
      );
    }
    if (before['cost_minor'] != now['cost_minor'] ||
        (now['cost_minor'] != null &&
            before['cost_currency_code'] != now['cost_currency_code'])) {
      await price(
        db,
        action: AuditAction.costChange,
        productId: id,
        productName: name,
        from: before['cost_minor'] as int?,
        to: now['cost_minor'] as int?,
        currency:
            (now['cost_currency_code'] ?? before['cost_currency_code'])
                as String?,
        currencyBefore: before['cost_currency_code'] as String?,
      );
    }
    final changed = changes(before, now, _productFields);
    if (before['unit_id'] != now['unit_id']) {
      changed['unit'] = [
        await _unit(db, before['unit_id'] as int?),
        await _unit(db, now['unit_id'] as int?),
      ];
    }
    if (before['supplier_id'] != now['supplier_id']) {
      changed['supplier'] = [
        (await row(db, 'suppliers', before['supplier_id'] as int?))?['name'],
        (await row(db, 'suppliers', now['supplier_id'] as int?))?['name'],
      ];
    }
    if (changed.isNotEmpty) {
      await audit.log(
        AuditAction.productEdit,
        entityType: 'product',
        entityId: id,
        productName: name,
        details: {'changes': changed},
      );
    }
    if (before['is_active'] != now['is_active']) {
      await audit.log(
        now['is_active'] == 1 ? AuditAction.productOn : AuditAction.productOff,
        entityType: 'product',
        entityId: id,
        productName: name,
      );
    }
  }

  static Future<String?> _unit(DatabaseExecutor db, int? id) async =>
      (await row(db, 'units', id))?['name_ar'] as String?;

  /// ONE PRICE (or cost) changed: of the product itself, of one of its
  /// packages ([packageId]), at a price level ([levelId]). [from] null = it
  /// had none, [to] null = it was taken away.
  static Future<void> price(
    DatabaseExecutor db, {
    AuditAction action = AuditAction.priceChange,
    required int productId,
    String? productName,
    required int? from,
    required int? to,
    required String? currency,
    String? currencyBefore,
    int? packageId,
    int? levelId,
    int? invoiceNo,
  }) async {
    if (from == to && (currencyBefore ?? currency) == currency) return;
    final package = packageId == null
        ? const <Map<String, Object?>>[]
        : await db.rawQuery(
            'SELECT u.name_ar FROM product_packages k '
            'JOIN units u ON u.id = k.unit_id WHERE k.id = ?',
            [packageId],
          );
    final level = await row(db, 'price_levels', levelId);
    await AuditRepository(db).log(
      action,
      productId: productId,
      productName: productName,
      entityType: 'product',
      entityId: productId,
      details: {
        'from': from,
        'to': to,
        'currency': currency,
        if (currencyBefore != currency) 'currency_before': currencyBefore,
        // Which price: `price` alone is the product's own.
        'package_id': ?packageId,
        if (package.isNotEmpty) 'package': package.first['name_ar'],
        if (level != null) ...{
          'level': levelId,
          'level_ar': level['name_ar'],
          'level_en': level['name_en'],
        },
        'invoice_no': invoiceNo,
      },
    );
  }

  /// A package ([unit]: "carton") of a product was added, changed, removed.
  static Future<void> packageChanged(
    DatabaseExecutor db,
    int productId,
    String? productName,
    Future<String?> unit,
    Map<String, List<Object?>> changed,
  ) async =>
      AuditRepository(db).log(
        AuditAction.productEdit,
        entityType: 'product',
        entityId: productId,
        productName: productName,
        details: {'package': await unit, 'changes': changed},
      );

  // ---- Customers ------------------------------------------------------------------

  static const List<String> _customerFields = [
    'name',
    'phone',
    'address',
    'notes',
    'credit_limit_base_minor',
    'default_due_days',
  ];

  static Future<void> customerMade(DatabaseExecutor db, int id) async {
    final now = await row(db, 'customers', id);
    if (now == null) return;
    await AuditRepository(db).log(
      AuditAction.customerCreate,
      entityType: 'customer',
      entityId: id,
      details: {'customer': now['name'], 'phone': now['phone']},
    );
  }

  static Future<void> customerChanged(
    DatabaseExecutor db,
    int id,
    Map<String, Object?>? before,
  ) async {
    final now = await row(db, 'customers', id);
    if (now == null || before == null) return;
    final audit = AuditRepository(db);
    final changed = changes(before, now, _customerFields);
    if (before['price_level_id'] != now['price_level_id']) {
      Future<Object?> level(Object? of) async =>
          (await row(db, 'price_levels', of as int?))?['name_ar'];
      changed['price_level'] = [
        await level(before['price_level_id']),
        await level(now['price_level_id']),
      ];
    }
    if (changed.isNotEmpty) {
      await audit.log(
        AuditAction.customerEdit,
        entityType: 'customer',
        entityId: id,
        details: {'customer': now['name'], 'changes': changed},
      );
    }
    if (before['is_active'] != now['is_active']) {
      await audit.log(
        now['is_active'] == 1
            ? AuditAction.customerOn
            : AuditAction.customerOff,
        entityType: 'customer',
        entityId: id,
        details: {'customer': now['name']},
      );
    }
  }

  /// A customer's account (a line, a card) added, changed, switched off.
  static const List<String> _accountFields = [
    'provider',
    'account_number',
    'label',
    'notes',
    'next_due_at',
    'is_active',
  ];

  static Future<void> accountChanged(
    DatabaseExecutor db,
    int id,
    Map<String, Object?>? before,
  ) async {
    final now = await row(db, 'customer_accounts', id);
    if (now == null) return;
    final changed = before == null
        ? const <String, List<Object?>>{}
        : changes(before, now, _accountFields);
    if (before != null && changed.isEmpty) return;
    final customerId = now['customer_id']! as int;
    await AuditRepository(db).log(
      AuditAction.customerEdit,
      entityType: 'customer',
      entityId: customerId,
      details: {
        'customer': (await row(db, 'customers', customerId))?['name'],
        'account': now['account_number'],
        if (before == null) 'account_added': 1,
        if (changed.isNotEmpty) 'changes': changed,
      },
    );
  }

  // ---- Suppliers, places, the lists of the shop ----------------------------------------

  static const List<String> _supplierFields = [
    'name',
    'phone',
    'address',
    'notes',
    'currency_code',
    'delivery_days',
    'is_active',
  ];

  /// Supplier [id] was added ([before] null) or changed.
  static Future<void> supplierSaved(
    DatabaseExecutor db,
    int id,
    Map<String, Object?>? before,
  ) async {
    final now = await row(db, 'suppliers', id);
    if (now == null) return;
    final changed = before == null
        ? const <String, List<Object?>>{}
        : changes(before, now, _supplierFields);
    if (before != null && changed.isEmpty) return;
    await AuditRepository(db).log(
      AuditAction.supplierSave,
      entityType: 'supplier',
      entityId: id,
      details: {
        'supplier': now['name'],
        if (before == null) 'added': 1 else 'changes': changed,
      },
    );
  }

  /// The name of stock place [id] — said only where the shop has several.
  static Future<String?> place(DatabaseExecutor db, int id) async {
    if (!await StockLedger.severalPlaces(db)) return null;
    return (await row(db, 'stock_locations', id))?['name'] as String?;
  }

  /// [name] was taken off one of the shop's own lists ([list]: 'unit',
  /// 'expense_category'…).
  static Future<void> removed(DatabaseExecutor db, String list, String name) =>
      renamed(db, list, name, null);

  /// [from] on one of the shop's lists is called [to] now; null = it is gone.
  static Future<void> renamed(
    DatabaseExecutor db,
    String list,
    String? from,
    String? to,
  ) async {
    if (from == to) return;
    await AuditRepository(db).log(
      AuditAction.settingChange,
      entityType: 'settings',
      details: {'key': list, 'from': from, 'to': to},
    );
  }

  // ---- A sale ------------------------------------------------------------------------

  /// A counter that has not reached the main device for this long says so with
  /// every sale (the alert's own limit may be longer).
  static const Duration outOfReach = Duration(minutes: 30);

  /// THE SALE [saved] — the last thing of its transaction. One small line; a
  /// discount, and each line that brought less than it cost, one more each.
  static Future<void> sale(DatabaseExecutor db, Invoice saved) async {
    final audit = AuditRepository(db);
    final owed = (saved.newBalanceBaseMinor ?? 0) -
        (saved.prevBalanceBaseMinor ?? 0);
    await audit.log(
      AuditAction.sale,
      entityType: 'invoice',
      entityId: saved.id,
      customerId: saved.customerId,
      details: {
        'invoice_no': saved.invoiceNo,
        'amount': saved.totalBaseMinor,
        'customer': saved.customerName,
        'items': saved.items.length,
        // What stayed on the customer's account.
        'unpaid': saved.customerId == null || owed <= 0 ? null : owed,
        'offline_minutes': await _minutesOutOfReach(db),
      },
    );
    final discount = saved.discountMinor;
    if (discount > 0 && saved.subtotalMinor > 0) {
      await audit.log(
        AuditAction.saleDiscount,
        entityType: 'invoice',
        entityId: saved.id,
        customerId: saved.customerId,
        details: {
          'invoice_no': saved.invoiceNo,
          'customer': saved.customerName,
          'discount_bp': (discount * 10000 / saved.subtotalMinor).round(),
          'amount': _inBase(saved, discount),
        },
      );
    }
    for (final item in saved.items) {
      final cost = item.cost?.baseMinor;
      final net = item.netBaseMinor;
      if (cost == null || net == null || net >= cost) continue;
      await audit.log(
        AuditAction.saleBelowCost,
        productId: item.productId,
        productName: item.productName,
        customerId: saved.customerId,
        entityType: 'invoice',
        entityId: saved.id,
        details: {
          'invoice_no': saved.invoiceNo,
          'sold_for': net,
          'cost': cost,
          'amount': net - cost,
        },
      );
    }
  }

  /// [discount] of a sale in the base currency, by the rate of its total.
  static int _inBase(Invoice sale, int discount) => sale.totalMinor == 0
      ? discount
      : (BigInt.from(discount) *
              BigInt.from(sale.totalBaseMinor) ~/
              BigInt.from(sale.totalMinor))
          .toInt();

  /// For how many minutes this counter has not heard from the main device;
  /// null when it has just now, and on every other device.
  static Future<int?> _minutesOutOfReach(DatabaseExecutor db) async {
    final sync = SyncRepository(db);
    if (await sync.role() != DeviceRole.client) return null;
    final now = DateTime.now();
    if (await sync.hubReachable(now: now)) return null;
    final last = await SyncStore(db).readInt(SyncStore.lastSyncAt);
    if (last <= 0) return null;
    final away = now.toUtc().millisecondsSinceEpoch - last;
    return away < outOfReach.inMilliseconds ? null : away ~/ 60000;
  }

  // ---- Settings -------------------------------------------------------------------

  /// SETTINGS THAT ARE NOT SAID HERE: what the app itself keeps in the table
  /// (stamps, counters, the licence, what was asked once), and what has an
  /// action of its own (the PIN, the payment QR, shifts, stock…).
  static bool isSaid(String key) =>
      !_quietSettings.contains(key) &&
      !key.startsWith(SettingsKeys.legalFooterText);

  static const Set<String> _quietSettings = {
    SettingsKeys.setupDone,
    SettingsKeys.lastNewItemUnitId,
    SettingsKeys.orderCoverDays,
    SettingsKeys.autoDeleteLastRunAt,
    SettingsKeys.pinHash,
    SettingsKeys.pinSalt,
    SettingsKeys.pinFailedAttempts,
    SettingsKeys.pinLockedUntil,
    SettingsKeys.pinRecoveryHash,
    SettingsKeys.pinRecoverySalt,
    SettingsKeys.pinRecoveryFailedAttempts,
    SettingsKeys.pinRecoveryLockedUntil,
    SettingsKeys.pinLockTimer,
    SettingsKeys.pinRecoveryLockTimer,
    SettingsKeys.pinUserLockTimers,
    SettingsKeys.pinRecoveryOfferShown,
    SettingsKeys.adminRequirePin,
    SettingsKeys.voidMaxAgeDays,
    SettingsKeys.debtReportEnabled,
    SettingsKeys.debtReportEnabledAt,
    SettingsKeys.debtReportFolderUri,
    SettingsKeys.debtReportFolderName,
    SettingsKeys.debtReportFolderKind,
    SettingsKeys.backupAutoEnabled,
    SettingsKeys.backupAutoEnabledAt,
    SettingsKeys.backupLastAt,
    SettingsKeys.licenseCode,
    SettingsKeys.licenseState,
    SettingsKeys.paymentQrEnabled,
    SettingsKeys.paymentQrText,
    SettingsKeys.paymentQrImageBase64,
    SettingsKeys.paymentQrCaption,
    SettingsKeys.paymentQrNote,
    SettingsKeys.legalFooterEnabled,
    SettingsKeys.faturaWarningShown,
    SettingsKeys.dailySummaryEnabled,
    SettingsKeys.dailySummaryEnabledAt,
    SettingsKeys.shiftsEnabled,
    SettingsKeys.shiftBlindClose,
    SettingsKeys.shiftNoShiftRule,
    SettingsKeys.inventoryEnabled,
    SettingsKeys.inventorySince,
    SettingsKeys.countersStock,
    SettingsKeys.inventoryRolesAsked,
    SettingsKeys.purchasesEnabled,
    SettingsKeys.purchasesSince,
    SettingsKeys.purchaseTaxInCost,
    SettingsKeys.purchasesRolesAsked,
    SettingsKeys.multiLocationEnabled,
    SettingsKeys.multiLocationRolesAsked,
    SettingsKeys.stockCheckedAt,
    SettingsKeys.leftShopNotice,
    SettingsKeys.activitySeen,
    SettingsKeys.alertNotified,
  };

  static const int _shownLength = 60;

  /// Setting [key] was [from] (null = nothing stored: the default) and is now
  /// [to]. A picture is said, not shown; a long text is cut. (Not while a new
  /// phone is being set up: those are first choices, not changes.)
  static Future<void> setting(
    DatabaseExecutor db,
    String key,
    String? from,
    String to,
  ) async {
    final was = from ?? SettingsKeys.defaults[key];
    if (!isSaid(key) || was == to || (was ?? '').isEmpty && to.isEmpty) return;
    final setup = await db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [SettingsKeys.setupDone],
    );
    if (setup.isEmpty || setup.first['value'] != '1') return;
    String? shown(String? value) => value == null
        ? null
        : key == SettingsKeys.shopLogoBase64
            ? (value.isEmpty ? '' : '…')
            : value.length > _shownLength
                ? '${value.substring(0, _shownLength)}…'
                : value;
    await AuditRepository(db).log(
      AuditAction.settingChange,
      entityType: 'settings',
      details: {'key': key, 'from': shown(was), 'to': shown(to)},
    );
  }

}
