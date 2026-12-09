import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/utils/due_dates.dart';
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import '../repositories/audit_repository.dart';
import 'review_list.dart';
import 'sync_spec.dart';
import 'sync_store.dart';

/// TWO DEVICES RENEWED THE SAME ACCOUNT WHILE APART (app 1.4.3,
/// docs/sync-design.md §6.7) — settled on the main device, and only there.
///
/// A renewal is a sale like any other: a counter saves it with nobody on
/// the line, and its account's dates move on that counter there and then
/// (`InvoiceRepository.save`: last renewal = the sale, next due = the day
/// of the sale + the account's period). Two devices that do so for the same
/// account without knowing of each other each wrote "due one period from
/// today" — the customer paid twice and would get one period.
///
/// THE RULE: BOTH SALES STAND, AND EVERY PAYMENT BUYS A PERIOD. The
/// standing renewals of the account (dates stored on the invoice, not
/// voided, not taken back) are read in the order `(created_at, uuid)`. A
/// renewal that carries the very "dates before" of an earlier one made on
/// another device was made BLIND — it is a link of the CHAIN:
/// - its "dates before" become the dates the renewal before it left (so
///   that voiding it later lands on the right dates), and
/// - the account is due one period after the LATER of its own day and the
///   day the account was already paid until (`nextDueAfter`, the function
///   the sale itself uses).
/// A renewal that is no link leaves what the sale always wrote: the day of
/// the sale + the period.
///
/// Changed invoices and the account are written with the triggers on: they
/// are the main device's own changes and travel to every device. One audit
/// line per blind renewal ([AuditAction.syncDoubleRenewal]) goes on the
/// owner's review list — to be read, there is nothing to put back.
///
/// WHICH RENEWALS ARE LINKS is remembered on the main device
/// (`renew:<uuid of the account>`, the uuids of the invoices): once a
/// link's "dates before" are rewritten nothing on the invoice says it was
/// one, and a later void of the renewal BEFORE it must take the extra
/// period off again — [settle] runs after a void or a return too
/// (`InvoiceCorrectionRepository`). A void of the link itself needs
/// nothing from here: it puts back the dates the link now carries.
class RenewalChain {
  RenewalChain._();

  /// `renew:<uuid of the account, hex>` → JSON list of invoice uuids (hex).
  static const String prefix = 'renew:';

  static const Set<String> _dateColumns = {'last_renewal_at', 'next_due_at'};

  /// After a batch of a device was applied (triggers on): every account the
  /// batch touched — its own row, or an invoice of it — is settled. Returns
  /// the accounts (uuid, hex) whose dates the chain decides: a "two devices
  /// changed the dates" note about one of them says nothing the owner
  /// should act on ([datesOnly]).
  static Future<Set<String>> afterBatch(
    Transaction txn,
    int device,
    Iterable<WireRow> rows,
  ) async {
    final accounts = <Uint8List>[];
    final invoices = <Uint8List>[];
    for (final row in rows) {
      if (row.deleted) continue;
      if (row.table == 'customer_accounts') {
        accounts.add(row.uuid);
      } else if (row.table == 'invoices' &&
          row.parents['account_id'] != null) {
        invoices.add(row.uuid);
      }
    }
    if (accounts.isEmpty && invoices.isEmpty) return const {};
    final ids = <int>{};
    // Accounts a renewal of which the device took back (void or return): the
    // device moved the account back by what IT knew, which may be stale —
    // the main device puts it where the standing chain leaves it.
    final undone = <int>{};
    for (final uuid in accounts) {
      final found = await txn.query(
        'customer_accounts',
        columns: ['id'],
        where: 'uuid = ?',
        whereArgs: [uuid],
        limit: 1,
      );
      if (found.isNotEmpty) ids.add(found.first['id']! as int);
    }
    for (final uuid in invoices) {
      final found = await txn.query(
        'invoices',
        columns: ['account_id', 'voided_at', 'renewal_undone'],
        where: 'uuid = ?',
        whereArgs: [uuid],
        limit: 1,
      );
      final account = found.isEmpty ? null : found.first['account_id'] as int?;
      if (account == null) continue;
      ids.add(account);
      if (found.first['voided_at'] != null ||
          found.first['renewal_undone'] == 1) {
        undone.add(account);
      }
    }
    final chained = <String>{};
    for (final id in ids) {
      final uuid = await settle(
        txn,
        id,
        device: device,
        force: undone.contains(id),
      );
      if (uuid != null) chained.add(uuid);
    }
    return chained;
  }

  /// Takes the renewal dates out of the details of a "two devices changed
  /// the same row" note; true when nothing else is left of it.
  static bool datesOnly(Map<String, Object?> details) {
    for (final key in const ['kept', 'replaced']) {
      final columns = details[key];
      if (columns is! List) continue;
      final rest = [
        for (final column in columns)
          if (!_dateColumns.contains(column)) column,
      ];
      if (rest.isEmpty) {
        details.remove(key);
      } else {
        details[key] = rest;
      }
    }
    final lost = details['lost'];
    if (lost is Map) {
      details['lost'] = {
        for (final MapEntry(:key, :value) in lost.entries)
          if (!_dateColumns.contains(key)) key: value,
      };
    }
    final names = [
      ...?(details['kept'] as List?),
      ...?(details['replaced'] as List?),
    ];
    details['names'] = names.join(', ');
    return names.isEmpty;
  }

  /// Settles the account [accountId] (see the class). Does nothing on a
  /// device that is not the main device of a shop — a cheap question, so
  /// that whoever voids a renewal may simply call it. [device] = the
  /// device whose rows are being taken in, when that is why.
  ///
  /// Returns the account's uuid (hex) when its dates are the chain's — it
  /// has a link —, else null.
  static Future<String?> settle(
    DatabaseExecutor txn,
    int accountId, {
    int? device,
    bool force = false,
  }) async {
    final state = await txn.query(
      'local_state',
      columns: ['role'],
      where: 'id = 1',
      limit: 1,
    );
    if (state.isEmpty || state.first['role'] != 'H') return null;
    final accounts = await txn.query(
      'customer_accounts',
      columns: [
        'uuid',
        'account_number',
        'customer_id',
        'renewal_days',
        'last_renewal_at',
        'next_due_at',
      ],
      where: 'id = ?',
      whereArgs: [accountId],
      limit: 1,
    );
    if (accounts.isEmpty) return null;
    final account = accounts.first;
    final accountHex = SyncSchema.uuidText(account['uuid']);
    final store = SyncStore(txn);
    final key = '$prefix$accountHex';
    final remembered = await store.readString(key);
    // Read by `idx_invoices_account`; a handful of rows.
    final rows = await txn.rawQuery(
      'SELECT i.id, i.uuid, i.invoice_no, i.created_at, '
      'i.prev_last_renewal_at AS prev_last, i.prev_next_due_at AS prev_next '
      'FROM invoices i WHERE i.account_id = ? AND i.renewal_prev_stored = 1 '
      'AND i.voided_at IS NULL AND i.renewal_undone = 0 '
      'ORDER BY i.created_at ASC, i.uuid ASC',
      [accountId],
    );
    if (remembered == null && rows.isEmpty) return null;
    // THE ORDER OF THE CHAIN: by date — but a renewal that says it was made
    // after one dated LATER than itself (its device's clock ran behind)
    // comes after that one.
    final order = _causal(rows);

    final standing = {
      for (final row in order) SyncSchema.uuidText(row['uuid']),
    };
    final before = <String>{
      if (remembered != null)
        for (final hex in jsonDecode(remembered) as List) '$hex',
    };
    // A link that was voided is none; the first renewal that stands has
    // nothing before it to be blind to.
    final links = before.intersection(standing);
    if (order.isNotEmpty) {
      links.remove(SyncSchema.uuidText(order.first['uuid']));
    }
    var changed = links.length != before.length;

    final days = account['renewal_days'] as int?;
    int? dueAfter(int ms) => days == null
        ? null
        : nextDueAfter(
            DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
            days,
          ).toUtc().millisecondsSinceEpoch;
    int maker(Map<String, Object?> row) =>
        ((row['invoice_no'] as int?) ?? 0) ~/ SyncSchema.numberSpan;

    // (renewal before it, renewal) of each blind renewal found now.
    final found = <(Map<String, Object?>, Map<String, Object?>)>[];
    var last = 0;
    int? due;
    for (var i = 0; i < order.length; i++) {
      final row = order[i];
      final hex = SyncSchema.uuidText(row['uuid']);
      final at = row['created_at']! as int;
      final prevLast = row['prev_last'] as int?;
      final prevNext = row['prev_next'] as int?;
      if (i == 0) {
        // The first renewal names one of the others as before it: they were
        // in a circle ([_causal]). What the account had before the first is
        // not known any more: none — never a renewal that comes after it.
        if (prevLast != null &&
            prevLast != at &&
            order.any((other) => other['created_at'] == prevLast)) {
          await txn.update(
            'invoices',
            {'prev_last_renewal_at': null, 'prev_next_due_at': null},
            where: 'id = ?',
            whereArgs: [row['id']],
          );
          changed = true;
        }
        last = at;
        due = dueAfter(at);
        continue;
      }
      // BLIND: it was made by another device than the renewal before it,
      // and did not know that one — the dates it found were older.
      final previous = order[i - 1];
      var link = links.contains(hex);
      if (!link &&
          (prevLast == null || prevLast < last) &&
          maker(previous) != maker(row)) {
        link = true;
        links.add(hex);
        found.add((previous, row));
      }
      // EVERY RENEWAL TAKES THE DATES THE ONE BEFORE IT LEFT: a link; one
      // that followed a renewal that has been taken back since (its device
      // may never have heard); one that saw a link's dates before the main
      // device moved them (it knew the sale, not the further period). Only
      // a due day somebody set by hand between two renewals stays.
      final stale = prevLast != last ||
          (prevNext != due && (link || prevNext == dueAfter(last)));
      if (stale) {
        await txn.update(
          'invoices',
          {'prev_last_renewal_at': last, 'prev_next_due_at': due},
          where: 'id = ?',
          whereArgs: [row['id']],
        );
        changed = true;
      }
      due = link ? dueAfter(due != null && due > at ? due : at) : dueAfter(at);
      last = at;
    }
    final result = links.isEmpty ? null : accountHex;
    if (links.length != before.length || !links.containsAll(before)) {
      await store.write(
        key,
        links.isEmpty ? null : jsonEncode(links.toList()..sort()),
      );
    }
    // THE ACCOUNT ENDS WHERE THE LAST RENEWAL LEAVES IT — when the chain
    // changed, when a device took a renewal back ([force]: it moved the
    // account by what it knew), and when the account stands at dates only
    // the app writes (a renewal's day, the day before one that was taken
    // back, none): a device's stale write. Dates somebody set by hand stay.
    final at = account['last_renewal_at'] as int?;
    if (order.isNotEmpty &&
        (at != last || account['next_due_at'] != due) &&
        (changed ||
            found.isNotEmpty ||
            force ||
            (at != last && await _appWrote(txn, accountId, at)))) {
      await txn.update(
        'customer_accounts',
        {'last_renewal_at': last, 'next_due_at': due},
        where: 'id = ?',
        whereArgs: [accountId],
      );
    }
    if (found.isEmpty) return result;

    final customers = await txn.query(
      'customers',
      columns: ['name'],
      where: 'id = ?',
      whereArgs: [account['customer_id']],
      limit: 1,
    );
    String? deviceName;
    if (device != null) {
      final named = await txn.query(
        'devices',
        columns: ['name'],
        where: 'device_no = ?',
        whereArgs: [device],
        limit: 1,
      );
      deviceName = named.isEmpty ? null : named.first['name'] as String?;
    }
    final audit = AuditRepository(txn);
    for (final (first, second) in found) {
      final line = await audit.log(
        AuditAction.syncDoubleRenewal,
        entityType: 'invoice',
        entityId: second['id'] as int?,
        details: {
          'table': 'customer_accounts',
          'row': accountHex,
          'device': device,
          'device_name':
              deviceName == null || deviceName.isEmpty ? null : deviceName,
          'customer': customers.isEmpty ? null : customers.first['name'],
          'account': account['account_number'],
          'invoice_no': first['invoice_no'],
          'other_invoice_no': second['invoice_no'],
          'due': due,
        },
      );
      await ReviewList.open(txn, line);
    }
    await _closeDateConflicts(txn, store, accountHex);
    return result;
  }

  /// [rows] (by date) in the order they were made: every renewal comes
  /// after the one it names as its "last renewal before" — and so after
  /// everything that one follows — even when it is dated earlier (its
  /// phone's clock ran behind); otherwise by date. Renewals that name each
  /// other in a circle (two main devices each put them in its own order)
  /// are taken by date from where the circle is broken. A few rows.
  ///
  /// (Moving one row at a time right after the one it names, as 1.4.3 first
  /// did, loses the order of a run of such rows: chaos seed 5124.)
  static List<Map<String, Object?>> _causal(List<Map<String, Object?>> rows) {
    // The renewal each one follows: the first (by date) of that day.
    final byDay = <Object?, int>{};
    for (var i = 0; i < rows.length; i++) {
      byDay.putIfAbsent(rows[i]['created_at'], () => i);
    }
    final follows = [
      for (var i = 0; i < rows.length; i++)
        switch (byDay[rows[i]['prev_last']]) {
          final int p when p != i => p,
          _ => null,
        },
    ];
    final done = List.filled(rows.length, false);
    final order = <Map<String, Object?>>[];
    while (order.length < rows.length) {
      var next = -1;
      for (var i = 0; i < rows.length && next < 0; i++) {
        final before = follows[i];
        if (!done[i] && (before == null || done[before])) next = i;
      }
      // Every one left follows another one left: a circle.
      if (next < 0) next = done.indexOf(false);
      done[next] = true;
      order.add(rows[next]);
    }
    return order;
  }

  /// Whether the account's "last renewal" [at] is one only the app writes:
  /// none, the day of one of its renewals, or what one of them found (a
  /// void or a return puts that back).
  static Future<bool> _appWrote(
    DatabaseExecutor txn,
    int accountId,
    int? at,
  ) async {
    if (at == null) return true;
    final rows = await txn.rawQuery(
      'SELECT 1 FROM invoices i WHERE i.account_id = ? '
      'AND i.renewal_prev_stored = 1 AND (i.created_at = ? OR '
      'i.prev_last_renewal_at = ?) LIMIT 1',
      [accountId, at, at],
    );
    return rows.isNotEmpty;
  }

  /// A "two devices changed this account's dates" line that is still on
  /// the review list is answered by the chain: putting the other dates
  /// back would take a paid period away. It leaves the list (the line
  /// itself stays in the log).
  static Future<void> _closeDateConflicts(
    DatabaseExecutor txn,
    SyncStore store,
    String accountHex,
  ) async {
    final open = await store.readPrefix(ReviewList.prefix);
    final keys = <int, String>{
      for (final key in open.keys)
        if (int.tryParse(key.substring(ReviewList.prefix.length))
            case final int id)
          id: key,
    };
    final ids = keys.keys.toList();
    for (var i = 0; i < ids.length; i += 400) {
      final part = ids.sublist(i, i + 400 > ids.length ? ids.length : i + 400);
      final lines = await txn.rawQuery(
        'SELECT id, details FROM audit_log WHERE action = ? '
        'AND id IN (${List.filled(part.length, '?').join(', ')})',
        [AuditAction.syncConflict.db, ...part],
      );
      for (final line in lines) {
        final text = line['details'] as String?;
        if (text == null) continue;
        final details = (jsonDecode(text) as Map).cast<String, Object?>();
        if (details['table'] != 'customer_accounts' ||
            details['row'] != accountHex ||
            !datesOnly(details)) {
          continue;
        }
        await store.write(keys[line['id']! as int]!, null);
      }
    }
  }
}
