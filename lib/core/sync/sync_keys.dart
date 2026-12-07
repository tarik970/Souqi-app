/// THIS DEVICE'S OWN KEY for the sync (docs/sync-design.md §2.4).
///
/// One X25519 key pair per device, made on first use and then always the
/// same. Its public half is what the Hub stores at pairing (and the client
/// stores of the Hub); the private half proves, in every later handshake,
/// that the caller is the device that was paired.
///
/// The 32-byte private seed lives in the Android Keystore through
/// flutter_secure_storage, entry [SecureSyncKeyStore.keyName] — the same
/// mechanism, with the same options, as the card-code keys and the licence
/// (lib/core/security/secure_key_store.dart). It is never in the database,
/// so a backup or a snapshot of the shop never carries it: a restored copy
/// on another phone is another device and must be paired.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../security/code_cipher.dart' show InMemoryKeyStore, SecretKeyStore;
import '../security/secure_key_store.dart';

abstract class SyncKeyStore {
  /// This device's static key pair: made on first use, then always the
  /// same.
  Future<SimpleKeyPair> deviceKeyPair();

  /// Its public half (32 bytes) — what the other device stores.
  Future<Uint8List> devicePublicKey();

  /// Destroys the key: this device is no longer the device that was
  /// paired. The next [deviceKeyPair] makes a new one. Only for leaving a
  /// shop for good.
  Future<void> forget();
}

/// The key in the Android Keystore.
class SecureSyncKeyStore implements SyncKeyStore {
  SecureSyncKeyStore({
    this._store = const SecureStorageKeyStore(),
    Random? random,
  }) : _random = random ?? Random.secure();

  /// The Keystore entry: the 32-byte private seed, base64.
  static const String keyName = 'souqi.sync.device.v1';

  final SecretKeyStore _store;
  final Random _random;
  Future<SimpleKeyPair>? _loading;

  /// One load for the life of the store. Memoized as a FUTURE, so two
  /// callers arriving together cannot each make a key and overwrite one
  /// another.
  @override
  Future<SimpleKeyPair> deviceKeyPair() =>
      _loading ??= _load().onError((Object error, StackTrace stack) {
        _loading = null; // let the next call try again
        Error.throwWithStackTrace(error, stack);
      });

  Future<SimpleKeyPair> _load() async {
    final stored = await _store.read(keyName);
    final Uint8List seed;
    if (stored != null) {
      final Uint8List bytes;
      try {
        bytes = base64Decode(stored);
      } on FormatException {
        throw StateError('the stored sync key is damaged');
      }
      if (bytes.length != 32) {
        // Never "repaired" by writing a new key over it: the device would
        // silently stop being the one the Hub knows. Leaving the shop and
        // pairing again ([forget]) is a decision, not a side effect.
        throw StateError('the stored sync key is damaged');
      }
      seed = bytes;
    } else {
      seed = Uint8List(32);
      for (var i = 0; i < seed.length; i++) {
        seed[i] = _random.nextInt(256);
      }
      await _store.write(keyName, base64Encode(seed));
    }
    return X25519().newKeyPairFromSeed(seed);
  }

  @override
  Future<Uint8List> devicePublicKey() async {
    final public = await (await deviceKeyPair()).extractPublicKey();
    return Uint8List.fromList(public.bytes);
  }

  @override
  Future<void> forget() async {
    _loading = null;
    await _store.delete(keyName);
  }
}

/// A key that lives as long as the object: for tests and the simulator,
/// where every simulated device gets its own.
class MemorySyncKeyStore implements SyncKeyStore {
  /// [random] makes the key repeatable (a seeded simulation).
  MemorySyncKeyStore({Random? random})
      : _inner = SecureSyncKeyStore(store: InMemoryKeyStore(), random: random);

  final SecureSyncKeyStore _inner;

  @override
  Future<SimpleKeyPair> deviceKeyPair() => _inner.deviceKeyPair();

  @override
  Future<Uint8List> devicePublicKey() => _inner.devicePublicKey();

  @override
  Future<void> forget() => _inner.forget();
}
