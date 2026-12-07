import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../domain/models/hub_only.dart';
import '../../core/utils/shop_clock.dart';

/// Typed access to the `settings` key/value table.
class SettingsRepository {
  SettingsRepository(this._db);

  final DatabaseExecutor _db;

  /// Raw value, or null when the key is absent.
  Future<String?> getStringOrNull(String key) async {
    final rows = await _db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
  }

  /// Value with fallback to [SettingsKeys.defaults], then [fallback].
  Future<String> getString(String key, {String fallback = ''}) async {
    return await getStringOrNull(key) ??
        SettingsKeys.defaults[key] ??
        fallback;
  }

  Future<int> getInt(String key, {int fallback = 0}) async {
    final raw = await getString(key, fallback: '$fallback');
    return int.tryParse(raw) ?? fallback;
  }

  Future<bool> getBool(String key, {bool fallback = false}) async {
    final raw = await getString(key, fallback: fallback ? '1' : '0');
    return raw == '1' || raw == 'true';
  }

  // A SETTING'S ROW IS NEVER REPLACED (schema version 13): `INSERT OR
  // REPLACE` deletes the row and makes a new one — with a new uuid and
  // version 1, and no trace of the old one. A new key is inserted, an
  // existing one is updated, and one that already holds the value is left
  // alone (no new version, no line in the change log).
  static const String _insertSql =
      'INSERT OR IGNORE INTO settings (key, value, updated_at) '
      'VALUES (?, ?, ?)';
  static const String _updateSql =
      'UPDATE settings SET value = ?, updated_at = ? '
      'WHERE key = ? AND value != ?';

  Future<void> setString(String key, String value) async {
    final now = ShopClock.now().toUtc().millisecondsSinceEpoch;
    try {
      await _db.rawInsert(_insertSql, [key, value, now]);
      // Changes nothing when the row was just made, or already said so.
      await _db.rawUpdate(_updateSql, [value, now, key, value]);
    } on DatabaseException catch (error) {
      if (!isHubOnlyError(error)) rethrow;
      await _writeOnClient({key: value}, now);
    }
  }

  /// THE DATABASE REFUSED ([isHubOnlyError]): this device is a CLIENT of a
  /// shop (app 1.4a) and [values] holds a setting of the SHOP, which only
  /// the Hub changes. What is this device's own in [values] (its device and
  /// printer settings, `SettingsKeys.scopeOf`) is written all the same — a
  /// form that saves both kinds at once does not lose the printer because
  /// of the shop's header. A shop setting that is only being written back
  /// as it is (the stored value, or the default while nothing is stored) is
  /// no change and passes in silence; one that would really change throws
  /// [HubOnlyException] — after the device's own were saved.
  ///
  /// Never reached on a device that is not a client: nothing refuses there.
  Future<void> _writeOnClient(Map<String, String> values, int now) async {
    var refused = false;
    for (final MapEntry(:key, :value) in values.entries) {
      if (SettingsKeys.scopeOf(key) != SettingScope.shop) {
        await _db.rawInsert(_insertSql, [key, value, now]);
        await _db.rawUpdate(_updateSql, [value, now, key, value]);
        continue;
      }
      final current =
          await getStringOrNull(key) ?? SettingsKeys.defaults[key] ?? '';
      if (current != value) refused = true;
    }
    if (refused) throw const HubOnlyException();
  }

  /// Every stored key with its raw value. Keys the user never changed are
  /// absent; callers layer [SettingsKeys.defaults] underneath.
  Future<Map<String, String>> getAll() async {
    final rows = await _db.query('settings', columns: ['key', 'value']);
    return {
      for (final row in rows) row['key'] as String: row['value'] as String,
    };
  }

  /// Writes several keys in one batch.
  Future<void> setMany(Map<String, String> values) async {
    if (values.isEmpty) return;
    final now = ShopClock.now().toUtc().millisecondsSinceEpoch;
    final batch = _db.batch();
    for (final entry in values.entries) {
      batch.rawInsert(_insertSql, [entry.key, entry.value, now]);
      batch.rawUpdate(_updateSql, [entry.value, now, entry.key, entry.value]);
    }
    try {
      await batch.commit(noResult: true);
    } on DatabaseException catch (error) {
      if (!isHubOnlyError(error)) rethrow;
      await _writeOnClient(values, now);
    }
  }

  Future<void> setInt(String key, int value) => setString(key, '$value');

  Future<void> setBool(String key, bool value) =>
      setString(key, value ? '1' : '0');

  Future<void> remove(String key) async {
    await _db.delete('settings', where: 'key = ?', whereArgs: [key]);
  }
}
