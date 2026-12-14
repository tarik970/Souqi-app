/// Where licensing keeps what it must not forget — in TWO places, each a
/// copy of the other: the Android Keystore (flutter_secure_storage) and the
/// `settings` table.
///
/// Two, because each can be lost alone: a Keystore entry can vanish with an
/// OS update or a lock-screen change, and the database is replaced by a
/// restore. Reading merges them so that losing either one — or putting an
/// older one back — never gains anything: the EARLIEST trial start, the
/// LATEST time seen, the NEWEST license, every used reset code, and the
/// HIGHEST count of trial invoices either copy ever saw
/// ([LicenseMemory.trialPeak]).
library;

import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../../data/repositories/settings_repository.dart';
import '../constants/settings_keys.dart';
import '../security/code_cipher.dart';
import 'clock_guard.dart';

/// What licensing remembers, apart from the activation code itself.
class LicenseMemory {
  const LicenseMemory({
    this.trialStartMs = 0,
    this.trialInvoiceBase = 0,
    this.trialPeak = 0,
    this.trialPeakAt,
    this.clock = const ClockState(),
    this.maxIssuedAt = 0,
    this.usedResets = const {},
  });

  /// When the trial began (epoch milliseconds, UTC); 0 = not begun.
  final int trialStartMs;

  /// The invoice counter when the trial began: a shop that already had
  /// invoices when licensing arrived gets thirty more, like anyone else.
  ///
  /// From app 1.4.0 it is a number in the device's OWN SERIES (the counter
  /// without its device number — the same thing on device 0), and the
  /// trial has used `series number now − this`. When the device joins a
  /// shop its series starts again at 0, and this is moved so that what was
  /// used stays used (`LicenseService.rebaseTrialInvoices`) — which makes
  /// it NEGATIVE: −12 says "twelve were used before series 0".
  final int trialInvoiceBase;

  /// THE TRIAL'S COUNT, WRITTEN DOWN AS A NUMBER (app 1.4.5): the highest
  /// count of trial invoices this device ever made, and — [trialPeakAt] —
  /// the series number its invoice counter stood at when it counted them.
  ///
  /// [trialInvoiceBase] alone is only half a count: the other half is the
  /// invoice counter, which lives in the database — and a database is
  /// REPLACED by a restore, by joining a shop, by leaving one. Put a backup
  /// from the trial's fifth invoice back and "counter − base" says five,
  /// whatever was sold since. This pair does not depend on the counter: a
  /// counter that stands BELOW [trialPeakAt] has gone back, and the count
  /// is then still [trialPeak] ([trialUsedByWitness]). The copy in the
  /// Keystore is the one a swapped database cannot take along.
  ///
  /// [trialPeakAt] null = nothing written down yet (a memory stored before
  /// 1.4.5): only the base counts.
  final int trialPeak;
  final int? trialPeakAt;

  /// How many trial invoices are used by what is written down here, with
  /// the invoice counter's series number at [series]; null when nothing is
  /// written down.
  ///
  /// A counter at or past the mark: what was counted then, and every
  /// number given since. A counter below the mark — the database was
  /// swapped for one with fewer invoices: what was counted then, no fewer.
  int? trialUsedByWitness(int series) {
    final at = trialPeakAt;
    if (at == null) return null;
    return series >= at ? trialPeak + (series - at) : trialPeak;
  }

  /// The clock guard's state.
  final ClockState clock;

  /// "Issued at" (seconds) of the newest license ever activated.
  final int maxIssuedAt;

  /// PIN reset codes already used: reset id → its "expires at" (seconds).
  final Map<int, int> usedResets;

  bool get isEmpty =>
      trialStartMs == 0 &&
      clock.isEmpty &&
      maxIssuedAt == 0 &&
      usedResets.isEmpty;

  LicenseMemory copyWith({
    int? trialStartMs,
    int? trialInvoiceBase,
    int? trialPeak,
    int? trialPeakAt,
    ClockState? clock,
    int? maxIssuedAt,
    Map<int, int>? usedResets,
  }) =>
      LicenseMemory(
        trialStartMs: trialStartMs ?? this.trialStartMs,
        trialInvoiceBase: trialInvoiceBase ?? this.trialInvoiceBase,
        trialPeak: trialPeak ?? this.trialPeak,
        trialPeakAt: trialPeakAt ?? this.trialPeakAt,
        clock: clock ?? this.clock,
        maxIssuedAt: maxIssuedAt ?? this.maxIssuedAt,
        usedResets: usedResets ?? this.usedResets,
      );

  /// Both memories as one, each fact taken from the side that gives away
  /// less.
  static LicenseMemory merge(LicenseMemory a, LicenseMemory b) {
    // The trial belongs to whoever began it first.
    final LicenseMemory trial;
    if (a.trialStartMs == 0) {
      trial = b;
    } else if (b.trialStartMs == 0) {
      trial = a;
    } else {
      trial = a.trialStartMs <= b.trialStartMs ? a : b;
    }
    // The count written down: the higher one (of two alike, the one marked
    // lower on the counter — it counts more from there). `LicenseService`
    // does not stop at this choice: at a start it asks EACH copy's own
    // pair against the counter and takes the largest answer.
    final LicenseMemory count;
    if (a.trialPeakAt == null) {
      count = b;
    } else if (b.trialPeakAt == null) {
      count = a;
    } else if (a.trialPeak != b.trialPeak) {
      count = a.trialPeak > b.trialPeak ? a : b;
    } else {
      count = a.trialPeakAt! <= b.trialPeakAt! ? a : b;
    }
    return LicenseMemory(
      trialStartMs: trial.trialStartMs,
      trialInvoiceBase: trial.trialInvoiceBase,
      trialPeak: count.trialPeak,
      trialPeakAt: count.trialPeakAt,
      clock: ClockState.newer(a.clock, b.clock),
      maxIssuedAt: a.maxIssuedAt > b.maxIssuedAt ? a.maxIssuedAt : b.maxIssuedAt,
      usedResets: {...a.usedResets, ...b.usedResets},
    );
  }

  Map<String, Object?> toJson() => {
        'v': 1,
        'trial': trialStartMs,
        'base': trialInvoiceBase,
        if (trialPeakAt != null) ...{'peak': trialPeak, 'peakAt': trialPeakAt},
        'latest': clock.latestMs,
        'last': clock.lastNowMs,
        'issued': maxIssuedAt,
        'resets': {
          for (final entry in usedResets.entries) '${entry.key}': entry.value,
        },
      };

  static LicenseMemory fromJson(Object? json) {
    if (json is! Map) return const LicenseMemory();
    int number(String key) {
      final value = json[key];
      return value is int ? value : 0;
    }

    final resets = <int, int>{};
    final raw = json['resets'];
    if (raw is Map) {
      for (final entry in raw.entries) {
        final id = int.tryParse('${entry.key}');
        final until = entry.value;
        if (id != null && until is int) resets[id] = until;
      }
    }
    final peakAt = json['peakAt'];
    final peak = number('peak');
    return LicenseMemory(
      trialStartMs: number('trial'),
      trialInvoiceBase: number('base'),
      trialPeak: peakAt is int && peak > 0 ? peak : 0,
      trialPeakAt: peakAt is int ? peakAt : null,
      clock: ClockState(latestMs: number('latest'), lastNowMs: number('last')),
      maxIssuedAt: number('issued'),
      usedResets: resets,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LicenseMemory && jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// What the two stores held when they were read.
class LoadedLicense {
  const LoadedLicense({
    required this.memory,
    required this.secureCode,
    required this.databaseCode,
    required this.secureMemory,
    required this.databaseMemory,
    required this.secureReadable,
  });

  /// Both memories merged.
  final LicenseMemory memory;

  /// The activation code each store holds (the text as stored), or null.
  final String? secureCode;
  final String? databaseCode;

  /// Each store's own memory, to see which one is behind.
  final LicenseMemory secureMemory;
  final LicenseMemory databaseMemory;

  /// False when the Keystore did not answer: nothing is written to it then.
  final bool secureReadable;
}

class LicenseStore {
  LicenseStore(this._db, this._keys);

  final Database _db;
  final SecretKeyStore _keys;

  /// The Keystore entry: `{"code": …, …the memory…}`.
  static const String keyName = 'souqi.license.v1';

  /// A random id made on the first start of a phone that has no ANDROID_ID,
  /// to stand in for it. It dies with the app's data.
  static const String installIdName = 'souqi.install_id.v1';

  Future<String?> _setting(String key) async {
    final rows = await _db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  static String? _blankToNull(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  static Object? _decode(String? text) {
    if (text == null || text.isEmpty) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  Future<LoadedLicense> load() async {
    Object? secureJson;
    var secureReadable = true;
    try {
      secureJson = _decode(await _keys.read(keyName));
    } on Object {
      secureReadable = false;
    }
    final secureMemory = LicenseMemory.fromJson(secureJson);
    final databaseMemory =
        LicenseMemory.fromJson(_decode(await _setting(SettingsKeys.licenseState)));
    return LoadedLicense(
      memory: LicenseMemory.merge(secureMemory, databaseMemory),
      secureCode: secureJson is Map ? _blankToNull(secureJson['code']) : null,
      databaseCode: _blankToNull(await _setting(SettingsKeys.licenseCode)),
      secureMemory: secureMemory,
      databaseMemory: databaseMemory,
      secureReadable: secureReadable,
    );
  }

  /// Writes the Keystore's copy. A Keystore that does not answer is not an
  /// error here: the database holds the other copy.
  Future<void> saveSecure(LicenseMemory memory, {String? code}) async {
    try {
      await _keys.write(
        keyName,
        jsonEncode({...memory.toJson(), 'code': ?code}),
      );
    } on Object {
      // The next start writes it again.
    }
  }

  /// The rows of the database's copy, for [executor] (a transaction when
  /// something else must land with them).
  static Future<void> saveDatabase(
    DatabaseExecutor executor,
    LicenseMemory memory, {
    String? code,
  }) async {
    Future<void> put(String key, String value) =>
        SettingsRepository(executor).setString(key, value);
    await put(SettingsKeys.licenseState, jsonEncode(memory.toJson()));
    if (code != null) await put(SettingsKeys.licenseCode, code);
  }

  /// The stand-in for a missing ANDROID_ID; [create] makes one when there is
  /// none yet. Null when there is none and none may be made.
  Future<String?> installId({required bool create}) async {
    try {
      final existing = _blankToNull(await _keys.read(installIdName));
      if (existing != null || !create) return existing;
      final fresh = _randomId();
      await _keys.write(installIdName, fresh);
      return fresh;
    } on Object {
      return null;
    }
  }

  static String _randomId() {
    final random = Random.secure();
    return [
      for (var i = 0; i < 16; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }
}
