/// WHAT THE HUB SHOWS AND A NEW DEVICE READS TO JOIN THE SHOP
/// (docs/sync-design.md §2.3).
///
/// As a QR code:
///
/// ```
/// souqi://pair?v=1&a=<ip,ip>&p=<port>&s=<secret>&k=<fingerprint>&h=<shop>
/// ```
///
///  - `v` — the version of this text, 1.
///  - `a` — the Hub's addresses, private IPv4 literals, at least one (a Hub
///    on Wi-Fi that also runs a hotspot has two).
///  - `p` — the port the Hub listens on.
///  - `s` — the one-time secret, 16 random bytes: the psk of the pairing
///    handshake. Seen only by a camera pointed at the Hub's screen; it is
///    what proves each side to the other. 2 minutes, single use.
///  - `k` — the first 8 bytes of the SHA-256 of the Hub's static public key.
///  - `h` — the first 8 bytes of the shop id.
///
/// `s`, `k` and `h` are in the project's Crockford base32
/// (lib/core/licensing/base32.dart): 26, 13 and 13 characters.
///
/// TYPED, for a phone without a camera: the Hub's address, and the secret
/// alone as 26 characters in groups of four ("K7QM-29XD-…"), the way the
/// shop already types activation codes. The fingerprint and the shop are
/// then unknown before the handshake — nothing is lost: it is the secret
/// that authenticates, and the Hub states both again inside the encrypted
/// link.
///
/// Pure Dart; nothing here opens a connection.
library;

import 'dart:math';
import 'dart:typed_data';

import '../licensing/base32.dart';
import 'lan.dart';

export 'lan.dart' show defaultSyncPort;

class PairingOffer {
  /// Throws [ArgumentError] for a field that could not be in a valid offer.
  PairingOffer({
    this.version = currentVersion,
    required List<String> addresses,
    this.port = defaultSyncPort,
    required List<int> secret,
    List<int>? hubKeyFingerprint,
    List<int>? shopIdPrefix,
  })  : addresses = List.unmodifiable(addresses),
        secret = Uint8List.fromList(secret),
        hubKeyFingerprint = hubKeyFingerprint == null
            ? null
            : Uint8List.fromList(hubKeyFingerprint),
        shopIdPrefix =
            shopIdPrefix == null ? null : Uint8List.fromList(shopIdPrefix) {
    final problem = _problem();
    if (problem != null) throw ArgumentError(problem);
  }

  static const int currentVersion = 1;
  static const int secretLength = 16;
  static const int fingerprintLength = 8;
  static const int shopPrefixLength = 8;

  /// More addresses than a device has interfaces is not an offer.
  static const int maxAddresses = 8;

  static const String _prefix = 'souqi://pair?';

  final int version;

  /// The Hub's addresses as IPv4 literals, to be tried in order.
  final List<String> addresses;

  final int port;

  /// The one-time secret (16 bytes).
  final Uint8List secret;

  /// The first 8 bytes of the SHA-256 of the Hub's static public key; null
  /// in the typed form.
  final Uint8List? hubKeyFingerprint;

  /// The first 8 bytes of the shop id; null in the typed form.
  final Uint8List? shopIdPrefix;

  /// A new one-time secret. [random] must be a secure source outside tests.
  static Uint8List newSecret([Random? random]) {
    final source = random ?? Random.secure();
    final secret = Uint8List(secretLength);
    for (var i = 0; i < secret.length; i++) {
      secret[i] = source.nextInt(256);
    }
    return secret;
  }

  String? _problem() {
    if (version != currentVersion) return 'version $version';
    if (addresses.isEmpty || addresses.length > maxAddresses) {
      return '${addresses.length} addresses';
    }
    for (final address in addresses) {
      if (LanAddress.parsePrivate(address) == null) {
        return 'not a private IPv4 address: $address';
      }
    }
    if (port < 1 || port > 65535) return 'port $port';
    if (secret.length != secretLength) return 'a secret is 16 bytes';
    final fingerprint = hubKeyFingerprint;
    if (fingerprint != null && fingerprint.length != fingerprintLength) {
      return 'a key fingerprint is 8 bytes';
    }
    final shop = shopIdPrefix;
    if (shop != null && shop.length != shopPrefixLength) {
      return 'a shop id prefix is 8 bytes';
    }
    return null;
  }

  /// The text of the QR code. Only an offer that knows the Hub's key
  /// fingerprint and the shop has one.
  String toQrText() {
    final fingerprint = hubKeyFingerprint;
    final shop = shopIdPrefix;
    if (fingerprint == null || shop == null) {
      throw StateError('a typed offer has no QR text');
    }
    return '${_prefix}v=$version'
        '&a=${addresses.join(',')}'
        '&p=$port'
        '&s=${base32Encode(secret)}'
        '&k=${base32Encode(fingerprint)}'
        '&h=${base32Encode(shop)}';
  }

  /// The secret as it is typed: 26 characters in groups of four.
  String get typedCode => groupCodeText(base32Encode(secret));

  /// The offer in a scanned QR text; null for anything that
  /// [toQrText] could not have written — another kind of QR code, a field
  /// missing, twice or unknown, an address that is not a private IPv4
  /// literal, a port out of range, a wrong length.
  static PairingOffer? parse(String text) {
    final trimmed = text.trim();
    if (!trimmed.startsWith(_prefix)) return null;
    final fields = <String, String>{};
    for (final part in trimmed.substring(_prefix.length).split('&')) {
      final equals = part.indexOf('=');
      if (equals <= 0) return null;
      final key = part.substring(0, equals);
      if (!_keys.contains(key) || fields.containsKey(key)) return null;
      fields[key] = part.substring(equals + 1);
    }
    if (fields.length != _keys.length) return null;
    if (fields['v'] != '$currentVersion') return null;

    final addresses = fields['a']!.split(',');
    final port = _parsePort(fields['p']!);
    final secret = _decode(fields['s']!, secretLength);
    final fingerprint = _decode(fields['k']!, fingerprintLength);
    final shop = _decode(fields['h']!, shopPrefixLength);
    if (port == null || secret == null || fingerprint == null || shop == null) {
      return null;
    }
    return _build(
      addresses: addresses,
      port: port,
      secret: secret,
      hubKeyFingerprint: fingerprint,
      shopIdPrefix: shop,
    );
  }

  static const Set<String> _keys = {'v', 'a', 'p', 's', 'k', 'h'};

  /// The offer from what was typed: the Hub's [address] as shown on its
  /// screen, the [port] when the Hub shows another than the usual one, and
  /// the 26-character [code].
  ///
  /// Forgiving the way the activation code is: spaces, dashes and lower
  /// case do not matter, O is read as 0, I and L as 1, Arabic-Indic digits
  /// as digits. Null when it still is not an address and a code.
  static PairingOffer? fromTyped({
    required String address,
    int port = defaultSyncPort,
    required String code,
  }) {
    final secret = _decode(normalizeCodeText(code), secretLength);
    if (secret == null) return null;
    return _build(
      addresses: [_typedAddress(address)],
      port: port,
      secret: secret,
    );
  }

  static PairingOffer? _build({
    required List<String> addresses,
    required int port,
    required Uint8List secret,
    Uint8List? hubKeyFingerprint,
    Uint8List? shopIdPrefix,
  }) {
    try {
      return PairingOffer(
        addresses: addresses,
        port: port,
        secret: secret,
        hubKeyFingerprint: hubKeyFingerprint,
        shopIdPrefix: shopIdPrefix,
      );
    } on ArgumentError {
      return null;
    }
  }

  /// A typed address without the spaces a keyboard adds and with
  /// Arabic-Indic digits as digits. Whether it IS an address is decided by
  /// the constructor.
  static String _typedAddress(String input) {
    final out = StringBuffer();
    for (final rune in input.runes) {
      var c = rune;
      if (c >= 0x0660 && c <= 0x0669) c = 0x30 + (c - 0x0660);
      if (c >= 0x06F0 && c <= 0x06F9) c = 0x30 + (c - 0x06F0);
      // Spaces, and the invisible direction marks of a right-to-left field.
      if (c == 0x20 || c == 0xA0 || c == 0x09) continue;
      if (c == 0x200E || c == 0x200F || (c >= 0x202A && c <= 0x202E)) continue;
      out.writeCharCode(c);
    }
    return out.toString();
  }

  static int? _parsePort(String text) {
    if (!_portText.hasMatch(text)) return null;
    final port = int.parse(text);
    return port >= 1 && port <= 65535 ? port : null;
  }

  static final RegExp _portText = RegExp(r'^[1-9][0-9]{0,4}$');

  static Uint8List? _decode(String text, int length) {
    final bytes = base32Decode(text);
    return bytes != null && bytes.length == length ? bytes : null;
  }
}
