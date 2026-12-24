import 'dart:convert';
import 'dart:typed_data';

import '../db/sync_schema.dart';

/// HOW A ROW OF EACH TABLE TRAVELS (app 1.4.0).
///
/// Inside one database rows refer to each other by `id`, and an id means
/// nothing on another device. On the wire a row therefore carries, for
/// every column that points at another row, THE UUID OF THAT ROW; the
/// device that receives it looks its own id up. This file says which
/// columns those are. `PRAGMA foreign_key_list` would not be enough: many
/// links were never declared (who made the row, the package of a line, the
/// subject of an audit line…).
///
/// test/data/sync_spec_test.dart reads the real schema and fails when a
/// table has an integer column named like a link that is neither here nor
/// in [notReferences] — a column added by a later version cannot be
/// forgotten.
abstract final class SyncSpec {
  /// The columns of EVERY table that point at a user.
  static const Map<String, String> commonReferences = {
    'created_by_user_id': 'users',
    'updated_by_user_id': 'users',
  };

  /// table → column → the table the column points at (always its `id`).
  static const Map<String, Map<String, String>> references = {
    'product_groups': {'parent_id': 'product_groups'},
    'products': {
      'unit_id': 'units',
      'supplier_id': 'suppliers',
      'group_id': 'product_groups',
    },
    'product_packages': {'product_id': 'products', 'unit_id': 'units'},
    'product_level_prices': {'product_id': 'products'},
    'package_level_prices': {'package_id': 'product_packages'},
    'stock_rules': {
      'product_id': 'products',
      'location_id': 'stock_locations',
    },
    'customer_accounts': {
      'customer_id': 'customers',
      'default_product_id': 'products',
    },
    'customer_prices': {
      'customer_id': 'customers',
      'product_id': 'products',
      'package_id': 'product_packages',
    },
    'users': {'role_id': 'roles'},
    'devices': {'location_id': 'stock_locations'},
    'shifts': {
      'user_id': 'users',
      'owner_key': 'users',
      'closed_by_user_id': 'users',
    },
    'shift_cash': {'shift_id': 'shifts'},
    'cash_movements': {'shift_id': 'shifts', 'approved_by_user_id': 'users'},
    'invoices': {
      'customer_id': 'customers',
      'account_id': 'customer_accounts',
      'voided_by_user_id': 'users',
      'shift_id': 'shifts',
      'void_shift_id': 'shifts',
      'location_id': 'stock_locations',
    },
    'invoice_items': {
      'invoice_id': 'invoices',
      'product_id': 'products',
      'package_id': 'product_packages',
      'location_id': 'stock_locations',
    },
    'invoice_returns': {
      'invoice_id': 'invoices',
      'customer_id': 'customers',
      'shift_id': 'shifts',
    },
    'invoice_return_items': {
      'return_id': 'invoice_returns',
      'invoice_item_id': 'invoice_items',
      'product_id': 'products',
      'location_id': 'stock_locations',
    },
    'purchases': {
      'supplier_id': 'suppliers',
      'location_id': 'stock_locations',
      'corrects_id': 'purchases',
      'voided_by_user_id': 'users',
    },
    'purchase_items': {
      'purchase_id': 'purchases',
      'product_id': 'products',
      'package_id': 'product_packages',
      'order_item_id': 'purchase_order_items',
    },
    'purchase_orders': {
      'supplier_id': 'suppliers',
      'cancelled_by_user_id': 'users',
    },
    'purchase_order_items': {
      'order_id': 'purchase_orders',
      'product_id': 'products',
      'package_id': 'product_packages',
    },
    'purchase_returns': {
      'purchase_id': 'purchases',
      'supplier_id': 'suppliers',
      'location_id': 'stock_locations',
    },
    'purchase_return_items': {
      'purchase_return_id': 'purchase_returns',
      'purchase_item_id': 'purchase_items',
      'product_id': 'products',
    },
    'voucher_batches': {
      'product_id': 'products',
      'purchase_item_id': 'purchase_items',
    },
    'voucher_codes': {
      'product_id': 'products',
      'batch_id': 'voucher_batches',
      'invoice_id': 'invoices',
      'invoice_item_id': 'invoice_items',
      'sold_customer_id': 'customers',
    },
    'debt_transactions': {
      'customer_id': 'customers',
      'invoice_id': 'invoices',
      'return_id': 'invoice_returns',
      'reverses_id': 'debt_transactions',
      'shift_id': 'shifts',
    },
    'supplier_transactions': {
      'supplier_id': 'suppliers',
      'purchase_id': 'purchases',
      'purchase_return_id': 'purchase_returns',
      'reverses_id': 'supplier_transactions',
      'shift_id': 'shifts',
    },
    'stocktakes': {'location_id': 'stock_locations'},
    'stocktake_lines': {
      'stocktake_id': 'stocktakes',
      'product_id': 'products',
      'replaces_id': 'stocktake_lines',
    },
    'stock_transfers': {
      'from_location_id': 'stock_locations',
      'to_location_id': 'stock_locations',
    },
    'stock_transfer_items': {
      'transfer_id': 'stock_transfers',
      'product_id': 'products',
    },
    'transfer_receipts': {
      'transfer_id': 'stock_transfers',
      'location_id': 'stock_locations',
    },
    'transfer_receipt_items': {
      'receipt_id': 'transfer_receipts',
      'transfer_item_id': 'stock_transfer_items',
      'product_id': 'products',
    },
    'stock_movements': {
      'location_id': 'stock_locations',
      'product_id': 'products',
      'invoice_id': 'invoices',
      'return_id': 'invoice_returns',
      'purchase_item_id': 'purchase_items',
      'purchase_return_item_id': 'purchase_return_items',
      'transfer_item_id': 'stock_transfer_items',
      'receipt_item_id': 'transfer_receipt_items',
      'stocktake_id': 'stocktakes',
      'reverses_id': 'stock_movements',
    },
    'recurring_expenses': {'category_id': 'expense_categories'},
    'expenses': {
      'category_id': 'expense_categories',
      'recurring_id': 'recurring_expenses',
      'shift_id': 'shifts',
    },
    'archived_days': {'archive_id': 'archive_runs'},
    'archived_stock': {
      'archive_id': 'archive_runs',
      'product_id': 'products',
      'location_id': 'stock_locations',
    },
    'archived_costs': {
      'archive_id': 'archive_runs',
      'product_id': 'products',
    },
    'audit_log': {'product_id': 'products', 'customer_id': 'customers'},
  };

  /// Columns where 0 is "none", not a row: the shift of a shop without
  /// users, a special price for the base unit.
  static const Map<String, Set<String>> zeroIsNone = {
    'shifts': {'owner_key'},
    'customer_prices': {'package_id'},
  };

  /// `audit_log.entity_id` points at a row of the table its `entity_type`
  /// names. A type that is not here (a bulk price change — its record is
  /// one device's own undo list —, a backup, the settings…) has no row
  /// another device could find: the number does not travel.
  static const String auditEntityColumn = 'entity_id';
  static const Map<String, String> auditEntityTables = {
    'archive': 'archive_runs',
    'batch': 'voucher_batches',
    'code': 'voucher_codes',
    'customer': 'customers',
    'debt_entry': 'debt_transactions',
    'expense': 'expenses',
    'invoice': 'invoices',
    'product': 'products',
    'location': 'stock_locations',
    'return': 'invoice_returns',
    'stock': 'stock_movements',
    // (App 2.0.4, so that a tap on the line opens them on every device.)
    'stocktake': 'stocktakes',
    'transfer': 'stock_transfers',
    'purchase': 'purchases',
    'order': 'purchase_orders',
    'purchase_return': 'purchase_returns',
    'supplier': 'suppliers',
    'supplier_entry': 'supplier_transactions',
    'role': 'roles',
    'shift': 'shifts',
    'user': 'users',
  };

  /// Integer columns that are named like a link and are none — the same on
  /// every device: a price level is one of five fixed slots (its id IS its
  /// identity), a licence number, a device number.
  static const Map<String, Set<String>> notReferences = {
    'product_level_prices': {'level_id'},
    'package_level_prices': {'level_id'},
    'customers': {'price_level_id'},
    'invoices': {'price_level_id'},
    'devices': {'license_id'},
  };

  /// THE TABLES WHOSE ROW IS ITS KEY (see `SyncSchema.naturalKeySql`): the
  /// columns that make the key. A row that arrives under a uuid this device
  /// does not know, but whose key it has, IS that row.
  static const Map<String, List<String>> naturalKeys = {
    'settings': ['key'],
    'currencies': ['code'],
    'price_levels': ['id'],
    'product_level_prices': ['product_id', 'level_id'],
    'package_level_prices': ['package_id', 'level_id'],
    'customer_prices': ['customer_id', 'product_id', 'package_id'],
    'stock_rules': ['product_id', 'location_id'],
    'shift_cash': ['shift_id', 'currency_code'],
    'archived_days': ['archive_id', 'day_start'],
    'archived_stock': ['archive_id', 'product_id', 'location_id'],
    'archived_costs': ['archive_id', 'product_id'],
  };

  /// Tables whose `id` is the same on every device and travels as it is.
  static const Set<String> sharedIdTables = {'price_levels'};

  /// TABLES THAT ALLOW ONE ROW PER KEY WITHOUT THE KEY BEING THE ROW'S
  /// NAME (a product has one package per unit — `UNIQUE (product_id,
  /// unit_id)`): two devices that both added "box" to one product made two
  /// rows the database will not hold side by side. The one that reached
  /// the Hub first stays; the other device's row BECOMES it (it takes that
  /// uuid, and what points at it follows). Unlike [naturalKeys] other rows
  /// point at these, so the Hub remembers which uuid stood for which
  /// (`SyncStore.aliasPrefix`).
  static const Map<String, List<String>> sameRowKeys = {
    'product_packages': ['product_id', 'unit_id'],
  };

  /// The key that makes two rows of [table] the same row; null = only the
  /// uuid does.
  static List<String>? keyOf(String table) =>
      naturalKeys[table] ?? sameRowKeys[table];

  /// WHAT A CLIENT MAY DELETE (app 1.4b): what it may also make and that
  /// the app deletes at all — a product nothing was sold of, a package, a
  /// price of a level, an expense. A delete of anything else that arrives
  /// from a client is not carried out: the row is sent back to it.
  /// (Documents are voided, never deleted, on a client; the ledger and the
  /// shifts are never deleted anywhere.)
  static const Set<String> clientDeletable = {
    'products',
    'product_packages',
    'product_level_prices',
    'package_level_prices',
    'expenses',
  };

  /// ROWS THAT ARE WRITTEN ONCE AND NEVER CHANGED: a row of these that the
  /// Hub already has is not written again, whatever arrives.
  static const Set<String> writtenOnce = {
    'debt_transactions',
    'cash_movements',
    'audit_log',
    'stock_movements',
    'supplier_transactions',
    'stocktake_lines',
    'transfer_receipts',
    'transfer_receipt_items',
    // A transfer is never changed (app 2.0.2): what became of it is a
    // paper of its own.
    'stock_transfers',
    'stock_transfer_items',
    // (NOT the lines of an order: merging two products moves the open ones
    // to the product that stays, app 2.0.7. Nothing else changes them.)
  };

  /// The references of [table], the common ones included.
  static Map<String, String> referencesOf(String table) => {
        ...commonReferences,
        ...?references[table],
      };

  // ---- Values on the wire ------------------------------------------------

  /// A column's value as JSON carries it: numbers and text as they are, a
  /// BLOB as `{"b": "<base64>"}`.
  static Object? encodeValue(Object? value) => value is Uint8List
      ? {'b': base64Encode(value)}
      : value is List<int>
          ? {'b': base64Encode(value)}
          : value;

  /// The inverse of [encodeValue].
  static Object? decodeValue(Object? value) {
    if (value is Map) {
      final blob = value['b'];
      if (blob is String) return base64Decode(blob);
      throw const FormatException('not a value');
    }
    return value;
  }
}

/// ONE ROW ON ITS WAY TO ANOTHER DEVICE.
class WireRow {
  const WireRow({
    required this.table,
    required this.uuid,
    required this.seq,
    this.deleted = false,
    this.values = const {},
    this.parents = const {},
    this.cols = allColumns,
    this.others = 0,
  });

  /// "Every column" as a mask.
  static const int allColumns = -1;

  factory WireRow.fromJson(Map<String, Object?> json) {
    final table = SyncSchema.tableOf(json['t']! as int);
    final uuid = SyncSchema.uuidFromText(json['u'] as String?);
    if (uuid == null) throw const FormatException('row without an id');
    return WireRow(
      // A table a NEWER app knows and this one does not: kept as '' and
      // skipped by the applier (the two devices' versions are compared at
      // the handshake, so this is a second line of defence).
      table: table ?? '',
      uuid: uuid,
      seq: json['s']! as int,
      deleted: json['d'] == 1,
      values: {
        for (final MapEntry(:key, :value)
            in ((json['r'] as Map?) ?? const {}).entries)
          key as String: SyncSpec.decodeValue(value),
      },
      parents: {
        for (final MapEntry(:key, :value)
            in ((json['p'] as Map?) ?? const {}).entries)
          key as String: value as String?,
      },
      cols: (json['c'] as int?) ?? allColumns,
      others: (json['h'] as int?) ?? 0,
    );
  }

  final String table;
  final Uint8List uuid;

  /// The line of the sender's change log this row was read for.
  final int seq;

  /// A tombstone: the row is gone.
  final bool deleted;

  /// Every column that is not a link (and not `id`), by name.
  final Map<String, Object?> values;

  /// Every link column → the uuid (hex) of the row it points at; null = no
  /// row.
  final Map<String, String?> parents;

  /// ON ITS WAY UP (a client's row for the Hub): the columns the client
  /// changed since the Hub last had the row — a bit per column
  /// (`SyncSchema.mergeColumns`); [allColumns] = all of them (a new row, or
  /// not known).
  final int cols;

  /// ON ITS WAY DOWN (the Hub's row for a client): the columns OTHER
  /// devices changed since this client last had the row. Only looked at
  /// when the client has changed the row itself and not sent that yet.
  final int others;

  String get uuidHex => SyncSchema.uuidText(uuid);

  /// The same row with other [seq], [cols], [others] or [parents].
  WireRow copy({
    int? seq,
    int? cols,
    int? others,
    Map<String, String?>? parents,
  }) =>
      WireRow(
        table: table,
        uuid: uuid,
        seq: seq ?? this.seq,
        deleted: deleted,
        values: values,
        parents: parents ?? this.parents,
        cols: cols ?? this.cols,
        others: others ?? this.others,
      );

  Map<String, Object?> toJson() => {
        't': SyncSchema.tableNo[table],
        'u': uuidHex,
        's': seq,
        if (deleted) 'd': 1,
        if (!deleted)
          'r': {
            for (final MapEntry(:key, :value) in values.entries)
              key: SyncSpec.encodeValue(value),
          },
        if (!deleted && parents.isNotEmpty) 'p': parents,
        if (cols != allColumns) 'c': cols,
        if (others != 0) 'h': others,
      };
}
