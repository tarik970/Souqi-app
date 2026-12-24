import 'dart:math';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../domain/models/voucher.dart' show AuditAction;
import '../db/sync_schema.dart';
import '../sync/correction_claims.dart';
import '../sync/field_copy.dart';
import '../sync/hand_in.dart';
import '../sync/product_revival.dart';
import '../sync/sync_store.dart';
import 'audit_repository.dart';
import 'document_prefix_repository.dart';
import 'stock_levels.dart';

/// What a device is in its shop (`local_state.role`).
enum DeviceRole {
  /// A shop of one device — every shop until it pairs a second one. No
  /// socket is opened, nothing is different from before 1.4.0.
  standalone('S'),

  /// The device that orders and stores the shop's truth.
  hub('H'),

  /// Every other device of the shop.
  client('C');

  const DeviceRole(this.db);

  /// How it is stored.
  final String db;

  static DeviceRole parse(Object? stored) => switch (stored) {
        'H' => DeviceRole.hub,
        'C' => DeviceRole.client,
        _ => DeviceRole.standalone,
      };

  /// Part of a shop with several devices.
  bool get isPaired => this != DeviceRole.standalone;
}

/// This device, as `local_state` holds it.
class DeviceIdentity {
  const DeviceIdentity({
    required this.deviceId,
    this.deviceName = '',
    this.numberPrefix = '',
    this.createdAt,
    this.deviceNo = 0,
    this.role = DeviceRole.standalone,
    this.shopId,
    this.epoch = 0,
    this.field = false,
  });

  /// A UUID made once, when the database first reached version 13 (or was
  /// created): the id of this INSTALL. Never shown as anything but its
  /// first characters. (Rows do not carry it — they carry [deviceNo].)
  final String deviceId;

  /// What the owner calls this device ("Counter 1"); '' = not named.
  final String deviceName;

  /// The "Device prefix" of invoice, return and receipt numbers; '' = none:
  /// numbers look as they always did.
  final String numberPrefix;
  final DateTime? createdAt;

  /// The device's number in its shop: 0 for the first device (every shop
  /// that never paired), then 1, 2, … given by the Hub. It is what a row's
  /// `device_id` holds and what makes this device's document numbers its
  /// own (`deviceNumberSpan`).
  final int deviceNo;
  final DeviceRole role;

  /// The shop's id (16 bytes), made when a device first became its Hub;
  /// null in a shop of one device.
  final Uint8List? shopId;

  /// Which Hub is the Hub: goes up when the Hub changes.
  final int epoch;

  /// A distributor's phone (app 2.0.7, `FieldCopy`): it holds no costs, no
  /// suppliers, and of the stock only its own place.
  final bool field;

  /// The short form of [deviceId] for a screen.
  String get shortId =>
      deviceId.length <= 8 ? deviceId : deviceId.substring(0, 8);
}

/// One line of the change log.
class ChangeLogEntry {
  const ChangeLogEntry({
    required this.seq,
    required this.table,
    required this.rowUuid,
    required this.op,
    required this.at,
    this.deviceNo,
    this.cols,
  });

  final int seq;

  /// The table's name ('' for a table number this version does not know).
  final String table;

  /// The row's id as text (`SyncSchema.uuidText`).
  final String rowUuid;

  /// 'I', 'U' or 'D'.
  final String op;
  final DateTime at;

  /// The device that made the change.
  final int? deviceNo;

  /// For an update: the mask of the columns that changed
  /// (`SyncSchema.mergeColumns`); null = not known, treat as all of them.
  final int? cols;
}

/// What a client has not sent to the Hub yet.
class PendingUploads {
  const PendingUploads({required this.records, required this.lines});

  static const PendingUploads none = PendingUploads(records: 0, lines: 0);

  /// Sales, returns, payments, expenses, shifts, products, customers… — a
  /// sale counts once, with its lines.
  final int records;

  /// Every row that waits, parts and audit lines included.
  final int lines;

  /// Everything this device made is on the Hub.
  bool get isEmpty => lines == 0;

  /// What a screen shows as "N waiting": the records — and 1 when only
  /// parts or audit lines wait (something does).
  int get shown => records > 0 ? records : (lines > 0 ? 1 : 0);
}

/// A number prefix that cannot be used.
class InvalidNumberPrefixException implements Exception {
  const InvalidNumberPrefixException(this.prefix);

  final String prefix;

  @override
  String toString() => 'InvalidNumberPrefixException($prefix)';
}

/// THIS DEVICE and the CHANGE LOG. See `SyncSchema` for the columns and the
/// triggers that fill them, and lib/data/sync/ for what reads the log.
/// The prefix is used — now or on papers already made — by another device
/// of the shop.
class PrefixTakenException implements Exception {
  const PrefixTakenException(this.prefix);

  final String prefix;

  @override
  String toString() => 'PrefixTakenException($prefix)';
}

/// A client changes its number prefix only by asking the main device,
/// which it can only while connected.
class PrefixNeedsHubException implements Exception {
  const PrefixNeedsHubException();

  @override
  String toString() => 'PrefixNeedsHubException';
}

class SyncRepository {
  SyncRepository(this._db);

  final DatabaseExecutor _db;

  /// A number prefix is 1 to 4 Latin letters or digits ("B", "K2").
  static const int maxPrefixLength = 4;

  /// The counter that remembers how far the change log was cut.
  static const String floorCounter = 'change_log_floor';

  /// A STANDALONE device drops lines older than this…
  ///
  /// SMALL ON PURPOSE: nobody reads the log of a shop of one device, and it
  /// is paid for in megabytes on the phone. A device that later joins a
  /// shop takes a full copy; one that becomes a Hub hands out full copies.
  static const Duration keepFor = Duration(days: 30);

  /// …and so is everything beyond this many lines, oldest first, with the
  /// tombstones older than the oldest line that stays.
  static const int maxLines = 20000;

  /// A HUB keeps a line until every device of the shop has pulled past it —
  /// but not longer than this, nor more lines than [hubMaxLines] (about
  /// 9 MB). A device that is further behind takes a full copy again.
  static const Duration hubKeepFor = Duration(days: 90);
  static const int hubMaxLines = 250000;

  /// The counter that remembers how many lines the log had after it was
  /// last compacted ([compactIfDue]). A counter, not a setting: it is this
  /// device's own business and no change of the shop's data.
  static const String compactedCounter = 'change_log_compacted';

  /// [compactIfDue] goes to work once this many lines came on top.
  static const int compactEvery = 2000;

  /// The prefix as it is stored: trimmed, upper case. Throws
  /// [InvalidNumberPrefixException] for anything but '' or 1–4 letters and
  /// digits.
  static String normalizePrefix(String input) {
    final prefix = input.trim().toUpperCase();
    if (prefix.isEmpty) return '';
    if (prefix.length > maxPrefixLength ||
        !RegExp(r'^[A-Z0-9]+$').hasMatch(prefix)) {
      throw InvalidNumberPrefixException(input);
    }
    return prefix;
  }

  /// A document number as it is shown: "123", or "B-123" with a prefix.
  static String displayNumber(String number, String? prefix) =>
      prefix == null || prefix.isEmpty ? number : '$prefix-$number';

  /// A new install id: a random version-4 UUID as text.
  static String newInstallId([Random? random]) {
    final source = random ?? Random.secure();
    final b = List<int>.generate(16, (_) => source.nextInt(256));
    b[6] = (b[6] & 0x0F) | 0x40;
    b[8] = (b[8] & 0x3F) | 0x80;
    String hex(int from, int to) => [
          for (var i = from; i < to; i++) b[i].toRadixString(16).padLeft(2, '0'),
        ].join();
    return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-'
        '${hex(10, 16)}';
  }

  /// Whether [text] is shaped like an install id.
  static bool isInstallId(String? text) =>
      text != null &&
      RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-'
              r'[0-9a-f]{12}$')
          .hasMatch(text);

  // ---- This device -------------------------------------------------------

  /// Null in a file that is not a device's live database (a snapshot, an
  /// archive file).
  Future<DeviceIdentity?> identity() async {
    final rows = await _db.query('local_state', where: 'id = 1', limit: 1);
    if (rows.isEmpty) return null;
    final row = rows.first;
    return DeviceIdentity(
      deviceId: row['device_id']! as String,
      deviceName: (row['device_name'] as String?) ?? '',
      numberPrefix: (row['number_prefix'] as String?) ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row['created_at']! as int,
        isUtc: true,
      ),
      deviceNo: (row['device_no'] as int?) ?? 0,
      role: DeviceRole.parse(row['role']),
      shopId: row['shop_id'] as Uint8List?,
      epoch: (row['epoch'] as int?) ?? 0,
      field: row['field_copy'] == 1,
    );
  }

  /// What this device is in its shop; standalone for a file that is no
  /// device's live database.
  /// How far this device's clock is from the shop's (the Hub's), as the
  /// last sync measured it: what `ShopClock` adds to every business stamp.
  /// 0 on a device on its own and on the Hub.
  Future<int> clockOffsetMs() async {
    final rows = await _db.query(
      'local_state',
      columns: ['clock_offset_ms'],
      limit: 1,
    );
    return rows.isEmpty ? 0 : (rows.first['clock_offset_ms'] as int?) ?? 0;
  }

  Future<DeviceRole> role() async {
    final rows = await _db.query(
      'local_state',
      columns: ['role'],
      where: 'id = 1',
      limit: 1,
    );
    return rows.isEmpty
        ? DeviceRole.standalone
        : DeviceRole.parse(rows.first['role']);
  }

  /// This device's identity; made now when the file has none (a database
  /// that was never a device's own). Rows written while it had none get
  /// their uuid here.
  Future<DeviceIdentity> ensureIdentity() async {
    final existing = await identity();
    if (existing != null) return existing;
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _db.insert('local_state', {
      'id': 1,
      'device_id': newInstallId(),
      'paused': 1,
      'created_at': now,
    });
    for (final table in SyncSchema.tables) {
      await SyncSchema.fill(_db, table, deviceNo: 0, at: now);
    }
    await _db.update('local_state', {'paused': 0}, where: 'id = 1');
    return (await identity())!;
  }

  /// Names this device ('' = no name). The audit log says what it was and
  /// what it is now, in the same transaction; a name that does not change
  /// writes nothing.
  Future<void> setDeviceName(String name) => _setIdentity(
        column: 'device_name',
        value: name.trim(),
      );

  /// Sets the "Device prefix". Numbers already given keep the prefix (or
  /// none) they were given with. Audited like [setDeviceName].
  ///
  /// IN A SHOP WITH SEVERAL DEVICES THE PREFIX IS THE MAIN DEVICE'S TO GIVE
  /// (app 1.4.2): "B-17" must be one paper, so two devices never number
  /// with the same prefix — also not two that cannot see each other.
  /// - On the MAIN DEVICE: throws [PrefixTakenException] for a prefix
  ///   another device of the shop uses or used.
  /// - On a CLIENT: throws [PrefixNeedsHubException] unless [granted] —
  ///   the main device has just said yes to exactly this prefix, or told
  ///   this device which one it has (`ClientSession`). The app asks the
  ///   main device first (`ClientRuntime.changePrefix`), which it can only
  ///   while connected.
  Future<void> setNumberPrefix(String prefix, {bool granted = false}) async {
    final value = normalizePrefix(prefix);
    final identity = await this.identity();
    if (identity != null && identity.numberPrefix != value) {
      if (identity.role == DeviceRole.client && !granted) {
        throw const PrefixNeedsHubException();
      }
      if (identity.role == DeviceRole.hub &&
          await prefixUsedByOthers(value, identity.deviceNo)) {
        throw PrefixTakenException(value);
      }
    }
    await _setIdentity(column: 'number_prefix', value: value);
  }

  /// Whether a device of the shop OTHER than [deviceNo] numbers its papers
  /// with [prefix] now (the shop's list of devices, removed ones included)
  /// or ever did (a paper stamped with it from another device's block of
  /// numbers). '' is no prefix and is nobody's. Asked when a prefix
  /// changes — rare enough for a walk through the papers.
  Future<bool> prefixUsedByOthers(String prefix, int deviceNo) async {
    if (prefix.isEmpty) return false;
    // A NEW PHONE THAT REPLACED A DEVICE (app 1.4.3, `repl:<new>` = the old
    // number) shares that device's prefix: its numbers go on above the old
    // device's.
    final replaced = await SyncStore(_db).read('repl:$deviceNo');
    final shared = <int>[deviceNo, if (replaced is int) replaced];
    final listed = await _db.rawQuery(
      'SELECT 1 FROM devices WHERE device_no NOT IN '
      '(${List.filled(shared.length, '?').join(', ')}) '
      "AND UPPER(COALESCE(prefix, '')) = ? LIMIT 1",
      [...shared, prefix],
    );
    if (listed.isNotEmpty) return true;
    const span = SyncSchema.numberSpan;
    for (final kind in DocumentKind.values) {
      final outside = [
        for (final no in shared)
          '(${kind.column} < ${no * span} OR ${kind.column} >= ${(no + 1) * span})',
      ].join(' AND ');
      final stamped = await _db.rawQuery(
        'SELECT 1 FROM ${kind.table} WHERE series_prefix = ? '
        'AND ${kind.column} IS NOT NULL AND $outside LIMIT 1',
        [prefix],
      );
      if (stamped.isNotEmpty) return true;
    }
    return false;
  }

  /// THE PREFIXES THE OTHER DEVICES OF THE SHOP NUMBER THEIR PAPERS WITH
  /// (upper case), as this device knows them — a device that was removed
  /// included: its papers are still in the books under it. "B-17" must be
  /// one paper, so the Device page does not let two devices share a prefix.
  /// (Each device chooses on its own: two that choose the same one while
  /// they cannot see each other are not stopped.) Empty outside a shop.
  Future<Set<String>> prefixesOfOthers() async {
    final own = await identity();
    if (own == null) return const {};
    final rows = await _db.query(
      'devices',
      columns: ['prefix'],
      where: 'device_no != ?',
      whereArgs: [own.deviceNo],
    );
    return {
      for (final row in rows)
        if (((row['prefix'] as String?) ?? '').isNotEmpty)
          (row['prefix']! as String).toUpperCase(),
    };
  }

  /// One column of `local_state` and its line in the audit log
  /// (`AuditAction.deviceIdentity`: "device_name" / "number_prefix" with
  /// what it is now, and the same key + "_before" with what it was; '' =
  /// none) — both or neither.
  Future<void> _setIdentity({
    required String column,
    required String value,
  }) {
    Future<void> body(DatabaseExecutor txn) async {
      final rows = await txn.query(
        'local_state',
        columns: [column],
        where: 'id = 1',
        limit: 1,
      );
      if (rows.isEmpty) return;
      final before = (rows.first[column] as String?) ?? '';
      if (before == value) return;
      await txn.update('local_state', {column: value}, where: 'id = 1');
      // THE SHOP'S LIST OF DEVICES SAYS THE SAME (app 1.4.1). On the main
      // device the list is its own to write, and its row there is how the
      // other devices know its name and its prefix. (A client's row is
      // written by the main device, at the client's next visit.)
      if (await SyncRepository(txn).role() == DeviceRole.hub) {
        await txn.update(
          'devices',
          {column == 'device_name' ? 'name' : 'prefix': value},
          where: 'is_hub = 1',
        );
      }
      await AuditRepository(txn).log(
        AuditAction.deviceIdentity,
        entityType: 'device',
        details: {column: value, '${column}_before': before},
      );
    }

    final db = _db;
    if (db is Database) return db.transaction(body);
    return body(db);
  }

  // ---- Who is signed in --------------------------------------------------

  /// The user the triggers stamp on every row written from now on; null =
  /// nobody (a shop without users, or the sign-in screen).
  Future<void> setCurrentUser(int? userId) => _db.update(
        'local_state',
        {'user_id': userId},
        where: 'id = 1',
      );

  Future<int?> currentUserId() async {
    final rows = await _db.query(
      'local_state',
      columns: ['user_id'],
      where: 'id = 1',
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['user_id'] as int?;
  }

  // ---- Settings that stay on this device ---------------------------------

  /// Makes `local_setting_keys` say what `SettingsKeys.localKeys` says
  /// today — at every start, so a key a later version of the app keeps on
  /// the device is known to the triggers without a schema step. Writes
  /// nothing when the two already agree.
  Future<void> refreshLocalSettingKeys() async {
    final stored = {
      for (final row in await _db.query('local_setting_keys'))
        row['key']! as String,
    };
    final wanted = SettingsKeys.localKeys.toSet();
    for (final key in wanted.difference(stored)) {
      await _db.insert('local_setting_keys', {'key': key});
    }
    for (final key in stored.difference(wanted)) {
      await _db.delete(
        'local_setting_keys',
        where: 'key = ?',
        whereArgs: [key],
      );
    }
  }

  // ---- A client's rules, and what it has not sent yet ----------------------

  /// The client rules this version of the app brings: 1 = app 1.4a (a
  /// client keeps its sales to itself), 2 = app 1.4b (it sends its work to
  /// the Hub and may write more tables), 3 = app 1.4.2 (it sells the card
  /// codes it was handed: a client writes card codes too), 4 = app 2.0.0
  /// (what a client does moves stock: the new tables of schema 15), 5 = app
  /// 2.0.1 (it receives goods), 6 = app 2.0.6 (it orders them).
  static const int clientRules = 6;

  /// MAKES A CLIENT'S DATABASE FOLLOW THE RULES OF THE APP THAT IS RUNNING
  /// — at every start (`AppStart.load`), never from the background sync.
  /// Does nothing on a device that is not a client, and nothing when the
  /// database already follows them.
  ///
  /// 1. `ro_mask` becomes what this version lets a client write
  ///    (`SyncSchema.clientReadOnlyMask`): a client that was updated from
  ///    1.4.0 may record a payment the moment it starts 1.4.1 — and one
  ///    that was put back to an older build is held to that build's rules.
  /// 2. ONCE, coming from 1.4a: a sale made there and changed afterwards
  ///    had its two log lines folded into one that says "changed"
  ///    ([compact] did that then). Nothing of a 1.4a client ever reached
  ///    the Hub, so every document of its own is still only here — its
  ///    line says "made" again, which is how this version knows.
  Future<void> adoptVersion() {
    Future<void> body(DatabaseExecutor db) async {
      final rows = await db.query(
        'local_state',
        columns: ['role', 'ro_mask', 'device_no'],
        where: 'id = 1',
        limit: 1,
      );
      if (rows.isEmpty) return;
      if (DeviceRole.parse(rows.first['role']) != DeviceRole.client) return;
      // A device that was REMOVED from its shop (app 1.4.3) writes nothing
      // for it any more: every table stays shut, at every start, until it
      // leaves the shop (`RemovedDevice`).
      final wanted = await RemovedDevice.isRemoved(db)
          ? RemovedDevice.readOnlyMask
          : await FieldCopy.clientMask(db);
      if (rows.first['ro_mask'] != wanted) {
        await db.update('local_state', {'ro_mask': wanted}, where: 'id = 1');
      }
      final store = SyncStore(db);
      // No correction is under way when the app starts: whatever this
      // device had asked the main device for (app 1.4.2) it lets go of —
      // the main device hears so at the next greeting.
      await CorrectionClaims.clear(db);
      final rules = await store.readInt(SyncStore.rulesVersion, orElse: 1);
      if (rules >= clientRules) return;
      if (rules >= 2) {
        // From 1.4b: nothing to repair, only the rules are newer.
        await store.write(SyncStore.rulesVersion, clientRules);
        return;
      }
      final device = (rows.first['device_no'] as int?) ?? 0;
      const span = SyncSchema.numberSpan;
      int no(String table) => SyncSchema.tableNo[table]!;
      await db.rawUpdate(
        'UPDATE change_log SET op = ${SyncSchema.opInsert} '
        'WHERE op = ${SyncSchema.opUpdate} AND cols IS NULL AND ('
        '(tbl = ${no('invoices')} AND EXISTS (SELECT 1 FROM invoices i '
        'WHERE i.uuid = change_log.row_uuid AND i.invoice_no / $span = $device)) '
        'OR (tbl = ${no('invoice_items')} AND EXISTS (SELECT 1 '
        'FROM invoice_items t JOIN invoices i ON i.id = t.invoice_id '
        'WHERE t.uuid = change_log.row_uuid AND i.invoice_no / $span = $device)) '
        'OR (tbl = ${no('invoice_returns')} AND EXISTS (SELECT 1 '
        'FROM invoice_returns r WHERE r.uuid = change_log.row_uuid '
        'AND r.return_no / $span = $device)) '
        'OR (tbl = ${no('invoice_return_items')} AND EXISTS (SELECT 1 '
        'FROM invoice_return_items t JOIN invoice_returns r '
        'ON r.id = t.return_id WHERE t.uuid = change_log.row_uuid '
        'AND r.return_no / $span = $device)))',
      );
      await store.write(SyncStore.rulesVersion, clientRules);
    }

    final db = _db;
    if (db is Database) return db.transaction(body);
    return body(db);
  }

  /// How old "the Hub is here" (`SyncStore.hubLiveAt`) may be for the Hub
  /// to count as reachable right now: the connection writes it every ten
  /// seconds and notices a dead line within a minute.
  static const Duration hubLiveFor = Duration(seconds: 45);

  /// CLIENT: whether the Hub is at the other end of an open connection
  /// right now, as far as this device can know. True on a device that is
  /// not a client (it needs nobody).
  Future<bool> hubReachable({DateTime? now}) async {
    if (await role() != DeviceRole.client) return true;
    final at = await SyncStore(_db).readInt(SyncStore.hubLiveAt);
    final age = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch - at;
    return at > 0 && age >= -hubLiveFor.inMilliseconds && age <= hubLiveFor.inMilliseconds;
  }

  /// The tables whose rows are a PART of something (the lines of a sale,
  /// the cash of a shift, a price of a product) or only say what was done
  /// (the audit log): not counted as "records" of their own
  /// ([pendingUploads]).
  static const Set<String> _partTables = {
    'invoice_items',
    'invoice_return_items',
    'shift_cash',
    'product_packages',
    'product_level_prices',
    'package_level_prices',
    'audit_log',
    // A sold card is part of its sale; codes given back are no record.
    'voucher_codes',
    // What a sale moved is part of it; a count is seen in the stock.
    'stock_movements',
    'purchase_items',
    'purchase_order_items',
    'purchase_return_items',
    'stock_transfer_items',
    'transfer_receipt_items',
    'stocktake_lines',
  };

  /// WHAT THIS CLIENT HAS MADE AND THE HUB HAS NOT ACKNOWLEDGED YET. On a
  /// client every line of the change log is exactly that: a line leaves
  /// the log when the Hub has it. Nothing on a device that is not a client.
  Future<PendingUploads> pendingUploads() async {
    if (await role() != DeviceRole.client) return PendingUploads.none;
    final lines = await changeCount();
    if (lines == 0) return PendingUploads.none;
    final parts = [
      for (final table in _partTables) SyncSchema.tableNo[table]!,
    ].join(', ');
    final records = ((await _db.rawQuery(
          'SELECT COUNT(*) AS n FROM (SELECT DISTINCT tbl, row_uuid '
          'FROM change_log WHERE tbl NOT IN ($parts))',
        ))
            .first['n'] as int?) ??
        0;
    return PendingUploads(records: records, lines: lines);
  }

  // ---- Writing without logging -------------------------------------------

  /// Runs [action] with the sync triggers standing still: rows it writes get
  /// no uuid, no version and no line in the change log from the triggers —
  /// for a restore's fix-up and a bulk seed (followed by [fillMissing]).
  /// Always switched back.
  ///
  /// NOT FOR THE SYNC: between the two updates a sale saved by the cashier
  /// would go unlogged. What applies another device's rows sets and clears
  /// `paused` INSIDE its own transaction (`SyncApplier`).
  Future<T> paused<T>(Future<T> Function() action) async {
    await _db.update('local_state', {'paused': 1}, where: 'id = 1');
    try {
      return await action();
    } finally {
      await _db.update('local_state', {'paused': 0}, where: 'id = 1');
    }
  }

  /// Gives every row without a uuid one (see [SyncSchema.fill]) — and a
  /// document written meanwhile its number in the series. Returns how many
  /// rows that were.
  Future<int> fillMissing() async {
    final device = await identity();
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await SyncSchema.fillSeries(_db);
    var filled = 0;
    for (final table in SyncSchema.tables) {
      filled += await SyncSchema.fill(
        _db,
        table,
        deviceNo: device?.deviceNo,
        at: now,
      );
    }
    return filled;
  }

  /// A RESTORE: the restored file becomes THIS device's database — it takes
  /// the install id, the name and the prefix of [own] (the phone it is
  /// restored on), never those of the phone that made the backup. Every row
  /// keeps its uuid and the number of the device that wrote it.
  ///
  /// The restored database is a shop of ONE device again (a restore is
  /// refused on a device that is part of a shop): standalone, nothing
  /// refused, this device's own clock. Its device NUMBER is the one its
  /// counters belong to — a backup made on device 2 goes on numbering as
  /// device 2 did, so a number is never given twice.
  static Future<void> adoptIdentity(
    DatabaseExecutor db,
    DeviceIdentity own, {
    required bool migratedFromOlder,
  }) async {
    final rows = await db.query('local_state', where: 'id = 1', limit: 1);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final counters = await db.rawQuery(
      'SELECT MAX(value) AS top FROM counters WHERE name IN (?, ?, ?, ?)',
      const ['invoice_no', 'receipt_no', 'return_no', 'shift_no'],
    );
    final top = (counters.first['top'] as int?) ?? 0;
    final deviceNo = top ~/ SyncSchema.numberSpan;
    final state = <String, Object?>{
      'device_id': own.deviceId,
      'device_name': own.deviceName,
      'number_prefix': own.numberPrefix,
      'user_id': null,
      'paused': 1,
      'created_at': own.createdAt?.toUtc().millisecondsSinceEpoch ?? now,
      'device_no': deviceNo,
      'role': DeviceRole.standalone.db,
      'shop_id': null,
      'epoch': 0,
      'clock_offset_ms': 0,
      'ro_mask': 0,
      'field_copy': 0,
    };
    if (rows.isEmpty) {
      await db.insert('local_state', {'id': 1, ...state});
    } else {
      await db.update('local_state', state, where: 'id = 1');
    }
    // Rows without a uuid: the restore's own fix-ups, written while the
    // triggers stood still.
    for (final table in SyncSchema.tables) {
      await SyncSchema.fill(db, table, deviceNo: deviceNo, at: now);
    }
    // The change log is a device's own sequence, and what a device knows
    // about its shop's other devices is not in a backup. Both start empty;
    // the sequence goes on where the backup's stopped, and the floor says
    // that everything before it is gone.
    await db.delete('change_log');
    await db.delete('sync_state');
    await db.delete('sync_peers');
    final last = await db.rawQuery(
      "SELECT seq FROM sqlite_sequence WHERE name = 'change_log'",
    );
    final lastSeq = last.isEmpty ? 0 : (last.first['seq'] as int?) ?? 0;
    if (lastSeq > 0) {
      final updated = await db.rawUpdate(
        'UPDATE counters SET value = ? WHERE name = ? AND value < ?',
        [lastSeq, floorCounter, lastSeq],
      );
      if (updated == 0) {
        await db.rawInsert(
          'INSERT OR IGNORE INTO counters (name, value) VALUES (?, ?)',
          [floorCounter, lastSeq],
        );
      }
    }
    await SyncRepository(db).refreshLocalSettingKeys();
    // What the stock movements add up to is not in a backup.
    await StockLevels.rebuild(db);
    await db.update('local_state', {'paused': 0}, where: 'id = 1');
  }

  /// Makes [db] a file that is NOT a device's live database (an archive
  /// file being filled): without the row the triggers do nothing.
  static Future<void> detach(DatabaseExecutor db) async {
    await db.delete('local_state');
    await db.delete('change_log');
  }

  // ---- The change log ----------------------------------------------------

  /// The lines after [afterSeq], oldest first.
  Future<List<ChangeLogEntry>> changes({int afterSeq = 0, int? limit}) async {
    final rows = await _db.query(
      'change_log',
      where: 'seq > ?',
      whereArgs: [afterSeq],
      orderBy: 'seq ASC',
      limit: limit,
    );
    return [
      for (final row in rows)
        ChangeLogEntry(
          seq: row['seq']! as int,
          table: SyncSchema.tableOf(row['tbl']! as int) ?? '',
          rowUuid: SyncSchema.uuidText(row['row_uuid']),
          op: SyncSchema.opLetter(row['op']! as int),
          at: DateTime.fromMillisecondsSinceEpoch(
            row['at']! as int,
            isUtc: true,
          ),
          deviceNo: row['device_no'] as int?,
          cols: row['cols'] as int?,
        ),
    ];
  }

  Future<int> changeCount() async =>
      ((await _db.rawQuery('SELECT COUNT(*) AS n FROM change_log'))
              .first['n'] as int?) ??
      0;

  /// The highest sequence of the log (0 = it never had a line).
  Future<int> head() async {
    final rows = await _db.rawQuery(
      "SELECT seq FROM sqlite_sequence WHERE name = 'change_log'",
    );
    return rows.isEmpty ? 0 : (rows.first['seq'] as int?) ?? 0;
  }

  /// The highest sequence number [compact] ever cut away: a reader whose
  /// own position is below it has missed lines and must take everything
  /// again. 0 = nothing was ever cut.
  Future<int> floor() async {
    final rows = await _db.query(
      'counters',
      columns: ['value'],
      where: 'name = ?',
      whereArgs: [floorCounter],
      limit: 1,
    );
    return rows.isEmpty ? 0 : (rows.first['value'] as int?) ?? 0;
  }

  /// KEEPS THE CHANGE LOG SMALL — BY WHAT THIS DEVICE IS.
  ///
  /// A CLIENT'S LOG IS THE SHOP'S UNSENT SALES. On a client NOTHING is ever
  /// dropped for its age or for the size of the log: the lines of one row
  /// are folded into one (the row itself says what it is now; the masks of
  /// its changed columns are OR-ed) and that is all. A line leaves a
  /// client's log only when the Hub has acknowledged it.
  ///
  /// STANDALONE (nobody reads the log), three rules, in this order:
  /// 1. ONE LINE PER ROW, as above.
  /// 2. AGE: a line older than [keepFor] is dropped, and the tombstones of
  ///    that age with it.
  /// 3. SIZE: beyond [maxLines] lines the oldest are dropped — and the
  ///    tombstones from before the oldest line that stays.
  ///
  /// THE HUB (its log is what the clients read): no folding — a client
  /// that already pulled half the lines of a row must still see the other
  /// half as they are. A line goes once EVERY device of the shop has pulled
  /// past it, and otherwise only at [hubKeepFor] / [hubMaxLines].
  ///
  /// Whatever is cut for age or size loses history, so the highest sequence
  /// cut is kept ([floor]).
  ///
  /// Returns how many lines were removed.
  Future<int> compact({
    DateTime? now,
    Duration? keepFor,
    int? maxLines,
  }) async {
    final role = await this.role();
    if (role == DeviceRole.client) return _fold();
    if (role == DeviceRole.hub) {
      return _compactHub(
        now: now,
        keepFor: keepFor ?? hubKeepFor,
        maxLines: maxLines ?? hubMaxLines,
      );
    }
    final folded = await _fold();
    final cut = await _cutOld(
      now: now,
      keepFor: keepFor ?? SyncRepository.keepFor,
      maxLines: maxLines ?? SyncRepository.maxLines,
    );
    return folded + cut;
  }

  /// ONE LINE PER ROW: of several lines about the same row only the newest
  /// stays, carrying the OR of their column masks (no mask when any of
  /// them had none — an insert, or a line whose columns are not known:
  /// "all of them"). Returns how many lines went.
  Future<int> _fold() async {
    final lines = await _db.rawQuery(
      'SELECT c.seq, c.tbl, c.row_uuid, c.op, c.cols FROM change_log c '
      'JOIN (SELECT tbl, row_uuid FROM change_log '
      'GROUP BY tbl, row_uuid HAVING COUNT(*) > 1) d '
      'ON d.tbl = c.tbl AND d.row_uuid = c.row_uuid '
      'ORDER BY c.tbl, c.row_uuid, c.seq',
    );
    if (lines.isEmpty) return 0;
    var index = 0;
    while (index < lines.length) {
      final tbl = lines[index]['tbl'];
      final key = SyncSchema.uuidText(lines[index]['row_uuid']);
      int? mask = 0;
      var last = index;
      var made = false;
      for (var i = index;
          i < lines.length &&
              lines[i]['tbl'] == tbl &&
              SyncSchema.uuidText(lines[i]['row_uuid']) == key;
          i++) {
        last = i;
        if (lines[i]['op'] == SyncSchema.opInsert) made = true;
        final cols = lines[i]['cols'] as int?;
        final known = lines[i]['op'] == SyncSchema.opUpdate && cols != null;
        mask = mask == null || !known ? null : mask | cols;
      }
      final survivor = lines[last];
      if (survivor['op'] == SyncSchema.opUpdate) {
        // A ROW MADE AND THEN CHANGED IS STILL A ROW THAT WAS MADE: the
        // line that stays says so (app 1.4b — on a client "a line that
        // says made" is how a row is known never to have reached the Hub).
        if (made) {
          await _db.rawUpdate(
            'UPDATE change_log SET op = ?, cols = NULL WHERE seq = ?',
            [SyncSchema.opInsert, survivor['seq']],
          );
        } else if (survivor['cols'] != mask) {
          await _db.rawUpdate(
            'UPDATE change_log SET cols = ? WHERE seq = ?',
            [mask, survivor['seq']],
          );
        }
      }
      index = last + 1;
    }
    return _db.rawDelete(
      'DELETE FROM change_log WHERE seq NOT IN ('
      'SELECT MAX(seq) FROM change_log GROUP BY tbl, row_uuid)',
    );
  }

  /// Rules 2 and 3 of a standalone device, and the bounds of a Hub.
  Future<int> _cutOld({
    required DateTime? now,
    required Duration keepFor,
    required int maxLines,
  }) async {
    var removed = 0;
    final cutoff =
        (now ?? DateTime.now()).subtract(keepFor).toUtc().millisecondsSinceEpoch;
    var cut = 0;
    final aged = await _db.rawQuery(
      'SELECT MAX(seq) AS seq FROM change_log WHERE at < ?',
      [cutoff],
    );
    final agedSeq = aged.first['seq'] as int?;
    if (agedSeq != null) {
      removed += await _db.rawDelete(
        'DELETE FROM change_log WHERE at < ?',
        [cutoff],
      );
      cut = agedSeq;
    }
    await _db.rawDelete(
      'DELETE FROM deleted_rows WHERE deleted_at < ? AND $_noLineLeft',
      [cutoff],
    );
    final count = await changeCount();
    if (count > maxLines) {
      final edge = await _db.rawQuery(
        'SELECT seq FROM change_log ORDER BY seq DESC LIMIT 1 OFFSET ?',
        [maxLines],
      );
      if (edge.isNotEmpty) {
        final edgeSeq = edge.first['seq']! as int;
        removed += await _db.rawDelete(
          'DELETE FROM change_log WHERE seq <= ?',
          [edgeSeq],
        );
        await _dropTombstonesBeforeOldestLine();
        if (edgeSeq > cut) cut = edgeSeq;
      }
    }
    await _raiseFloor(cut);
    return removed;
  }

  /// A tombstone is needed as long as its line is in the log, and no
  /// longer.
  ///
  /// "ITS LINE" IS LOOKED FOR, NOT GUESSED FROM THE TOMBSTONE'S AGE (app
  /// 1.4.2): the Hub SAYS A DELETE AGAIN — a new line, the old tombstone —
  /// when a device uploads a change to a row the Hub deleted
  /// (`SyncReceiver`). Judged by its age, that tombstone went at the next
  /// tidying while the device had still not heard of the delete; its next
  /// upload of the row was then taken as a NEW row, without the parts the
  /// delete had taken along on the Hub (chaos seed 2034: a product back on
  /// every device, its packages only on the one that never lost it).
  Future<void> _dropTombstonesBeforeOldestLine() async {
    final oldest = await _db.rawQuery('SELECT MIN(at) AS at FROM change_log');
    final oldestAt = oldest.first['at'] as int?;
    if (oldestAt == null) {
      await _db.delete('deleted_rows');
    } else {
      await _db.rawDelete(
        'DELETE FROM deleted_rows WHERE deleted_at < ? AND $_noLineLeft',
        [oldestAt],
      );
    }
  }

  /// No line of the log speaks of the tombstone's row any more (answered
  /// from the log's index on table, row and position).
  static const String _noLineLeft = 'NOT EXISTS (SELECT 1 FROM change_log c '
      'WHERE c.tbl = deleted_rows.tbl AND c.row_uuid = deleted_rows.row_uuid)';

  Future<void> _raiseFloor(int cut) async {
    if (cut > 0 && cut > await floor()) {
      await _setCounter(floorCounter, cut);
    }
  }

  /// The Hub: what every device of the shop has pulled goes at once; the
  /// rest only at the bounds. A REMOVED DEVICE THAT HAS NOT HANDED IN is
  /// one of "every device" (app 1.4.3, `HandInDesk.holding`): the deletes
  /// it never heard of stay until it has.
  Future<int> _compactHub({
    required DateTime? now,
    required Duration keepFor,
    required int maxLines,
  }) async {
    final peers = await _db.rawQuery(
      'SELECT MIN(pulled_seq) AS seq, COUNT(*) AS n FROM sync_peers',
    );
    var everyone = (peers.first['n'] as int? ?? 0) == 0
        ? await head()
        : (peers.first['seq'] as int?) ?? 0;
    final held = await HandInDesk.holding(_db);
    if (held != null && held < everyone) everyone = held;
    var removed = 0;
    if (everyone > 0) {
      removed += await _db.rawDelete(
        'DELETE FROM change_log WHERE seq <= ?',
        [everyone],
      );
      if (removed > 0) {
        await _dropTombstonesBeforeOldestLine();
        await _raiseFloor(everyone);
      }
    }
    removed += await _cutOld(now: now, keepFor: keepFor, maxLines: maxLines);
    // What deleted products were, where every device has heard of the
    // delete (app 1.4.3): gone with their tombstones.
    await ProductRevival.tidy(_db);
    return removed;
  }

  Future<void> _setCounter(String name, int value) async {
    final updated = await _db.rawUpdate(
      'UPDATE counters SET value = ? WHERE name = ?',
      [value, name],
    );
    if (updated == 0) {
      await _db.insert('counters', {'name': name, 'value': value});
    }
  }

  /// [compact], WHEN THERE IS SOMETHING TO GAIN — what the app calls once
  /// per launch (the housekeeping). Compacting reads the whole log; on most
  /// launches of most days there is nothing to cut, and then this costs
  /// three one-row reads. It is due when
  /// - [compactEvery] lines came on top since the last time, or
  /// - (not on a client) the oldest line, or the oldest tombstone, is past
  ///   the age its role keeps, or the log is over its role's size.
  ///
  /// Returns how many lines were removed (0 = not due, or nothing to cut).
  /// Run it inside a transaction: the cut and the floor belong together.
  Future<int> compactIfDue({DateTime? now}) async {
    final role = await this.role();
    final count = await changeCount();
    final counter = await _db.query(
      'counters',
      columns: ['value'],
      where: 'name = ?',
      whereArgs: [compactedCounter],
      limit: 1,
    );
    final last = counter.isEmpty ? 0 : (counter.first['value'] as int?) ?? 0;
    var due = count >= last + compactEvery;
    if (!due && role != DeviceRole.client) {
      final keep = role == DeviceRole.hub ? hubKeepFor : keepFor;
      final most = role == DeviceRole.hub ? hubMaxLines : maxLines;
      final cutoff =
          (now ?? DateTime.now()).subtract(keep).toUtc().millisecondsSinceEpoch;
      final oldestLine = await _db.rawQuery(
        'SELECT at FROM change_log ORDER BY seq ASC LIMIT 1',
      );
      final oldestTombstone = await _db.rawQuery(
        'SELECT MIN(deleted_at) AS at FROM deleted_rows',
      );
      bool old(List<Map<String, Object?>> rows) {
        final at = rows.isEmpty ? null : rows.first['at'] as int?;
        return at != null && at < cutoff;
      }

      due = count > most || old(oldestLine) || old(oldestTombstone);
    }
    if (!due) return 0;
    final removed = await compact(now: now);
    await _setCounter(compactedCounter, await changeCount());
    return removed;
  }
}
