import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/vouchers/code_import.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/stock.dart';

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
