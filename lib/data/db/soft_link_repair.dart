import 'dart:convert';

import 'package:sqflite/sqflite.dart';

/// LINKS THAT POINT AT THE WRONG ROW (app 1.4.1) — the repair of what
/// databases written before schema 14 can hold.
///
/// `SyncSchema.softLinks` are the links the schema never declared, into a
/// table whose ids SQLite hands out again (a plain `INTEGER PRIMARY KEY`:
/// delete the newest batch of cards, and the next batch gets its number).
/// Since schema 14 the database clears such a link when its row goes. A
/// database from before could hold a link whose row went long ago — and
/// then either nothing has its id (the link points at NO row; schema 14
/// cleared those from its first day) or a LATER row took it (the link
/// points at the WRONG row: the audit line of a batch loaded by mistake and
/// deleted now names the batch that was loaded after it).
///
/// THE RULE: A LINK STAYS ONLY WHEN IT IS PROVEN RIGHT. The row must be
/// there, and then, by what the link points at:
///
/// - A BATCH OF CARDS (`audit_log.entity_id` of a 'batch' line). Deleting a
///   batch has always written its own line (`BATCH_DELETE`, in the same
///   transaction, since the first version that could delete one), and the
///   audit log is never deleted from, so its ids are the order things
///   happened in. A line names the batch that is there today exactly when
///   no delete of that number was logged AFTER the line. The line of a
///   delete itself names no row at all (schema 14 stores it without the
///   link). No clock is asked.
///
/// - A PRODUCT (`audit_log.product_id`, and `entity_id` of a 'product'
///   line). Deleting a product writes no line, so one of these proves it:
///   - the product was made no later than the line was written
///     (`created_at`): a row that took an old id was made after the old row
///     was deleted, and so after every line about the old row;
///   - or the line is about a card code that is there and belongs to the
///     product (a code's id never comes back, a code never changes its
///     product, and a product that has codes cannot be deleted);
///   - or a batch of cards of the product was loaded at or before the line
///     and has not been deleted since (a product that has a batch cannot be
///     deleted) — the same reading of the log as for a batch.
///   The last two ask no clock: a product made while the phone's clock was
///   ahead keeps the links of everything written about its cards. Where
///   only the clock can speak (a special price for a product that never
///   had cards) and it speaks against the link, the link is cleared — it
///   cannot be proven; the line keeps the name it stored.
///
/// - A CUSTOMER (`audit_log.entity_id` of a 'customer' line,
///   `voucher_codes.sold_customer_id`). Customers are never deleted, by no
///   version of the app: no customer's id was ever given twice, so a
///   customer that is there IS the one that was meant.
///
/// Every link that is not proven is cleared (NULL), and what was cleared is
/// counted — by where it pointed ([LinkRepairResult.byKind]) and by why
/// ([LinkRepairResult.gone] / [LinkRepairResult.wrong]) — for ONE line in
/// the audit log (`AuditAction.linkRepair`).
///
/// Run by `MigrationV14` on a database that comes from version 13, and once
/// by `Schema14Followup` on a database that app 1.4.0 had already brought
/// to 14. Running it again finds nothing.
abstract final class SoftLinkRepair {
  /// `AuditAction.linkRepair.db`, for the migration (which writes its line
  /// without the model, like version 7 did).
  static const String auditAction = 'LINK_REPAIR';

  /// "A delete of the batch the audit line [line] names was logged after
  /// that line."
  static String _deletedSince(String line) =>
      '(EXISTS (SELECT 1 FROM audit_log d '
      "WHERE d.action = 'BATCH_DELETE' AND d.entity_type = 'batch' "
      'AND d.entity_id = $line.entity_id AND d.id > $line.id))';

  /// "A batch of cards of the product `p` was loaded at or before the audit
  /// line `t` and has not been deleted since."
  static final String _hadCards =
      '(EXISTS (SELECT 1 FROM audit_log i '
      'JOIN voucher_batches b ON b.id = i.entity_id '
      "WHERE i.action = 'CODE_IMPORT' AND i.entity_type = 'batch' "
      'AND i.id <= t.id AND b.product_id = p.id '
      'AND NOT ${_deletedSince('i')}))';

  static const String _madeBefore = 'p.created_at <= t.created_at';

  /// The links of `SyncSchema.softLinks` as schema 14 knew them, each with
  /// its proof. (A copy on purpose: a link a later version adds is kept
  /// honest by the triggers from its first row and has no old rows to
  /// repair. test/data/soft_link_repair_test.dart says so when the two
  /// lists drift apart.)
  static final List<SoftLinkProof> proofs = [
    SoftLinkProof(
      kind: 'product',
      table: 'audit_log',
      column: 'product_id',
      parent: 'products',
      proof: '$_madeBefore '
          "OR (t.entity_type = 'code' AND EXISTS (SELECT 1 FROM voucher_codes c "
          'WHERE c.id = t.entity_id AND c.product_id = p.id)) '
          'OR $_hadCards',
    ),
    SoftLinkProof(
      kind: 'product',
      table: 'audit_log',
      column: 'entity_id',
      parent: 'products',
      whenColumn: 'entity_type',
      whenValue: 'product',
      proof: '$_madeBefore OR $_hadCards',
    ),
    const SoftLinkProof(
      kind: 'customer',
      table: 'audit_log',
      column: 'entity_id',
      parent: 'customers',
      whenColumn: 'entity_type',
      whenValue: 'customer',
    ),
    SoftLinkProof(
      kind: 'batch',
      table: 'audit_log',
      column: 'entity_id',
      parent: 'voucher_batches',
      whenColumn: 'entity_type',
      whenValue: 'batch',
      proof: "t.action IS NOT 'BATCH_DELETE' AND NOT ${_deletedSince('t')}",
    ),
    const SoftLinkProof(
      kind: 'customer',
      table: 'voucher_codes',
      column: 'sold_customer_id',
      parent: 'customers',
    ),
  ];

  /// Clears every link of [proofs] that is not proven right and says what
  /// it cleared. Plain SQL (SQLite 3.9); the caller's transaction.
  static Future<LinkRepairResult> run(DatabaseExecutor db) async {
    // Every proof is asked BEFORE anything is cleared: the proof of a
    // product reads the batch links of other lines, and those must still
    // be what they were.
    final unproven = <SoftLinkProof, List<int>>{};
    final dangling = <SoftLinkProof, int>{};
    for (final proof in proofs) {
      dangling[proof] = _count(await db.rawQuery(
        'SELECT COUNT(*) FROM "${proof.table}" t WHERE ${proof._isLink} '
        'AND NOT ${proof._there(proven: false)}',
      ));
      unproven[proof] = [
        for (final row in await db.rawQuery(
          'SELECT t.rowid AS id FROM "${proof.table}" t '
          'WHERE ${proof._isLink} AND NOT ${proof._there(proven: true)}',
        ))
          row['id']! as int,
      ];
    }
    // Since schema 16 the activity log refuses every edit
    // (`MigrationV16.guards`), a link that names another row among them.
    // This repair is the one thing that takes such a link away: the guard
    // steps aside for it, inside the caller's transaction.
    final guard = (await db.rawQuery(
      "SELECT sql FROM sqlite_master WHERE type = 'trigger' "
      "AND name = 'trg_audit_frozen'",
    ))
        .firstOrNull;
    if (guard != null) await db.execute('DROP TRIGGER trg_audit_frozen');
    final byKind = <String, int>{};
    var gone = 0;
    var wrong = 0;
    for (final MapEntry(key: proof, value: ids) in unproven.entries) {
      if (ids.isEmpty) continue;
      for (var from = 0; from < ids.length; from += _chunk) {
        final part = ids.sublist(
          from,
          from + _chunk > ids.length ? ids.length : from + _chunk,
        );
        await db.rawUpdate(
          'UPDATE "${proof.table}" SET "${proof.column}" = NULL '
          'WHERE rowid IN (${List.filled(part.length, '?').join(', ')})',
          part,
        );
      }
      byKind[proof.kind] = (byKind[proof.kind] ?? 0) + ids.length;
      gone += dangling[proof]!;
      wrong += ids.length - dangling[proof]!;
    }
    if (guard != null) await db.execute(guard['sql']! as String);
    return LinkRepairResult(byKind: byKind, gone: gone, wrong: wrong);
  }

  /// Rows per UPDATE: under SQLite's limit of 999 bound values.
  static const int _chunk = 500;

  static int _count(List<Map<String, Object?>> rows) =>
      (rows.first.values.first as int?) ?? 0;
}

/// One kind of link and what proves it (see [SoftLinkRepair]).
class SoftLinkProof {
  const SoftLinkProof({
    required this.kind,
    required this.table,
    required this.column,
    required this.parent,
    this.whenColumn,
    this.whenValue,
    this.proof,
  });

  /// What the link points at, as the audit line counts it: 'product',
  /// 'batch', 'customer'.
  final String kind;

  final String table;
  final String column;
  final String parent;

  /// The link is one only in the rows whose [whenColumn] is [whenValue].
  final String? whenColumn;
  final String? whenValue;

  /// What must hold BESIDE the row being there — SQL over `t` (the link's
  /// own row) and `p` (the row it points at); null where the parent's ids
  /// never come back and being there is the proof.
  final String? proof;

  String get _isLink => 't."$column" IS NOT NULL'
      '${whenColumn == null ? '' : " AND t.\"$whenColumn\" = '$whenValue'"}';

  /// "The row is there" — and, with [proven], "it is the one that was
  /// meant".
  String _there({required bool proven}) =>
      '(EXISTS (SELECT 1 FROM "$parent" p WHERE p.id = t."$column"'
      '${proven && proof != null ? ' AND ($proof)' : ''}))';
}

/// What a [SoftLinkRepair.run] cleared.
class LinkRepairResult {
  const LinkRepairResult({
    required this.byKind,
    required this.gone,
    required this.wrong,
  });

  /// Cleared links by what they pointed at: 'product', 'batch', 'customer'.
  final Map<String, int> byKind;

  /// Of them: links whose row was gone, and links whose row was there but
  /// could not be proven to be the one that was meant.
  final int gone;
  final int wrong;

  int get total => gone + wrong;

  /// The facts of the audit line: `links` (all of them, what the log
  /// shows), then how many of each kind and of each reason.
  Map<String, Object?> get details => {
        'links': total,
        for (final MapEntry(:key, :value) in byKind.entries) key: value,
        if (gone > 0) 'gone': gone,
        if (wrong > 0) 'wrong': wrong,
      };

  String get detailsJson => jsonEncode(details);
}
