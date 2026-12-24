import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../config/wholesale.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/sideways.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/stock.dart' show StockFilter;
import '../../l10n/generated/app_localizations.dart';
import '../activity/activity_alerts_screen.dart';
import '../archive/archive_screen.dart';
import '../customers/customer_detail_screen.dart';
import '../customers/customer_widgets.dart';
import '../customers/customers_providers.dart';
import '../customers/customers_screen.dart';
import '../customers/due_screen.dart';
import '../customers/quick_search.dart';
import '../customers/renewal.dart';
import '../debts/debt_providers.dart';
import '../debts/debtors_screen.dart';
import '../expenses/expense_providers.dart';
import '../expenses/expense_reminder.dart';
import '../expenses/expenses_screen.dart';
import '../hub_absence/hub_absence_gate.dart';
import '../license/license_gate.dart';
import '../price_check/price_check_screen.dart';
import '../price_check/price_lookup.dart';
import '../products/products_screen.dart';
import '../purchases/purchase_providers.dart';
import '../purchases/purchases_screen.dart';
import '../sale/sale_screen.dart';
import '../security/admin_lock.dart';
import '../security/audit_log_screen.dart';
import '../settings/settings_screen.dart';
import '../shifts/home_shift_card.dart';
import '../setup/setup_screen.dart';
import '../stats/stats_screen.dart';
import '../stock/stock_list_screen.dart';
import '../stock/stock_providers.dart';
import '../stock/stock_widgets.dart';
import '../stock/transfer_screens.dart' show HomeForgottenTransfersCard;
import '../sync/left_shop_notice.dart';
import '../sync/removed_device.dart';
import '../sync/review_list_screen.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import '../users/user_switch_button.dart';
import '../vans/van_day_screen.dart';
import '../vans/van_providers.dart';
import '../vans/van_screens.dart';
import '../vouchers/card_stock_screen.dart';
import '../vouchers/voucher_providers.dart';

/// The home screen.
///
/// ONE layout for every shop type: the quick customer search on top, then
/// the cards that need an answer today (debts, renewals due), then the grid
/// of large destination tiles — two columns, every tile the same size.
///
/// The SHOP TYPE setting only changes the ORDER of the tiles, never what the
/// shop can do:
///
/// - Cards & subscriptions: Sale, Due for renewal, Customers, Card stock,
///   Products, Archive, Statistics, Settings.
/// - Both: Sale, Products, Customers, Due for renewal, Card stock, Archive,
///   Statistics, Settings.
/// - Grocery: the same order as Both, with Due for renewal and Card stock
///   left out while those two have nothing to show (no account is due, no
///   card product exists) — a grocer who never sells cards is not offered a
///   tile into an empty screen, and the tile appears by itself the day there
///   is data behind it.
///
/// - Wholesale: Sale, Customers, Debts, Products, Archive, Statistics,
///   Settings — the debtors list is a tile of its own (through the debt PIN
///   like everywhere else). Due for renewal and Card stock follow Products
///   under the grocery rule: only while there is something behind them.
///
/// Typing in the search box replaces everything under it with the results.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  /// Names of the next renewals shown on the "Due for renewal" card.
  static const int dueNamesOnHome = 3;

  /// The destinations, in the order a cards / subscriptions shop wants them.
  static const List<String> _cardsOrder = [
    'sale',
    'due',
    'customers',
    'cards',
    'products',
    'archive',
    'stats',
    'settings',
  ];

  /// The order a grocery ("Both") shop wants them in.
  static const List<String> _goodsOrder = [
    'sale',
    'products',
    'customers',
    'due',
    'cards',
    'archive',
    'stats',
    'settings',
  ];

  /// The order a wholesale shop wants them in.
  static const List<String> _wholesaleOrder = [
    'sale',
    'customers',
    'debts',
    'products',
    'due',
    'cards',
    'archive',
    'stats',
    'settings',
  ];

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  // Owned by this screen for its whole life.
  final _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    super.dispose();
  }

  /// Back from the background — possibly on another day: "due today" and
  /// the badge are re-read rather than left as they were yesterday.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    ref
      ..invalidate(dueOverviewProvider)
      ..invalidate(dueCountProvider)
      // Cards may have expired overnight.
      ..invalidate(voucherAvailabilityProvider)
      ..invalidate(lowStockCountProvider)
      // A debt may have become overdue overnight.
      ..invalidate(debtorsProvider)
      // The day of a monthly expense may have come.
      ..invalidate(dueRecurringProvider)
      // Another device may have sold the last of something.
      ..invalidate(stockLowCountProvider)
      // …or have received goods without their prices.
      ..invalidate(pricesMissingCountProvider)
      ..invalidate(activityAlertsProvider);
  }

  void _push(WidgetBuilder builder) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: builder))
      .then((_) {
    // What was done there may be something the owner wants to know (app
    // 2.0.4). Asked for once back here, never while selling.
    if (mounted) ref.invalidate(activityAlertsProvider);
  });

  /// The three tiles behind "PIN to open settings, archive and statistics".
  /// The expenses are the owner's figures too: a fourth tile behind it.
  /// Each with the permission it is behind in a shop with users.
  static const Map<String, Permission> _adminTiles = {
    'archive': Permission.viewArchive,
    'stats': Permission.viewStatistics,
    'settings': Permission.settings,
    'expenses': Permission.expenses,
  };

  /// Opens a tile. With that setting on, the PIN comes first for the three
  /// — unless their session is still unlocked. With it off (as read when
  /// the home was built) the tile opens at once, exactly as before.
  Future<void> _open(_NavItem item) async {
    // The debtors list has its own way in: the debt PIN, when it is set.
    if (item.id == 'debts') return openDebtors(context);
    // …and so has the stock: its own permission in a shop with users.
    if (item.id == 'stock') return openStock(context);
    if (item.id == 'purchases') return openPurchases(context);
    if (item.id == 'vans') return openVans(context);
    if (item.id == 'van-day') return openVanDay(context);
    if (item.id == 'activity') return openActivityLog(context);
    final permission = _adminTiles[item.id];
    // (Asked for every one of them: which are locked is not one answer any
    // more — a counter of a shop without users keeps its settings behind
    // the shop's PIN while its archive is open, `adminGateProvider`.)
    if (permission != null) {
      if (!await requireAdminAccess(context, permission: permission) ||
          !mounted) {
        return;
      }
    }
    // THE CUSTOMERS PAGE (app 1.4.5) is behind a permission of its own in
    // a shop with users; nothing is asked without users.
    if (item.id == 'customers' &&
        (!await authorize(context, Permission.viewCustomers, opensAScreen: true) ||
            !mounted)) {
      return;
    }
    _push(item.builder);
  }

  void _openCustomer(CustomerHit hit) => _push(
        (_) => CustomerDetailScreen(customerId: hit.customer.id!),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final shopType = ref.watch(shopTypeProvider).value ?? shopTypeGrocery;
    final wholesale = shopType == shopTypeWholesale;
    // A grocer and a wholesaler get the renewal and card-stock tiles only
    // once there is something behind them.
    final grocery = shopType == shopTypeGrocery || wholesale;
    // The renewals card belongs to a shop that sells subscriptions.
    final renewalsCard = featureOn(Feature.customers) && featureOn(Feature.accounts) && !grocery;
    final dueCount =
        featureOn(Feature.accounts) ? ref.watch(dueCountProvider).value ?? 0 : 0;
    final lowStock =
        featureOn(Feature.vouchers) ? ref.watch(lowStockCountProvider).value ?? 0 : 0;
    // "There is at least one card product": one is either low on stock or
    // has codes left, so the two counts together answer it (and both are
    // already read for the badges).
    final hasCardProducts = featureOn(Feature.vouchers) &&
        (lowStock > 0 ||
            (ref.watch(voucherAvailabilityProvider).value?.isNotEmpty ??
                false));
    final query = _query.trim();
    final debtOn = featureOn(Feature.debt);
    // Read here so that a tap on Settings, Archive or Statistics already
    // knows whether the PIN stands in front of them.
    ref.watch(adminRequirePinProvider);

    // Every destination this build has, by id; the order comes after.
    final byId = <String, _NavItem>{
      'sale': _NavItem(
        id: 'sale',
        label: l10n.navSale,
        icon: Icons.point_of_sale,
        builder: (_) => const SaleScreen(),
      ),
      if (featureOn(Feature.customers))
        'customers': _NavItem(
          id: 'customers',
          label: l10n.navCustomers,
          icon: Icons.people_outline,
          builder: (_) => const CustomersScreen(),
        ),
      // Grocery: only once something is actually due.
      if (featureOn(Feature.accounts) && (!grocery || dueCount > 0))
        'due': _NavItem(
          id: 'due',
          label: l10n.navDue,
          icon: Icons.event_repeat,
          badge: dueCount,
          builder: (_) => const DueScreen(),
        ),
      // Wholesale: the debtors list as a tile of its own.
      if (wholesale && debtOn)
        'debts': _NavItem(
          id: 'debts',
          label: l10n.debtsTitle,
          icon: Icons.account_balance_wallet_outlined,
          // Opened by openDebtors (see _open), never by this builder alone.
          builder: (_) => const DebtorsScreen(),
        ),
      'products': _NavItem(
        id: 'products',
        label: l10n.navProducts,
        icon: Icons.inventory_2,
        builder: (_) => const ProductsScreen(),
      ),
      // Price check (app 1.2.0): only once the shop turned it on in the
      // settings. Placed right after Products (see `items` below).
      if (ref.watch(priceCheckEnabledProvider).value ?? false)
        'priceCheck': _NavItem(
          id: 'priceCheck',
          label: l10n.priceCheckTitle,
          icon: Icons.price_check,
          builder: (_) => const PriceCheckScreen(),
        ),
      // STOCK (app 2.0.0): only in a shop that keeps it, and only for
      // whoever may see it.
      if (featureOn(Feature.inventory) &&
          ref.watch(
            userSessionProvider
                .select((session) => session.allows(Permission.viewStock)),
          ))
        'stock': _NavItem(
          id: 'stock',
          label: l10n.stkTitle,
          icon: Icons.warehouse_outlined,
          badge: ref.watch(stockLowCountProvider).value ?? 0,
          // Opened by openStock (see _open), never by this builder alone.
          builder: (_) => const StockListScreen(),
        ),
      // VANS (app 2.0.7): the owner's view of all of them in a shop that has
      // one; on the phone that sells from a van, the end of its day.
      if (ref.watch(ownVanProvider).value != null)
        'van-day': _NavItem(
          id: 'van-day',
          label: l10n.vanDayTitle,
          icon: Icons.nightlight_outlined,
          // Opened by openVanDay (see _open).
          builder: (_) => const VansScreen(),
        ),
      if (ref.watch(seesVansProvider) &&
          (!DeviceGate.isClient || ref.watch(ownVanProvider).value == null))
        'vans': _NavItem(
          id: 'vans',
          label: l10n.vanTitle,
          icon: Icons.local_shipping_outlined,
          builder: (_) => const VansScreen(),
        ),
      // PURCHASES (app 2.0.1): only in a shop that enters them, and only for
      // whoever receives goods or pays suppliers.
      if (featureOn(Feature.purchases) &&
          ref.watch(
            userSessionProvider.select(
              (session) =>
                  session.allows(Permission.receivePurchases) ||
                  session.allows(Permission.paySuppliers),
            ),
          ))
        'purchases': _NavItem(
          id: 'purchases',
          label: l10n.purTitle,
          icon: Icons.local_shipping_outlined,
          badge: ref.watch(seesCostsProvider)
              ? ref.watch(pricesMissingCountProvider).value ?? 0
              : 0,
          // Opened by openPurchases (see _open).
          builder: (_) => const PurchasesScreen(),
        ),
      // Grocery: only once the shop has card products.
      if (featureOn(Feature.vouchers) && (!grocery || hasCardProducts))
        'cards': _NavItem(
          id: 'cards',
          label: l10n.navCardStock,
          icon: Icons.confirmation_number_outlined,
          // Card products that are out of stock or at their threshold.
          badge: lowStock,
          builder: (_) => const CardStockScreen(),
        ),
      'archive': _NavItem(
        id: 'archive',
        label: l10n.navArchive,
        icon: Icons.receipt_long,
        builder: (_) => const ArchiveScreen(),
      ),
      'stats': _NavItem(
        id: 'stats',
        label: l10n.navStats,
        icon: Icons.bar_chart,
        builder: (_) => const StatsScreen(),
      ),
      // Expenses (app 1.2.0): only for a shop that switched the profit
      // reports on.
      if (featureOn(Feature.profit))
        'expenses': _NavItem(
          id: 'expenses',
          label: l10n.expensesTitle,
          icon: Icons.payments_outlined,
          builder: (_) => const ExpensesScreen(),
        ),
      // THE ACTIVITY LOG (app 2.0.4) of somebody the owner gave it to — a
      // manager, an accountant — who may have no way into the settings,
      // where the owner opens it.
      if (ref.watch(
        userSessionProvider.select(
          (session) =>
              session.multiUser &&
              !session.isOwner &&
              session.activityScope != null,
        ),
      ))
        'activity': _NavItem(
          id: 'activity',
          label: l10n.auditLogTitle,
          icon: Icons.fact_check_outlined,
          // Opened by openActivityLog (see _open).
          builder: (_) => const AuditLogScreen(),
        ),
      'settings': _NavItem(
        id: 'settings',
        label: l10n.navSettings,
        icon: Icons.settings,
        builder: (_) => const SettingsScreen(),
      ),
    };
    final order = shopType == shopTypeCards
        ? HomeScreen._cardsOrder
        : wholesale
            ? HomeScreen._wholesaleOrder
            : HomeScreen._goodsOrder;
    final items = [
      for (final id in order) ...[
        ?byId[id],
        // Whatever the shop type: Price check follows Products.
        if (id == 'products') ...[
          ?byId['priceCheck'],
          ?byId['stock'],
          ?byId['vans'],
          ?byId['van-day'],
          ?byId['purchases'],
        ],
        // …and Expenses follow Statistics.
        if (id == 'stats') ...[?byId['expenses'], ?byId['activity']],
      ],
    ];

    final Widget idle = ListView(
      key: const ValueKey('home-idle'),
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // The trial that is running, or "not activated": nothing once a
        // license is in place.
        const LicenseBanner(),
        // SEVERAL DEVICES (1.4.1): the countdown of a client that will stop
        // selling unless it meets the main device, and — once it has — that
        // it did. No height on every other device and every other day.
        const HubAbsenceBanner(),
        // A PHONE THE MAIN DEVICE REMOVED (1.4.3): what happened, what was
        // handed in or still waits. No height on every other device.
        const RemovedDeviceBanner(),
        // A PHONE THAT LEFT ITS SHOP (1.4.5) and still holds the shop's
        // users and its PIN: says so, and offers "Reset users and PIN". No
        // height on every other phone.
        const LeftShopCard(),
        // THE MAIN DEVICE (1.4.2): what the merge of the devices' work
        // decided on its own and the owner has not looked at. No height
        // while nothing waits. Behind the same door as the settings.
        HomeReviewCard(
          onOpen: () async {
            if (!await requireAdminAccess(
                  context,
                  permission: Permission.settings,
                ) ||
                !mounted) {
              return;
            }
            _push((_) => const ReviewListScreen());
          },
        ),
        // THE ALERTS (2.0.4) out of the activity log: the main device only;
        // no height while there are none.
        const HomeAlertsCard(),
        // The shift of whoever is signed in (1.3.0): no height at all while
        // shifts are off.
        const HomeShiftCard(),
        // Products at or under their minimum (2.0.0): no height at all while
        // stock is off or nothing is low.
        HomeLowStockCard(
          onOpen: () => openStock(context, filter: StockFilter.low),
        ),
        // A load that waits in front of the van's own phone (2.0.7).
        const HomeVanLoadCard(),
        // Transfers not received for three days (2.0.2): the main device
        // only; no height while there are none.
        const HomeForgottenTransfersCard(),
        // The monthly expenses whose day has come (nothing is drawn while
        // none is due). A shop that keeps its figures behind the PIN sees
        // only how many, and records them on the Expenses screen.
        // (Not on a client of a shop: the monthly expenses are the main
        // device's list, and the reminder to record one is its job — two
        // devices reminded of the same rent would record it twice.)
        if (featureOn(Feature.profit))
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: ExpenseDueCard(
              compact: ref.watch(adminRequirePinProvider).value != false,
              onOpen: () {
                final expenses = byId['expenses'];
                if (expenses != null) _open(expenses);
              },
            ),
          ),
        if (debtOn)
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: HomeDebtsCard(),
          ),
        if (renewalsCard)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: HomeDueCard(onOpen: _push, onOpenCustomer: _openCustomer),
          ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: GridView.count(
            key: const ValueKey('home-tiles'),
            crossAxisCount: _tileColumns(context),
            // A little wider than tall: 6–8 tiles on a phone screen.
            childAspectRatio: 1.25,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            // The whole home is one scroll; the grid is as tall as its rows.
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final item in items)
                _NavCard(item: item, onTap: () => _open(item)),
            ],
          ),
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.appTitle),
        // Who is signed in, and "Switch user" — nothing at all in a shop
        // without a second user.
        actions: const [UserSwitchButton()],
      ),
      // TWO FIXED SLOTS in this order whatever is shown: the search box and
      // the area under it. The box never moves to another index while the
      // keyboard comes and goes (see the note in the sale screen: a Column
      // matches children by position, and a text field that changes index
      // loses its state and drops the keyboard).
      body: Column(
        children: [
          if (featureOn(Feature.customers))
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: QuickSearchField(
                controller: _search,
                onChanged: (text) => setState(() => _query = text),
              ),
            ),
          Expanded(
            child: query.isEmpty
                ? idle
                : QuickSearchResults(
                    query: query,
                    onTap: _openCustomer,
                    actionsFor: (hit) => [
                      if (featureOn(Feature.accounts) && hit.account != null)
                        RenewButton(
                          key: ValueKey('renew-${hit.account!.id}'),
                          onPressed: () => startRenewal(context, hit),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _NavItem {
  const _NavItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.builder,
    this.badge = 0,
  });

  final String id;
  final String label;
  final IconData icon;
  final WidgetBuilder builder;

  /// A count shown on the icon; nothing when 0.
  final int badge;
}

/// An icon with a count on its corner.
class _BadgedIcon extends ConsumerWidget {
  const _BadgedIcon({required this.item, required this.size, this.color});

  final _NavItem item;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(appLocaleProvider).languageCode;
    final icon = Icon(item.icon, size: size, color: color);
    if (item.badge <= 0) return icon;
    return Badge(
      key: ValueKey('home-badge-${item.id}'),
      label: Text(formatMinor(item.badge, decimals: 0, locale: locale)),
      child: icon,
    );
  }
}

/// One destination tile: a big icon over its label, the same size on every
/// shop type.
/// How many tiles the home screen has in a row: TWO on an upright phone, as
/// always.
///
/// A PHONE HELD SIDEWAYS (app 1.4.5, [isSidewaysPhone]) is wide and leaves
/// some 210 dp under the search box: two tiles across would each be taller
/// than that — one row to a screen, and a long way down to the settings.
/// There the row takes as many tiles as fit at about the width a tile has
/// upright (four on a small phone, five on a tall one), two rows to a
/// screen.
int _tileColumns(BuildContext context) {
  if (!isSidewaysPhone(context)) return 2;
  return (MediaQuery.sizeOf(context).width / 145).floor().clamp(3, 6);
}

class _NavCard extends StatelessWidget {
  const _NavCard({required this.item, required this.onTap});

  final _NavItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: ValueKey('home-nav-${item.id}'),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _BadgedIcon(item: item, size: 40, color: theme.colorScheme.primary),
              const SizedBox(height: 8),
              // Two lines at the tile's width, then scaled down rather than
              // clipped: a long label and a large system font must both fit.
              Flexible(
                child: LayoutBuilder(
                  builder: (context, constraints) => FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ConstrainedBox(
                      constraints:
                          BoxConstraints(maxWidth: constraints.maxWidth),
                      child: Text(
                        item.label,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The "Due for renewal" card of a cards / subscriptions shop, in the same
/// style as the Debts card: how many are overdue, due today and due soon,
/// the next three names, and a way into the full list. A quiet line when
/// nothing is due.
class HomeDueCard extends ConsumerWidget {
  const HomeDueCard({
    super.key,
    required this.onOpen,
    required this.onOpenCustomer,
  });

  final ValueChanged<WidgetBuilder> onOpen;
  final ValueChanged<CustomerHit> onOpenCustomer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final overview =
        ref.watch(dueOverviewProvider(HomeScreen.dueNamesOnHome)).value;
    final counts = overview?.counts;
    final total = counts?.total ?? 0;
    String count(int value) => formatMinor(value, decimals: 0, locale: locale);

    // Only the buckets that hold something, so the line stays short.
    final buckets = <String>[
      if ((counts?.overdue ?? 0) > 0)
        l10n.dueSectionOverdue(count(counts!.overdue)),
      if ((counts?.today ?? 0) > 0) l10n.dueSectionToday(count(counts!.today)),
      if ((counts?.soon ?? 0) > 0)
        l10n.dueSectionSoon(overview!.soonDays, count(counts!.soon)),
    ];
    final names = [
      for (final hit in overview?.hits ?? const <CustomerHit>[])
        hit.customer.name,
    ];

    return Card(
      key: const ValueKey('home-due'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onOpen((_) => const DueScreen()),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(
                total > 0 ? Icons.event_repeat : Icons.event_available,
                size: 36,
                color: total > 0
                    ? theme.colorScheme.primary
                    : theme.colorScheme.outline,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.navDue,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.outline),
                    ),
                    if (overview == null)
                      const Text('…')
                    else if (total == 0)
                      Text(
                        l10n.dueEmpty,
                        key: const ValueKey('home-due-empty'),
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: theme.colorScheme.outline),
                      )
                    else ...[
                      Text(
                        buckets.join(' · '),
                        key: const ValueKey('home-due-counts'),
                        maxLines: 2,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: (counts?.overdue ?? 0) > 0
                              ? theme.colorScheme.error
                              : null,
                        ),
                      ),
                      if (names.isNotEmpty)
                        Text(
                          names.join(' · '),
                          key: const ValueKey('home-due-names'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(color: theme.colorScheme.outline),
                        ),
                    ],
                  ],
                ),
              ),
              if (total > 0)
                TextButton(
                  key: const ValueKey('home-due-see-all'),
                  onPressed: () => onOpen((_) => const DueScreen()),
                  child: Text(l10n.dueSeeAll(count(total))),
                )
              else
                const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

/// The "Debts" card of the home screen: the total outstanding and how many
/// customers are overdue; a tap opens the debtors list.
///
/// With the "PIN to open debts" setting on and the PIN not yet entered, the
/// card shows a lock instead of the figures — and does not read them.
class HomeDebtsCard extends ConsumerWidget {
  const HomeDebtsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final pinRequired = ref.watch(debtRequirePinProvider).value;
    final locked =
        pinRequired == null || (pinRequired && !ref.watch(debtUnlockedProvider));
    // Not watched while locked: nothing is read from the ledger behind the
    // door.
    final snapshot = locked ? null : ref.watch(debtorsProvider).value;
    final money = ref.watch(baseMoneyProvider);
    final overdue = snapshot?.overdueCount ?? 0;

    return Card(
      key: const ValueKey('home-debts'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openDebtors(context),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(
                pinRequired == true && locked
                    ? Icons.lock_outline
                    : Icons.menu_book_outlined,
                size: 36,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.debtsTitle,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.outline),
                    ),
                    if (pinRequired == true && locked)
                      Text(
                        l10n.debtLockedMessage,
                        key: const ValueKey('home-debts-locked'),
                      )
                    else ...[
                      // One line, scaled down: totals run into the millions
                      // and the system font may be large.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          snapshot == null
                              ? '…'
                              : money(snapshot.totalOutstandingBaseMinor),
                          key: const ValueKey('home-debts-total'),
                          maxLines: 1,
                          style: theme.textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (snapshot != null)
                        Text(
                          overdue == 0
                              ? l10n.homeDebtsNoOverdue
                              : l10n.homeDebtsOverdue(
                                  formatMinor(
                                    overdue,
                                    decimals: 0,
                                    locale: locale,
                                  ),
                                ),
                          key: const ValueKey('home-debts-overdue'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: overdue == 0
                                ? theme.colorScheme.outline
                                : theme.colorScheme.error,
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
