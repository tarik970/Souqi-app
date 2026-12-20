import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/format/series_number.dart';
import '../../core/money/exchange.dart';
import '../../core/security/code_cipher.dart';
import '../../core/utils/shop_clock.dart';
import '../../core/utils/voucher_format.dart';
import '../../core/vouchers/code_import.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/invoice.dart';
import '../../domain/models/product.dart';
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import '../sync/code_leases.dart';
import '../sync/hub_change.dart' show HubChange;
import '../sync/hub_restore.dart';
import 'audit_repository.dart';
import 'document_prefix_repository.dart';

/// The stock of prepaid card codes: loading batches, counting, selling inside
/// the invoice transaction, voiding, returning, looking a card up.
///
/// Three rules hold for every method here:
///
/// 1. A code is only ever written encrypted (see [CodeCipher]) and only ever
///    read back in the clear by the few methods that say so in their name.
/// 2. Every change of status and its audit line share one transaction.
/// 3. Nothing here puts a code into an exception, a log line or a `toString`.
class VoucherRepository {
  VoucherRepository(this._db, this._cipher);

  final Database _db;
  final CodeCipher _cipher;

  /// Rows per `IN (…)` list — well under sqlite's bound-parameter limit.
  static const int _chunk = 400;

  /// Codes a list screen reads at a time (app 1.4.5; until then a list
  /// stopped at 500 codes and the rest of a batch could not be looked
  /// through). A list is read page by page as it is scrolled — by key, never
  /// by OFFSET — and every row read is decrypted once, for its mask: a
  /// screen holds only the masked rows it has shown, whatever the batch.
  static const int pageSize = 100;

  static int _ms(DateTime moment) => moment.toUtc().millisecondsSinceEpoch;

  static DateTime? _date(Object? ms) => ms == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(ms as int, isUtc: true);

  /// "Can be sold now": AVAILABLE and not past its expiry. One bound
  /// argument, the current time.
  static const String _sellable =
      "status = 'AVAILABLE' AND (expiry_at IS NULL OR expiry_at > ?)";

  /// WHOSE A CODE IS (`reserved_device_id`: a device number, as text).
  /// - In a shop of ONE device nothing reserves a code: the column is NULL
  ///   on every row and every code can be sold here, as it always could.
  /// - IN A SHOP WITH SEVERAL DEVICES A CODE HAS EXACTLY ONE OWNER and only
  ///   the owner sells it — an unreserved code is nobody's there, never
  ///   "anybody's". Becoming the Hub reserves every code to it
  ///   (`DeviceRepository`); from app 1.4.2 the Hub hands blocks of codes
  ///   to the other devices (`CodeLeases`), and A CLIENT SELLS A CODE ONLY
  ///   WHEN IT ALSO HOLDS ITS SECRET under its own key — the row's
  ///   ciphertext is the Hub's and means nothing to it.
  ///   The database refuses a sale by anyone else too
  ///   (`trg_voucher_sold_owner`).
  /// (The stock COUNTS of the stock screens do not look at it: they show
  /// the shop's stock. What THIS device can sell is [availableByProduct].)
  static const String notReservedElsewhere = '(CASE WHEN '
      '${SyncSchema.pairedSql} '
      'THEN (c.reserved_device_id = ${SyncSchema.deviceSql} '
      "AND ((SELECT role FROM local_state WHERE id = 1) != 'C' "
      'OR ${CodeLeases.hasCipherSql})) '
      'ELSE (c.reserved_device_id IS NULL '
      'OR c.reserved_device_id = ${SyncSchema.deviceSql}) END)';

  Future<String> _role() async {
    final rows = await _db.query(
      'local_state',
      columns: ['role'],
      where: 'id = 1',
      limit: 1,
    );
    return rows.isEmpty ? 'S' : (rows.first['role'] as String?) ?? 'S';
  }

  /// Voiding, returning to stock, expiry and batches are the main
  /// device's: it owns the stock. Throws on a client.
  Future<void> _hubOnly() async {
    if (await _role() == 'C') {
      throw const HubOnlyException(HubOnlyReason.cardStock);
    }
  }

  static const String _countsSql = '''
    SUM(CASE WHEN c.status = 'AVAILABLE'
              AND (c.expiry_at IS NULL OR c.expiry_at > ?) THEN 1 ELSE 0 END)
      AS n_available,
    SUM(CASE WHEN c.status = 'AVAILABLE'
              AND c.expiry_at IS NOT NULL AND c.expiry_at <= ? THEN 1 ELSE 0 END)
      AS n_expired,
    SUM(CASE WHEN c.status = 'SOLD' THEN 1 ELSE 0 END) AS n_sold,
    SUM(CASE WHEN c.status = 'VOID' THEN 1 ELSE 0 END) AS n_void''';

  // ---- Counting ---------------------------------------------------------

  /// How many codes of each product THIS DEVICE can sell right now.
  /// Products with none are absent from the map.
  ///
  /// In a shop of one device that is every unsold code (answered from the
  /// index alone, as it always was). In a shop with several devices it is
  /// what this device owns — the Hub's pool on the Hub, on another device
  /// the codes it was handed.
  Future<Map<int, int>> availableByProduct({DateTime? now}) async {
    final paired = await _role() != 'S';
    final rows = await _db.rawQuery(
      paired
          ? 'SELECT c.product_id, COUNT(*) AS n FROM voucher_codes c '
              "WHERE c.status = 'AVAILABLE' "
              'AND (c.expiry_at IS NULL OR c.expiry_at > ?) '
              'AND $notReservedElsewhere GROUP BY c.product_id'
          : 'SELECT product_id, COUNT(*) AS n FROM voucher_codes '
              'WHERE $_sellable GROUP BY product_id',
      [_ms(now ?? ShopClock.now())],
    );
    return {
      for (final row in rows) row['product_id'] as int: row['n'] as int,
    };
  }

  /// Every "sold from code stock" product with its counts — and any other
  /// product that still holds codes, so stock never becomes unreachable
  /// because somebody flipped the switch off.
  Future<List<ProductStock>> stockOverview({DateTime? now}) async {
    final at = _ms(now ?? ShopClock.now());
    final rows = await _db.rawQuery(
      '''
      SELECT p.*, s.n_available, s.n_expired, s.n_sold, s.n_void
        FROM products p
        LEFT JOIN (
          SELECT c.product_id AS pid, $_countsSql
            FROM voucher_codes c GROUP BY c.product_id
        ) s ON s.pid = p.id
       WHERE (p.kind = 'SERVICE' AND p.sold_from_code_stock = 1)
          OR s.pid IS NOT NULL
       ORDER BY p.is_active DESC, p.name_norm ASC''',
      [at, at],
    );
    return [
      for (final row in rows)
        ProductStock(
          product: Product.fromMap(row),
          available: (row['n_available'] as int?) ?? 0,
          expired: (row['n_expired'] as int?) ?? 0,
          sold: (row['n_sold'] as int?) ?? 0,
          voided: (row['n_void'] as int?) ?? 0,
        ),
    ];
  }

  /// Active card products that are out of stock or at their threshold: the
  /// number on the home screen badge.
  Future<int> lowStockCount({DateTime? now}) async {
    final rows = await _db.rawQuery(
      '''
      SELECT COUNT(*) AS n
        FROM products p
        LEFT JOIN (
          SELECT product_id AS pid, COUNT(*) AS n_available
            FROM voucher_codes WHERE $_sellable GROUP BY product_id
        ) s ON s.pid = p.id
       WHERE p.kind = 'SERVICE' AND p.is_active = 1
         AND p.sold_from_code_stock = 1
         AND COALESCE(s.n_available, 0) <= COALESCE(p.low_stock_threshold, 0)''',
      [_ms(now ?? ShopClock.now())],
    );
    return (rows.first['n'] as int?) ?? 0;
  }

  /// The batches of one product, newest first, with what is left of each.
  Future<List<VoucherBatch>> batches(int productId, {DateTime? now}) async {
    final at = _ms(now ?? ShopClock.now());
    final rows = await _db.rawQuery(
      '''
      SELECT b.*, $_countsSql
        FROM voucher_batches b
        LEFT JOIN voucher_codes c ON c.batch_id = b.id
       WHERE b.product_id = ?
       GROUP BY b.id
       ORDER BY b.id DESC''',
      [at, at, productId],
    );
    return [for (final row in rows) _batch(row)];
  }

  /// ONE batch with what is left of it — counted over all its codes: the
  /// head of its list, which shows them a page at a time. Null when the
  /// batch is gone.
  Future<VoucherBatch?> batchById(int batchId, {DateTime? now}) async {
    final at = _ms(now ?? ShopClock.now());
    final rows = await _db.rawQuery(
      '''
      SELECT b.*, $_countsSql
        FROM voucher_batches b
        LEFT JOIN voucher_codes c ON c.batch_id = b.id
       WHERE b.id = ?
       GROUP BY b.id''',
      [at, at, batchId],
    );
    return rows.isEmpty ? null : _batch(rows.first);
  }

  static VoucherBatch _batch(Map<String, Object?> row) => VoucherBatch(
        id: row['id'] as int,
        productId: row['product_id'] as int,
        createdAt: _date(row['created_at'])!,
        codeCount: row['code_count'] as int,
        costPerCardMinor: row['cost_per_card_minor'] as int?,
        costCurrencyCode: row['cost_currency_code'] as String?,
        expiryAt: _date(row['expiry_at']),
        note: row['note'] as String?,
        available: (row['n_available'] as int?) ?? 0,
        expired: (row['n_expired'] as int?) ?? 0,
        sold: (row['n_sold'] as int?) ?? 0,
        voided: (row['n_void'] as int?) ?? 0,
      );

  // ---- Loading ----------------------------------------------------------

  /// How many of [codes] this product already holds, in any status — for the
  /// report shown BEFORE saving. Uses the hashes; nothing is decrypted.
  Future<int> countExisting(int productId, List<ParsedCode> codes) async {
    if (codes.isEmpty) return 0;
    final hash = await _cipher.hasher();
    final existing = await _existingHashes(
      _db,
      productId,
      [for (final code in codes) hash(code.code)],
    );
    return existing.length;
  }

  static Future<Set<String>> _existingHashes(
    DatabaseExecutor db,
    int productId,
    List<String> hashes,
  ) async {
    final found = <String>{};
    for (var i = 0; i < hashes.length; i += _chunk) {
      final part = hashes.sublist(
        i,
        i + _chunk > hashes.length ? hashes.length : i + _chunk,
      );
      final rows = await db.rawQuery(
        'SELECT code_hash FROM voucher_codes WHERE product_id = ? '
        'AND code_hash IN (${List.filled(part.length, '?').join(',')})',
        [productId, ...part],
      );
      found.addAll(rows.map((row) => row['code_hash'] as String));
    }
    return found;
  }

  /// Loads [parsed] as ONE new batch of [productId], in one transaction.
  ///
  /// Codes the product already has (found by hash, whatever their status —
  /// a card that was sold last month must not come back as stock) are left
  /// out and counted. When nothing is left to add, no batch is created.
  ///
  /// [source] is only a word for the audit log: "paste", "file" or "scan".
  Future<ImportReport> addBatch({
    required int productId,
    required CodeParseResult parsed,
    DateTime? expiryAt,
    int? costPerCardMinor,
    String? costCurrencyCode,
    String? note,
    String source = 'paste',
    int? purchaseItemId,
    DateTime? now,
  }) async {
    // SEVERAL DEVICES (app 1.4a): card codes are loaded on the Hub only —
    // it owns every code of the shop. Refused here, with the reason,
    // before a single card is hashed (the database would refuse the batch
    // row anyway). Nothing on a device that is not a client.
    final local = await _db.query(
      'local_state',
      columns: ['role'],
      where: 'id = 1',
      limit: 1,
    );
    if (local.isNotEmpty && local.first['role'] == 'C') {
      throw const HubOnlyException(HubOnlyReason.cardStock);
    }
    final at = now ?? ShopClock.now();
    final hash = await _cipher.hasher();

    // Hash and encrypt BEFORE the transaction: the database is not held
    // locked while a thousand cards are being encrypted.
    final rows = <({String hash, Uint8List cipher, String? serial})>[];
    final seen = <String>{};
    var repeated = 0;
    for (final entry in parsed.codes) {
      final h = hash(entry.code);
      if (!seen.add(h)) {
        repeated++;
        continue;
      }
      rows.add((
        hash: h,
        cipher: await _cipher.encrypt(entry.code),
        serial: entry.serial,
      ));
    }

    return _db.transaction((txn) async {
      final product = await txn.query(
        'products',
        columns: ['name', 'kind'],
        where: 'id = ?',
        whereArgs: [productId],
        limit: 1,
      );
      if (product.isEmpty || product.first['kind'] != ProductKind.service.db) {
        throw ArgumentError.value(productId, 'productId', 'not a card product');
      }
      final existing = await _existingHashes(
        txn,
        productId,
        [for (final row in rows) row.hash],
      );
      final fresh = [
        for (final row in rows)
          if (!existing.contains(row.hash)) row,
      ];
      final report = ImportReport(
        added: fresh.length,
        duplicatesInBatch: parsed.duplicateLines + repeated,
        duplicatesExisting: existing.length,
        emptyLines: parsed.emptyLines,
        invalidLines: parsed.invalidLines,
      );
      if (fresh.isEmpty) return report;

      final hasCost = costPerCardMinor != null && costCurrencyCode != null;
      final batchId = await txn.insert('voucher_batches', {
        'product_id': productId,
        'created_at': _ms(at),
        'code_count': fresh.length,
        'cost_per_card_minor': hasCost ? costPerCardMinor : null,
        'cost_currency_code': hasCost ? costCurrencyCode : null,
        'expiry_at': expiryAt == null ? null : _ms(expiryAt),
        'note': note == null || note.trim().isEmpty ? null : note.trim(),
        // The line of the purchase the cards came with (app 2.0.1).
        'purchase_item_id': ?purchaseItemId,
      });
      final batch = txn.batch();
      for (final row in fresh) {
        batch.insert('voucher_codes', {
          'product_id': productId,
          'batch_id': batchId,
          'code_cipher': row.cipher,
          'code_hash': row.hash,
          'serial': row.serial,
          'expiry_at': expiryAt == null ? null : _ms(expiryAt),
          'status': VoucherStatus.available.db,
          'created_at': _ms(at),
        });
      }
      await batch.commit(noResult: true);
      await AuditRepository(txn).log(
        AuditAction.codeImport,
        productId: productId,
        productName: product.first['name'] as String,
        entityType: 'batch',
        entityId: batchId,
        details: {
          'count': fresh.length,
          'duplicates': report.duplicates,
          'source': source,
        },
        at: at,
      );
      return ImportReport(
        added: report.added,
        duplicatesInBatch: report.duplicatesInBatch,
        duplicatesExisting: report.duplicatesExisting,
        emptyLines: report.emptyLines,
        invalidLines: report.invalidLines,
        batchId: batchId,
      );
    });
  }

  // ---- Selling ----------------------------------------------------------

  /// Takes the codes one invoice line sells. Called by
  /// `InvoiceRepository.save` INSIDE the invoice's transaction, after the
  /// item row exists.
  ///
  /// Does nothing unless the product is a SERVICE marked "sold from code
  /// stock". Otherwise it picks as many sellable codes as the line's
  /// quantity — earliest expiry first (codes with no expiry last), then the
  /// oldest batch, then the lowest id — and marks each SOLD with the time,
  /// the invoice and item ids and the sale snapshots that outlive the
  /// invoice.
  ///
  /// Throws [InsufficientCodeStockException] when there are not enough,
  /// [CodeQuantityException] for a fractional quantity, and
  /// [CodeUnreadableException] when too few of the codes this device could
  /// sell can be decrypted here (unreadable ones are passed over) — each of
  /// which rolls the whole invoice back. A card that
  /// could not be printed is never marked sold.
  static Future<int> sellForItem(
    Transaction txn, {
    required CodeCipher cipher,
    required Invoice invoice,
    required int invoiceId,
    required int invoiceNo,
    required InvoiceItem item,
    required int itemId,
    required int productId,
  }) async {
    final product = await txn.query(
      'products',
      columns: ['name', 'kind', 'sold_from_code_stock'],
      where: 'id = ?',
      whereArgs: [productId],
      limit: 1,
    );
    if (product.isEmpty ||
        product.first['kind'] != ProductKind.service.db ||
        product.first['sold_from_code_stock'] != 1) {
      return 0;
    }
    if (item.qtyThousandths % 1000 != 0) {
      throw CodeQuantityException(item.productName);
    }
    final wanted = item.qtyThousandths ~/ 1000;
    final at = _ms(invoice.createdAt);
    // A MAIN DEVICE RESTORED FROM A BACKUP (app 1.4.3) sells no card until
    // the devices have brought the codes' statuses back (one key read
    // otherwise; `CardsAwaitedException`).
    await HubRestore.checkCards(txn);
    // A MAIN DEVICE BEING MOVED, or one that learned it was replaced (app
    // 1.4.3): its cards go to the new main device (`CardsMovingException`).
    await HubChange.checkCards(txn);

    // A CODE THIS DEVICE CANNOT READ is passed over, not sold (a card that
    // could not be printed is never marked sold): one a counter gave back
    // under the key of a main device that never came back waits for that
    // key (app 1.4.3, `HubChange.lockUnreadable`) — the sale takes the next.
    // Only when too few readable ones are left does it say so.
    final picked = <Map<String, Object?>>[];
    var unreadable = 0;
    var offset = 0;
    while (picked.length < wanted) {
      final page = await txn.rawQuery(
        '''
        SELECT c.id, ${CodeLeases.cipherSql} AS code_cipher,
               b.cost_per_card_minor, b.cost_currency_code
          FROM voucher_codes c
          JOIN voucher_batches b ON b.id = c.batch_id
         WHERE c.product_id = ?
           AND c.status = 'AVAILABLE'
           AND (c.expiry_at IS NULL OR c.expiry_at > ?)
           AND $notReservedElsewhere
         ORDER BY c.expiry_at IS NULL, c.expiry_at, c.batch_id, c.id
         LIMIT ? OFFSET ?''',
        [productId, at, wanted - picked.length, offset],
      );
      if (page.isEmpty) break;
      offset += page.length;
      for (final row in page) {
        try {
          // Proves the card can be printed before it is taken out of stock.
          await cipher.decrypt(row['code_cipher'] as Uint8List);
          picked.add(row);
        } on CodeUnreadableException {
          unreadable++;
        }
      }
    }
    if (picked.length < wanted && unreadable > 0) {
      throw const CodeUnreadableException();
    }
    if (picked.length < wanted) {
      throw InsufficientCodeStockException(
        productName: item.productName,
        requested: wanted,
        available: picked.length,
      );
    }

    // What the card went for and what it cost, in base currency, as of now.
    final currencies = {
      for (final row in await txn.query('currencies'))
        row['code'] as String: (
          decimals: row['decimal_places'] as int,
          rate: RateFraction(row['rate_num'] as int, row['rate_den'] as int),
        ),
    };
    final baseDecimals = currencies[invoice.baseCurrencyCode]?.decimals ?? 0;
    final priceBase = convertMinor(
      amountMinor: item.origUnitPriceMinor,
      fromDecimals: currencies[item.origCurrencyCode]?.decimals ?? 0,
      fromRate: item.origRate,
      toDecimals: baseDecimals,
      toRate: RateFraction.one,
    );

    for (final row in picked) {
      int? costBase;
      final cost = row['cost_per_card_minor'] as int?;
      final costCurrency = currencies[row['cost_currency_code']];
      if (cost != null && costCurrency != null) {
        costBase = convertMinor(
          amountMinor: cost,
          fromDecimals: costCurrency.decimals,
          fromRate: costCurrency.rate,
          toDecimals: baseDecimals,
          toRate: RateFraction.one,
        );
      }
      final changed = await txn.update(
        'voucher_codes',
        {
          'status': VoucherStatus.sold.db,
          'status_changed_at': at,
          'status_note': null,
          'sold_at': at,
          'invoice_id': invoiceId,
          'invoice_item_id': itemId,
          'sold_invoice_no': invoiceNo,
          'sold_customer_id': invoice.customerId,
          'sold_customer_name': invoice.customerName,
          'sold_account_number': invoice.accountNumber,
          'sold_price_base_minor': priceBase,
          'sold_cost_base_minor': costBase,
        },
        where: "id = ? AND status = 'AVAILABLE'",
        whereArgs: [row['id']],
      );
      if (changed != 1) {
        throw StateError('a card code changed hands during the sale');
      }
    }
    return wanted;
  }

  // ---- Reading codes ----------------------------------------------------

  /// With the PREFIX of the invoice that sold it (app 1.4.1): the code keeps
  /// only the invoice's stored number, and outlives the invoice.
  static final String _viewColumns = '''
    c.id, c.product_id, c.batch_id, ${CodeLeases.cipherSql} AS code_cipher,
    c.serial, c.expiry_at, c.reserved_device_id,
    c.status, c.status_changed_at, c.status_note, c.sold_at, c.invoice_id,
    c.invoice_item_id, c.sold_invoice_no, c.sold_customer_name,
    c.sold_account_number, p.name AS product_name,
    ${DocumentPrefixRepository.sql(DocumentKind.invoice, 'c.sold_invoice_no')}
      AS sold_invoice_prefix''';

  static const String _viewFrom =
      'FROM voucher_codes c JOIN products p ON p.id = c.product_id';

  /// The stored code, or null when it cannot be decrypted here.
  Future<String?> _plain(Object? blob) async {
    try {
      return await _cipher.decrypt(blob as Uint8List);
    } on CodeUnreadableException {
      return null;
    }
  }

  Future<VoucherCodeView> _view(Map<String, Object?> row) async {
    final plain = await _plain(row['code_cipher']);
    return VoucherCodeView(
      id: row['id'] as int,
      productId: row['product_id'] as int,
      productName: row['product_name'] as String,
      batchId: row['batch_id'] as int,
      masked: plain == null ? codeFullyMasked : maskCode(plain),
      unreadable: plain == null,
      serial: row['serial'] as String?,
      expiryAt: _date(row['expiry_at']),
      status: VoucherStatus.fromDb(row['status'] as String),
      statusChangedAt: _date(row['status_changed_at']),
      statusNote: row['status_note'] as String?,
      soldAt: _date(row['sold_at']),
      invoiceId: row['invoice_id'] as int?,
      invoiceItemId: row['invoice_item_id'] as int?,
      soldInvoiceNo: row['sold_invoice_no'] as int?,
      soldInvoicePrefix: shownPrefixOf(
        row['sold_invoice_prefix'] as String?,
        row['sold_invoice_no'] as int?,
      ),
      soldCustomerName: row['sold_customer_name'] as String?,
      soldAccountNumber: row['sold_account_number'] as String?,
    );
  }

  /// The codes [where] matches, masked — ALL of them unless [limit] says
  /// how many. (Nothing here stops at a fixed number any more: a list that
  /// silently ended at 500 hid the rest of a batch, and whatever worked on
  /// "the listed codes" missed them.)
  Future<List<VoucherCodeView>> _views(
    String where,
    List<Object?> args, {
    String orderBy = 'c.id ASC',
    int? limit,
  }) async {
    final rows = await _db.rawQuery(
      _viewsSql(where, orderBy: orderBy, limited: limit != null),
      [...args, ?limit],
    );
    return [for (final row in rows) await _view(row)];
  }

  static String _viewsSql(
    String where, {
    String orderBy = 'c.id ASC',
    bool limited = false,
  }) =>
      'SELECT $_viewColumns $_viewFrom WHERE $where ORDER BY $orderBy'
      '${limited ? ' LIMIT ?' : ''}';

  /// Every code an invoice sold, masked — including the ones voided since.
  /// All of them: a return has to find the cards of every line.
  Future<List<VoucherCodeView>> codesOfInvoice(int invoiceId) =>
      _views('c.invoice_id = ?', [invoiceId]);

  /// WHICH codes a page of a batch holds: the first N ids of the batch after
  /// a given id. `idx_codes_batch` keeps a batch's codes by status and, in
  /// each status, by id — so the page is the first N of each status after
  /// that id (three short walks in the index, no row read), and of those
  /// the first N. Three arguments per status — batch, after, limit — then
  /// the limit once more.
  ///
  /// (Written from [VoucherStatus.values]: a status added one day is in the
  /// list the day it exists.)
  static final String _batchPageWhere = 'c.id IN (SELECT id FROM (${[
    for (final status in VoucherStatus.values)
      'SELECT * FROM (SELECT id FROM voucher_codes '
          "WHERE batch_id = ? AND status = '${status.db}' AND id > ? "
          'ORDER BY id LIMIT ?)',
  ].join(' UNION ALL ')} ORDER BY id LIMIT ?))';

  /// The statement [codesOfBatchPage] runs, for the tests that read its
  /// query plan: a page is found in the index, wherever it lies in the
  /// batch and however large the table is.
  static String get batchPageSql => _viewsSql(_batchPageWhere);

  /// The arguments of [batchPageSql].
  static List<Object?> batchPageArgs(int batchId, int afterId, int limit) => [
        for (final _ in VoucherStatus.values) ...[batchId, afterId, limit],
        limit,
      ];

  /// A PAGE of the codes of one batch, masked, in the order they were
  /// loaded: the [limit] codes after the code [afterId] (0 = from the
  /// first).
  ///
  /// By key (see [_batchPageWhere]), never by OFFSET: a page costs the same
  /// wherever it lies in the batch, and reads [limit] rows of the table —
  /// the ones it returns.
  Future<List<VoucherCodeView>> codesOfBatchPage(
    int batchId, {
    int afterId = 0,
    int limit = pageSize,
  }) =>
      _views(_batchPageWhere, batchPageArgs(batchId, afterId, limit));

  /// The codes of one batch, masked — ALL of them, read a page at a time.
  /// A screen lists them with [codesOfBatchPage] as it is scrolled.
  Future<List<VoucherCodeView>> codesOfBatch(int batchId) async {
    final all = <VoucherCodeView>[];
    for (;;) {
      final page = await codesOfBatchPage(
        batchId,
        afterId: all.isEmpty ? 0 : all.last.id,
      );
      all.addAll(page);
      if (page.length < pageSize) return all;
    }
  }

  /// "Still marked AVAILABLE and past its expiry." One bound argument, the
  /// current time.
  static const String _expired = "c.status = 'AVAILABLE' "
      'AND c.expiry_at IS NOT NULL AND c.expiry_at <= ?';

  /// AVAILABLE codes past their expiry, the longest expired first: never
  /// sold automatically, listed for the owner to decide. ALL of them; a
  /// screen shows them per product, a page at a time ([expiredProducts],
  /// [expiredCodesPage]).
  Future<List<VoucherCodeView>> expiredCodes({int? productId, DateTime? now}) =>
      _views(
        '$_expired${productId == null ? '' : ' AND c.product_id = ?'}',
        [_ms(now ?? ShopClock.now()), ?productId],
        orderBy: 'c.expiry_at ASC, c.id ASC',
      );

  /// The products that hold expired codes and HOW MANY each — counted, not
  /// listed, so the number is right for 5 codes and for 5,000. The product
  /// whose codes expired longest ago comes first.
  Future<List<ExpiredProduct>> expiredProducts({DateTime? now}) async {
    final rows = await _db.rawQuery(
      'SELECT c.product_id, p.name AS product_name, COUNT(*) AS n, '
      'MIN(c.expiry_at) AS oldest $_viewFrom WHERE $_expired '
      'GROUP BY c.product_id ORDER BY oldest ASC, c.product_id ASC',
      [_ms(now ?? ShopClock.now())],
    );
    return [
      for (final row in rows)
        ExpiredProduct(
          productId: row['product_id'] as int,
          productName: row['product_name'] as String,
          count: row['n'] as int,
        ),
    ];
  }

  /// A PAGE of one product's expired codes, masked, the longest expired
  /// first: the [limit] codes after [after] — the last code of the page
  /// before (null = from the first). By key, in the order
  /// `idx_codes_status` already keeps them in.
  Future<List<VoucherCodeView>> expiredCodesPage(
    int productId, {
    VoucherCodeView? after,
    int limit = pageSize,
    DateTime? now,
  }) {
    final cursor = after?.expiryAt == null ? null : _ms(after!.expiryAt!);
    return _views(
      _expiredPageWhere(first: cursor == null),
      [
        _ms(now ?? ShopClock.now()),
        productId,
        if (cursor != null) ...[cursor, cursor, after!.id],
      ],
      orderBy: _expiredPageOrder,
      limit: limit,
    );
  }

  /// The first page: [_expired] of the product. A later one: the same, from
  /// the expiry of the last row read on — where the index is entered — and
  /// past that row (the codes of that date already read are passed over in
  /// the index, without their rows). Arguments: now, the product — then the
  /// last row's expiry, twice, and its id.
  static String _expiredPageWhere({required bool first}) => first
      ? '$_expired AND c.product_id = ?'
      : "c.status = 'AVAILABLE' AND c.expiry_at <= ? AND c.product_id = ? "
          'AND c.expiry_at >= ? AND (c.expiry_at > ? OR c.id > ?)';

  static const String _expiredPageOrder = 'c.expiry_at ASC, c.id ASC';

  /// The statement [expiredCodesPage] runs — its [first] page, or a later
  /// one — for the tests that read its query plan.
  static String expiredPageSql({required bool first}) => _viewsSql(
        _expiredPageWhere(first: first),
        orderBy: _expiredPageOrder,
        limited: true,
      );

  /// The codes an invoice prints: the ones still SOLD on it, IN THE CLEAR.
  ///
  /// Only for the printer / share pipeline. A voided code is not printed
  /// again, and one returned to stock is no longer on the invoice at all.
  Future<List<InvoiceCode>> printableCodes(int invoiceId) async {
    final rows = await _db.rawQuery(
      'SELECT c.id, c.invoice_item_id, ${CodeLeases.cipherSql} AS code_cipher, '
      'c.serial, c.expiry_at, '
      'COALESCE(it.product_name, p.name) AS product_name '
      'FROM voucher_codes c '
      'JOIN products p ON p.id = c.product_id '
      'LEFT JOIN invoice_items it ON it.id = c.invoice_item_id '
      "WHERE c.invoice_id = ? AND c.status = 'SOLD' "
      'ORDER BY COALESCE(it.sort_order, 0), c.invoice_item_id, c.id',
      [invoiceId],
    );
    final codes = <InvoiceCode>[];
    for (final row in rows) {
      final plain = await _plain(row['code_cipher']);
      codes.add(InvoiceCode(
        id: row['id'] as int,
        invoiceItemId: row['invoice_item_id'] as int?,
        productName: row['product_name'] as String,
        code: plain,
        masked: plain == null ? codeFullyMasked : maskCode(plain),
        unreadable: plain == null,
        serial: row['serial'] as String?,
        expiryAt: _date(row['expiry_at']),
      ));
    }
    return codes;
  }

  /// One code IN THE CLEAR, for showing on screen after the PIN. Logged.
  ///
  /// Throws [CodeUnreadableException] when this device cannot decrypt it.
  Future<String> reveal(int codeId) async {
    final rows = await _db.rawQuery(
      'SELECT $_viewColumns $_viewFrom WHERE c.id = ? LIMIT 1',
      [codeId],
    );
    if (rows.isEmpty) throw StateError('no such code');
    final row = rows.first;
    final plain = await _cipher.decrypt(row['code_cipher'] as Uint8List);
    await AuditRepository(_db).log(
      AuditAction.codeReveal,
      productId: row['product_id'] as int,
      productName: row['product_name'] as String,
      entityType: 'code',
      entityId: codeId,
      details: {
        'tail': codeTail(plain),
        'serial': row['serial'],
        'status': row['status'],
        'invoice_no': row['sold_invoice_no'],
      },
    );
    return plain;
  }

  /// "Was this card sold, and to whom?" — finds [code] by its hash in every
  /// product. Logged, with how many rows matched and never the code.
  Future<List<CodeLookupResult>> lookup(String code) async {
    final hash = await _cipher.hash(code);
    final found = await _views('c.code_hash = ?', [hash]);
    await AuditRepository(_db).log(
      AuditAction.codeLookup,
      productId: found.length == 1 ? found.single.productId : null,
      productName: found.length == 1 ? found.single.productName : null,
      details: {
        'found': found.length,
        if (found.isNotEmpty) 'status': found.first.status.db,
        if (found.isNotEmpty) 'invoice_no': found.first.soldInvoiceNo,
      },
    );
    return found;
  }

  // ---- Returns and mistakes ---------------------------------------------

  /// Marks [codeId] VOID: the card is gone for good (defective, refunded,
  /// given away, expired and written off). Works on a SOLD code and on one
  /// still in stock. The sale snapshots of a sold code are kept — the card
  /// WAS sold, to that customer, on that invoice — only its status says it
  /// no longer counts. Returns false when the code was already void.
  Future<bool> voidCode(int codeId, {required String reason, DateTime? now}) =>
      _changeStatus(
        codeId,
        to: VoucherStatus.voided,
        action: AuditAction.codeVoid,
        reason: reason,
        now: now,
      );

  /// "Return to stock": a SOLD (or voided) code becomes AVAILABLE again and
  /// forgets its sale. For the card sold by mistake and handed back unused.
  /// Returns false when the code was already in stock.
  Future<bool> returnToStock(
    int codeId, {
    required String reason,
    DateTime? now,
  }) =>
      _changeStatus(
        codeId,
        to: VoucherStatus.available,
        action: AuditAction.codeRestore,
        reason: reason,
        now: now,
      );

  Future<bool> _changeStatus(
    int codeId, {
    required VoucherStatus to,
    required AuditAction action,
    required String reason,
    DateTime? now,
  }) async {
    await _hubOnly();
    final at = now ?? ShopClock.now();
    return _db.transaction(
      (txn) => changeStatusIn(
        txn,
        cipher: _cipher,
        codeId: codeId,
        to: to,
        action: action,
        reason: reason,
        at: at,
      ),
    );
  }

  /// The SOLD codes of [invoiceId] — the ones a void or a return still has
  /// to decide about — as (code id, invoice item id).
  static Future<List<({int id, int? invoiceItemId})>> soldCodesOf(
    DatabaseExecutor db,
    int invoiceId,
  ) async {
    final rows = await db.rawQuery(
      'SELECT id, invoice_item_id FROM voucher_codes '
      "WHERE invoice_id = ? AND status = 'SOLD' ORDER BY id",
      [invoiceId],
    );
    return [
      for (final row in rows)
        (id: row['id'] as int, invoiceItemId: row['invoice_item_id'] as int?),
    ];
  }

  /// Changes the status of one code and writes its audit line, INSIDE the
  /// caller's transaction — the way a voided invoice or a return takes its
  /// cards back together with everything else it undoes, or not at all.
  ///
  /// [cipher] is only used for the last digits in the audit line; without
  /// it (or when the code cannot be read on this device) the line simply
  /// has none. [details] adds facts to the line (a return number).
  /// Returns false when the code is gone or already has that status.
  static Future<bool> changeStatusIn(
    Transaction txn, {
    required CodeCipher? cipher,
    required int codeId,
    required VoucherStatus to,
    required AuditAction action,
    required String reason,
    required DateTime at,
    Map<String, Object?> details = const {},
  }) async {
    final rows = await txn.rawQuery(
      'SELECT $_viewColumns $_viewFrom WHERE c.id = ? LIMIT 1',
      [codeId],
    );
    if (rows.isEmpty) return false;
    final row = rows.first;
    final from = VoucherStatus.fromDb(row['status'] as String);
    if (from == to) return false;
    // SEVERAL DEVICES (app 1.4.2). An UNSOLD code that another device
    // holds is that device's to sell — it may be selling it this minute —
    // and is not voided over its head: the owner takes the cards back
    // first. And a code that goes BACK INTO STOCK on the main device goes
    // into the main device's stock, whoever sold it.
    //
    // ON A COUNTER (app 1.4.3 — only ever inside a void or a return; the
    // stock screens stay the main device's, [_hubOnly]): the counter never
    // names an owner. A code of its own sale is back in ITS block — still
    // reserved to it, its secret still here (`CodeLeases.cipherPrefix`: a
    // sale does not drop it), sellable again at once, offline. A code
    // another device sold stays that device's on this counter and is
    // sellable nowhere, until the main device has the correction and takes
    // the code into ITS stock (`SyncReceiver._code`) — the one behaviour,
    // whoever corrects another device's card sale.
    final local = await txn.rawQuery(
      'SELECT device_no, role FROM local_state WHERE id = 1',
    );
    final paired = local.isNotEmpty && local.first['role'] != 'S';
    final here = local.isEmpty ? '0' : '${local.first['device_no'] ?? 0}';
    if (paired &&
        from == VoucherStatus.available &&
        row['reserved_device_id'] != here) {
      throw const CodeElsewhereException();
    }
    var tail = '';
    if (cipher != null) {
      try {
        tail = codeTail(await cipher.decrypt(row['code_cipher'] as Uint8List));
      } on CodeUnreadableException {
        // Logged without its last digits.
      }
    }

    final values = <String, Object?>{
      'status': to.db,
      'status_changed_at': _ms(at),
      'status_note': reason.trim().isEmpty ? null : reason.trim(),
    };
    if (to == VoucherStatus.available) {
      // Back on the shelf as if it had never left.
      values.addAll(const {
        'sold_at': null,
        'invoice_id': null,
        'invoice_item_id': null,
        'sold_invoice_no': null,
        'sold_customer_id': null,
        'sold_customer_name': null,
        'sold_account_number': null,
        'sold_price_base_minor': null,
        'sold_cost_base_minor': null,
      });
      if (paired && local.first['role'] == 'H') {
        values['reserved_device_id'] = here;
      }
    }
    await txn.update(
      'voucher_codes',
      values,
      where: 'id = ? AND status = ?',
      whereArgs: [codeId, from.db],
    );
    await AuditRepository(txn).log(
      action,
      productId: row['product_id'] as int,
      productName: row['product_name'] as String,
      entityType: 'code',
      entityId: codeId,
      details: {
        'from': from.db,
        'tail': tail,
        'serial': row['serial'],
        'invoice_no': row['sold_invoice_no'],
        'reason': reason.trim(),
        ...details,
      },
      at: at,
    );
    return true;
  }

  /// Voids every expired, unsold code of [productId] (or of one batch) in
  /// one transaction. Returns how many went.
  Future<int> voidExpired({
    required int productId,
    int? batchId,
    required String reason,
    DateTime? now,
  }) async {
    await _hubOnly();
    final at = now ?? ShopClock.now();
    // In a shop with several devices: the main device's own. (A device
    // gives its expired codes back by itself at its next sync.)
    final own = await _role() == 'S'
        ? ''
        : ' AND reserved_device_id = ${SyncSchema.deviceSql}';
    return _db.transaction((txn) async {
      final changed = await txn.rawUpdate(
        'UPDATE voucher_codes SET status = ?, status_changed_at = ?, '
        'status_note = ? '
        "WHERE product_id = ? AND status = 'AVAILABLE' "
        'AND expiry_at IS NOT NULL AND expiry_at <= ?$own'
        '${batchId == null ? '' : ' AND batch_id = ?'}',
        [
          VoucherStatus.voided.db,
          _ms(at),
          reason.trim().isEmpty ? null : reason.trim(),
          productId,
          _ms(at),
          ?batchId,
        ],
      );
      if (changed == 0) return 0;
      await AuditRepository(txn).log(
        AuditAction.codeVoid,
        productId: productId,
        productName: await _productName(txn, productId),
        entityType: batchId == null ? 'product' : 'batch',
        entityId: batchId ?? productId,
        details: {'count': changed, 'expired': true, 'reason': reason.trim()},
        at: at,
      );
      return changed;
    });
  }

  /// Gives the unsold codes of a batch a new expiry (or none): the date was
  /// typed wrong, or the provider extended the cards. Logged, because it can
  /// put expired cards back on sale.
  Future<int> setBatchExpiry(int batchId, DateTime? expiryAt) async {
    await _hubOnly();
    return _db.transaction((txn) async {
      final batch = await txn.query(
        'voucher_batches',
        where: 'id = ?',
        whereArgs: [batchId],
        limit: 1,
      );
      if (batch.isEmpty) return 0;
      final productId = batch.first['product_id'] as int;
      final value = expiryAt == null ? null : _ms(expiryAt);
      await txn.update(
        'voucher_batches',
        {'expiry_at': value},
        where: 'id = ?',
        whereArgs: [batchId],
      );
      final changed = await txn.update(
        'voucher_codes',
        {'expiry_at': value},
        where: "batch_id = ? AND status = 'AVAILABLE'",
        whereArgs: [batchId],
      );
      await AuditRepository(txn).log(
        AuditAction.codeExpiryChange,
        productId: productId,
        productName: await _productName(txn, productId),
        entityType: 'batch',
        entityId: batchId,
        details: {'count': changed, 'expiry_at': value},
      );
      return changed;
    });
  }

  static Future<String?> _productName(DatabaseExecutor db, int id) async {
    final rows = await db.query(
      'products',
      columns: ['name'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['name'] as String;
  }

  /// Deletes a batch nothing was sold from, with its codes. Returns how many
  /// codes went, or null when the batch has a SOLD code — sold codes are the
  /// record of who got which card and are never deleted. (A code voided
  /// after a sale keeps its sale snapshot and blocks the delete the same
  /// way.)
  ///
  /// Throws [CodeElsewhereException] while a code of the batch is with
  /// another device (app 1.4.2): that device may be selling it.
  Future<int?> deleteUnsoldBatch(int batchId) async {
    await _hubOnly();
    final paired = await _role() != 'S';
    return _db.transaction((txn) async {
      final batch = await txn.query(
        'voucher_batches',
        where: 'id = ?',
        whereArgs: [batchId],
        limit: 1,
      );
      if (batch.isEmpty) return 0;
      if (paired) {
        final elsewhere = await txn.rawQuery(
          'SELECT 1 FROM voucher_codes WHERE batch_id = ? '
          "AND status = 'AVAILABLE' "
          'AND reserved_device_id IS NOT ${SyncSchema.deviceSql} LIMIT 1',
          [batchId],
        );
        if (elsewhere.isNotEmpty) throw const CodeElsewhereException();
      }
      final sold = Sqflite.firstIntValue(await txn.rawQuery(
        'SELECT COUNT(*) FROM voucher_codes '
        "WHERE batch_id = ? AND (status = 'SOLD' OR sold_at IS NOT NULL)",
        [batchId],
      ));
      if ((sold ?? 0) > 0) return null;
      final productId = batch.first['product_id'] as int;
      final deleted = await txn.delete(
        'voucher_codes',
        where: 'batch_id = ?',
        whereArgs: [batchId],
      );
      await txn.delete('voucher_batches', where: 'id = ?', whereArgs: [batchId]);
      await AuditRepository(txn).log(
        AuditAction.batchDelete,
        productId: productId,
        productName: await _productName(txn, productId),
        entityType: 'batch',
        entityId: batchId,
        details: {'count': deleted},
      );
      return deleted;
    });
  }

  // ---- Export -----------------------------------------------------------

  /// The unsold codes of [productId] (or of one batch) IN THE CLEAR, as the
  /// lines of a text file: `serial,code` when a card has a serial, the code
  /// alone otherwise — the same shapes the import reads. Logged with the
  /// count. Codes this device cannot decrypt are left out and counted in
  /// [CodeExport.unreadable].
  Future<CodeExport> exportAvailable({
    required int productId,
    int? batchId,
  }) async {
    final rows = await _db.rawQuery(
      'SELECT ${CodeLeases.cipherSql} AS code_cipher, c.serial '
      'FROM voucher_codes c '
      "WHERE c.product_id = ? AND c.status = 'AVAILABLE'"
      '${batchId == null ? '' : ' AND c.batch_id = ?'} '
      'ORDER BY c.batch_id, c.id',
      [productId, ?batchId],
    );
    final lines = <String>[];
    var unreadable = 0;
    for (final row in rows) {
      final plain = await _plain(row['code_cipher']);
      if (plain == null) {
        unreadable++;
        continue;
      }
      final serial = row['serial'] as String?;
      lines.add(serial == null || serial.isEmpty ? plain : '$serial,$plain');
    }
    await AuditRepository(_db).log(
      AuditAction.codeExport,
      productId: productId,
      productName: await _productName(_db, productId),
      entityType: batchId == null ? 'product' : 'batch',
      entityId: batchId ?? productId,
      details: {'count': lines.length},
    );
    return CodeExport(lines: lines, unreadable: unreadable);
  }

  /// Notes that an invoice carrying codes was printed or shared again.
  Future<void> logReprint({
    required int invoiceNo,
    required int codeCount,
    required String output,
    String? productName,
    int? productId,
  }) =>
      AuditRepository(_db).log(
        AuditAction.invoiceReprint,
        productId: productId,
        productName: productName,
        entityType: 'invoice',
        details: {'invoice_no': invoiceNo, 'count': codeCount, 'output': output},
      );
}

/// The card code is with another device of the shop (it was handed to it
/// to sell, or was with it when it was removed): it is not voided or
/// deleted here until that device has given it back, or the owner has
/// released it (app 1.4.2).
class CodeElsewhereException implements Exception {
  const CodeElsewhereException();

  @override
  String toString() => 'CodeElsewhereException';
}

/// The result of [VoucherRepository.exportAvailable]. Deliberately without a
/// `toString`: the lines are codes.
class CodeExport {
  const CodeExport({required this.lines, required this.unreadable});

  final List<String> lines;
  final int unreadable;
}
