import 'package:sqflite/sqflite.dart';

import '../db/sync_schema.dart';
import 'purchase_rest.dart';
import 'sync_store.dart';

/// THE RIGHT TO CORRECT A PAPER THE MAIN DEVICE ALREADY HAS (app 1.4.2,
/// docs/sync-design.md §6.3 — the "lease" of a correction).
///
/// A ledger entry is cancelled ONCE. An entry the main device has not seen
/// is its maker's alone and is cancelled there, offline too. For one the
/// main device has, a device first ASKS: the main device says yes when
/// nobody else is at it and the entry is not cancelled already, and from
/// then on tells everybody else "being corrected on Counter 2" — itself
/// included. The device then has the newest state of the entry (it pulls
/// before it goes on) and runs the app's ordinary `DebtRepository.reverse`;
/// the claim ends when the reversal arrives on the main device, when the
/// device lets go of it (the cashier cancelled), at the device's next
/// greeting if it no longer holds it, or when the device is removed. NEVER
/// BY A CLOCK.
///
/// Both sides keep it in their own `sync_state` (`claim:<kind>:<uuid>`):
/// the main device the number of the device that holds it, the device a 1
/// (a 2 for an invoice it has corrected and not sent yet — see below).
///
/// THE ONE GAP THAT IS LEFT, AND HOW IT IS CLOSED. A device sends an entry
/// up, the main device takes it, and the answer is lost: the main device
/// has the entry and its maker still thinks it is its own alone — and would
/// cancel it without asking. So for as long as a device MAY not know that
/// its entries have arrived, nobody else is given them ([unsureMaker]): the
/// main device knows that a device has heard its answers when the device
/// asks for the main device's news, which it does only after everything it
/// sent was answered ([noteSure]). Ledger entries are never changed and
/// never deleted on any device, so two reversals of one entry could not be
/// put right afterwards: they must not happen.
///
/// AN INVOICE IS CORRECTED BY ONE DEVICE AT A TIME, WHOEVER MADE IT (app
/// 1.4.3, kind [invoice]). The same right, for voiding an invoice or
/// returning from it: its maker's alone while the main device has not seen
/// it; afterwards any device of the shop asks, and the one that is told yes
/// runs the app's ordinary void or return. Three things are different:
///
/// - AN INVOICE CAN BE CORRECTED MORE THAN ONCE (two returns), so the claim
///   ends when A correction of the holder's arrives — the invoice row with
///   its void, or a return document for it — and whoever goes on with the
///   rest asks again.
/// - A CORRECTION THAT IS MADE AND NOT YET SENT KEEPS THE CLAIM. The device
///   marks it 2 = "made" in the correction's own transaction ([made]): it
///   no longer lets the device correct anything ([holds] is false), it
///   survives a restart of the app ([clear]), and the device goes on naming
///   it in its greetings until its correction has gone up ([held]) — so the
///   main device gives the invoice to nobody else while a void of it waits
///   in a counter that is out of reach.
/// - THE SALE'S OWN DEBT ENTRY CAN BE CANCELLED FROM THE LEDGER TOO, and a
///   void of the invoice cancels the very same entry. So the two claims
///   exclude each other ([_whoIsAt]): whoever is at the entry keeps
///   everybody else off its invoice, and the other way round.
abstract final class CorrectionClaims {
  static const String prefix = 'claim:';

  /// A ledger entry, to be reversed.
  static const String debt = 'debt';

  /// An invoice, to be voided or returned from (app 1.4.3).
  static const String invoice = 'inv';

  /// A purchase, to be voided or returned from (app 2.0.1) — the rule of an
  /// invoice. It has no twin: what it wrote into the supplier's account is
  /// cancelled under calculated ids, which two devices write as one.
  static const String purchase = 'pur';

  static const Set<String> _kinds = {debt, invoice, purchase};

  static String key(String kind, Object? uuid) =>
      '$prefix$kind:${uuid is String ? uuid : SyncSchema.uuidText(uuid)}';

  // ---- The main device -----------------------------------------------------

  /// How much of device N's work the main device knows N knows it has.
  static const String surePrefix = 'sure:';

  /// MAIN DEVICE, when device [deviceNo] asks for its news: by then the
  /// device has heard the answer to everything it has sent so far.
  static Future<void> noteSure(DatabaseExecutor db, int deviceNo) async {
    final rows = await db.query(
      'sync_peers',
      columns: ['pushed_seq'],
      where: 'device_no = ?',
      whereArgs: [deviceNo],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final pushed = (rows.first['pushed_seq'] as int?) ?? 0;
    final store = SyncStore(db);
    final key = '$surePrefix$deviceNo';
    if (await store.read(key) != pushed) await store.write(key, pushed);
  }

  /// The device that MADE the ledger entry [entry] (its row here) when it
  /// may still believe the entry is its own alone: something of its work
  /// arrived here and it has not been heard from since. Null = nobody —
  /// also when the maker is the main device, is [asker] itself, or was
  /// removed (a removed device sends nothing any more).
  static Future<int?> unsureMaker(
    DatabaseExecutor db,
    Map<String, Object?> entry, {
    int? asker,
  }) async {
    // Whose a paper is: its number (a device is a range of numbers); an
    // entry without one, the stamp of the device that wrote it.
    final number =
        entry['receipt_no'] ?? entry['invoice_no'] ?? entry['purchase_no'];
    final maker = number is int
        ? number ~/ SyncSchema.numberSpan
        : int.tryParse('${entry['device_id']}');
    if (maker == null || maker == asker) return null;
    final device = await db.query(
      'devices',
      columns: ['is_hub', 'revoked_at'],
      where: 'device_no = ?',
      whereArgs: [maker],
      limit: 1,
    );
    if (device.isEmpty ||
        device.first['is_hub'] == 1 ||
        device.first['revoked_at'] != null) {
      return null;
    }
    final peer = await db.query(
      'sync_peers',
      columns: ['pushed_seq'],
      where: 'device_no = ?',
      whereArgs: [maker],
      limit: 1,
    );
    final pushed = peer.isEmpty ? 0 : (peer.first['pushed_seq'] as int?) ?? 0;
    final sure = await SyncStore(db).read('$surePrefix$maker');
    return pushed > (sure is int ? sure : 0) ? maker : null;
  }

  static Future<String> _nameOf(DatabaseExecutor db, int deviceNo) async {
    final named = await db.query(
      'devices',
      columns: ['name'],
      where: 'device_no = ?',
      whereArgs: [deviceNo],
      limit: 1,
    );
    return named.isEmpty ? '' : (named.first['name'] as String?) ?? '';
  }

  /// The paper [uuid] of [kind] as the main device holds it — with `done`
  /// (not null = it is cancelled / voided already) and `twin`, the uuid of
  /// the paper whose correction would undo the same thing: for the debt
  /// entry of a sale its invoice, for an invoice sold on credit the debt
  /// entry of the sale while it stands. Null = not here.
  static Future<Map<String, Object?>?> _paper(
    DatabaseExecutor db,
    String kind,
    Object? uuid,
  ) async {
    final rows = await db.rawQuery(
      kind == purchase
          ? 'SELECT p.id, p.purchase_no, p.device_id, p.voided_at AS done, '
              'NULL AS twin FROM purchases p WHERE p.uuid = ? LIMIT 1'
          : kind == invoice
          ? 'SELECT i.invoice_no, i.device_id, i.voided_at AS done, '
              '(SELECT t.uuid FROM debt_transactions t '
              "WHERE t.invoice_id = i.id AND t.type = 'DEBT' "
              'AND NOT EXISTS (SELECT 1 FROM debt_transactions rv '
              'WHERE rv.reverses_id = t.id) LIMIT 1) AS twin '
              'FROM invoices i WHERE i.uuid = ? LIMIT 1'
          : 'SELECT t.receipt_no, t.invoice_no, t.device_id, '
              '(SELECT rv.id FROM debt_transactions rv '
              'WHERE rv.reverses_id = t.id) AS done, '
              "CASE WHEN t.type = 'DEBT' THEN (SELECT i.uuid FROM invoices i "
              'WHERE i.id = t.invoice_id) END AS twin '
              'FROM debt_transactions t WHERE t.uuid = ? LIMIT 1',
      [uuid],
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// The device that is at [paper] ([_paper]) right now, other than
  /// [asker]: the one that holds its claim, the one that holds the claim of
  /// its twin, or its maker while it may still think the paper its own.
  /// Null = nobody.
  static Future<int?> _whoIsAt(
    DatabaseExecutor db,
    String kind,
    Object? uuid,
    Map<String, Object?> paper, {
    int? asker,
  }) async {
    final held = await holder(db, kind, uuid);
    if (held != null && held != asker) return held;
    final twin = paper['twin'];
    if (twin != null) {
      final other = await holder(db, kind == invoice ? debt : invoice, twin);
      if (other != null && other != asker) return other;
    }
    return unsureMaker(db, paper, asker: asker);
  }

  /// MAIN DEVICE: whether its own owner must leave the paper [uuid] alone
  /// for now — a device is correcting it, or its maker may still think it
  /// its own. [kind]: a ledger entry ([debt]) or an invoice ([invoice]).
  static Future<bool> busy(
    DatabaseExecutor db,
    Object? uuid, {
    String kind = debt,
  }) async =>
      await busyWith(db, uuid, kind: kind) != null;

  /// MAIN DEVICE: the name of the device the paper [uuid] is busy with
  /// ([busy]) — possibly empty; null = it is free.
  static Future<String?> busyWith(
    DatabaseExecutor db,
    Object? uuid, {
    String kind = debt,
  }) async {
    final bytes = uuid is String ? SyncSchema.uuidFromText(uuid) : uuid;
    final paper = await _paper(db, kind, bytes);
    if (paper == null) return null;
    final device = await _whoIsAt(db, kind, bytes, paper);
    return device == null ? null : _nameOf(db, device);
  }

  /// Device [deviceNo] asks to correct [uuidHex]. The answer as it goes
  /// over the wire: `ok` 1, or 0 with `why` — `held` (and `by`, the name
  /// of the device that is at it), `done` (already cancelled / voided),
  /// `gone`. A purchase the main device has only a part of says so with its
  /// yes: `waiting`, the name of the device the rest comes from (app 2.0.3;
  /// goods of it can be sent back, it is not voided or corrected. A device
  /// that does not know the word does not read it).
  static Future<Map<String, Object?>> grant(
    Database db,
    int deviceNo,
    String kind,
    String uuidHex,
  ) =>
      db.transaction((txn) async {
        final uuid = SyncSchema.uuidFromText(uuidHex);
        if (!_kinds.contains(kind) || uuid == null) {
          return {'ok': 0, 'why': 'unknown'};
        }
        final paper = await _paper(txn, kind, uuid);
        if (paper == null) return {'ok': 0, 'why': 'gone'};
        if (paper['done'] != null) {
          return {'ok': 0, 'why': 'done', 'by': await _doneOn(txn, kind, uuid)};
        }
        // Somebody else is at it — or its maker may still think it its own,
        // and be correcting it.
        final other = await _whoIsAt(txn, kind, uuid, paper, asker: deviceNo);
        if (other != null) {
          return {'ok': 0, 'why': 'held', 'by': await _nameOf(txn, other)};
        }
        await SyncStore(txn).write(key(kind, uuidHex), deviceNo);
        final rest = kind == purchase
            ? await PurchaseRest.waitingFor(txn, paper['id']! as int)
            : null;
        return {'ok': 1, 'waiting': ?rest};
      });

  /// The name of the device that corrected the paper [uuid] already (app
  /// 1.4.6: whoever comes second is told by whom); '' = not known — an
  /// invoice does not say who voided it on which device.
  static Future<String> _doneOn(
    DatabaseExecutor db,
    String kind,
    Object uuid,
  ) async {
    if (kind != debt) return '';
    final rows = await db.rawQuery(
      'SELECT rv.device_id FROM debt_transactions t '
      'JOIN debt_transactions rv ON rv.reverses_id = t.id '
      'WHERE t.uuid = ? LIMIT 1',
      [uuid],
    );
    final device =
        rows.isEmpty ? null : int.tryParse('${rows.first['device_id']}');
    return device == null ? '' : _nameOf(db, device);
  }

  /// MAIN DEVICE — A CARD CODE TAKEN OUT OF A SALE BY A DEVICE THAT DOES
  /// NOT OWN IT (app 1.4.3). A code that is SOLD here ([code], the main
  /// device's row) comes from device [deviceNo] as back in stock or as void
  /// ([incoming]). That is taken only as part of the device's correction of
  /// the code's invoice, in whatever order the rows arrive:
  ///
  /// - true: the device holds the claim of that invoice, or its void of the
  ///   invoice / a return of its own for it is here already;
  /// - null: neither yet — the rest of its correction may still be on the
  ///   way (the row waits);
  /// - false: this is no correction of the sale the code is on here.
  ///
  /// THE INVOICE WAS DELETED HERE meanwhile (the code keeps its sale's
  /// number, its link is gone — lease chaos seed 2010): nothing of the sale
  /// is left to ask, so the device must hold the claim of an invoice that
  /// was deleted here — the one its row names ([invoiceUuid], hex), when it
  /// names one (a code put back on the shelf names none).
  static Future<bool?> tookOut(
    DatabaseExecutor db,
    int deviceNo,
    Map<String, Object?> code,
    Map<String, Object?> incoming, {
    Object? invoiceUuid,
  }) async {
    // A code that was taken back as used keeps the number of its sale: it
    // must be the sale the main device has it on.
    final number = incoming['sold_invoice_no'];
    if (number != null && number != code['sold_invoice_no']) return false;
    final invoiceId = code['invoice_id'];
    if (invoiceId is! int) {
      if (code['sold_invoice_no'] == null) return false;
      return _correctsDeleted(db, deviceNo, invoiceUuid);
    }
    final rows = await db.rawQuery(
      'SELECT i.uuid, i.voided_at, (SELECT 1 FROM invoice_returns r '
      'WHERE r.invoice_id = i.id '
      'AND r.return_no / ${SyncSchema.numberSpan} = ? LIMIT 1) AS returned '
      'FROM invoices i WHERE i.id = ? LIMIT 1',
      [deviceNo, invoiceId],
    );
    if (rows.isEmpty) return false;
    final sale = rows.first;
    if (sale['voided_at'] != null || sale['returned'] != null) return true;
    if (await holder(db, invoice, sale['uuid']) == deviceNo) return true;
    return null;
  }

  /// Whether device [deviceNo] holds the claim of an invoice that has been
  /// deleted here ([named], hex: that very one).
  static Future<bool> _correctsDeleted(
    DatabaseExecutor db,
    int deviceNo,
    Object? named,
  ) async {
    final start = '$prefix$invoice:';
    for (final MapEntry(:key, :value)
        in (await SyncStore(db).readPrefix(start)).entries) {
      if (value != deviceNo) continue;
      final hex = key.substring(start.length);
      if (named is String && named.toLowerCase() != hex.toLowerCase()) {
        continue;
      }
      final gone = await db.rawQuery(
        'SELECT 1 FROM deleted_rows WHERE tbl = ? AND row_uuid = ? LIMIT 1',
        [SyncSchema.tableNo['invoices'], SyncSchema.uuidFromText(hex)],
      );
      if (gone.isNotEmpty) return true;
    }
    return false;
  }

  /// Device [deviceNo] lets go of [uuidHex] (nothing when it is not the
  /// holder).
  static Future<void> release(
    DatabaseExecutor db,
    int deviceNo,
    String kind,
    String uuidHex,
  ) async {
    final store = SyncStore(db);
    if (await store.read(key(kind, uuidHex)) == deviceNo) {
      await store.write(key(kind, uuidHex), null);
    }
  }

  /// At a device's greeting: of the claims the main device holds for it,
  /// only those it still names ([held], as `kind:uuid`) stay.
  static Future<void> keepOnly(
    DatabaseExecutor db,
    int deviceNo,
    Iterable<Object?> held,
  ) async {
    final store = SyncStore(db);
    final named = {for (final item in held) '$prefix$item'};
    for (final MapEntry(:key, :value)
        in (await store.readPrefix(prefix)).entries) {
      if (value == deviceNo && !named.contains(key)) {
        await store.write(key, null);
      }
    }
  }

  /// The device is removed: whatever it was correcting is free again.
  static Future<void> dropAll(DatabaseExecutor db, int deviceNo) =>
      keepOnly(db, deviceNo, const []);

  /// The device that is correcting [uuid] right now; null = nobody.
  static Future<int?> holder(
    DatabaseExecutor db,
    String kind,
    Object? uuid,
  ) async {
    final value = await SyncStore(db).read(key(kind, uuid));
    return value is int ? value : null;
  }

  /// The correction of [uuid] has arrived: the claim has done its work.
  static Future<void> done(DatabaseExecutor db, String kind, Object? uuid) =>
      SyncStore(db).write(key(kind, uuid), null);

  // ---- A device ------------------------------------------------------------

  /// What a device keeps under a claim's key: it was told yes and may
  /// correct the paper ([_asked]), or it has corrected it and the
  /// correction has not gone up yet ([_made]).
  static const int _asked = 1;
  static const int _made = 2;

  /// This device was told yes.
  static Future<void> take(DatabaseExecutor db, String kind, Object? uuid) =>
      SyncStore(db).write(key(kind, uuid), _asked);

  /// Whether this device may correct [uuid] now: it was told yes, and has
  /// not used that yes.
  static Future<bool> holds(
    DatabaseExecutor db,
    String kind,
    Object? uuid,
  ) async =>
      await SyncStore(db).read(key(kind, uuid)) == _asked;

  /// A DEVICE HAS CORRECTED [uuid] (in the correction's own transaction):
  /// the yes is used up — a second correction asks again — and the device
  /// goes on naming the paper in its greetings until the correction has
  /// gone up ([held]).
  static Future<void> made(DatabaseExecutor db, String kind, Object? uuid) =>
      SyncStore(db).write(key(kind, uuid), _made);

  /// The correction of [uuid] was made HERE, with the right to it or without
  /// needing one: a device that had asked keeps the paper until its
  /// correction has gone up ([made]); for everybody else nothing is held
  /// any more ([done]). (App 1.4.6, for the reversal of a ledger entry.)
  static Future<void> used(
    DatabaseExecutor db,
    String kind,
    Object? uuid,
  ) async {
    final role = await db.query(
      'local_state',
      columns: ['role'],
      where: 'id = 1',
      limit: 1,
    );
    if (role.isNotEmpty &&
        role.first['role'] == 'C' &&
        await holds(db, kind, uuid)) {
      return made(db, kind, uuid);
    }
    return done(db, kind, uuid);
  }

  /// What this device holds, as `kind:uuid` — said in every greeting: what
  /// it was told yes for, and what it has corrected and not sent yet. (A
  /// correction that has gone up is forgotten here.)
  static Future<List<String>> held(DatabaseExecutor db) async {
    final store = SyncStore(db);
    final out = <String>[];
    for (final MapEntry(:key, :value)
        in (await store.readPrefix(prefix)).entries) {
      final name = key.substring(prefix.length);
      if (value == _made && !await _unsent(db, name)) {
        await store.write(key, null);
        continue;
      }
      out.add(name);
    }
    return out;
  }

  /// Whether the correction this device made of [name] (`kind:uuid`) still
  /// waits in its log: the void of the invoice, or a return made from it —
  /// or a card code it changed (a card put back on the shelf no longer
  /// names its invoice, and the main device may need the claim to take it
  /// when the invoice was deleted there: [tookOut]).
  static Future<bool> _unsent(DatabaseExecutor db, String name) async {
    final at = name.indexOf(':');
    final uuid = SyncSchema.uuidFromText(name.substring(at + 1));
    if (at < 0 || uuid == null) return false;
    if (name.substring(0, at) == debt) {
      // The REVERSAL of the entry (app 1.4.6).
      return (await db.rawQuery(
        'SELECT 1 FROM debt_transactions t '
        'JOIN debt_transactions rv ON rv.reverses_id = t.id '
        'JOIN change_log l ON l.tbl = ? AND l.row_uuid = rv.uuid '
        'WHERE t.uuid = ? LIMIT 1',
        [SyncSchema.tableNo['debt_transactions'], uuid],
      ))
          .isNotEmpty;
    }
    if (name.substring(0, at) == purchase) {
      return (await db.rawQuery(
        'SELECT 1 FROM change_log l WHERE l.tbl = ? AND l.row_uuid = ? '
        'UNION ALL '
        'SELECT 1 FROM purchases p '
        'JOIN purchase_returns r ON r.purchase_id = p.id '
        'JOIN change_log l ON l.tbl = ? AND l.row_uuid = r.uuid '
        'WHERE p.uuid = ? LIMIT 1',
        [
          SyncSchema.tableNo['purchases'],
          uuid,
          SyncSchema.tableNo['purchase_returns'],
          uuid,
        ],
      ))
          .isNotEmpty;
    }
    if (name.substring(0, at) != invoice) return false;
    final rows = await db.rawQuery(
      'SELECT 1 FROM change_log l WHERE l.tbl = ? AND l.row_uuid = ? '
      'UNION ALL '
      'SELECT 1 FROM invoices i '
      'JOIN invoice_returns r ON r.invoice_id = i.id '
      'JOIN change_log l ON l.tbl = ? AND l.row_uuid = r.uuid '
      'WHERE i.uuid = ? '
      'UNION ALL '
      'SELECT 1 FROM change_log l WHERE l.tbl = ? LIMIT 1',
      [
        SyncSchema.tableNo['invoices'],
        uuid,
        SyncSchema.tableNo['invoice_returns'],
        uuid,
        SyncSchema.tableNo['voucher_codes'],
      ],
    );
    return rows.isNotEmpty;
  }

  /// The app starts: no correction is under way, so nothing this device
  /// was told yes for is held any more. What it has CORRECTED and not sent
  /// stays ([made]).
  static Future<void> clear(DatabaseExecutor db) async {
    final store = SyncStore(db);
    for (final MapEntry(:key, :value)
        in (await store.readPrefix(prefix)).entries) {
      if (value != _made) await store.write(key, null);
    }
  }
}
