import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/vouchers/code_import.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/location_repository.dart';
import 'package:souqi/data/repositories/stocktake_repository.dart';
import 'package:souqi/data/repositories/transfer_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/order_repository.dart';
import 'package:souqi/data/repositories/product_group_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/purchase_repository.dart';
import 'package:souqi/data/repositories/purchase_switch.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/supplier_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/product_import.dart';
import 'package:souqi/domain/models/purchase.dart';
import 'package:souqi/domain/models/purchase_order.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/domain/models/stocktake.dart';
import 'package:souqi/domain/models/supplier.dart';
import 'package:souqi/domain/models/transfer.dart';
import 'package:souqi/domain/models/van.dart';
import 'package:souqi/features/stock/transfer_paper.dart';
import 'package:souqi/features/stock/transfer_screens.dart';

import '../../data/db_test_utils.dart';
import 'landscape_kit.dart';

/// A customer's name as long as real ones get.
const sidewaysCustomer = 'عبد الرحمن محمد الأحمد — سوبر ماركت النور';

/// Product 1 of [busyShop], as a page is given it.
final sidewaysStockProduct = Product(
  id: 1,
  name: sidewaysProduct(1),
  kind: ProductKind.goods,
  unitId: 4,
  priceMinor: 5250001,
  currencyCode: 'SYP',
);

/// [busyShop] KEEPS STOCK (app 2.0.0): the first five products counted — one
/// in the hundred thousands, one below its minimum, one below zero —, with
/// costs and a long history; the others are not counted yet.
Future<void> busyStock(AppDatabase database) async {
  await busyShop(database);
  final stock = StockRepository(database.db);
  await stock.switchOn();
  final place = (await stock.here())!.id;
  for (final (id, qty) in [
    (1, 123456789),
    (2, 2000),
    (3, 0),
    (4, 40500),
    (5, 1000),
  ]) {
    await database.db.update(
      'products',
      {'cost_minor': 4125000 + id, 'cost_currency_code': 'SYP'},
      where: 'id = ?',
      whereArgs: [id],
    );
    await stock.count(
      productId: id,
      locationId: place,
      countedThousandths: qty,
    );
    await stock.writeOff(
      productId: id,
      locationId: place,
      qtyThousandths: 1500,
      reason: WriteOffReason.damaged,
      note: 'كسر أثناء التنزيل من السيارة — 2 من كل كرتونة',
    );
  }
  await stock.setMinimum(
    productId: 2,
    locationId: place,
    minThousandths: 24000,
  );
}

/// A supplier's name as long as real ones get.
const sidewaysSupplier = 'شركة الأحمد وأولاده لتجارة المواد الغذائية بالجملة';

/// [busyStock] BUYS (app 2.0.1): supplier 2 with a long name is owed in two
/// currencies, part of it overdue. Its purchases: 1 (three lines, a carton,
/// free goods, transport, tax, partly paid, something sent back), 2 in
/// dollars, 3 voided, 4 the correction of it; 5 is a cash purchase, 6 waits
/// for its prices, and one delivery is still being typed in. Two groups with
/// products in them.
Future<void> busyPurchases(AppDatabase database) async {
  await busyStock(database);
  final db = database.db;
  await PurchaseSwitch(db).on();
  final suppliers = SupplierRepository(db);
  final purchases = PurchaseRepository(db);
  final cash = (await db.query('suppliers', where: 'is_cash = 1'))
      .single['id']! as int;
  final ahmad = await suppliers.save(const Supplier(
    name: sidewaysSupplier,
    phone: '0944 123 456',
    address: 'دمشق، سوق الهال، الشارع الرئيسي، بناء 14',
    notes: 'يوصل كل يوم ثلاثاء قبل الظهر',
    deliveryDays: 3,
  ));
  await suppliers.save(const Supplier(name: 'Mersin Toptan Gıda', phone: '5'));
  PurchaseLine line(int id, int qty, int? price, {int? factor, int free = 0}) =>
      PurchaseLine(
        productId: id,
        name: sidewaysProduct(id),
        code: '${100 + id}',
        unitName: factor == null ? 'قطعة' : 'كرتونة',
        baseUnitName: 'قطعة',
        packageFactorThousandths: factor == null ? null : factor * 1000,
        qtyThousandths: qty * 1000,
        freeThousandths: free * 1000,
        priceMinor: price,
        expiresAt: DateTime(2027, 11, 30),
      );
  final now = DateTime.now();
  DateTime ago(int days) => now.subtract(Duration(days: days));
  final first = await purchases.receive(PurchaseDraft(
    supplierId: ahmad,
    supplierDocNo: 'INV-2026/004417',
    supplierDocAt: ago(21),
    purchasedAt: ago(20),
    currencyCode: 'SYP',
    lines: [
      line(1, 1234, 49500000, factor: 12, free: 6),
      line(2, 240, 4175000),
      line(3, 36, 4190000),
    ],
    discountMinor: 25000000,
    transportMinor: 75000000,
    taxMinor: 12500000,
    payment: const PurchasePayment(amountMinor: 1000000000),
    dueAt: ago(5),
    note: 'وصلت كرتونتان مبللتان — وعد بخصمها من الفاتورة القادمة',
  ));
  final item = (await purchases.byId(first))!.items.first;
  await purchases.returnGoods(first, {item.id: 24000}, reason: 'كسر');
  await purchases.receive(PurchaseDraft(
    supplierId: ahmad,
    currencyCode: 'USD',
    lines: [line(4, 99, 123456)],
    dueAt: now.add(const Duration(days: 9)),
  ));
  final wrong = await purchases.receive(PurchaseDraft(
    supplierId: ahmad,
    currencyCode: 'SYP',
    lines: [line(5, 10, 4300000)],
  ));
  await purchases.receive(
    PurchaseDraft(
      supplierId: ahmad,
      currencyCode: 'SYP',
      lines: [line(5, 12, 4300000)],
      correctsId: wrong,
    ),
    correctionReason: 'كانت اثنتي عشرة',
  );
  await purchases.receive(PurchaseDraft(
    supplierId: cash,
    currencyCode: 'SYP',
    lines: [line(2, 5, 4400000)],
    payment: const PurchasePayment(amountMinor: 22000000),
  ));
  await purchases.receive(PurchaseDraft(
    supplierId: ahmad,
    currencyCode: 'SYP',
    lines: [line(6, 48, null)],
  ));
  await suppliers.pay(
    supplierId: ahmad,
    amountMinor: 500000,
    currencyCode: 'USD',
    paidMinor: 6500000000,
    paidCurrencyCode: 'SYP',
    note: 'سلّمها أبو محمد باليد',
  );
  await purchases.saveDraft(PurchaseDraft(
    supplierId: ahmad,
    currencyCode: 'SYP',
    lines: [line(7, 3, 4100000)],
  ));
  final groups = ProductGroupRepository(db);
  await groups.assign([1, 2, 3], await groups.create('Cleaning and household'));
  await groups.assign([4, 5], await groups.create('مشروبات غازية وعصائر'));
}

/// [busyPurchases] ORDERS (app 2.0.6): products 1–5 are to be filled up, the
/// first four from supplier 2. Order 1 came in part (its prices on it), 2
/// was cancelled, 3 is open.
Future<void> busyOrders(AppDatabase database) async {
  await busyPurchases(database);
  final db = database.db;
  final stock = StockRepository(db);
  final place = (await stock.here())!.id;
  for (var id = 1; id <= 5; id++) {
    await stock.setMinimum(
      productId: id,
      locationId: place,
      minThousandths: 24000,
      fillToThousandths: () => 987654000,
    );
    if (id < 5) await ProductRepository(db).setSupplier(id, 2);
  }
  final orders = OrderRepository(db);
  OrderLine line(int id, int qty, {int? price}) => OrderLine(
        productId: id,
        name: sidewaysProduct(id),
        code: '${100 + id}',
        packageFactorThousandths: 12000,
        unitName: 'كرتونة كبيرة',
        baseUnitName: 'قطعة',
        qtyThousandths: qty * 1000,
        priceMinor: price,
      );
  final first = await orders.save(
    supplierId: 2,
    currencyCode: 'SYP',
    lines: [line(1, 1234, price: 49500000), line(2, 20, price: 50100000)],
    note: 'قبل الظهر من فضلكم، والمخزن من الباب الخلفي',
  );
  final draft = await orders.draftToReceive(first, currencyCode: 'SYP');
  await PurchaseRepository(db).receive(
    draft.copyWith(
      lines: [draft.lines.first.copyWith(qtyThousandths: 1000000)],
    ),
  );
  final second = await orders.save(supplierId: 2, lines: [line(3, 5)]);
  await orders.cancel(second, reason: 'السعر ارتفع كثيراً هذا الأسبوع');
  await orders.save(supplierId: 2, lines: [line(4, 9)]);
}

/// What a file with everything in it would do to [busyShop].
final ImportCheck busyImport = ImportCheck(
  columns: const {},
  ignoredColumns: const ['Colour of the package', 'ملاحظات قديمة', 'Raf no'],
  newGroups: const ['مشروبات غازية وعصائر', 'Cleaning and household'],
  newSuppliers: const [sidewaysSupplier],
  rows: [
    ImportRow(
      number: 12345,
      kind: ImportKind.error,
      name: sidewaysProduct(1),
      values: const ImportValues(),
      issues: [
        for (final problem in ImportProblem.values)
          ImportIssue(
            problem,
            column: importColumn(ImportField.packageBarcode, 4),
            text: '6211234567890',
            otherRow: 19999,
            otherName: sidewaysProduct(2),
          ),
      ],
    ),
    for (final kind in [ImportKind.fresh, ImportKind.update, ImportKind.same])
      ImportRow(
        number: 2 + kind.index,
        kind: kind,
        name: sidewaysProduct(3),
        priceCurrency: 'SYP',
        costCurrency: 'SYP',
        switchesOn: kind == ImportKind.update,
        stockKept: const [1],
        values: const ImportValues(
          priceMinor: 123456789000,
          barcode: '6211234567890',
          costMinor: 113456789000,
          group: 'مشروبات غازية وعصائر',
          stock: {1: 123456789},
        ),
        changes: [
          if (kind == ImportKind.update) ...[
            ImportChange(
              importColumn(ImportField.price),
              123456789000,
              133456789000,
            ),
            ImportChange(
              importColumn(ImportField.barcode),
              '6211234567890',
              '6211234567891',
            ),
            ImportChange(
              importColumn(ImportField.group),
              null,
              'Cleaning and household',
            ),
          ],
        ],
      ),
  ],
);

/// The name of product [i] of [busyShop] (1–12; its code is 100 + i).
String sidewaysProduct(int i) => 'Sunflower oil $i L, imported';

/// A SHOP WITH SOMETHING ON EVERY LIST — what the screens of the landscape
/// matrix are drawn over, so that a list has rows to squeeze and a row has
/// long names and large amounts to overflow with:
///
///   * the dollar has a rate (the currency pickers and the rate shortcut);
///   * twelve products with codes 101–112, the first four favorites
///     (products 1–12), and "Card 5000" sold from code stock with a batch of
///     two codes (product 13);
///   * eight customers — the first with a long Arabic name — three of them
///     with an overdue account, four owing money;
///   * twelve sales of three lines each over the last hours, every second
///     one with a customer.
Future<void> busyShop(AppDatabase database) async {
  final sql = database.db;
  await sql.update(
    'currencies',
    {'rate_num': 13000, 'rate_den': 1, 'rate_updated_at': 1},
    where: 'code = ?',
    whereArgs: ['USD'],
  );
  final unit = await insertUnit(sql);
  final products = <int>[];
  for (var i = 1; i <= 12; i++) {
    final id = await insertProduct(
      sql,
      name: sidewaysProduct(i),
      code: '${100 + i}',
      unitId: unit,
    );
    await sql.update(
      'products',
      {'is_favorite': i <= 4 ? 1 : 0, 'price_minor': 5250000 + i},
      where: 'id = ?',
      whereArgs: [id],
    );
    products.add(id);
  }
  final card = await insertProduct(
    sql,
    name: 'Card 5000',
    kind: 'SERVICE',
    soldFromCodeStock: 1,
  );
  await VoucherRepository(sql, CodeCipher(sidewaysKeys)).addBatch(
    productId: card,
    parsed: parseCodeList(
      '1111222233334444\n5555666677778888',
      columns: CodeColumns.codeOnly,
    ),
  );

  final customers = CustomerRepository(sql);
  final debts = DebtRepository(sql);
  for (var i = 1; i <= 8; i++) {
    final id = await customers.insert(
      Customer(
        name: i == 1 ? sidewaysCustomer : 'Customer number $i of the shop',
        phone: '0944 123 45$i',
      ),
    );
    if (i <= 3) {
      await customers.insertAccount(
        CustomerAccount(
          customerId: id,
          accountNumber: '00${i}1',
          provider: 'MTN',
          nextDueAt: DateTime(2020),
        ),
      );
    }
    if (i <= 4) {
      await debts.addManualDebt(
        customerId: id,
        amountBaseMinor: 1250000 * i,
        at: DateTime.now().subtract(Duration(days: i)),
      );
    }
  }

  for (var i = 1; i <= 12; i++) {
    final id = await insertInvoice(
      sql,
      invoiceNo: i,
      createdAt: DateTime.now().subtract(Duration(hours: i)),
      subtotalMinor: 15750006,
      customerName: i.isEven ? sidewaysCustomer : null,
      customerPhone: i.isEven ? '0944 123 451' : null,
    );
    for (var line = 0; line < 3; line++) {
      await insertInvoiceItem(
        sql,
        invoiceId: id,
        productId: products[line],
        name: sidewaysProduct(line + 1),
        unitPriceMinor: 5250001 + line,
        sortOrder: line,
      );
    }
  }
}

/// [busyShop], as a shop that sells cards and subscriptions (the home
/// screen leads with other tiles).
Future<void> busyCardsShop(AppDatabase database) async {
  await busyShop(database);
  await SettingsRepository(database.db)
      .setString(SettingsKeys.shopType, 'CARDS');
}

/// A place's name as long as real ones get.
const sidewaysStore = 'مستودع المنطقة الصناعية الكبير — الطابق الثاني';
const sidewaysVan = 'سيارة التوزيع رقم 3 — خط الريف الشمالي';

/// Transfer 2 of [busyPlaces], read once it is made (still on its way).
StockTransfer? sidewaysTransfer;

/// Stocktake 1 of [busyPlaces] (open), read once it is made.
Stocktake? sidewaysStocktake;

/// [busyStock] IN SEVERAL PLACES (app 2.0.2): place 3 the store (one step),
/// place 4 the van (receives), a phone that sells from the van. Transfers:
/// 1 to the van, received short; 2 to the van, on its way; 3 to the store;
/// 4 cancelled. Stocktake 1 is open — counted on two phones, sold while
/// counting, a line replaced —, stocktake 2 is applied.
Future<void> busyPlaces(AppDatabase database) async {
  await busyStock(database);
  final db = database.db;
  final places = LocationRepository(db);
  await places.switchOn();
  final shop = (await StockRepository(db).here())!.id;
  final store =
      await places.add(name: sidewaysStore, kind: StockLocation.warehouse);
  final van = await places.add(name: sidewaysVan, kind: StockLocation.van);
  await db.insert('devices', {
    'device_no': 2,
    'install_id': 'van-phone',
    'paired_at': 1,
    'name': 'هاتف سائق السيارة الثالثة — سامسونج',
  });
  await places.setDeviceLocation(2, van);
  final stock = StockRepository(db);
  await stock.count(
    productId: 2,
    locationId: store,
    countedThousandths: 123456789,
  );
  await stock.restIsZero(locationId: van);
  final transfers = TransferRepository(db);
  TransferDraftLine line(int id, int qty) => TransferDraftLine(
        productId: id,
        productName: sidewaysProduct(id),
        unitName: 'كرتونة كبيرة',
        packageFactorThousandths: 12000,
        qtyThousandths: qty * 1000,
        baseQtyThousandths: qty * 12000,
        baseUnitName: 'قطعة',
      );
  final first = await transfers.send(
    fromId: shop,
    toId: van,
    lines: [line(1, 9999), line(4, 3), line(5, 1)],
    note: 'تسليم صباح الخميس — التوقيع من السائق والمستودع',
  );
  final sent = (await transfers.transfer(first))!;
  await transfers.receive(first, {
    for (final l in sent.lines)
      l.id: l.productId == 4 ? l.baseQtyThousandths - 6000 : l.baseQtyThousandths,
  });
  final second = await transfers.send(
    fromId: shop,
    toId: van,
    lines: [line(1, 123), line(4, 1)],
  );
  sidewaysTransfer = await transfers.transfer(second);
  await transfers.send(fromId: store, toId: shop, lines: [line(2, 5)]);
  final cancelled =
      await transfers.send(fromId: shop, toId: van, lines: [line(1, 1)]);
  await transfers.cancel(cancelled, note: 'السيارة معطلة');

  final takes = StocktakeRepository(db);
  final open = await takes.open(
    name: 'جرد نهاية السنة — الرفوف الأمامية والمستودع الخلفي',
    locationId: shop,
  );
  await takes.count(open, productId: 1, countedThousandths: 123000000);
  final wrong = await takes.count(open, productId: 4, countedThousandths: 1000);
  await takes.count(open,
      productId: 4, countedThousandths: 40500, replacesId: wrong);
  await db.update('local_state', {'device_no': 2});
  await takes.count(open, productId: 1, countedThousandths: 456789);
  await takes.count(open, productId: 5, countedThousandths: 999999);
  await db.update('local_state', {'device_no': 0});
  sidewaysStocktake = await takes.stocktake(open);
  final done = await takes.open(name: 'جرد رف الزيوت', locationId: van);
  await takes.count(done, productId: 1, countedThousandths: 5000);
  await takes.apply(done);
}

/// "End of day" of a van: one product with every number long.
const longVanCount = VanCount(
  productId: 1,
  name: 'زيت دوار الشمس المستورد 5 لتر — عبوة اقتصادية كبيرة',
  unitName: 'كرتونة كبيرة',
  expectedThousandths: 123456789,
  backThousandths: 100000000,
  damagedThousandths: 3000500,
);

/// The paper of a transfer with everything long on it.
TransferPaperScreen longTransferPaperScreen() => TransferPaperScreen(
      title: 'TR-2-000123',
      paper: transferPaper(
        TransferPaper(
          no: 2000000123,
          prefix: 'TR',
          at: DateTime(2026, 12, 22, 9, 30),
          from: sidewaysStore,
          to: sidewaysVan,
          language: 'ar',
          userName: 'عبد الرحمن محمد الأحمد',
          note: 'تسليم صباح الخميس — التوقيع من السائق والمستودع',
          lines: [
            for (var i = 1; i <= 6; i++)
              TransferPaperLine(
                name: sidewaysProduct(i),
                qtyThousandths: 123456789,
                unitName: 'كرتونة كبيرة',
              ),
          ],
        ),
      ),
    );
