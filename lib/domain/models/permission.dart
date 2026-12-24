/// USERS & PERMISSIONS (app 1.3.0; permissions v2 in app 1.4.5): what a
/// user may do and see, the roles that say so, and the users themselves.
/// Pure Dart — no database, no widgets.
library;

import 'dart:convert';

/// One thing a role may or may not do. [wire] is the name stored in
/// `roles.permissions` and in the audit log: never rename one, never reuse
/// one for something else.
///
/// PERMISSIONS V2 (app 1.4.5): one permission for every screen and every
/// action. Nine were added, and what a few of the old ones cover became
/// narrower — the part that left each got a permission of its own:
///
/// | 1.3.0 – 1.4.4                  | 1.4.5                                |
/// |--------------------------------|--------------------------------------|
/// | `sellOnCredit` credit + partial| `sellOnCredit` + [sellPartial]       |
/// | `debtPayments` open + pay      | [viewDebts] + `debtPayments`         |
/// | `manageCustomers` add + edit   | [addCustomers] + `manageCustomers`   |
/// | (the customers page: anybody)  | [viewCustomers]                      |
/// | `manageProducts` add/edit/price| [addProducts] + `manageProducts` + [editPrices] |
/// | `expenses` record/edit/delete  | `expenses` + [manageExpenses]        |
/// | `shifts` open + close          | `shifts` + [closeShift]              |
/// | (devices: the Owner)           | [manageDevices]                      |
///
/// A role stored by an older version is read with the right-hand column
/// filled in ([RoleGrants.fromV1]): NOBODY LOSES WHAT THEY COULD DO.
///
/// New values go at the END of the enum (what is stored are the names, but
/// the order of the old ones is in tests and in people's heads).
enum Permission {
  /// Save a sale that is paid in full.
  sell('sell'),

  /// Give a discount on an invoice — up to the role's `discountMaxBp`.
  discount('discount'),

  /// Change an item's price while selling.
  changePrice('changePrice'),

  /// Save a sale with a line priced below its cost.
  sellBelowCost('sellBelowCost'),

  /// Sell fully on credit (nothing paid now). A part payment is
  /// [sellPartial].
  sellOnCredit('sellOnCredit'),

  /// Take a payment on a customer's debt. Opening the debts is [viewDebts]
  /// (a user who takes payments gets in as well).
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

  /// Open the invoices page (the archive). WHICH invoices it shows is the
  /// role's scope ([ScopeArea.invoices]).
  viewArchive('viewArchive'),

  /// Edit and delete products, their units and packages. Adding one is
  /// [addProducts]; changing a price is [editPrices].
  manageProducts('manageProducts'),

  /// The bulk price change and the bulk cost change.
  bulkPriceCost('bulkPriceCost'),

  /// Edit customers, their accounts and their special prices. Adding one is
  /// [addCustomers]; the page itself is [viewCustomers].
  manageCustomers('manageCustomers'),

  /// Card codes: load, reveal, void, return to stock, export, look up.
  cardCodes('cardCodes'),

  /// Open the expenses and record one. Which ones the list shows is the
  /// role's scope; editing and deleting is [manageExpenses].
  expenses('expenses'),

  /// Open one's own shift. Closing it is [closeShift].
  shifts('shifts'),

  /// Cash in / cash out of the drawer during a shift.
  cashInOut('cashInOut'),

  /// Close somebody else's shift, see the expected cash, correct a closed
  /// shift. (Whose shifts the list shows is the role's scope.)
  manageShifts('manageShifts'),

  /// Open the settings.
  settings('settings'),

  /// Backup, restore, archive files.
  backupRestore('backupRestore'),

  /// Add, edit and remove users; edit roles and their permissions.
  manageUsers('manageUsers'),

  // ---- app 1.4.5 ---------------------------------------------------------

  /// Save a sale with a part payment (the rest goes on the customer's
  /// account).
  sellPartial('sellPartial'),

  /// Open the debts: the debtors list, a customer's account, statements.
  viewDebts('viewDebts'),

  /// Open the customers page.
  viewCustomers('viewCustomers'),

  /// Add a customer.
  addCustomers('addCustomers'),

  /// Add a product (also: a new item typed at the sale becomes a product).
  addProducts('addProducts'),

  /// Change a product's price in the catalogue (also: keep a price typed
  /// at the sale as the product's price).
  editPrices('editPrices'),

  /// Edit and delete expenses, their categories and the recurring ones.
  manageExpenses('manageExpenses'),

  /// Close one's own shift and count the cash.
  closeShift('closeShift'),

  /// Devices & sync: add and remove devices, move the main device.
  manageDevices('manageDevices'),

  // ---- app 1.4.6 ---------------------------------------------------------

  /// Return or void a sale ANOTHER USER made — besides [returns] and
  /// [voidInvoices], which say what may be done at all. It also opens
  /// another user's (another device's) invoice to a user whose scope leaves
  /// it out: they find it by its number.
  correctOthers('correctOthers'),

  // ---- app 2.0.0: stock --------------------------------------------------

  /// Open the stock list and a product's history. (What a sale says about
  /// the stock under a line everybody sees.)
  viewStock('viewStock'),

  /// Count the opening stock.
  countStock('countStock'),

  /// "I counted it now" for one product, write-offs, minimum levels.
  adjustStock('adjustStock'),

  /// Sell more than there is where the shop forbids it.
  sellBelowStock('sellBelowStock'),

  // ---- app 2.0.1: purchases ------------------------------------------------
  /// Receive goods, send them back to the supplier, correct or void a
  /// purchase. The PRICES on it take [viewCostProfit]: without it the goods
  /// come in and the prices are missing until somebody fills them in.
  receivePurchases('receivePurchases'),

  /// Add, change and switch off suppliers.
  manageSuppliers('manageSuppliers'),

  /// What the shop owes its suppliers: the balances, paying, a starting
  /// balance or a correction. (Balances and payments — not what one thing
  /// cost.)
  paySuppliers('paySuppliers'),

  // ---- app 2.0.2: several locations ----------------------------------------
  /// Send goods to another place, receive them, say what became of a
  /// transfer; "Take from" another place for one sale.
  transferStock('transferStock'),

  /// Open a stocktake (since app 2.0.5 on any device), review it, apply or
  /// cancel it (the main device). (Counting in one is [countStock].)
  approveStocktake('approveStocktake'),

  // ---- app 2.0.4: the activity log -----------------------------------------
  /// Open the activity log — of everybody, of one device or of one user
  /// ([ActivityScope], in the role).
  viewActivityLog('viewActivityLog'),

  // ---- app 2.0.5: the cash drawer ------------------------------------------
  /// Open the cash drawer by hand. (With a sale it opens by itself, as the
  /// printer's settings say: that takes nothing but [sell].)
  openDrawer('openDrawer');

  const Permission(this.wire);

  final String wire;

  static Permission? fromWire(String? wire) {
    for (final permission in values) {
      if (permission.wire == wire) return permission;
    }
    return null;
  }
}

/// How the role editor groups the permissions — every permission is in
/// exactly one group (a test keeps it so).
enum PermissionGroup {
  selling,
  invoices,
  debts,
  customers,
  products,
  stock,
  cards,
  expenses,
  shifts,
  reports,
  admin,
}

const Map<PermissionGroup, List<Permission>> permissionGroups = {
  PermissionGroup.selling: [
    Permission.sell,
    Permission.sellOnCredit,
    Permission.sellPartial,
    Permission.discount,
    Permission.changePrice,
    Permission.sellBelowCost,
  ],
  PermissionGroup.invoices: [
    Permission.viewArchive,
    Permission.returns,
    Permission.voidInvoices,
    Permission.correctOthers,
    Permission.deleteInvoices,
  ],
  PermissionGroup.debts: [
    Permission.viewDebts,
    Permission.debtPayments,
    Permission.debtAdjust,
  ],
  PermissionGroup.customers: [
    Permission.viewCustomers,
    Permission.addCustomers,
    Permission.manageCustomers,
  ],
  PermissionGroup.products: [
    Permission.addProducts,
    Permission.manageProducts,
    Permission.editPrices,
    Permission.bulkPriceCost,
  ],
  PermissionGroup.stock: [
    Permission.viewStock,
    Permission.countStock,
    Permission.adjustStock,
    Permission.sellBelowStock,
    Permission.receivePurchases,
    Permission.manageSuppliers,
    Permission.paySuppliers,
    Permission.transferStock,
    Permission.approveStocktake,
  ],
  PermissionGroup.cards: [Permission.cardCodes],
  PermissionGroup.expenses: [
    Permission.expenses,
    Permission.manageExpenses,
  ],
  PermissionGroup.shifts: [
    Permission.shifts,
    Permission.closeShift,
    Permission.cashInOut,
    Permission.openDrawer,
    Permission.manageShifts,
  ],
  PermissionGroup.reports: [
    Permission.viewStatistics,
    Permission.viewCostProfit,
    Permission.viewActivityLog,
  ],
  PermissionGroup.admin: [
    Permission.settings,
    Permission.manageUsers,
    Permission.backupRestore,
    Permission.manageDevices,
  ],
};

/// THE OWNER'S PART OF THE APP: the settings, the users, backup and
/// restore, the devices — and what rewrites the whole shop. In a shop
/// WITHOUT users a counter does everything else without a PIN; these ask
/// for the shop's PIN (`UserSession.openCounter`).
const Set<Permission> ownerAreaPermissions = {
  Permission.settings,
  Permission.manageUsers,
  Permission.backupRestore,
  Permission.manageDevices,
  Permission.deleteInvoices,
  Permission.bulkPriceCost,
  // Applying a stocktake (app 2.0.2): on the main device only, like the
  // deletes and the bulk prices above.
  Permission.approveStocktake,
  // Who did what (app 2.0.4).
  Permission.viewActivityLog,
};

/// What "Other devices can add products and change prices" (a setting of
/// the main device, for a shop without users) switches off on the counters.
const Set<Permission> catalogPermissions = {
  Permission.addProducts,
  Permission.manageProducts,
  Permission.editPrices,
};

/// What "Other devices can receive, count and move stock" (a setting of the
/// main device, for a shop without users) switches off on the counters.
/// Selling below zero
/// where the shop forbids it is not the till's to decide: without users it
/// takes the shop's PIN, on every device.
const Set<Permission> countersStockPermissions = {
  Permission.countStock,
  Permission.adjustStock,
  Permission.receivePurchases,
  Permission.manageSuppliers,
  Permission.transferStock,
  // On a counter: opening one (it is applied on the main device only).
  Permission.approveStocktake,
};

/// WHAT NOBODY MAY ON A DISTRIBUTOR'S PHONE (app 2.0.7), the Owner
/// included: what these open never reaches such a phone (`FieldCopy`).
const Set<Permission> fieldPhonePermissions = {
  Permission.viewCostProfit,
  Permission.receivePurchases,
  Permission.manageSuppliers,
  Permission.paySuppliers,
};

/// EVERY permission of app 2.0 (docs/inventory-design.md §15): a role
/// somebody has gets none of them by itself.
const Set<Permission> stockPermissions = {
  Permission.viewStock,
  Permission.countStock,
  Permission.adjustStock,
  Permission.sellBelowStock,
  ...purchasePermissions,
  ...locationPermissions,
};

/// Of [stockPermissions], those that only mean something in a shop with
/// several locations (app 2.0.2): the owner is asked to give them to the
/// managers when several locations are switched on.
const Set<Permission> locationPermissions = {
  Permission.transferStock,
  Permission.approveStocktake,
};

/// Of [stockPermissions], those that only mean something in a shop that
/// enters what it buys. The owner is asked to give the managers the others
/// when stock is switched on, and these when purchases are.
const Set<Permission> purchasePermissions = {
  Permission.receivePurchases,
  Permission.manageSuppliers,
  Permission.paySuppliers,
};

/// A LIST WHOSE ROWS A ROLE MAY SEE IN PART (app 1.4.5): each has a
/// [DataScope] in the role.
enum ScopeArea {
  /// The invoices page (voided ones with their invoice).
  invoices('invoices'),

  /// Return documents.
  returns('returns'),

  /// Debt payments (receipts) and the other ledger entries.
  payments('payments'),

  /// Shifts and their Z reports.
  shifts('shifts'),

  /// Expenses.
  expenses('expenses'),

  /// THE STOCK (app 2.0.2): of every location, or ([DataScope.device]) only
  /// of the one this device sells from. ([DataScope.own] means the same as
  /// [DataScope.device] here: stock is nobody's own.) Only asked in a shop
  /// with several locations.
  stock('stock');

  const ScopeArea(this.wire);

  /// The choices the role editor offers for this list.
  List<DataScope> get choices => this == stock
      ? const [DataScope.all, DataScope.device]
      : DataScope.values;

  final String wire;

  static ScopeArea? fromWire(String? wire) {
    for (final area in values) {
      if (area.wire == wire) return area;
    }
    return null;
  }
}

/// HOW MUCH OF A LIST a role sees.
enum DataScope {
  /// Every device's and every user's rows.
  all('all'),

  /// What was recorded on the device the user is working on.
  device('device'),

  /// What the user recorded themselves (on any device).
  own('own');

  const DataScope(this.wire);

  final String wire;

  static DataScope? fromWire(String? wire) {
    for (final scope in values) {
      if (scope.wire == wire) return scope;
    }
    return null;
  }
}

/// WHOSE LINES OF THE ACTIVITY LOG a role reads (app 2.0.4), with
/// [Permission.viewActivityLog]. Unlike [DataScope] it can name ONE device or
/// ONE user of the shop — an accountant who looks after counter 2, a partner
/// who watches one cashier. Devices by their number in the shop and users by
/// the uuid of their row: both mean the same on every device.
class ActivityScope {
  const ActivityScope._(this.wire);

  /// Everything the shop did.
  static const ActivityScope all = ActivityScope._('all');

  /// What the reader did themselves.
  static const ActivityScope own = ActivityScope._('own');

  /// Device [no] (0 = the main device).
  factory ActivityScope.device(int no) => ActivityScope._('$_device$no');

  /// The user whose row has [uuid] (hex).
  factory ActivityScope.user(String uuid) => ActivityScope._('$_user$uuid');

  static const String _device = 'device:';
  static const String _user = 'user:';

  /// How it is stored in the role: 'all', 'own', 'device:2', 'user:9f3c…'.
  final String wire;

  int? get deviceNo => wire.startsWith(_device)
      ? int.tryParse(wire.substring(_device.length))
      : null;

  String? get userUuid =>
      wire.startsWith(_user) ? wire.substring(_user.length) : null;

  /// Null: a word this version does not know. (Whoever reads it then sees
  /// only their own lines: never more than was meant.)
  static ActivityScope? fromWire(String wire) {
    if (wire == all.wire) return all;
    if (wire == own.wire) return own;
    final scope = ActivityScope._(wire);
    return scope.deviceNo != null || (scope.userUuid ?? '').isNotEmpty
        ? scope
        : null;
  }

  @override
  bool operator ==(Object other) =>
      other is ActivityScope && other.wire == wire;

  @override
  int get hashCode => wire.hashCode;
}

/// The preset roles' keys (`roles.preset_key`).
abstract final class RolePreset {
  static const String owner = 'OWNER';
  static const String manager = 'MANAGER';
  static const String cashier = 'CASHIER';
}

/// What a Manager may do until the Owner says otherwise: everything but
/// deleting invoices, cost and profit, the settings, backup and restore,
/// the users and the devices.
const Set<Permission> defaultManagerPermissions = {
  Permission.sell,
  Permission.discount,
  Permission.changePrice,
  Permission.sellBelowCost,
  Permission.sellOnCredit,
  Permission.sellPartial,
  Permission.viewDebts,
  Permission.debtPayments,
  Permission.debtAdjust,
  Permission.returns,
  Permission.voidInvoices,
  Permission.correctOthers,
  Permission.viewStatistics,
  Permission.viewArchive,
  Permission.addProducts,
  Permission.manageProducts,
  Permission.editPrices,
  Permission.bulkPriceCost,
  Permission.viewCustomers,
  Permission.addCustomers,
  Permission.manageCustomers,
  Permission.cardCodes,
  Permission.expenses,
  Permission.manageExpenses,
  Permission.shifts,
  Permission.closeShift,
  Permission.cashInOut,
  Permission.manageShifts,
  Permission.viewStock,
  Permission.countStock,
  Permission.adjustStock,
  Permission.sellBelowStock,
  Permission.receivePurchases,
  Permission.manageSuppliers,
  Permission.paySuppliers,
  Permission.transferStock,
  Permission.approveStocktake,
  Permission.openDrawer,
};

/// A Manager sees every list whole.
const Map<ScopeArea, DataScope> defaultManagerScopes = {
  ScopeArea.invoices: DataScope.all,
  ScopeArea.returns: DataScope.all,
  ScopeArea.payments: DataScope.all,
  ScopeArea.shifts: DataScope.all,
  ScopeArea.expenses: DataScope.all,
  ScopeArea.stock: DataScope.all,
};

/// A Cashier sells for cash, sees their own invoices and opens and closes
/// their own shift. Everything else is off until the Owner switches it on.
const Set<Permission> defaultCashierPermissions = {
  Permission.sell,
  Permission.viewArchive,
  Permission.shifts,
  Permission.closeShift,
};

/// A Cashier sees their own rows only.
const Map<ScopeArea, DataScope> defaultCashierScopes = {
  ScopeArea.invoices: DataScope.own,
  ScopeArea.returns: DataScope.own,
  ScopeArea.payments: DataScope.own,
  ScopeArea.shifts: DataScope.own,
  ScopeArea.expenses: DataScope.own,
  ScopeArea.stock: DataScope.device,
};

/// What the Manager and Cashier presets were made with before app 1.4.5
/// (schema version 13 wrote exactly these lists).
const Set<Permission> v1ManagerPermissions = {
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

const Set<Permission> v1CashierPermissions = {
  Permission.sell,
  Permission.debtPayments,
  Permission.shifts,
};

/// 100 % in basis points.
const int fullDiscountBp = 10000;

/// WHAT A ROLE GRANTS: its permissions and how much of each list it sees —
/// and how that is stored in `roles.permissions` (one JSON list, as since
/// 1.3.0; no schema change):
///
///     ["@v2", "@v2.1", "@v2.2", "@v2.3", "@v2.4", "@v2.5", "sell", "viewArchive", …, "scope.invoices=own", …, "scope.activity=all"]
///
/// - `@v2` says the list was written by app 1.4.5 or later: its names mean
///   what [Permission] says today.
/// - a list WITHOUT it is from 1.3.0 – 1.4.4 and is read through [fromV1].
/// - names this version does not know (a newer app's) are left out.
/// - `@v2.1` says the list was written by app 1.4.6 or later, which knows
///   [Permission.correctOthers]. A 1.4.5 list without it gets that
///   permission when the role could correct others' sales then: it returns
///   or voids, and sees more than its own invoices. NOBODY LOSES ANYTHING.
/// - `@v2.2` says it was written by app 2.0.0 or later, which knows the
///   four stock permissions. A list without it has none of them, and gets
///   none: the owner gives them (asked once, when stock is switched on).
/// - `@v2.3` says it was written by app 2.0.1 or later, which knows the
///   three permissions of buying. The same rule.
/// - `@v2.4` says it was written by app 2.0.2 or later, which knows the
///   permissions of transfers and stocktakes and the list scope of the
///   stock. The same rule; a list without a stock scope sees every
///   location.
/// - `scope.activity=…` (app 2.0.4) is how much of the activity log a role
///   with [Permission.viewActivityLog] reads. The log used to be the
///   Owner's alone, so no role gets that permission by itself: the owner
///   gives it.
/// - `@v2.5` says it was written by app 2.0.5 or later, which knows
///   [Permission.openDrawer]. A list without it does not have it: whoever
///   opened no drawer yesterday opens none today until the owner says so.
class RoleGrants {
  const RoleGrants({
    this.permissions = const {},
    this.scopes = const {},
    this.activity = ActivityScope.all,
    this.v2 = true,
  });

  final Set<Permission> permissions;

  /// Missing = [DataScope.all].
  final Map<ScopeArea, DataScope> scopes;

  /// How much of the activity log.
  final ActivityScope activity;

  /// The stored list carried the `@v2` mark.
  final bool v2;

  static const String v2Mark = '@v2';
  static const String v21Mark = '@v2.1';
  static const String v22Mark = '@v2.2';
  static const String v23Mark = '@v2.3';
  static const String v24Mark = '@v2.4';
  static const String v25Mark = '@v2.5';

  static const String _activityPrefix = 'scope.activity=';
  static const String _scopePrefix = 'scope.';

  DataScope scopeOf(ScopeArea area) => scopes[area] ?? DataScope.all;

  /// The built-in grants of a preset role; null for any other role (and
  /// for the Owner, who may do everything whatever is stored).
  static RoleGrants? defaultsOf(String? presetKey) => switch (presetKey) {
        RolePreset.manager => const RoleGrants(
            permissions: defaultManagerPermissions,
            scopes: defaultManagerScopes,
          ),
        RolePreset.cashier => const RoleGrants(
            permissions: defaultCashierPermissions,
            scopes: defaultCashierScopes,
          ),
        _ => null,
      };

  /// The largest discount of a preset role nobody changed.
  static int? defaultDiscountOf(String? presetKey) => switch (presetKey) {
        RolePreset.manager => fullDiscountBp,
        RolePreset.cashier => 0,
        _ => null,
      };

  /// A role of app 1.3.0 – 1.4.4, read as what it MEANT: every permission
  /// it had, plus the new permission of each part that left one of them.
  /// It saw every list whole — except the shifts, which only
  /// `manageShifts` showed in full.
  static RoleGrants fromV1(Set<Permission> v1) {
    final permissions = <Permission>{
      ...v1,
      // The customers page was open to everybody.
      Permission.viewCustomers,
      if (v1.contains(Permission.sellOnCredit)) Permission.sellPartial,
      if (v1.contains(Permission.debtPayments)) Permission.viewDebts,
      if (v1.contains(Permission.manageCustomers)) Permission.addCustomers,
      if (v1.contains(Permission.manageProducts)) ...[
        Permission.addProducts,
        Permission.editPrices,
      ],
      if (v1.contains(Permission.expenses)) Permission.manageExpenses,
      if (v1.contains(Permission.shifts)) Permission.closeShift,
      // Every invoice was open to everybody who returns or voids.
      if (_corrects(v1)) Permission.correctOthers,
    };
    return RoleGrants(
      permissions: permissions,
      scopes: {
        ScopeArea.invoices: DataScope.all,
        ScopeArea.returns: DataScope.all,
        ScopeArea.payments: DataScope.all,
        ScopeArea.expenses: DataScope.all,
        ScopeArea.shifts: v1.contains(Permission.manageShifts)
            ? DataScope.all
            : DataScope.own,
      },
      v2: false,
    );
  }

  static bool _corrects(Set<Permission> permissions) =>
      permissions.contains(Permission.returns) ||
      permissions.contains(Permission.voidInvoices);

  /// What is stored in `roles.permissions` ([stored]) as grants.
  ///
  /// A v1 list is read as WHAT IT MEANT ([fromV1]) — nothing lost, and
  /// nothing new shown to somebody who works in the shop today (a cashier
  /// who took debt payments yesterday takes them today, opens the same
  /// invoices from a customer's page, and does not suddenly see the
  /// invoices page).
  ///
  /// The one exception: a PRESET NOBODY CHANGED (exactly the list and the
  /// largest discount schema 13 wrote) that NO USER HAS ([inUse] false)
  /// simply becomes today's default ([defaultsOf]) — a new shop's Cashier
  /// is the 1.4.5 Cashier. Whenever it is not known whether somebody has
  /// the role, somebody has.
  static RoleGrants decode(
    String? stored, {
    String? presetKey,
    int? discountMaxBp,
    bool inUse = true,
  }) {
    final permissions = <Permission>{};
    final scopes = <ScopeArea, DataScope>{};
    var v2 = false;
    var v21 = false;
    var activity = ActivityScope.all;
    if (stored != null && stored.isNotEmpty) {
      try {
        final decoded = jsonDecode(stored);
        if (decoded is List) {
          for (final token in decoded) {
            if (token is! String) continue;
            if (token == v2Mark) {
              v2 = true;
            } else if (token == v21Mark) {
              v21 = true;
            } else if (token.startsWith(_activityPrefix)) {
              activity = ActivityScope.fromWire(
                    token.substring(_activityPrefix.length),
                  ) ??
                  ActivityScope.own;
            } else if (token.startsWith(_scopePrefix)) {
              final parts = token.substring(_scopePrefix.length).split('=');
              if (parts.length != 2) continue;
              final area = ScopeArea.fromWire(parts[0]);
              final scope = DataScope.fromWire(parts[1]);
              if (area != null && scope != null) scopes[area] = scope;
            } else {
              final permission = Permission.fromWire(token);
              if (permission != null) permissions.add(permission);
            }
          }
        }
      } on FormatException {
        // Text that is not a list: nothing allowed.
      }
    }
    if (v2) {
      if (!v21 &&
          _corrects(permissions) &&
          scopes[ScopeArea.invoices] != DataScope.own) {
        permissions.add(Permission.correctOthers);
      }
      return RoleGrants(
        permissions: permissions,
        scopes: scopes,
        activity: activity,
      );
    }
    // The Owner's row says nothing and never did: `Role.allows` and
    // `Role.scopeOf` answer for it.
    if (presetKey == RolePreset.owner) {
      return RoleGrants(permissions: permissions, v2: false);
    }

    final defaults = defaultsOf(presetKey);
    if (!inUse &&
        defaults != null &&
        _isUntouchedV1(presetKey, permissions, discountMaxBp)) {
      return defaults;
    }
    return fromV1(permissions);
  }

  static bool _isUntouchedV1(
    String? presetKey,
    Set<Permission> v1,
    int? discountMaxBp,
  ) {
    final was = switch (presetKey) {
      RolePreset.manager => v1ManagerPermissions,
      RolePreset.cashier => v1CashierPermissions,
      _ => null,
    };
    if (was == null) return false;
    if (discountMaxBp != null &&
        discountMaxBp != defaultDiscountOf(presetKey)) {
      return false;
    }
    return v1.length == was.length && v1.containsAll(was);
  }

  /// The stored form: the mark, the permissions in the order of the enum,
  /// then the scope of every list.
  String encode() => jsonEncode([
        v2Mark,
        v21Mark,
        v22Mark,
        v23Mark,
        v24Mark,
        v25Mark,
        for (final permission in Permission.values)
          if (permissions.contains(permission)) permission.wire,
        for (final area in ScopeArea.values)
          '$_scopePrefix${area.wire}=${scopeOf(area).wire}',
        '$_activityPrefix${activity.wire}',
      ]);
}

/// A role: a name, what it may do and how much of each list it sees.
class Role {
  const Role({
    this.id,
    this.presetKey,
    this.name,
    this.permissions = const {},
    this.scopes = const {},
    this.activity = ActivityScope.all,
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

  /// How much of each list the role sees; missing = the whole list. Read
  /// through [scopeOf]: the Owner sees everything.
  final Map<ScopeArea, DataScope> scopes;

  /// How much of the activity log it reads. Read through [activityScope].
  final ActivityScope activity;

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

  /// How much of the list [area] the role sees. The Owner: everything.
  DataScope scopeOf(ScopeArea area) =>
      isOwner ? DataScope.all : (scopes[area] ?? DataScope.all);

  /// How much of the activity log the role reads; null = none of it. The
  /// Owner: everything, always.
  ActivityScope? get activityScope => isOwner
      ? ActivityScope.all
      : allows(Permission.viewActivityLog)
          ? activity
          : null;

  /// The largest discount, in basis points: 0 without the permission.
  int get maxDiscountBp => isOwner
      ? fullDiscountBp
      : allows(Permission.discount)
          ? discountMaxBp
          : 0;

  RoleGrants get grants => RoleGrants(
        permissions: permissions,
        scopes: scopes,
        activity: activity,
      );

  Role copyWith({
    String? name,
    bool clearName = false,
    Set<Permission>? permissions,
    Map<ScopeArea, DataScope>? scopes,
    ActivityScope? activity,
    int? discountMaxBp,
    bool? isActive,
    int? sortOrder,
  }) =>
      Role(
        id: id,
        presetKey: presetKey,
        name: clearName ? null : (name ?? this.name),
        permissions: permissions ?? this.permissions,
        scopes: scopes ?? this.scopes,
        activity: activity ?? this.activity,
        discountMaxBp: discountMaxBp ?? this.discountMaxBp,
        isActive: isActive ?? this.isActive,
        sortOrder: sortOrder ?? this.sortOrder,
      );

  /// The stored form of [permissions] and [scopes] (missing = every list
  /// whole): see [RoleGrants.encode].
  static String encodePermissions(
    Set<Permission> permissions, [
    Map<ScopeArea, DataScope> scopes = const {},
    ActivityScope activity = ActivityScope.all,
  ]) =>
      RoleGrants(permissions: permissions, scopes: scopes, activity: activity)
          .encode();

  /// The permissions of a stored list, read as [RoleGrants.decode] reads
  /// them (a list of an older version with what it meant then). Names this
  /// version does not know are left out; text that is not a list holds no
  /// permission of its own.
  static Set<Permission> decodePermissions(String? stored) =>
      RoleGrants.decode(stored).permissions;

  /// [inUse]: whether a user has the role — only asked for a preset of an
  /// older version that nobody changed ([RoleGrants.decode]).
  factory Role.fromMap(Map<String, Object?> row, {bool inUse = true}) {
    final presetKey = row['preset_key'] as String?;
    final discountMaxBp = (row['discount_max_bp'] as int?) ?? 0;
    final grants = RoleGrants.decode(
      row['permissions'] as String?,
      presetKey: presetKey,
      discountMaxBp: discountMaxBp,
      inUse: inUse,
    );
    return Role(
      id: row['id'] as int?,
      presetKey: presetKey,
      name: row['name'] as String?,
      permissions: grants.permissions,
      scopes: {
        for (final area in ScopeArea.values) area: grants.scopeOf(area),
      },
      activity: grants.activity,
      discountMaxBp: discountMaxBp,
      isActive: (row['is_active'] as int?) != 0,
      sortOrder: (row['sort_order'] as int?) ?? 0,
    );
  }

  Map<String, Object?> toRow() => {
        'preset_key': presetKey,
        'name': name,
        'permissions': encodePermissions(permissions, scopes, activity),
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
