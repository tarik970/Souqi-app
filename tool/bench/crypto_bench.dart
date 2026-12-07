// Throughput of the pure-Dart primitives the sync channel uses
// (package:cryptography, already a dependency of the app), on the Dart VM.
// The numbers of docs/sync-design.md §3.1 come from this script.
//
//   dart run tool/bench/crypto_bench.dart
//
// Reads and writes nothing; prints MB/s per primitive. Desktop figures: they
// rank the options, they are not what a phone does.
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

Future<void> main() async {
  const chunk = 256 * 1024;
  const chunks = 32; // 8 MB
  final random = Random(7);
  final data = Uint8List(chunk);
  for (var i = 0; i < chunk; i++) {
    data[i] = random.nextInt(256);
  }

  Future<void> aead(String name, Cipher cipher) async {
    final key = await cipher.newSecretKey();
    // warm up
    await cipher.encrypt(data, secretKey: key, nonce: List.filled(12, 1));
    final sw = Stopwatch()..start();
    SecretBox? last;
    for (var i = 0; i < chunks; i++) {
      final nonce = Uint8List(12)..[0] = i;
      last = await cipher.encrypt(data, secretKey: key, nonce: nonce);
    }
    final enc = sw.elapsedMilliseconds;
    sw
      ..reset()
      ..start();
    for (var i = 0; i < chunks; i++) {
      await cipher.decrypt(last!, secretKey: key);
    }
    final dec = sw.elapsedMilliseconds;
    final mb = chunk * chunks / 1048576;
    stdout.writeln('$name: encrypt ${(mb / enc * 1000).toStringAsFixed(1)} MB/s, '
        'decrypt ${(mb / dec * 1000).toStringAsFixed(1)} MB/s');
  }

  await aead('ChaCha20-Poly1305', Chacha20.poly1305Aead());
  await aead('AES-256-GCM', AesGcm.with256bits());

  final x = X25519();
  final sw = Stopwatch()..start();
  const rounds = 50;
  for (var i = 0; i < rounds; i++) {
    final a = await x.newKeyPair();
    final b = await x.newKeyPair();
    await x.sharedSecretKey(keyPair: a, remotePublicKey: await b.extractPublicKey());
  }
  stdout.writeln('X25519: ${(sw.elapsedMilliseconds / rounds).toStringAsFixed(1)} ms '
      'per (2 key pairs + 1 shared secret)');

  // zlib on something that compresses like row text.
  final text = Uint8List.fromList(List.generate(
      8 * 1048576, (i) => 'invoice_items|سكر أبيض|1000|5250|SYP|'.codeUnitAt(i % 37) & 0xFF));
  sw
    ..reset()
    ..start();
  final z = ZLibCodec(level: 6).encode(text);
  stdout.writeln('zlib level 6: ${(8 / sw.elapsedMilliseconds * 1000).toStringAsFixed(0)} MB/s '
      '(8 MB -> ${(z.length / 1024).toStringAsFixed(0)} KB)');
}
