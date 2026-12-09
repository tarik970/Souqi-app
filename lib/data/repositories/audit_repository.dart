import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../core/utils/shop_clock.dart';
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import '../sync/hand_in.dart';
import 'document_prefix_repository.dart';

/// The log of sensitive actions: revealing a code, reprinting an invoice
/// that carries codes, voiding, returning to stock, loading and exporting.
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

  /// Returns the id of the line.
  Future<int> log(
    AuditAction action, {
    int? productId,
    String? productName,
    String? entityType,
    int? entityId,
    Map<String, Object?> details = const {},
    DateTime? at,
  }) async {
    final clean = <String, Object?>{
      for (final entry in details.entries)
        if (entry.value != null) entry.key: entry.value,
    };
    try {
      return await _db.insert('audit_log', {
        'created_at': (at ?? ShopClock.now()).toUtc().millisecondsSinceEpoch,
        'action': action.db,
        'entity_type': entityType,
        'entity_id': entityId,
        'details': clean.isEmpty ? null : jsonEncode(clean),
        'product_id': productId,
        'product_name': productName,
      });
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
      'SELECT a.id, a.created_at, a.action, a.details, a.product_id, '
      'a.product_name, a.created_by_user_id AS user_id, u.name AS user_name '
      'FROM audit_log a LEFT JOIN users u ON u.id = a.created_by_user_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}'
      'ORDER BY a.id DESC LIMIT ?',
      [...args, limit],
    );
    return _withPrefixes(rows.map(_entry).toList());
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
          'SELECT a.id, a.created_at, a.action, a.details, a.product_id, '
          'a.product_name, a.created_by_user_id AS user_id, '
          'u.name AS user_name '
          'FROM audit_log a LEFT JOIN users u ON u.id = a.created_by_user_id '
          'WHERE a.id IN (${List.filled(part.length, '?').join(', ')}) '
          'ORDER BY a.id',
          part,
        ),
      );
    }
    return _withPrefixes(rows.map(_entry).toList());
  }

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
    var details = const <String, Object?>{};
    final raw = row['details'] as String?;
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          details = {
            for (final entry in decoded.entries) '${entry.key}': entry.value,
          };
        }
      } on FormatException {
        // A line written by hand or by an older build: list it without
        // details rather than not at all.
      }
    }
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
    );
  }
}
