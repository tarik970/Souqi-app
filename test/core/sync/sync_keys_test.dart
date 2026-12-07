import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/security/secure_key_store.dart';
import 'package:souqi/core/sync/noise.dart';
import 'package:souqi/core/sync/sync_keys.dart';

void main() {
  group('MemorySyncKeyStore', () {
    test('the key is made on first use and then always the same', () async {
      final store = MemorySyncKeyStore();
      final public = await store.devicePublicKey();
      expect(public, hasLength(32));
      expect(await store.devicePublicKey(), public);
      final pair = await store.deviceKeyPair();
      expect((await pair.extractPublicKey()).bytes, public);
      expect(identical(await store.deviceKeyPair(), pair), isTrue);
    });

    test('two devices have two keys', () async {
      expect(await MemorySyncKeyStore().devicePublicKey(),
          isNot(await MemorySyncKeyStore().devicePublicKey()));
    });

    test('a seeded store is repeatable (for the simulator)', () async {
      final a = await MemorySyncKeyStore(random: Random(5)).devicePublicKey();
      final b = await MemorySyncKeyStore(random: Random(5)).devicePublicKey();
      final c = await MemorySyncKeyStore(random: Random(6)).devicePublicKey();
      expect(a, b);
      expect(a, isNot(c));
    });

    test('forget: the next key is another one', () async {
      final store = MemorySyncKeyStore();
      final before = await store.devicePublicKey();
      await store.forget();
      final after = await store.devicePublicKey();
      expect(after, isNot(before));
      expect(await store.devicePublicKey(), after);
    });

    test('it is an X25519 pair that agrees with another one', () async {
      final a = await MemorySyncKeyStore().deviceKeyPair();
      final b = await MemorySyncKeyStore().deviceKeyPair();
      final x = X25519();
      final ab = await x.sharedSecretKey(
          keyPair: a, remotePublicKey: await b.extractPublicKey());
      final ba = await x.sharedSecretKey(
          keyPair: b, remotePublicKey: await a.extractPublicKey());
      expect(await ab.extractBytes(), await ba.extractBytes());
      // And the Noise layer reads the same pair out of it.
      final noise = await NoiseKeyPair.fromSimpleKeyPair(a);
      expect(noise.publicKey, (await a.extractPublicKey()).bytes);
    });
  });

  group('SecureSyncKeyStore', () {
    late InMemoryKeyStore keystore;

    setUp(() => keystore = InMemoryKeyStore());

    test('keeps the 32-byte seed under souqi.sync.device.v1', () async {
      expect(SecureSyncKeyStore.keyName, 'souqi.sync.device.v1');
      final store = SecureSyncKeyStore(store: keystore);
      expect(keystore.values, isEmpty, reason: 'nothing before first use');
      final public = await store.devicePublicKey();
      expect(keystore.values.keys, [SecureSyncKeyStore.keyName]);
      final seed = base64Decode(keystore.values[SecureSyncKeyStore.keyName]!);
      expect(seed, hasLength(32));
      // What is stored is the private seed of exactly that public key.
      expect(NoiseKeyPair.fromPrivateKey(seed).publicKey, public);
      expect(base64Encode(public),
          isNot(keystore.values[SecureSyncKeyStore.keyName]));
    });

    test('a second store over the same Keystore is the same device',
        () async {
      final first = await SecureSyncKeyStore(store: keystore).devicePublicKey();
      final stored = keystore.values[SecureSyncKeyStore.keyName];
      final second =
          await SecureSyncKeyStore(store: keystore).devicePublicKey();
      expect(second, first);
      expect(keystore.values[SecureSyncKeyStore.keyName], stored);
    });

    test('two callers arriving together share one key', () async {
      final store = SecureSyncKeyStore(store: _SlowStore(keystore));
      final results = await Future.wait([
        store.devicePublicKey(),
        store.devicePublicKey(),
        store.deviceKeyPair().then((p) async =>
            Uint8List.fromList((await p.extractPublicKey()).bytes)),
      ]);
      expect(results[1], results[0]);
      expect(results[2], results[0]);
      expect(await SecureSyncKeyStore(store: keystore).devicePublicKey(),
          results[0]);
    });

    test('a damaged stored key is an error, never silently replaced',
        () async {
      for (final damaged in [
        base64Encode([1, 2, 3]),
        base64Encode(List.filled(33, 7)),
        'not base64 !!',
        '',
      ]) {
        keystore.values[SecureSyncKeyStore.keyName] = damaged;
        final store = SecureSyncKeyStore(store: keystore);
        await expectLater(store.deviceKeyPair(), throwsStateError,
            reason: '"$damaged"');
        await expectLater(store.devicePublicKey(), throwsStateError);
        expect(keystore.values[SecureSyncKeyStore.keyName], damaged);
      }
    });

    test('a Keystore that fails is tried again, not remembered', () async {
      final flaky = _FlakyStore(keystore);
      final store = SecureSyncKeyStore(store: flaky);
      await expectLater(store.devicePublicKey(), throwsStateError);
      flaky.broken = false;
      expect(await store.devicePublicKey(), hasLength(32));
    });

    test('forget removes the entry; the device is then a new one', () async {
      final store = SecureSyncKeyStore(store: keystore);
      final before = await store.devicePublicKey();
      await store.forget();
      expect(keystore.values, isEmpty);
      final after = await store.devicePublicKey();
      expect(after, isNot(before));
      expect(keystore.values.keys, [SecureSyncKeyStore.keyName]);
    });

    test('through flutter_secure_storage itself (its test platform)',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      FlutterSecureStorage.setMockInitialValues({});
      // The default store: SecureStorageKeyStore, as the app uses it.
      final store = SecureSyncKeyStore();
      final public = await store.devicePublicKey();
      final stored =
          await const SecureStorageKeyStore().read(SecureSyncKeyStore.keyName);
      expect(base64Decode(stored!), hasLength(32));
      expect(await SecureSyncKeyStore().devicePublicKey(), public);
      await store.forget();
      expect(
          await const SecureStorageKeyStore().read(SecureSyncKeyStore.keyName),
          isNull);
    });
  });
}

class _SlowStore implements SecretKeyStore {
  _SlowStore(this._inner);

  final SecretKeyStore _inner;

  @override
  Future<String?> read(String name) async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return _inner.read(name);
  }

  @override
  Future<void> write(String name, String value) async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return _inner.write(name, value);
  }

  @override
  Future<void> delete(String name) => _inner.delete(name);
}

class _FlakyStore implements SecretKeyStore {
  _FlakyStore(this._inner);

  final SecretKeyStore _inner;
  bool broken = true;

  @override
  Future<String?> read(String name) async {
    if (broken) throw StateError('the Keystore does not answer');
    return _inner.read(name);
  }

  @override
  Future<void> write(String name, String value) => _inner.write(name, value);

  @override
  Future<void> delete(String name) => _inner.delete(name);
}
