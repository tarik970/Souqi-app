import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/utils/normalize.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/stock.dart';
import '../../domain/models/voucher.dart';
import 'audit_repository.dart';
import 'settings_repository.dart';
import 'stock_ledger.dart';
import 'stock_repository.dart';

/// Why a change of the places was refused.
enum LocationRefusal {
  /// Another place has that name.
  nameTaken,

  /// No name.
  noName,

  /// A device sells from it ([LocationException.devices] names them).
  inUse,

  /// The shop itself and "on the way" are never switched off.
  fixed,
}

class LocationException implements Exception {
  const LocationException(this.refusal, {this.devices = const []});

  final LocationRefusal refusal;
  final List<String> devices;

  @override
  String toString() => 'LocationException(${refusal.name})';
}

/// SEVERAL LOCATIONS (app 2.0.2, docs/inventory-design.md §3): the switch,
/// the warehouses and vans, and where each device sells from. All of it the
/// shop's choice, made on the MAIN DEVICE only; it travels. A place is
/// switched off, never deleted.
class LocationRepository {
  LocationRepository(this._db);

  final Database _db;

  // ---- The switch ----------------------------------------------------------

  /// ON: the hidden place "on the way" is made (its id calculated from the
  /// shop's, so that two main devices make one), and from now on a device
  /// given a place of its own sells from it.
  Future<void> switchOn({String? approvedBy}) => _db.transaction((txn) async {
        await _mainOnly(txn);
        if (await StockLedger.switchedOnAt(txn) == null) {
          throw StateError('several locations need stock');
        }
        await StockRepository.makeShop(txn);
        await makeTransit(txn);
        await SettingsRepository(txn)
            .setString(SettingsKeys.multiLocationEnabled, '1');
        await _log(txn, {'several': 1, 'approved_by': approvedBy});
      });

  /// OFF: every device sells from the shop again, and no screen names a
  /// place. Nothing is deleted; goods on the way stay on the way.
  Future<void> switchOff({String? approvedBy}) => _db.transaction((txn) async {
        await _mainOnly(txn);
        await SettingsRepository(txn)
            .setString(SettingsKeys.multiLocationEnabled, '0');
        await _log(txn, {'several': 0, 'approved_by': approvedBy});
      });

  /// Whether the shop has several places — its own switch.
  static Future<bool> isOn(DatabaseExecutor db) =>
      StockLedger.severalPlaces(db);

  /// "On the way", made when there is none.
  static Future<int> makeTransit(DatabaseExecutor db) async {
    final there =
        await db.rawQuery('SELECT ${StockLedger.transitLocationSql} AS id');
    if (there.first['id'] case final int id) return id;
    final state = await db.query('local_state', columns: ['shop_id'], limit: 1);
    return db.insert('stock_locations', {
      'uuid': StockIds.transitLocation(
        state.isEmpty ? null : state.first['shop_id'] as Uint8List?,
      ),
      'kind': StockLocation.transit,
      'needs_receipt': 0,
    });
  }

  // ---- Reading -------------------------------------------------------------

  /// Every place a person can choose — the shop first, then by the order
  /// they were made in; never "on the way". [all]: the switched-off ones
  /// too.
  Future<List<StockLocation>> places({bool all = false}) async => [
        for (final row in await _db.query(
          'stock_locations',
          where: "kind != 'TRANSIT'${all ? '' : ' AND is_active = 1'}",
          orderBy: "kind = 'SHOP' DESC, sort_order, id",
        ))
          StockLocation.fromMap(row),
      ];

  /// "On the way"; null when the shop never had several places.
  Future<StockLocation?> transit() async {
    final rows = await _db.rawQuery(
      'SELECT * FROM stock_locations WHERE id = '
      '${StockLedger.transitLocationSql}',
    );
    return rows.isEmpty ? null : StockLocation.fromMap(rows.first);
  }

  /// Where each device of the shop sells from: device number → its place
  /// (null = the shop).
  Future<Map<int, int?>> deviceLocations() async => {
        for (final row in await _db.query(
          'devices',
          columns: ['device_no', 'location_id'],
          where: 'revoked_at IS NULL',
        ))
          row['device_no']! as int: row['location_id'] as int?,
      };

  // ---- Changing ------------------------------------------------------------

  /// A NEW PLACE: a warehouse, or a van. A van sells only what it holds,
  /// and receives what it is sent (Q18); a warehouse beside the shop takes
  /// a transfer in one step. Returns its id.
  Future<int> add({
    required String name,
    required String kind,
    bool? needsReceipt,
    BelowZero? belowZero,
    String? approvedBy,
  }) =>
      _db.transaction((txn) async {
        await _mainOnly(txn);
        final clean = await _name(txn, name);
        final isVan = kind == StockLocation.van;
        final last = await txn.rawQuery(
          'SELECT COALESCE(MAX(sort_order), 0) AS n FROM stock_locations',
        );
        final id = await txn.insert('stock_locations', {
          'name': clean,
          'kind': isVan ? StockLocation.van : StockLocation.warehouse,
          'needs_receipt': (needsReceipt ?? isVan) ? 1 : 0,
          'below_zero':
              (belowZero ?? (isVan ? BelowZero.forbid : BelowZero.warn)).db,
          'sort_order': (last.first['n']! as int) + 1,
        });
        await _log(txn, {
          'added': clean,
          'kind': isVan ? StockLocation.van : StockLocation.warehouse,
          'approved_by': approvedBy,
        }, id);
        return id;
      });

  Future<void> rename(int id, String name, {String? approvedBy}) =>
      _db.transaction((txn) async {
        await _mainOnly(txn);
        final clean = await _name(txn, name, except: id);
        final was = await _row(txn, id);
        if (was == null || was.name == clean) return;
        await txn.update(
          'stock_locations',
          {'name': clean},
          where: 'id = ?',
          whereArgs: [id],
        );
        await _log(
          txn,
          {'renamed': clean, 'was': was.name, 'approved_by': approvedBy},
          id,
        );
      });

  /// "Receive with confirmation": goods sent here wait on the way until
  /// somebody here says what came (Q18: on for vans, off for a warehouse
  /// beside the shop). For transfers sent from now on.
  Future<void> setNeedsReceipt(int id, bool on, {String? approvedBy}) =>
      _db.transaction((txn) async {
        await _mainOnly(txn);
        final changed = await txn.update(
          'stock_locations',
          {'needs_receipt': on ? 1 : 0},
          where: "id = ? AND needs_receipt != ? AND kind != 'TRANSIT'",
          whereArgs: [id, on ? 1 : 0],
        );
        if (changed == 0) return;
        await _log(
          txn,
          {'receipt': on ? 1 : 0, 'name': (await _row(txn, id))?.name},
          id,
        );
      });

  /// A place switched off (or on again). Off is refused for the shop, and
  /// while a device sells from it. Its goods and its history stay.
  Future<void> setActive(int id, bool on, {String? approvedBy}) =>
      _db.transaction((txn) async {
        await _mainOnly(txn);
        final place = await _row(txn, id);
        if (place == null || place.isActive == on) return;
        if (!on) {
          if (place.isShop || place.isTransit) {
            throw const LocationException(LocationRefusal.fixed);
          }
          final users = await txn.query(
            'devices',
            columns: ['name', 'device_no'],
            where: 'location_id = ? AND revoked_at IS NULL',
            whereArgs: [id],
          );
          if (users.isNotEmpty) {
            throw LocationException(
              LocationRefusal.inUse,
              devices: [
                for (final row in users)
                  (row['name'] as String?)?.trim().isNotEmpty == true
                      ? row['name']! as String
                      : '#${row['device_no']}',
              ],
            );
          }
        }
        await txn.update(
          'stock_locations',
          {'is_active': on ? 1 : 0},
          where: 'id = ?',
          whereArgs: [id],
        );
        await _log(
          txn,
          {'active': on ? 1 : 0, 'name': place.name, 'approved_by': approvedBy},
          id,
        );
      });

  /// WHERE DEVICE [deviceNo] SELLS FROM: [locationId], or (null) the shop.
  /// A link from the device to the place: a van can change its phone, and a
  /// phone its van. Nothing in the past moves.
  Future<void> setDeviceLocation(
    int deviceNo,
    int? locationId, {
    String? approvedBy,
  }) =>
      _db.transaction((txn) async {
        await _mainOnly(txn);
        String? name = '';
        int? place;
        if (locationId != null) {
          final row = await _row(txn, locationId);
          if (row == null || !row.isActive || row.isTransit) {
            throw const LocationException(LocationRefusal.fixed);
          }
          // The shop itself is written as "the shop": nothing.
          if (!row.isShop) {
            place = row.id;
            name = row.name;
          }
        }
        final changed = await txn.update(
          'devices',
          {'location_id': place},
          where: 'device_no = ? AND location_id IS NOT ?',
          whereArgs: [deviceNo, place],
        );
        if (changed == 0) return;
        final device = await txn.query(
          'devices',
          columns: ['name'],
          where: 'device_no = ?',
          whereArgs: [deviceNo],
          limit: 1,
        );
        await _log(txn, {
          'device': deviceNo,
          'device_name': device.isEmpty ? null : device.first['name'],
          'place': name,
          'approved_by': approvedBy,
        });
      });

  // ---- Helpers -------------------------------------------------------------

  static Future<StockLocation?> _row(DatabaseExecutor db, int id) async {
    final rows = await db.query(
      'stock_locations',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : StockLocation.fromMap(rows.first);
  }

  static Future<String> _name(
    DatabaseExecutor db,
    String name, {
    int? except,
  }) async {
    final clean = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (clean.isEmpty) throw const LocationException(LocationRefusal.noName);
    final wanted = normalizeName(clean);
    for (final row in await db.query(
      'stock_locations',
      columns: ['id', 'name'],
      where: "kind != 'TRANSIT' AND name != ''",
    )) {
      if (row['id'] == except) continue;
      if (normalizeName(row['name']! as String) == wanted) {
        throw const LocationException(LocationRefusal.nameTaken);
      }
    }
    return clean;
  }

  static Future<void> _mainOnly(DatabaseExecutor db) async {
    if (!await StockLedger.isMain(db)) throw const HubOnlyException();
  }

  static Future<void> _log(
    DatabaseExecutor db,
    Map<String, Object?> details, [
    int? id,
  ]) =>
      AuditRepository(db).log(
        AuditAction.stockLocation,
        entityType: id == null ? 'settings' : 'location',
        entityId: id,
        details: details,
      );
}
