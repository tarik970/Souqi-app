import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../core/utils/shop_clock.dart';
import '../../domain/models/voucher.dart';
import '../../core/constants/settings_keys.dart';
import '../db/migrations/migration_v16.dart';
import '../db/sync_schema.dart';
import '../sync/hand_in.dart';
import 'activity_index.dart';
import 'document_prefix_repository.dart';

/// THE ACTIVITY LOG OF THE SHOP (until app 2.0.3 the log of sensitive actions
/// only): everything that is done, by whom, on which device, when, and what
/// changed. Read by `ActivityRepository`.
///
/// NOBODY EDITS OR DELETES A LINE — the database refuses it (`MigrationV16`).
///
/// Written through whatever executor the action itself runs on, so a logged
/// action and its log line land in the same transaction — a void that was
/// rolled back leaves no line saying it happened, and one that went through
/// cannot lose its line.
///
/// The details are a small JSON map of facts (a count, an invoice number,
/// the reason typed). A code never goes in here, in any form but the last
/// characters the screens already show.
class AuditRepository {
  AuditRepository(this._db);

  final DatabaseExecutor _db;

  /// Rows the screen loads at once.
  static const int pageSize = 200;

  /// Told of every line this device writes, the moment it is written — still
  /// inside the transaction of its action, so only to look LATER (app 2.0.5,
  /// `AlertNotifier`).
  static void Function()? onLine;

  /// Returns the id of the line.
  ///
  /// A line ABOUT a product or a customer ([entityType]) belongs to them
  /// without being told; anything else names them ([productId],
  /// [customerId]), so that "everything about Ahmad" finds it.
  /// [amountMinor]: its amount in the base currency, where [details] do not
  /// say it (`ActivityIndex.amount`).
  Future<int> log(
    AuditAction action, {
    int? productId,
    String? productName,
    int? customerId,
    int? amountMinor,
    String? entityType,
    int? entityId,
    Map<String, Object?> details = const {},
    DateTime? at,
  }) async {
    final clean = <String, Object?>{
      for (final entry in details.entries)
        if (entry.value != null) entry.key: entry.value,
    };
    if (entityType == 'product') productId ??= entityId;
    if (entityType == 'customer') customerId ??= entityId;
    if (productId != null && productName == null) {
      productName = await _nameOf('products', productId);
    }
    if (customerId == null && entityId != null) {
      customerId = await _customerOf(entityType, entityId);
    }
    // (Only an amount "in some currency" asks for the shop's own.)
    final base = clean.containsKey('currency') ? await _baseCurrency() : null;
    try {
      onLine?.call();
      return await _db.rawInsert(
        'INSERT INTO audit_log (created_at, action, entity_type, entity_id, '
        'details, product_id, product_name, customer_id, amount_minor, search) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, '
        '(SELECT id FROM customers WHERE id = ?), ?, ?)',
        [
          (at ?? ShopClock.now()).toUtc().millisecondsSinceEpoch,
          action.db,
          entityType,
          entityId,
          if (clean.isEmpty) null else jsonEncode(clean),
          productId,
          productName,
          customerId,
          amountMinor ?? ActivityIndex.amount(clean, baseCurrency: base),
          ActivityIndex.searchText(clean, product: productName),
        ],
      );
    } on DatabaseException catch (error) {
      // A DEVICE THAT WAS REMOVED FROM ITS SHOP (app 1.4.3) writes nothing
      // for the shop any more — its database refuses, this table too, so
      // that nothing can enter its log after it has handed in. What it
      // still does is read, print and make a backup: those must not fail
      // for want of a line nobody will ever collect. (Every other refusal
      // is an error, as before.)
      if ('$error'.contains(SyncSchema.hubOnlyError) &&
          await RemovedDevice.isRemoved(_db)) {
        return 0;
      }
      rethrow;
    }
  }

  /// Whose account, whose invoice, whose return a line is about.
  Future<int?> _customerOf(String? entityType, int id) async {
    final sql = switch (entityType) {
      'debt_entry' => 'SELECT customer_id FROM debt_transactions WHERE id = ?',
      'invoice' => 'SELECT customer_id FROM invoices WHERE id = ?',
      'return' => 'SELECT i.customer_id FROM invoice_returns r '
          'JOIN invoices i ON i.id = r.invoice_id WHERE r.id = ?',
      _ => null,
    };
    if (sql == null) return null;
    final rows = await _db.rawQuery(sql, [id]);
    return rows.isEmpty ? null : rows.first['customer_id'] as int?;
  }

  Future<String?> _nameOf(String table, int id) async {
    final rows = await _db.query(
      table,
      columns: ['name'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['name'] as String?;
  }

  Future<String?> _baseCurrency() async {
    final rows = await _db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [SettingsKeys.baseCurrencyCode],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  /// The columns every reader of the log needs, of `audit_log a`.
  static const String columns = 'a.id, a.created_at, a.action, a.details, '
      'a.product_id, a.product_name, a.entity_type, a.entity_id, '
      'a.customer_id, a.amount_minor, a.device_id, '
      'a.created_by_user_id AS user_id, u.name AS user_name';

  /// Newest first. [from] inclusive, [to] exclusive; [beforeId] continues a
  /// list below the last row already shown. [userId]: only what that user
  /// did (app 1.3.0).
  ///
  /// Each line comes with the name of the user who wrote it — the database
  /// stamped who was signed in (`created_by_user_id`, see `SyncSchema`);
  /// nobody in a shop without users.
  Future<List<AuditEntry>> list({
    DateTime? from,
    DateTime? to,
    int? beforeId,
    int? userId,
    int limit = pageSize,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    if (from != null) {
      where.add('a.created_at >= ?');
      args.add(from.toUtc().millisecondsSinceEpoch);
    }
    if (to != null) {
      where.add('a.created_at < ?');
      args.add(to.toUtc().millisecondsSinceEpoch);
    }
    if (beforeId != null) {
      where.add('a.id < ?');
      args.add(beforeId);
    }
    if (userId != null) {
      where.add('a.created_by_user_id = ?');
      args.add(userId);
    }
    final rows = await _db.rawQuery(
      'SELECT $columns '
      'FROM audit_log a LEFT JOIN users u ON u.id = a.created_by_user_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}'
      'ORDER BY a.id DESC LIMIT ?',
      [...args, limit],
    );
    return entriesOf(rows);
  }

  /// The lines with these ids, oldest first (the owner's review list reads
  /// the lines it is about).
  Future<List<AuditEntry>> byIds(List<int> ids) async {
    if (ids.isEmpty) return const [];
    final rows = <Map<String, Object?>>[];
    for (var i = 0; i < ids.length; i += 400) {
      final part = ids.sublist(i, i + 400 > ids.length ? ids.length : i + 400);
      rows.addAll(
        await _db.rawQuery(
          'SELECT $columns '
          'FROM audit_log a LEFT JOIN users u ON u.id = a.created_by_user_id '
          'WHERE a.id IN (${List.filled(part.length, '?').join(', ')}) '
          'ORDER BY a.id',
          part,
        ),
      );
    }
    return entriesOf(rows);
  }

  /// Rows of [columns] as entries, with the prefixes of their documents.
  Future<List<AuditEntry>> entriesOf(List<Map<String, Object?>> rows) =>
      _withPrefixes(rows.map(_entry).toList());

  /// The same lines, each with the prefixes of the documents it names
  /// (`AuditEntry.documentPrefixes`): the log keeps a document's stored
  /// number, a person reads "B-17". One lookup per kind of document for
  /// the whole page.
  Future<List<AuditEntry>> _withPrefixes(List<AuditEntry> entries) async {
    final numbers = {
      for (final kind in DocumentKind.values)
        kind: {
          for (final entry in entries)
            if (entry.details[kind.auditKey] case final int number) number,
        },
    };
    if (numbers.values.every((set) => set.isEmpty)) return entries;
    final prefixes = await DocumentPrefixRepository(_db).resolve(
      invoices: numbers[DocumentKind.invoice]!,
      returns: numbers[DocumentKind.saleReturn]!,
      receipts: numbers[DocumentKind.receipt]!,
      shifts: numbers[DocumentKind.shift]!,
    );
    return [
      for (final entry in entries)
        entry.withDocumentPrefixes({
          for (final kind in DocumentKind.values)
            if (entry.details[kind.auditKey] case final int number)
              if (prefixes.of(kind, number) case final String prefix)
                kind.auditKey: prefix,
        }),
    ];
  }

  static AuditEntry _entry(Map<String, Object?> row) {
    // (A line written by hand or by an older build is listed without details
    // rather than not at all.)
    final details = MigrationV16.detailsOf(row['details']);
    return AuditEntry(
      id: row['id'] as int,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row['created_at'] as int,
        isUtc: true,
      ),
      action: row['action'] as String,
      productId: row['product_id'] as int?,
      productName: row['product_name'] as String?,
      details: details,
      userId: row['user_id'] as int?,
      userName: row['user_name'] as String?,
      entityType: row['entity_type'] as String?,
      entityId: row['entity_id'] as int?,
      customerId: row['customer_id'] as int?,
      amountMinor: row['amount_minor'] as int?,
      deviceNo: int.tryParse('${row['device_id'] ?? 0}') ?? 0,
    );
  }
}
