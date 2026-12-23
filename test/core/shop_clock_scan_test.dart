import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/utils/shop_clock.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';

/// WHICH CLOCK A REPOSITORY READS (app 1.4.0).
///
/// What a repository writes into a row as a business timestamp — and what
/// it compares with one — is SHOP TIME (`ShopClock.now()`): the same on
/// every device of a shop. The device's own clock (`DateTime.now`) is for
/// what is about this device alone.
///
/// The first half reads the SOURCE of lib/data/repositories: every
/// `DateTime.now` still there is on [deviceClock], file by file with its
/// count and its reason, so a new stamp is a choice somebody made and not
/// a habit. The second half checks, on a real database, that the stamps
/// do follow the shop's clock — and that a PIN's lock-out does not.
void main() {
  setUpAll(sqfliteFfiInit);
  tearDown(ShopClock.reset);

  /// `DateTime.now()` and the tear-off `DateTime.now`.
  final deviceNow = RegExp(r'\bDateTime\.now\b');

  /// THE DEVICE'S OWN CLOCK, where it is right: file → how many times, why.
  const deviceClock = <String, (int, String)>{
    // The lock-out of the shop PIN is counted on the phone where the wrong
    // PINs were typed; shop time moving at a sync must not shorten it.
    // From 1.4.5 no clock a person can set decides a lock-out at all
    // (lib/core/security/lock_clock.dart): the two reads left are the
    // moment a lock WOULD end, to show, and `PinLocked.remaining` for a
    // `PinLocked` made the old way, from a moment alone.
    'pin_repository.dart': (2, 'PIN lock-out: the moment shown, never judged'),
    // The same for a user's own PIN (`_now`); what it writes into a user's
    // row (`removed_at`) goes through `_shopNow`.
    'user_repository.dart': (1, 'user PIN lock-out timers'),
    // This device's own log: its identity's `created_at`, the stamps of
    // rows it fills in after a restore, and the cut-off of the change log
    // (the log is compared with what this device itself wrote down). And
    // "was the main device heard from in the last seconds" (`hubReachable`,
    // app 1.4.1): the stamp it is compared with is this device's own too
    // (`ClientSession` writes it), and shop time moving must not make the
    // main device look near or far.
    'sync_repository.dart': (
      6,
      'device identity, restore fill-in, change-log compaction, '
          'whether the main device is connected right now',
    ),
    // The same question at a sale: "for how long has the main device been
    // out of reach" (app 2.0.4), against the same stamp.
    'activity_log.dart': (1, 'how long the main device was out of reach'),
    // "Is this client out of touch with the shop's books" (the offline
    // credit rule, app 1.4.1): how long ago THIS device last synced — the
    // stamp it is compared with is the one the connection wrote on this
    // device's own clock (`SyncStore.lastSyncAt`). And "was this payment
    // announced in the last two minutes" (`PaymentIntents`, app 1.4.6): the
    // main device wrote that stamp on its own clock too.
    'debt_repository.dart': (
      2,
      'how long ago this device last synced; how long ago a payment was '
          'announced to it',
    ),
    // "Days since the main device was met" (app 1.4.1): the stamps are this
    // device's own, and the app hands in the licensing clock — the device
    // clock is only what a caller without one falls back to.
    'hub_absence_repository.dart': (
      1,
      'days since the main device was met (fallback; the app hands in '
          'the licensing clock)',
    ),
  };

  List<File> repositories() => [
        for (final entity in Directory('lib/data/repositories').listSync())
          if (entity is File && entity.path.endsWith('.dart')) entity,
      ]..sort((a, b) => a.path.compareTo(b.path));

  String nameOf(File file) => file.path.replaceAll('\\', '/').split('/').last;

  String withoutComment(String line) {
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('//')) return '';
    final at = line.indexOf(' // ');
    return at < 0 ? line : line.substring(0, at);
  }

  /// file name → the lines that read the device's clock.
  Map<String, List<String>> scan() {
    final found = <String, List<String>>{};
    for (final file in repositories()) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        for (final _ in deviceNow.allMatches(withoutComment(lines[i]))) {
          (found[nameOf(file)] ??= [])
              .add('${nameOf(file)}:${i + 1}: ${lines[i].trim()}');
        }
      }
    }
    return found;
  }

  group('the source of lib/data/repositories', () {
    test('the scanner sees a call and a tear-off, not a comment', () {
      expect(deviceNow.hasMatch('final at = DateTime.now();'), isTrue);
      expect(deviceNow.hasMatch(': _now = clock ?? DateTime.now;'), isTrue);
      expect(deviceNow.hasMatch('(now ?? DateTime.now()).toUtc()'), isTrue);
      expect(deviceNow.hasMatch('final at = ShopClock.now();'), isFalse);
      expect(deviceNow.hasMatch(': _now = clock ?? ShopClock.now;'), isFalse);
      expect(withoutComment('  /// what `DateTime.now()` is'), '');
      expect(
        deviceNow.hasMatch(withoutComment('x = 1; // not DateTime.now()')),
        isFalse,
      );
    });

    test('the repositories are there to be read', () {
      final names = repositories().map(nameOf).toSet();
      expect(names.length, greaterThan(20), reason: 'run from the project');
      expect(names, containsAll(deviceClock.keys));
      expect(names, contains('invoice_repository.dart'));
    });

    test('every DateTime.now left is the device\'s own business', () {
      final found = scan();
      final problems = <String>[];
      for (final MapEntry(key: name, value: lines) in found.entries) {
        final expected = deviceClock[name]?.$1 ?? 0;
        if (lines.length != expected) {
          problems.add(
            '$name reads the device clock ${lines.length} time(s), '
            '$expected allowed'
            '${deviceClock[name] == null ? '' : ' (${deviceClock[name]!.$2})'}'
            ':\n  ${lines.join('\n  ')}',
          );
        }
      }
      for (final name in deviceClock.keys) {
        if (!found.containsKey(name)) {
          problems.add('$name is on the list and reads none: take it off.');
        }
      }
      expect(
        problems,
        isEmpty,
        reason: 'A timestamp stored in a row of the shop (created_at, '
            'sold_at, recorded_at, a due date) or compared with one is '
            'ShopClock.now(). If this one is about THIS device (a file '
            'name, a duration, a lock-out, the change log), add it to '
            '`deviceClock` with its reason.\n${problems.join('\n')}',
      );
    });

    test('and the ones that stamp do read the shop\'s clock', () {
      final shopNow = RegExp(r'\bShopClock\.now\b');
      int count(String name) => shopNow
          .allMatches(
            File('lib/data/repositories/$name')
                .readAsLinesSync()
                .map(withoutComment)
                .join('\n'),
          )
          .length;
      for (final name in const [
        'audit_repository.dart',
        'cost_change_repository.dart',
        'currency_repository.dart',
        'customer_repository.dart',
        'debt_repository.dart',
        'expense_repository.dart',
        'invoice_correction_repository.dart',
        'price_change_repository.dart',
        'pricing_repository.dart',
        'product_merge_repository.dart',
        'product_repository.dart',
        'settings_repository.dart',
        'shift_repository.dart',
        'user_repository.dart',
        'voucher_repository.dart',
        'year_archive_repository.dart',
      ]) {
        expect(count(name), greaterThan(0), reason: name);
      }
    });
  });

  group('on a database', () {
    const ahead = Duration(days: 3);

    /// [stamp] (UTC milliseconds) was taken [offset] from the device clock,
    /// which read [before] just before and [after] just after.
    void expectStamp(
      Object? stamp,
      Duration offset, {
      required DateTime before,
      required DateTime after,
      required String what,
    }) {
      final ms = stamp! as int;
      // A second of slack: sqlite and Dart read the clock apart.
      expect(
        ms,
        greaterThanOrEqualTo(
          before.add(offset).toUtc().millisecondsSinceEpoch - 1000,
        ),
        reason: what,
      );
      expect(
        ms,
        lessThanOrEqualTo(
          after.add(offset).toUtc().millisecondsSinceEpoch + 1000,
        ),
        reason: what,
      );
    }

    test('with the Hub three days ahead, what a repository stamps is three '
        'days ahead — and back on the device\'s clock after reset', () async {
      final database = await openTestDb();
      addTearDown(database.close);
      final db = database.db;
      final customers = CustomerRepository(db);

      for (final offset in [Duration.zero, ahead, Duration.zero]) {
        offset == Duration.zero
            ? ShopClock.reset()
            : ShopClock.apply(offset.inMilliseconds);
        final before = DateTime.now();

        final customerId =
            await customers.insert(Customer(name: 'Ahmad ${offset.inDays}'));
        await AuditRepository(db).log(AuditAction.codeReveal);
        final payment = await DebtRepository(db).recordPayment(
          customerId: customerId,
          amountMinor: 1000,
          currencyCode: 'SYP',
          currencyDecimals: 0,
          baseCode: 'SYP',
          baseDecimals: 0,
        );
        final shifts = ShiftRepository(db);
        final shift = await shifts.open();
        await shifts.close(
          shift.id,
          counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 0)],
        );
        final after = DateTime.now();

        final customer = (await db.query(
          'customers',
          where: 'id = ?',
          whereArgs: [customerId],
        ))
            .single;
        expectStamp(customer['created_at'], offset,
            before: before, after: after, what: 'customers.created_at');
        final audit =
            (await db.query('audit_log', orderBy: 'id DESC', limit: 1)).single;
        expectStamp(audit['created_at'], offset,
            before: before, after: after, what: 'audit_log.created_at');
        final entry = (await db.query(
          'debt_transactions',
          where: 'id = ?',
          whereArgs: [payment.id],
        ))
            .single;
        expectStamp(entry['created_at'], offset,
            before: before, after: after, what: 'the payment\'s date');
        expectStamp(entry['recorded_at'], offset,
            before: before, after: after, what: 'when it was written');
        final opened = (await db.query(
          'shifts',
          where: 'id = ?',
          whereArgs: [shift.id],
        ))
            .single;
        expectStamp(opened['opened_at'], offset,
            before: before, after: after, what: 'shifts.opened_at');
        expectStamp(opened['closed_at'], offset,
            before: before, after: after, what: 'shifts.closed_at');
      }
    });

    test('a PIN\'s lock-out stays on the device\'s own clock', () async {
      final database = await openTestDb();
      addTearDown(database.close);
      final pin = PinRepository(SettingsRepository(database.db));
      await pin.set('1234');
      ShopClock.apply(ahead.inMilliseconds);

      final before = DateTime.now();
      for (var i = 0; i < PinRepository.freeAttempts; i++) {
        await pin.verify('0000');
      }
      final until = await pin.lockedUntil();
      expect(until, isNotNull, reason: 'locked after the free attempts');
      // Seconds or minutes from now on THIS phone — not three days away.
      expect(
        until!.isBefore(before.add(const Duration(days: 1))),
        isTrue,
        reason: 'the lock-out is not counted in shop time',
      );
    });
  });
}
