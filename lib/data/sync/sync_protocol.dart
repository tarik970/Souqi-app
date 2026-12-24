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
  ///
  /// 4 = app 1.4.3: a device that was removed hands in everything it had not
  /// sent before it is refused for good (a hello answered with `handin`), a
  /// device corrects another device's invoice with the Hub's yes, renews
  /// accounts, and follows the Hub when it moves or is replaced by another
  /// device (`reconcile`). A 1.4.2 Hub would refuse those rows and a 1.4.2
  /// client would not hand its work in — the two do not talk until both are
  /// updated ("update the app" on both); each goes on selling meanwhile.
  ///
  /// 5 = app 1.4.4: an old main device that was REPLACED by a promote hands
  /// in like a removed device and is retired. On the wire: the promoted
  /// device's greeting of it is unchanged (`hub`, `replaces`); the answer
  /// `handin` to a former main device carries `strike` (the line of its log
  /// the promoted device had), `strike_epoch` (the epoch of that log) and
  /// `skip` (devices whose lines it does not send); the hand-in session
  /// answers `givekey` (its card key, pool and state) before `retire`; a
  /// counter's `hello` says which device it follows and where (`main`,
  /// `main_at`). A 1.4.3 main device would not answer `givekey` in a
  /// hand-in and would wait for a demote that never comes; a 1.4.3 old main
  /// device would wait for the owner's tap and reconcile instead of handing
  /// in — the two do not talk until both are updated.
  ///
  /// 6 = app 1.4.5: PERMISSIONS V2. The messages are the ones of 5 — what
  /// the rows MEAN changed. `roles.permissions` carries nine new
  /// permissions, how much of each list a role sees (`scope.<list>=…`) and
  /// the mark `@v2`; several old names cover less than they did
  /// (`sellOnCredit` is no longer a part payment, `manageProducts` no
  /// longer adding a product or changing a price, `shifts` no longer
  /// closing one…), and the shop's settings carry "other devices can add
  /// products and change prices". A 1.4.4 counter would read a 1.4.5 role
  /// as if nothing had changed — allowing what the owner has just taken
  /// away, showing every invoice to a cashier who may see their own — and
  /// a 1.4.4 main device would hand a 1.4.5 counter roles it must guess
  /// the meaning of. The two do not talk until both are updated ("update
  /// the app" on both); each goes on selling meanwhile.
  ///
  /// 7 = app 1.4.6: a counter asks the main device before it saves a payment
  /// (`ask` `pay`: what does the customer owe right now; the main device
  /// answers with every payment it has said yes to counted in); the answer
  /// to a claim on a paper that is already reversed is `done` with the
  /// device that did it (`by`); `roles.permissions` carries
  /// `correctOthers` and the mark `@v2.1`. A 1.4.5 main device would not
  /// answer `pay` — a payment over the debt would be saved unasked again —
  /// and a 1.4.5 counter would return other users' sales without the
  /// permission. The two do not talk until both are updated ("update the
  /// app" on both); each goes on selling meanwhile.
  ///
  /// 8 = app 2.0.0: STOCK (schema 15, docs/inventory-design.md). The messages
  /// are the ones of 7. The rows of sixteen new tables travel, the movements
  /// of a sale inside the batch of the sale, and `roles.permissions` carries
  /// the stock permissions and the mark `@v2.2`. A 1.4 device does not know
  /// the tables and would leave their rows out; a 1.4 counter would sell
  /// without taking anything from the stock. The two do not talk until both
  /// are updated ("update the app" on both); each goes on selling meanwhile.
  ///
  /// 9 = app 2.0.1: PURCHASES. No new message and no new table (schema 15 has
  /// them all). What the rows MEAN changed: a sale on a counter is costed by
  /// the moving average every device works out from the deliveries — a 2.0.0
  /// counter would go on saving the old cost with every sale —,
  /// `roles.permissions` carries the three permissions of purchases and the
  /// mark `@v2.3`, which a 2.0.0 device would drop with the next change of
  /// the role, a claim may be for a purchase (`pur`), which a 2.0.0 main
  /// device answers with "unknown", counters make product groups, and a void
  /// of a purchase is final. The two do not talk until both are updated
  /// ("update the app" on both); each goes on selling meanwhile.
  ///
  /// 10 = app 2.0.2: SEVERAL LOCATIONS. No new message and no new table
  /// (schema 15 has them all). A device may ask `xfer` (before it receives
  /// a transfer), which a 2.0.1 main device answers with "unknown"; the main
  /// device takes a second paper about a transfer back (REVERSAL movements
  /// that name a paper of a transfer); a device's place
  /// (`devices.location_id`) and the shop's switch `multi_location_enabled`
  /// decide where it sells from, which a 2.0.1 counter ignores;
  /// `roles.permissions` carries two new permissions, the stock scope and
  /// the mark `@v2.4`; an applied stocktake is final. The two do not talk
  /// until both are updated ("update the app" on both); each goes on selling
  /// meanwhile.
  ///
  /// 11 = app 2.0.4: THE ACTIVITY LOG. No new message and no new table, but
  /// schema 16: a line of `audit_log` carries the customer, the amount and
  /// what it is looked up by; everything a person does is a line now, most of
  /// them of actions a 2.0.3 device has no words for; `roles.permissions`
  /// carries `viewActivityLog` and its scope; and a
  /// purchase the main device voided without its missing part takes that part
  /// back when it comes (a 2.0.3 device would keep it). The two do not talk
  /// until both are updated ("update the app" on both); each goes on selling
  /// meanwhile.
  ///
  /// 12 = app 2.0.5. No new message, no new table, schema 16. What the rows
  /// MEAN changed: two suppliers may be one (the main device moves what a
  /// counter wrote on the one that was merged away, and the entries that
  /// carry a balance over name the bill they are for — a 2.0.4 device would
  /// call that bill paid); a stocktake may be opened on a counter, and the
  /// lines of a second count say 0 of the first; a line of a sale may take
  /// from a place of its own; `roles.permissions` carries `openDrawer` and
  /// the mark `@v2.5`; the drawer, the merge and "Correct anyway" are lines
  /// of the activity log a 2.0.4 device has no words for. The two do not
  /// talk until both are updated ("update the app" on both); each goes on
  /// selling meanwhile.
  ///
  /// 13 = app 2.0.6: WHAT TO ORDER. No new message, but schema 17: two new
  /// tables (`purchase_orders`, `purchase_order_items`), which a counter
  /// writes too; a purchase line names the order line it was received for; a
  /// count carries the date on the packages; and a count can be taken back (a
  /// REVERSAL that names it, also of quantity 0) — a 2.0.5 device would
  /// refuse such a row and keep the count. The two do not talk until both are
  /// updated ("update the app" on both); each goes on selling meanwhile.
  ///
  /// 14 = app 2.0.7: THE FIELD COPY, and schema 18. No new message; the
  /// greeting and the grant say whether the device is a field phone
  /// (`field`), and to such a device columns, rows and whole tables are not
  /// sent (`FieldCopy`) — a 2.0.6 counter would take a missing cost for a
  /// product that has none and send it back; a 2.0.6 main device would send
  /// everything. The stock movements of an archived year are added up in two
  /// new tables (`archived_stock`, `archived_costs`), which a 2.0.6 device
  /// does not know: its stock would be wrong by a year's sales. The two do
  /// not talk until both are updated ("update the app" on both); each goes on
  /// selling meanwhile.
  static const int version = 14;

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

  /// The device that was asked is no longer the shop's main device: the
  /// device that asks knows a newer one (its `epoch` is higher — app
  /// 1.4.3, `reconcile.dart`). Said by whichever of the two notices first;
  /// the details carry the `epoch` of the one that says it.
  stale,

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
    this.follow,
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
        follow: switch (json['follow']) {
          final Map follow => FollowClaim.fromJson(follow.cast()),
          _ => null,
        },
      );

  /// A DEVICE OF THE SHOP THAT FOLLOWS A NEW MAIN DEVICE (app 1.4.3), over
  /// that device's one-time code: who it already is in the shop. Null for a
  /// phone that joins.
  final FollowClaim? follow;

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
        'follow': ?follow?.toJson(),
      };
}

/// What a device that follows a new main device says it is in the shop
/// ([PairRequest.follow]): its number, its `devices` row (by uuid), its
/// number prefix and the shop.
class FollowClaim {
  const FollowClaim({
    required this.deviceNo,
    required this.rowUuid,
    required this.prefix,
    required this.shopId,
  });

  factory FollowClaim.fromJson(Map<String, Object?> json) => FollowClaim(
        deviceNo: json['no']! as int,
        rowUuid: base64Decode(json['row']! as String),
        prefix: (json['prefix'] as String?) ?? '',
        shopId: base64Decode(json['shop']! as String),
      );

  final int deviceNo;
  final Uint8List rowUuid;
  final String prefix;
  final Uint8List shopId;

  Map<String, Object?> toJson() => {
        'no': deviceNo,
        'row': base64Encode(rowUuid),
        'prefix': prefix,
        'shop': base64Encode(shopId),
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
    this.starts,
    this.name,
    this.field = false,
    this.hub,
  });

  factory PairGrant.fromJson(Map<String, Object?> json) => PairGrant(
        shopId: base64Decode(json['shop']! as String),
        deviceNo: json['no']! as int,
        epoch: (json['epoch'] as int?) ?? 1,
        hubKey: base64Decode(json['hub_key']! as String),
        hubName: (json['hub_name'] as String?) ?? '',
        shopName: (json['shop_name'] as String?) ?? '',
        prefix: (json['prefix'] as String?) ?? '',
        starts: switch (json['starts']) {
          final Map starts => {
              for (final MapEntry(:key, :value) in starts.entries)
                if (value is int) '$key': value,
            },
          _ => null,
        },
        name: json['name'] as String?,
        field: json['field'] == 1,
        hub: switch (json['hub']) {
          final Map row => row.cast<String, Object?>(),
          _ => null,
        },
      );

  /// THE MAIN DEVICE'S OWN ROW of the list of devices (app 2.0.7), for a
  /// counter that follows it over its code: that one may never have heard of
  /// it (`HubChange.followOver`).
  final Map<String, Object?>? hub;

  /// THE DEVICE IS A FIELD PHONE (app 2.0.7, `FieldCopy`): the copy it is
  /// about to get, and everything after it, is the reduced one.
  final bool field;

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

  /// A NEW PHONE THAT REPLACES A DEVICE (app 1.4.3): the first number of
  /// each of its series (counter name → number in the series) — its papers
  /// go on above the replaced device's, under the same prefix. Null for an
  /// ordinary new device.
  final Map<String, int>? starts;

  /// A NEW PHONE THAT REPLACES A DEVICE: the replaced device's name, which
  /// it takes (null for an ordinary new device).
  final String? name;

  Map<String, Object?> toJson() => {
        'shop': base64Encode(shopId),
        'no': deviceNo,
        'epoch': epoch,
        'hub_key': base64Encode(hubKey),
        'hub_name': hubName,
        'shop_name': shopName,
        'prefix': prefix,
        'starts': ?starts,
        'name': ?name,
        if (field) 'field': 1,
        'hub': ?hub,
      };
}
