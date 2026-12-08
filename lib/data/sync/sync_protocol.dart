import 'dart:convert';
import 'dart:typed_data';

/// THE WORDS TWO DEVICES OF ONE SHOP EXCHANGE (app 1.4.0), on top of
/// `SyncMessage` (lib/core/sync/link.dart). Everything here is JSON.
abstract final class SyncProtocol {
  /// Goes up when a device speaking the older version could misunderstand
  /// the newer one. Two devices with different numbers do not sync; both
  /// say "update the app".
  ///
  /// 1 = app 1.4.0 (a client only takes). 2 = app 1.4.1: a client sends
  /// its own work up (`push` / `pushAck`), and is not sent its own rows
  /// back. A 1.4.0 Hub would not understand a push and a 1.4.0 client
  /// would never upload — so the two do not talk until both are updated;
  /// each goes on selling meanwhile, and what a client made waits on it.
  ///
  /// 3 = app 1.4.2: a client sells card codes the Hub handed it, asks the
  /// Hub for their secrets, for its number prefix and before it corrects a
  /// paper the Hub has (`ask` / `answer`), and sends changes of card codes
  /// up. A 1.4.1 Hub would refuse those rows and a 1.4.1 client would not
  /// know its prefix is the Hub's to give — the two do not talk until both
  /// are updated ("update the app" on both).
  static const int version = 3;

  /// How many bytes of the shop's copy one message carries.
  static const int snapshotChunkBytes = 192 * 1024;
}

/// Why a device will not talk to another — the `reason` of a
/// `SyncMessageType.refused` or `pairRefuse`. THE NAMES ARE THE WIRE
/// FORMAT.
enum SyncRefusal {
  /// The device was removed from the shop by its owner.
  revoked,

  /// The Hub does not know this device (it was never added, or its adding
  /// was not completed).
  unknownDevice,

  /// The device belongs to another shop.
  wrongShop,

  /// The two apps cannot sync with each other: one of them is older.
  version,

  /// The device asked for changes the Hub no longer keeps: it needs a whole
  /// copy of the shop again.
  behind,

  /// The shop already has as many devices as its licence allows.
  full,

  /// The device that was asked is not a shop's main device.
  notHub,

  /// The owner said no on the Hub (or did not answer in time).
  declined,

  /// Anything else — an unreadable message, a step out of place.
  protocol;

  static SyncRefusal parse(Object? name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return SyncRefusal.protocol;
  }
}

/// The other device refused ([reason]); [details] is what it said with it
/// (its app version, the line its log starts at…).
class SyncRefusedException implements Exception {
  const SyncRefusedException(this.reason, [this.details = const {}]);

  final SyncRefusal reason;
  final Map<String, Object?> details;

  @override
  String toString() => 'SyncRefusedException(${reason.name})';
}

/// A device asking to be added to a shop.
class PairRequest {
  const PairRequest({
    required this.installId,
    required this.name,
    required this.publicKey,
    required this.appVersion,
    required this.schemaVersion,
    this.model = '',
    this.licenseId,
    this.protocol = SyncProtocol.version,
  });

  factory PairRequest.fromJson(Map<String, Object?> json) => PairRequest(
        installId: json['install']! as String,
        name: (json['name'] as String?) ?? '',
        publicKey: base64Decode(json['key']! as String),
        appVersion: (json['app'] as String?) ?? '',
        schemaVersion: json['schema']! as int,
        model: (json['model'] as String?) ?? '',
        licenseId: json['license'] as int?,
        protocol: (json['v'] as int?) ?? 0,
      );

  final String installId;

  /// What the owner called the device ("Counter 2"); may be ''.
  final String name;

  /// The device's static public key (32 bytes): from now on it is how the
  /// Hub recognises it.
  final Uint8List publicKey;
  final String appVersion;
  final int schemaVersion;
  final String model;
  final int? licenseId;
  final int protocol;

  Map<String, Object?> toJson() => {
        'v': protocol,
        'install': installId,
        'name': name,
        'key': base64Encode(publicKey),
        'app': appVersion,
        'schema': schemaVersion,
        'model': model,
        'license': ?licenseId,
      };
}

/// The Hub's yes: what the new device is in the shop.
class PairGrant {
  const PairGrant({
    required this.shopId,
    required this.deviceNo,
    required this.epoch,
    required this.hubKey,
    required this.hubName,
    required this.shopName,
    this.prefix = '',
  });

  factory PairGrant.fromJson(Map<String, Object?> json) => PairGrant(
        shopId: base64Decode(json['shop']! as String),
        deviceNo: json['no']! as int,
        epoch: (json['epoch'] as int?) ?? 1,
        hubKey: base64Decode(json['hub_key']! as String),
        hubName: (json['hub_name'] as String?) ?? '',
        shopName: (json['shop_name'] as String?) ?? '',
        prefix: (json['prefix'] as String?) ?? '',
      );

  final Uint8List shopId;

  /// The device's number in the shop: what makes its document numbers its
  /// own.
  final int deviceNo;
  final int epoch;

  /// The Hub's static public key (32 bytes).
  final Uint8List hubKey;
  final String hubName;
  final String shopName;

  /// The number prefix the Hub suggests for the device ('' = none).
  final String prefix;

  Map<String, Object?> toJson() => {
        'shop': base64Encode(shopId),
        'no': deviceNo,
        'epoch': epoch,
        'hub_key': base64Encode(hubKey),
        'hub_name': hubName,
        'shop_name': shopName,
        'prefix': prefix,
      };
}
