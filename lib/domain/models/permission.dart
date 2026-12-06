/// USERS & PERMISSIONS (app 1.3.0): what a user may do, the roles that say
/// so, and the users themselves. Pure Dart — no database, no widgets.
library;

import 'dart:convert';

/// One thing a role may or may not do. [wire] is the name stored in
/// `roles.permissions` and in the audit log: never rename one, never reuse
/// one for something else.
enum Permission {
  /// Save a sale.
  sell('sell'),

  /// Give a discount on an invoice — up to the role's `discountMaxBp`.
  discount('discount'),

  /// Change an item's price while selling.
  changePrice('changePrice'),

  /// Save a sale with a line priced below its cost.
  sellBelowCost('sellBelowCost'),

  /// Sell on credit or with a partial payment.
  sellOnCredit('sellOnCredit'),

  /// Open the debts (the debtors list, a customer's account, statements)
  /// and take payments.
  debtPayments('debtPayments'),

  /// Write the ledger by hand: manual debts, opening balances, reversing an
  /// entry, adjusting a balance.
  debtAdjust('debtAdjust'),

  /// Take goods back (a return document).
  returns('returns'),

  /// Void an invoice.
  voidInvoices('voidInvoices'),

  /// Delete invoices, the retention period, archiving a year.
  deleteInvoices('deleteInvoices'),

  /// See cost prices and the profit reports.
  viewCostProfit('viewCostProfit'),

  /// Open the statistics (and the daily summary).
  viewStatistics('viewStatistics'),

  /// Open the invoice archive.
  viewArchive('viewArchive'),

  /// Add, edit and delete products, their prices, units and packages.
  manageProducts('manageProducts'),

  /// The bulk price change and the bulk cost change.
  bulkPriceCost('bulkPriceCost'),

  /// Add and edit customers, their accounts and their special prices.
  manageCustomers('manageCustomers'),

  /// Card codes: load, reveal, void, return to stock, export, look up.
  cardCodes('cardCodes'),

  /// Record, edit and delete expenses.
  expenses('expenses'),

  /// Open and close one's own shift.
  shifts('shifts'),

  /// Cash in / cash out of the drawer during a shift.
  cashInOut('cashInOut'),

  /// See every user's shifts and the expected cash, correct a closed shift.
  manageShifts('manageShifts'),

  /// Open the settings.
  settings('settings'),

  /// Backup, restore, archive files.
  backupRestore('backupRestore'),

  /// Add, edit and remove users; edit roles and their permissions.
  manageUsers('manageUsers');

  const Permission(this.wire);

  final String wire;

  static Permission? fromWire(String? wire) {
    for (final permission in values) {
      if (permission.wire == wire) return permission;
    }
    return null;
  }
}

/// The preset roles' keys (`roles.preset_key`).
abstract final class RolePreset {
  static const String owner = 'OWNER';
  static const String manager = 'MANAGER';
  static const String cashier = 'CASHIER';
}

/// What a Manager may do until the Owner says otherwise: everything but
/// deleting invoices, cost and profit, the settings, backup and restore,
/// and the users.
const Set<Permission> defaultManagerPermissions = {
  Permission.sell,
  Permission.discount,
  Permission.changePrice,
  Permission.sellBelowCost,
  Permission.sellOnCredit,
  Permission.debtPayments,
  Permission.debtAdjust,
  Permission.returns,
  Permission.voidInvoices,
  Permission.viewStatistics,
  Permission.viewArchive,
  Permission.manageProducts,
  Permission.bulkPriceCost,
  Permission.manageCustomers,
  Permission.cardCodes,
  Permission.expenses,
  Permission.shifts,
  Permission.cashInOut,
  Permission.manageShifts,
};

/// A Cashier sells, takes debt payments and opens and closes their own
/// shift. Everything else is off.
const Set<Permission> defaultCashierPermissions = {
  Permission.sell,
  Permission.debtPayments,
  Permission.shifts,
};

/// 100 % in basis points.
const int fullDiscountBp = 10000;

/// A role: a name and what it may do.
class Role {
  const Role({
    this.id,
    this.presetKey,
    this.name,
    this.permissions = const {},
    this.discountMaxBp = 0,
    this.isActive = true,
    this.sortOrder = 0,
  });

  final int? id;

  /// [RolePreset] for the three built-in roles; null for the shop's own.
  final String? presetKey;

  /// Null on a preset the shop never renamed: its name is then the
  /// built-in one in the app's language.
  final String? name;

  /// What the role may do. Read through [allows]: the Owner role may do
  /// everything whatever this holds.
  final Set<Permission> permissions;

  /// The largest discount the role may give, in basis points of the
  /// subtotal (10000 = no limit). Only means something with
  /// [Permission.discount].
  final int discountMaxBp;
  final bool isActive;
  final int sortOrder;

  bool get isOwner => presetKey == RolePreset.owner;
  bool get isPreset => presetKey != null;

  /// THE question about a role. The Owner may do everything, always.
  bool allows(Permission permission) =>
      isOwner || permissions.contains(permission);

  /// The largest discount, in basis points: 0 without the permission.
  int get maxDiscountBp => isOwner
      ? fullDiscountBp
      : allows(Permission.discount)
          ? discountMaxBp
          : 0;

  Role copyWith({
    String? name,
    bool clearName = false,
    Set<Permission>? permissions,
    int? discountMaxBp,
    bool? isActive,
    int? sortOrder,
  }) =>
      Role(
        id: id,
        presetKey: presetKey,
        name: clearName ? null : (name ?? this.name),
        permissions: permissions ?? this.permissions,
        discountMaxBp: discountMaxBp ?? this.discountMaxBp,
        isActive: isActive ?? this.isActive,
        sortOrder: sortOrder ?? this.sortOrder,
      );

  /// The stored form of [permissions]: a JSON list of wire names, in the
  /// order of the enum.
  static String encodePermissions(Set<Permission> permissions) => jsonEncode([
        for (final permission in Permission.values)
          if (permissions.contains(permission)) permission.wire,
      ]);

  /// Names this version does not know (a permission of a newer app) are
  /// left out; text that is not a list is "nothing allowed".
  static Set<Permission> decodePermissions(String? stored) {
    if (stored == null || stored.isEmpty) return const {};
    try {
      final decoded = jsonDecode(stored);
      if (decoded is! List) return const {};
      return {
        for (final wire in decoded)
          if (wire is String) ?Permission.fromWire(wire),
      };
    } on FormatException {
      return const {};
    }
  }

  factory Role.fromMap(Map<String, Object?> row) => Role(
        id: row['id'] as int?,
        presetKey: row['preset_key'] as String?,
        name: row['name'] as String?,
        permissions: decodePermissions(row['permissions'] as String?),
        discountMaxBp: (row['discount_max_bp'] as int?) ?? 0,
        isActive: (row['is_active'] as int?) != 0,
        sortOrder: (row['sort_order'] as int?) ?? 0,
      );

  Map<String, Object?> toRow() => {
        'preset_key': presetKey,
        'name': name,
        'permissions': encodePermissions(permissions),
        'discount_max_bp': discountMaxBp.clamp(0, fullDiscountBp),
        'is_active': isActive ? 1 : 0,
        'sort_order': sortOrder,
      };
}

/// Someone who uses the app.
class AppUser {
  const AppUser({
    this.id,
    required this.name,
    required this.roleId,
    this.isPrimary = false,
    this.hasOwnPin = false,
    this.isActive = true,
    this.removedAt,
    this.color,
    this.initials,
  });

  final int? id;
  final String name;
  final int roleId;

  /// THE FIRST USER, the Owner the shop started with: their PIN is the
  /// shop's own PIN (with its recovery code). Never deactivated, removed or
  /// given another role.
  final bool isPrimary;

  /// A PIN of their own is stored (everyone but the primary owner).
  final bool hasOwnPin;
  final bool isActive;

  /// Removed from the lists; the row stays, so that what they did keeps
  /// its name.
  final DateTime? removedAt;

  /// The tile colour (ARGB) and up to two letters shown on it; null = made
  /// from the name.
  final int? color;
  final String? initials;

  bool get isRemoved => removedAt != null;

  /// Can sign in.
  bool get canSignIn => isActive && !isRemoved;

  /// The letters on the tile: [initials], or the first letters of the
  /// first two words of the name.
  String get badge {
    final own = initials?.trim() ?? '';
    if (own.isNotEmpty) return own;
    final words =
        name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    String first(String word) => String.fromCharCode(word.runes.first);
    return words.length == 1
        ? first(words[0])
        : '${first(words[0])}${first(words[1])}';
  }

  factory AppUser.fromMap(Map<String, Object?> row) => AppUser(
        id: row['id'] as int?,
        name: row['name'] as String,
        roleId: row['role_id'] as int,
        isPrimary: (row['is_primary'] as int?) == 1,
        hasOwnPin: ((row['pin_hash'] as String?) ?? '').isNotEmpty,
        isActive: (row['is_active'] as int?) != 0,
        removedAt: row['removed_at'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                row['removed_at'] as int,
                isUtc: true,
              ),
        color: row['color'] as int?,
        initials: row['initials'] as String?,
      );
}

/// The tile colours a new user is given in turn (ARGB).
const List<int> userTileColors = [
  0xFF12332B,
  0xFFB26A00,
  0xFF1565C0,
  0xFF6A1B9A,
  0xFFAD1457,
  0xFF2E7D32,
  0xFF4E342E,
  0xFF00838F,
];
