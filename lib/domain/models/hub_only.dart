/// WHAT A DEVICE OF A SHOP WITH SEVERAL DEVICES REFUSES TO DO (app 1.4.0).
///
/// In phase 1.4a a CLIENT is a read copy of the whole shop plus its own cash
/// sales; everything else is changed on the Hub. The database itself refuses
/// a client's write to a Hub-only table (`local_state.ro_mask`,
/// `SyncSchema.hubOnlyError`); the repositories refuse earlier, with a
/// reason, so that the screen can say something a seller understands
/// ([HubOnlyException]). And ANY paired device — the Hub too — refuses what
/// would go around the change log: a restore, removing an archived year
/// ([PairedDeviceException]).
///
/// A standalone device — every shop that never paired — refuses nothing.
library;

import 'device_removed.dart';
import 'hub_absence.dart';

/// Why a client refused.
enum HubOnlyReason {
  /// The sale (or its correction) writes the debt ledger: something stays
  /// unpaid, a credit balance is used, a refund goes onto the account.
  credit,

  /// The sale renews a customer's account (its dates move), or the
  /// correction would move them back.
  renewal,

  /// The sale takes prepaid card codes from the stock, or the correction
  /// would void / restock them; loading codes.
  cardStock,

  /// The invoice was not made on this device: it is corrected on the Hub.
  otherDevice,

  /// The sale has already reached the Hub (app 1.4.1): correcting or
  /// voiding it — and taking back a ledger entry the Hub has — needs the
  /// Hub at the other end of the connection right now, so that two devices
  /// never correct the same paper behind each other's back.
  needsHub,

  /// Another device of the shop is correcting this very paper right now
  /// (app 1.4.2): it asked the main device first, and until its correction
  /// has arrived nobody else — the main device included — corrects it.
  beingCorrected,

  /// Deleting invoices (from the archive page, or the automatic "delete
  /// after N days"): a client keeps the copy the Hub sends it.
  deleteInvoices,

  /// This is a distributor's phone (app 2.0.7): costs, profit, suppliers and
  /// purchases never reach it. Nobody's PIN brings them.
  fieldPhone,

  /// Anything else that only the Hub changes (the catalog, customers,
  /// settings of the shop, expenses, users, deleting invoices…).
  generic,
}

/// A client was asked to change what only the Hub changes. Thrown BEFORE
/// anything is written.
class HubOnlyException implements Exception {
  const HubOnlyException([this.reason = HubOnlyReason.generic]);

  final HubOnlyReason reason;

  @override
  String toString() => 'HubOnlyException(${reason.name})';
}

/// What a paired device (Hub or client) does not do.
enum PairedRefusal {
  /// Restoring a backup: it replaces every row without a line in the change
  /// log — the other devices would never learn of it.
  restore,

  /// Archiving a year / removing archived invoices: the same.
  archive,
}

/// A device that is part of a shop with several devices was asked for
/// something that goes around the change log. "First remove the devices /
/// leave the shop."
class PairedDeviceException implements Exception {
  const PairedDeviceException(this.what);

  final PairedRefusal what;

  @override
  String toString() => 'PairedDeviceException(${what.name})';
}

/// What the database's own guard fails with (`SyncSchema.hubOnlyError` —
/// repeated here so that this file needs nothing of the data layer; a test
/// keeps the two the same).
const String hubOnlyDatabaseError = 'souqi:hub_only';

/// Whether [error] is "only the Hub changes this": the typed refusal of a
/// repository, or the database's own guard (a `DatabaseException` whose
/// text carries [hubOnlyDatabaseError]).
bool isHubOnlyError(Object? error) {
  if (error == null) return false;
  if (error is HubOnlyException) return true;
  if (error is PairedDeviceException) return false;
  return error.toString().contains(hubOnlyDatabaseError);
}

/// Whether [error] is a refusal of this file — nothing went wrong, the
/// device said no: a message for the seller, never a line in the error log.
///
/// Since app 1.4.1 also "this client has not met the main device for too
/// long" ([HubAbsentException]): the same kind of answer.
///
/// Since app 1.4.3 also "this phone was removed from the shop"
/// ([DeviceRemovedException]).
bool isDeviceRefusal(Object? error) =>
    error is PairedDeviceException ||
    error is HubAbsentException ||
    error is DeviceRemovedException ||
    isHubOnlyError(error);

/// The reason of a refusal ([HubOnlyReason.generic] for the database's own
/// guard, which knows none).
HubOnlyReason hubOnlyReasonOf(Object? error) =>
    error is HubOnlyException ? error.reason : HubOnlyReason.generic;

/// WHERE A REFUSAL NOBODY CAUGHT IS SAID OUT LOUD. The app puts a listener
/// here (`DeviceRefusalHost`, above every screen); the central error paths
/// (`reportError`, the two "uncaught error" hooks) hand a refusal to it
/// instead of writing it to the error log. No listener — the background
/// engine, a test — and nothing happens.
abstract final class DeviceRefusalNotice {
  static void Function(Object refusal)? _listener;

  /// Sets (or, with null, removes) the listener. Returns the one before.
  static void Function(Object refusal)? listen(
    void Function(Object refusal)? listener,
  ) {
    final before = _listener;
    _listener = listener;
    return before;
  }

  static void Function(Object refusal)? get listener => _listener;

  /// Hands [refusal] to the listener; true when there was one.
  static bool raise(Object refusal) {
    final listener = _listener;
    if (listener == null) return false;
    listener(refusal);
    return true;
  }
}
