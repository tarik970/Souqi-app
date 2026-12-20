/// A whole file SEALED WITH A PASSWORD'S KEY, a chunk at a time: what the
/// `.souqi-archive` of a year has been since app 1.2.0 and the database
/// inside a `.souqi` backup is since app 2.0.0.
///
///     chunk = length (4 bytes, big endian) ‖ nonce ‖ AES-256-GCM(gzip(1 MB)) ‖ tag
///
/// Every chunk is bound to its place (its index, and whether it is the last)
/// and to what the file is ([label]): one moved, repeated, cut off the end or
/// taken from another kind of file does not open. The file is never in memory
/// whole.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'backup_crypto.dart';
import 'backup_file.dart';

/// Bytes of the file sealed at a time. A megabyte: small enough for any
/// phone's memory, large enough that the 28 bytes of nonce and tag per chunk
/// are nothing.
const int sealedChunkSize = 1 << 20;

/// The biggest sealed chunk a reader accepts: a crafted length must not make
/// the phone allocate a gigabyte. A chunk of [sealedChunkSize] that does not
/// compress at all is a little more than its own size.
const int sealedMaxChunk = sealedChunkSize * 2;

/// The password is right and the sealed file is damaged all the same, or is
/// not the file its manifest describes.
class CorruptSealedFileException implements Exception {
  const CorruptSealedFileException(this.detail);

  final String detail;

  @override
  String toString() => 'CorruptSealedFileException($detail)';
}

/// A sealed file, as a manifest describes it.
class SealedFileInfo {
  const SealedFileInfo({
    required this.plainSize,
    required this.plainSha256,
    required this.sealedSize,
    required this.sealedSha256,
    required this.chunks,
  });

  /// The file itself.
  final int plainSize;
  final String plainSha256;

  /// As it is in the zip.
  final int sealedSize;
  final String sealedSha256;
  final int chunks;

  Map<String, Object?> toJson() => {
        'plainSize': plainSize,
        'plainSha256': plainSha256,
        'sealedSize': sealedSize,
        'sealedSha256': sealedSha256,
        'chunks': chunks,
      };
}

List<int> _chunkAad(String label, int index, {required bool last}) =>
    utf8.encode('$label:$index:${last ? 1 : 0}');

/// Compresses and seals [plain] into [sealed] with [key].
Future<SealedFileInfo> sealFile({
  required File plain,
  required File sealed,
  required BackupKey key,
  required String label,
}) async {
  final size = await plain.length();
  final chunks =
      size == 0 ? 1 : (size + sealedChunkSize - 1) ~/ sealedChunkSize;
  final input = await plain.open();
  final output = sealed.openWrite();
  try {
    for (var index = 0; index < chunks; index++) {
      final bytes = await input.read(sealedChunkSize);
      final box = await key.seal(
        gzip.encode(bytes),
        aad: _chunkAad(label, index, last: index == chunks - 1),
      );
      final length = ByteData(4)..setUint32(0, box.length);
      output
        ..add(length.buffer.asUint8List())
        ..add(box);
      // One megabyte at a time reaches the disk before the next is read.
      await output.flush();
    }
  } finally {
    await input.close();
    await output.close();
  }
  final sealedInfo = await describeFile('sealed', sealed);
  final plainInfo = await describeFile('plain', plain);
  return SealedFileInfo(
    plainSize: plainInfo.size,
    plainSha256: plainInfo.sha256,
    sealedSize: sealedInfo.size,
    sealedSha256: sealedInfo.sha256,
    chunks: chunks,
  );
}

/// Opens [sealed] with [key] into [plain]. Throws
/// [WrongBackupPasswordException] when the first chunk's tag fails (the
/// password is wrong) and [CorruptSealedFileException] when the file is
/// damaged further in or is not what [info] says; [plain] is then gone.
Future<void> openSealedFile({
  required File sealed,
  required File plain,
  required BackupKey key,
  required SealedFileInfo info,
  required String label,
}) async {
  Future<void> dropPlain() async {
    try {
      if (await plain.exists()) await plain.delete();
    } on FileSystemException {
      // The app's own temporary folder.
    }
  }

  final input = await sealed.open();
  final output = plain.openWrite();
  var ok = false;
  try {
    final total = await input.length();
    var offset = 0;
    for (var index = 0; index < info.chunks; index++) {
      final header = await input.read(4);
      if (header.length != 4) {
        throw const CorruptSealedFileException('payload cut short');
      }
      final length = ByteData.sublistView(header).getUint32(0);
      offset += 4;
      if (length < 28 || length > sealedMaxChunk || offset + length > total) {
        throw const CorruptSealedFileException('payload chunk length');
      }
      final box = await input.read(length);
      offset += length;
      final Uint8List packed;
      try {
        packed = await key.open(
          box,
          aad: _chunkAad(label, index, last: index == info.chunks - 1),
        );
      } on WrongBackupPasswordException {
        // The first chunk is what tells a wrong password; any other failing
        // after it opened is damage.
        if (index == 0) rethrow;
        throw const CorruptSealedFileException('payload chunk damaged');
      }
      try {
        output.add(gzip.decode(packed));
      } on FormatException {
        throw const CorruptSealedFileException('payload chunk content');
      }
      await output.flush();
    }
    if (offset != total) {
      throw const CorruptSealedFileException('payload has extra bytes');
    }
    ok = true;
  } finally {
    await input.close();
    await output.close();
    if (!ok) await dropPlain();
  }
  final actual = await describeFile('plain', plain);
  if (actual.size != info.plainSize || actual.sha256 != info.plainSha256) {
    await dropPlain();
    throw const CorruptSealedFileException('payload checksum');
  }
}
