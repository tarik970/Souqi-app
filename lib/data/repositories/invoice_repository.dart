import 'package:sqflite/sqflite.dart';

import '../../core/licensing/license_status.dart';
import '../../core/security/code_cipher.dart';
import '../../domain/models/debt.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/invoice.dart';
import '../../domain/models/pricing.dart';
import '../../domain/models/product.dart';
import '../../domain/models/profit.dart';
import 'counter_repository.dart';
import 'customer_repository.dart';
import 'debt_repository.dart';
import 'pricing_repository.dart';
import 'product_repository.dart';
import 'sale_costing.dart';
import 'sync_repository.dart';
import 'voucher_repository.dart';

/// Reads and writes invoices.
///
/// Takes a [Database] (not a [DatabaseExecutor]) because saving an invoice
/// must run in one transaction: drawing the sequential invoice number, the
/// invoice row, all item rows, the products created or re-priced by the
/// sale and the renewal dates of the attached account either all land or
/// none do.
class InvoiceRepository {
  InvoiceRepository(this._db, {this.codeCipher, this.guard});

  final Database _db;

  /// Set when prepaid card codes are sold from stock (the
  /// vouchers feature): saving an invoice then takes the codes of
  /// its card lines in the same transaction. Null = the feature is off and
  /// such a product sells like any other service.
  final CodeCipher? codeCipher;

  /// The license check of a sale (phase 5b). Asked BEFORE anything is
  /// written: without a valid license or a running trial, [save] throws
  /// [LicenseRequiredException] and saves nothing. Null = no licensing (a
  /// repository built by a test).
  final LicenseGuard? guard;

  static const _counters = CounterRepository();

  /// Saves [draft] and returns it with its database id and invoice number.
  ///
  /// The number comes from the persisted counter inside the same transaction,
  /// so numbers are sequential, never reused and never shared by two saves.
  ///
  /// The same transaction also carries out each item's catalog instructions
  /// ("type-to-sell"): an item typed into the sale becomes a product — or is
  /// linked to the product that already has that name — and a price the
  /// seller changed becomes the product's saved price. Because it is one
  /// transaction, a sale that is never saved leaves the catalog untouched,
  /// and a save that fails leaves no half-created products behind.
  ///
  /// [payment] is how the sale was paid (the payment sheet of the debt
  /// ledger). The part of the total that was not paid goes onto the
  /// customer's account as a DEBT entry in this same transaction, and the
  /// invoice row keeps what it will print: paid, from credit, the balance
  /// before and after. A sale that may not go on credit — no customer, or a
  /// credit limit nobody overrode — throws here and nothing at all is saved.
  /// Null = the debt ledger is off: the sale is simply paid and the ledger
  /// is not touched.
  Future<Invoice> save(Invoice draft, {SalePayment? payment}) async {
    if (draft.items.isEmpty) {
      throw ArgumentError.value(draft, 'draft', 'an invoice needs items');
    }
    // The license, checked here and not only on the screens: every way of
    // saving an invoice comes through this method.
    await guard?.ensureCanSell();
    final saved = await _db.transaction((txn) async {
      final products = ProductRepository(txn);
      // SEVERAL DEVICES (app 1.4a): what this device is, read HERE — in the
      // transaction, from the database, never from a static the background
      // engine does not have. A client sells for cash and writes its own
      // invoice, nothing else ([_clientMaySell]); every other device sells
      // exactly as before.
      final client = await SyncRepository(txn).role() == DeviceRole.client;
      if (client) await _clientMaySell(txn, products, draft, payment);
      // Before anything is written: the checks that can refuse the sale.
      final ledger = payment == null
          ? null
          : await DebtRepository.planSale(txn, draft: draft, payment: payment);
      if (payment != null) {
        draft = draft.copyWith(
          paidMinor: payment.paidMinor,
          creditUsedMinor: payment.creditUsedMinor,
          prevBalanceBaseMinor: ledger?.prevBalanceBaseMinor,
          newBalanceBaseMinor: ledger?.newBalanceBaseMinor,
        );
      }
      final invoiceNo = await _counters.next(txn, CounterRepository.invoiceNo);
      // What the account's dates are BEFORE this sale renews it, kept on
      // the invoice: voiding it (or returning the package) puts them back.
      final renewalBefore = draft.renewsAccount
          ? await txn.query(
              'customer_accounts',
              columns: ['last_renewal_at', 'next_due_at'],
              where: 'id = ?',
              whereArgs: [draft.accountId],
              limit: 1,
            )
          : const <Map<String, Object?>>[];
      final id = await txn.insert('invoices', {
        ...draft.toRow(invoiceNo: invoiceNo),
        if (renewalBefore.isNotEmpty) ...{
          'renewal_prev_stored': 1,
          'prev_last_renewal_at': renewalBefore.first['last_renewal_at'],
          'prev_next_due_at': renewalBefore.first['next_due_at'],
        },
      });
      if (ledger != null) {
        await DebtRepository.postSale(
          txn,
          plan: ledger,
          draft: draft,
          invoiceId: id,
          invoiceNo: invoiceNo,
        );
      }
      // A renewal moves the account's dates in this same transaction: the
      // invoice and the new due date land together, or neither does.
      if (draft.renewsAccount) {
        await CustomerRepository(txn)
            .recordRenewal(draft.accountId!, draft.createdAt);
      }
      // COST & PROFIT (app 1.2.0): what each line earned, net of its share
      // of the discount and without the tax — the lines add up to exactly
      // total − tax in the base currency — and, below, what it cost.
      final nets = allocateNetBase(
        lines: [
          for (final item in draft.items)
            (item.lineTotalMinor, item.taxRateBp ?? 0),
        ],
        netBaseMinor: draft.totalBaseMinor - draft.taxBaseMinor,
        taxMode: draft.tax?.mode,
      );
      final costing = await SaleCosting.load(
        txn,
        baseCurrencyCode: draft.baseCurrencyCode,
      );
      final saved = <InvoiceItem>[];
      for (var i = 0; i < draft.items.length; i++) {
        final item = draft.items[i];
        var productId = item.productId;
        // The product may have been deleted while the item sat in the cart
        // (an unused product is hard-deleted). A dangling id would fail the
        // foreign key and take the whole sale with it; the line's own
        // snapshot — name, unit, price — is all the invoice needs.
        if (productId != null && !await products.exists(productId)) {
          productId = null;
        }
        if (productId == null && item.productId != null) {
          // Sold as what it was; nothing to create or update.
        } else if (productId == null && item.saveAsProduct) {
          // On a client the typed item is a LINE: no product is made, and
          // one that has the name is only pointed at — never reactivated,
          // re-priced or given a barcode. The catalog is the Hub's.
          productId = client
              ? (await products.findByName(item.productName))?.id
              : await _productForTypedItem(txn, products, item);
        } else if (productId != null && item.updateProductPrice && !client) {
          await _rememberPrice(txn, products, productId, item);
        }
        // The cost snapshot, read here — inside the transaction — like the
        // price: a cost changed tomorrow never changes this sale's profit.
        var cost = productId == null
            ? null
            : await costing.forLine(txn, productId: productId, item: item);
        final itemId = await txn.insert('invoice_items', {
          ...item.toRow(invoiceId: id, sortOrder: i),
          'product_id': productId,
          ...?cost?.toRow(),
          'net_base_minor': nets[i],
        });
        // A product sold from code stock: its codes are taken here, so the
        // invoice and the cards it hands out exist together or not at all.
        // Two sales can never be given the same card — transactions run one
        // at a time — and a sale that cannot get all its cards throws and
        // is rolled back whole.
        final cipher = codeCipher;
        if (cipher != null && productId != null) {
          final cards = await VoucherRepository.sellForItem(
            txn,
            cipher: cipher,
            invoice: draft,
            invoiceId: id,
            invoiceNo: invoiceNo,
            item: item,
            itemId: itemId,
            productId: productId,
          );
          // Cards cost what their BATCHES cost, card by card.
          if (cards > 0) {
            cost = await costing.forCards(
              txn,
              itemId: itemId,
              productId: productId,
            );
            await txn.update(
              'invoice_items',
              cost?.toRow() ?? SaleCosting.unknownRow,
              where: 'id = ?',
              whereArgs: [itemId],
            );
          }
        }
        saved.add(
          item
              .saved(id: itemId, productId: productId)
              .withProfit(cost: cost, netBaseMinor: nets[i]),
        );
      }
      // What the database stamped on the row (app 1.3.0): the device's
      // number prefix and who sold. The paper printed next shows them.
      final stamped = await txn.query(
        'invoices',
        columns: ['series_prefix', 'cashier_name'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      return draft.copyWith(
        id: id,
        invoiceNo: invoiceNo,
        items: saved,
        seriesPrefix: stamped.first['series_prefix'] as String?,
        cashierName: stamped.first['cashier_name'] as String?,
      );
    });
    // One invoice fewer in a trial.
    await guard?.saleSaved();
    return saved;
  }

  /// WHAT A CLIENT MAY SELL (app 1.4a): a cash sale, paid in full, that
  /// writes nothing but its own invoice. Asked first in the transaction —
  /// BEFORE the number is drawn or anything is written — and it refuses,
  /// with the reason, every sale that would write what only the Hub writes:
  /// - the debt ledger ([HubOnlyReason.credit]): something stays unpaid, or
  ///   a credit balance is used. (A sale PAID IN FULL to a named customer
  ///   posts no ledger entry — `DebtRepository.postSale` — and is fine.)
  /// - a customer's account ([HubOnlyReason.renewal]): the sale would move
  ///   its renewal dates;
  /// - the card stock ([HubOnlyReason.cardStock]): a line whose product is
  ///   sold from code stock would take codes.
  ///
  /// What a sale does to the catalog — a product made from a typed item, a
  /// price written back — is not refused: on a client [save] simply does
  /// not do it.
  Future<void> _clientMaySell(
    Transaction txn,
    ProductRepository products,
    Invoice draft,
    SalePayment? payment,
  ) async {
    if (payment != null &&
        (payment.paidMinor < draft.totalMinor || payment.creditUsedMinor > 0)) {
      throw const HubOnlyException(HubOnlyReason.credit);
    }
    if (draft.renewsAccount) {
      throw const HubOnlyException(HubOnlyReason.renewal);
    }
    // Card codes are only taken while the feature is on (a cipher).
    if (codeCipher == null) return;
    for (final item in draft.items) {
      // The product the line will point at — as [save] works it out below.
      var productId = item.productId;
      if (productId == null && item.saveAsProduct) {
        productId = (await products.findByName(item.productName))?.id;
      }
      if (productId == null) continue;
      final rows = await txn.query(
        'products',
        columns: ['kind', 'sold_from_code_stock'],
        where: 'id = ?',
        whereArgs: [productId],
        limit: 1,
      );
      if (rows.isNotEmpty &&
          rows.first['kind'] == ProductKind.service.db &&
          rows.first['sold_from_code_stock'] == 1) {
        throw const HubOnlyException(HubOnlyReason.cardStock);
      }
    }
  }

  /// "Remember last price": the price the seller changed becomes the saved
  /// price of what was sold. Retail and the base unit — every sale before
  /// wholesale, and every sale without it — is the product's own price, as
  /// it always was; a sale at another price level, or by the package,
  /// writes THAT level's or package's price instead and leaves Retail alone.
  static Future<void> _rememberPrice(
    Transaction txn,
    ProductRepository products,
    int productId,
    InvoiceItem item,
  ) async {
    final level = item.priceLevelId ?? retailLevelId;
    if (item.packageId == null && level == retailLevelId) {
      await products.updatePriceFromSale(
        productId,
        priceMinor: item.origUnitPriceMinor,
        currencyCode: item.origCurrencyCode,
      );
      return;
    }
    await PricingRepository(txn).updatePriceFromSale(
      productId,
      packageId: item.packageId,
      levelId: level,
      priceMinor: item.origUnitPriceMinor,
      currencyCode: item.origCurrencyCode,
    );
  }

  /// The product a typed item belongs to: the existing product with the same
  /// normalized name (the duplicate guard — "السكر" is "سكر"), otherwise a new
  /// one made from the line. No code is assigned; it can be added later from
  /// the Products screen.
  Future<int> _productForTypedItem(
    Transaction txn,
    ProductRepository products,
    InvoiceItem item,
  ) async {
    final barcode = item.newProductBarcode;
    // Asked HERE, inside the save's transaction, and once per item: what the
    // sale screen saw may be stale (another sale saved the name meanwhile),
    // and an earlier line of this same invoice may have just created it —
    // "أرز" then "ارز" in one cart is one product.
    final existing = await products.findByName(item.productName);
    if (existing != null) {
      // Selling it again with "save" on means the shop wants it back.
      if (!existing.isActive) await products.setActive(existing.id!, true);
      // Started from its barcode: the product learns it (if it had none).
      if (barcode != null) await products.adoptBarcode(existing.id!, barcode);
      if (item.updateProductPrice) {
        await _rememberPrice(txn, products, existing.id!, item);
      }
      return existing.id!;
    }

    // The unit may have been deleted while the item sat in the cart; a
    // dangling id would fail the foreign key and take the whole sale with it.
    var unitId = item.kind == ProductKind.goods ? item.unitId : null;
    if (unitId != null) {
      final rows = await txn.query(
        'units',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [unitId],
        limit: 1,
      );
      if (rows.isEmpty) unitId = null;
    }
    // A NEW ITEM SOLD AT A LEVEL ABOVE RETAIL: its price is that level's
    // price. Retail gets the same price only when the seller said so
    // ("also set as Retail"); otherwise the product has no Retail price yet
    // (0), and the first Retail sale asks for one.
    final level = item.priceLevelId ?? retailLevelId;
    final aboveRetail = level != retailLevelId;
    final productId = await products.insert(Product(
      name: item.productName,
      // One barcode, one product: never a second product on the same one.
      barcode: barcode != null && !await products.isBarcodeTaken(barcode)
          ? barcode
          : null,
      kind: item.kind,
      unitId: unitId,
      priceMinor: aboveRetail && !item.alsoSetRetail
          ? 0
          : item.origUnitPriceMinor,
      currencyCode: item.origCurrencyCode,
    ));
    if (aboveRetail && item.origUnitPriceMinor > 0) {
      await PricingRepository(txn)
          .setLevelPrice(productId, level, item.origUnitPriceMinor);
    }
    return productId;
  }

  Future<Invoice?> getById(int id) async {
    final rows =
        await _db.query('invoices', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return Invoice.fromMap(rows.first, items: await _itemsOf(id));
  }

  Future<Invoice?> getByNumber(int invoiceNo) async {
    final rows = await _db.query(
      'invoices',
      where: 'invoice_no = ?',
      whereArgs: [invoiceNo],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Invoice.fromMap(
      rows.first,
      items: await _itemsOf(rows.first['id'] as int),
    );
  }

  /// The number the next saved invoice will get (for a preview on the sale
  /// screen). Does not consume it.
  ///
  /// This is the number it will be STORED under; a screen shows
  /// `seriesNumberOf` of it (document_number.dart), like every number.
  Future<int> peekNextInvoiceNo() async {
    final rows = await _db.query(
      'counters',
      columns: ['value'],
      where: 'name = ?',
      whereArgs: [CounterRepository.invoiceNo],
      limit: 1,
    );
    return rows.isEmpty ? 1 : (rows.first['value'] as int) + 1;
  }

  Future<List<InvoiceItem>> _itemsOf(int invoiceId) async {
    final rows = await _db.query(
      'invoice_items',
      where: 'invoice_id = ?',
      whereArgs: [invoiceId],
      orderBy: 'sort_order ASC, id ASC',
    );
    return rows.map(InvoiceItem.fromMap).toList();
  }
}
