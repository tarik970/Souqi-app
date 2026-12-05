/// The `.souqi-archive` file (app 1.2.0): the invoices of an archived year,
/// taken out of the shop's database and kept in a file of their own.
///
///     manifest.json   what is inside: the period, the counts and totals,
///                     the schema version of the database in it, the size
///                     and SHA-256 of the payload (sealed and in the clear),
///                     how the password key is derived
///     manifest.sig    HMAC-SHA256 of manifest.json with the password's
///                     signing key — checked once the password is entered
///     archive.bin     an sqlite database (the app's own schema, holding the
///                     invoices, their lines, the returns and their lines),
///                     gzip-compressed and SEALED with AES-256-GCM under the
///                     key derived from the password — in chunks, each bound
///                     to its place, so the file is never in memory whole
///
/// The crypto is the backup's (`backup_crypto.dart`): the same key
/// derivation, the same seal, the same signature. Unlike a backup, whose
/// database travels in the clear beside its sealed keys, an archive leaves
/// the phone for good — so the invoices themselves are sealed.
///
/// Only these three names are ever read out of the zip, each to a fixed file
/// name: nothing in a crafted file can choose where it lands.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';

import 'backup_crypto.dart';
import 'backup_file.dart';

const String archiveFileExtension = 'souqi-archive';
const String archiveFileMimeType = 'application/octet-stream';

const String archiveFormatName = 'souqi-archive';
const int archiveFormatVersion = 1;

abstract final class ArchiveFileEntry {
  static const manifest = 'manifest.json';
  static const signature = 'manifest.sig';
  static const payload = 'archive.bin';
}

/// Bytes of the database sealed at a time. A megabyte: small enough for any
/// phone's memory, large enough that the 28 bytes of nonce and tag per chunk
/// are nothing.
const int archiveChunkSize = 1 << 20;

/// The biggest sealed chunk a reader accepts: a crafted length must not make
/// the phone allocate a gigabyte. A chunk of [archiveChunkSize] that does not
/// compress at all is a little more than its own size.
const int archiveMaxSealedChunk = archiveChunkSize * 2;

/// Not an archive file at all, or one whose content does not match its
/// manifest.
class CorruptArchiveFileException implements Exception {
  const CorruptArchiveFileException([this.detail]);

  final String? detail;

  @override
  String toString() => 'CorruptArchiveFileException($detail)';
}

/// Made by a newer version of the app: its database has a schema (or the
/// file a format) this version does not know.
class NewerArchiveFileException implements Exception {
  const NewerArchiveFileException({this.appVersion});

  /// The app version that made it, as the manifest says.
  final String? appVersion;

  @override
  String toString() => 'NewerArchiveFileException($appVersion)';
}

/// What an archive holds.
class ArchiveFileCounts {
  const ArchiveFileCounts({
    this.invoices = 0,
    this.items = 0,
    this.returns = 0,
    this.returnItems = 0,
  });

  final int invoices;
  final int items;
  final int returns;
  final int returnItems;

  Map<String, Object?> toJson() => {
        'invoices': invoices,
        'items': items,
        'returns': returns,
        'returnItems': returnItems,
      };

  static ArchiveFileCounts fromJson(Object? json) {
    if (json is! Map) throw const CorruptArchiveFileException('counts');
    int n(String key) {
      final value = json[key];
      if (value is int && value >= 0) return value;
      throw CorruptArchiveFileException('counts.$key');
    }

    return ArchiveFileCounts(
      invoices: n('invoices'),
      items: n('items'),
      returns: n('returns'),
      returnItems: n('returnItems'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ArchiveFileCounts &&
      other.invoices == invoices &&
      other.items == items &&
      other.returns == returns &&
      other.returnItems == returnItems;

  @override
  int get hashCode => Object.hash(invoices, items, returns, returnItems);

  @override
  String toString() => 'ArchiveFileCounts(${toJson()})';
}

/// The sealed payload, as the manifest describes it.
class ArchivePayloadInfo {
  const ArchivePayloadInfo({
    required this.plainSize,
    required this.plainSha256,
    required this.sealedSize,
    required this.sealedSha256,
    required this.chunks,
  });

  /// The database file itself.
  final int plainSize;
  final String plainSha256;

  /// `archive.bin` as it is in the zip.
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

class ArchiveManifest {
  const ArchiveManifest({
    required this.appVersion,
    required this.schemaVersion,
    required this.createdAt,
    required this.rangeFrom,
    required this.rangeTo,
    required this.label,
    required this.counts,
    required this.totalBaseMinor,
    required this.returnsBaseMinor,
    required this.baseCurrencyCode,
    required this.baseDecimals,
    required this.shopName,
    required this.payload,
    required this.kdf,
    this.formatVersion = archiveFormatVersion,
  });

  final int formatVersion;
  final String appVersion;

  /// The schema of the database inside.
  final int schemaVersion;
  final DateTime createdAt;

  /// The period: invoices made from [rangeFrom] (inclusive) to [rangeTo]
  /// (exclusive) — with ALL their returns, whatever the date of a return.
  final DateTime rangeFrom;
  final DateTime rangeTo;

  /// "2025", or "01/03/2025 – 30/06/2025" for a period that is no year.
  final String label;
  final ArchiveFileCounts counts;

  /// What the invoices that were not voided came to, and what the returns
  /// gave back — in the shop's base currency, [baseCurrencyCode], whose
  /// amounts have [baseDecimals] decimals.
  final int totalBaseMinor;
  final int returnsBaseMinor;
  final String baseCurrencyCode;
  final int baseDecimals;
  final String shopName;
  final ArchivePayloadInfo payload;
  final BackupKdf kdf;

  List<int> toBytes() => utf8.encode(
        const JsonEncoder.withIndent('  ').convert({
          'format': archiveFormatName,
          'formatVersion': formatVersion,
          'appVersion': appVersion,
          'schemaVersion': schemaVersion,
          'createdAt': createdAt.toUtc().millisecondsSinceEpoch,
          'createdAtIso': createdAt.toUtc().toIso8601String(),
          'rangeFrom': rangeFrom.toUtc().millisecondsSinceEpoch,
          'rangeTo': rangeTo.toUtc().millisecondsSinceEpoch,
          'label': label,
          'counts': counts.toJson(),
          'totalBaseMinor': totalBaseMinor,
          'returnsBaseMinor': returnsBaseMinor,
          'baseCurrencyCode': baseCurrencyCode,
          'baseDecimals': baseDecimals,
          'shopName': shopName,
          'payload': payload.toJson(),
          'kdf': kdf.toJson(),
        }),
      );

  /// Throws [CorruptArchiveFileException] for anything that is not an
  /// archive manifest, and [NewerArchiveFileException] for a format this
  /// version cannot read yet.
  static ArchiveManifest fromBytes(List<int> bytes) {
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const CorruptArchiveFileException('manifest is not JSON');
    }
    if (decoded is! Map || decoded['format'] != archiveFormatName) {
      throw const CorruptArchiveFileException('not a Souqi archive');
    }
    final Map<Object?, Object?> json = decoded;
    final formatVersion = json['formatVersion'];
    final appVersion = json['appVersion'];
    if (formatVersion is! int || formatVersion < 1) {
      throw const CorruptArchiveFileException('formatVersion');
    }
    if (formatVersion > archiveFormatVersion) {
      throw NewerArchiveFileException(
        appVersion: appVersion is String ? appVersion : null,
      );
    }
    T field<T>(String key) {
      final value = json[key];
      if (value is T) return value;
      throw CorruptArchiveFileException(key);
    }

    final kdf = field<Map<Object?, Object?>>('kdf');
    if (kdf['name'] != BackupKdf.name ||
        kdf['iterations'] is! int ||
        kdf['salt'] is! String) {
      throw const CorruptArchiveFileException('kdf');
    }
    final List<int> salt;
    try {
      salt = base64Decode(kdf['salt'] as String);
    } on FormatException {
      throw const CorruptArchiveFileException('kdf.salt');
    }
    final payload = field<Map<Object?, Object?>>('payload');
    int size(String key) {
      final value = payload[key];
      if (value is int && value >= 0) return value;
      throw CorruptArchiveFileException('payload.$key');
    }

    String hash(String key) {
      final value = payload[key];
      if (value is String && value.length == 64) return value;
      throw CorruptArchiveFileException('payload.$key');
    }

    final from = field<int>('rangeFrom');
    final to = field<int>('rangeTo');
    final schema = field<int>('schemaVersion');
    final decimals = field<int>('baseDecimals');
    if (to <= from || schema < 1 || decimals < 0 || decimals > 4) {
      throw const CorruptArchiveFileException('manifest fields');
    }
    return ArchiveManifest(
      formatVersion: formatVersion,
      appVersion: field<String>('appVersion'),
      schemaVersion: schema,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        field<int>('createdAt'),
        isUtc: true,
      ),
      rangeFrom: DateTime.fromMillisecondsSinceEpoch(from, isUtc: true),
      rangeTo: DateTime.fromMillisecondsSinceEpoch(to, isUtc: true),
      label: field<String>('label'),
      counts: ArchiveFileCounts.fromJson(json['counts']),
      totalBaseMinor: field<int>('totalBaseMinor'),
      returnsBaseMinor: field<int>('returnsBaseMinor'),
      baseCurrencyCode: field<String>('baseCurrencyCode'),
      baseDecimals: decimals,
      shopName: field<String>('shopName'),
      payload: ArchivePayloadInfo(
        plainSize: size('plainSize'),
        plainSha256: hash('plainSha256'),
        sealedSize: size('sealedSize'),
        sealedSha256: hash('sealedSha256'),
        chunks: size('chunks'),
      ),
      kdf: BackupKdf(iterations: kdf['iterations'] as int, salt: salt),
    );
  }
}

/// What binds a sealed chunk to its place: its index, and whether it is the
/// last. A chunk moved, repeated or cut off the end fails its tag.
List<int> _chunkAad(int index, {required bool last}) =>
    utf8.encode('$archiveFormatName-v1:$index:${last ? 1 : 0}');

/// Compresses and seals [plain] into [sealed] with [key], a chunk at a time.
Future<ArchivePayloadInfo> sealArchivePayload({
  required File plain,
  required File sealed,
  required BackupKey key,
}) async {
  final size = await plain.length();
  final chunks = size == 0 ? 1 : (size + archiveChunkSize - 1) ~/ archiveChunkSize;
  final input = await plain.open();
  final output = sealed.openWrite();
  try {
    for (var index = 0; index < chunks; index++) {
      final bytes = await input.read(archiveChunkSize);
      final box = await key.seal(
        gzip.encode(bytes),
        aad: _chunkAad(index, last: index == chunks - 1),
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
  final sealedInfo = await describeFile(ArchiveFileEntry.payload, sealed);
  final plainInfo = await describeFile('archive.db', plain);
  return ArchivePayloadInfo(
    plainSize: plainInfo.size,
    plainSha256: plainInfo.sha256,
    sealedSize: sealedInfo.size,
    sealedSha256: sealedInfo.sha256,
    chunks: chunks,
  );
}

/// Opens [sealed] with [key] into [plain]. Throws
/// [WrongBackupPasswordException] when the first chunk's tag fails (the
/// password is wrong) and [CorruptArchiveFileException] when the file is
/// damaged further in or is not what [info] says.
Future<void> openArchivePayload({
  required File sealed,
  required File plain,
  required BackupKey key,
  required ArchivePayloadInfo info,
}) async {
  final input = await sealed.open();
  final output = plain.openWrite();
  var ok = false;
  try {
    final total = await input.length();
    var offset = 0;
    for (var index = 0; index < info.chunks; index++) {
      final header = await input.read(4);
      if (header.length != 4) {
        throw const CorruptArchiveFileException('payload cut short');
      }
      final length = ByteData.sublistView(header).getUint32(0);
      offset += 4;
      if (length < 28 ||
          length > archiveMaxSealedChunk ||
          offset + length > total) {
        throw const CorruptArchiveFileException('payload chunk length');
      }
      final box = await input.read(length);
      offset += length;
      final Uint8List packed;
      try {
        packed = await key.open(
          box,
          aad: _chunkAad(index, last: index == info.chunks - 1),
        );
      } on WrongBackupPasswordException {
        // The first chunk is what tells a wrong password; any other failing
        // after it opened is damage.
        if (index == 0) rethrow;
        throw const CorruptArchiveFileException('payload chunk damaged');
      }
      try {
        output.add(gzip.decode(packed));
      } on FormatException {
        throw const CorruptArchiveFileException('payload chunk content');
      }
      await output.flush();
    }
    if (offset != total) {
      throw const CorruptArchiveFileException('payload has extra bytes');
    }
    ok = true;
  } finally {
    await input.close();
    await output.close();
    if (!ok && await plain.exists()) {
      try {
        await plain.delete();
      } on FileSystemException {
        // The app's own temporary folder.
      }
    }
  }
  final actual = await describeFile('archive.db', plain);
  if (actual.size != info.plainSize || actual.sha256 != info.plainSha256) {
    try {
      await plain.delete();
    } on FileSystemException {
      // The app's own temporary folder.
    }
    throw const CorruptArchiveFileException('payload checksum');
  }
}

/// Writes the zip. The payload is sealed already: it is stored, not
/// compressed again.
Future<void> writeArchiveZip(
  String path, {
  required List<int> manifest,
  required String signature,
  required File payload,
}) async {
  final target = File(path);
  await target.parent.create(recursive: true);
  if (await target.exists()) await target.delete();
  final encoder = ZipFileEncoder();
  encoder.create(path);
  try {
    encoder.addArchiveFile(
      ArchiveFile.bytes(ArchiveFileEntry.manifest, manifest),
    );
    encoder.addArchiveFile(
      ArchiveFile.bytes(ArchiveFileEntry.signature, utf8.encode(signature)),
    );
    await encoder.addFile(
      payload,
      ArchiveFileEntry.payload,
      ZipFileEncoder.store,
    );
  } finally {
    await encoder.close();
  }
}

/// An archive file taken apart in a folder of the app's own: its manifest
/// read and its payload checked against it — not yet opened with the
/// password.
class ExtractedArchiveFile {
  const ExtractedArchiveFile({
    required this.dir,
    required this.manifest,
    required this.manifestBytes,
    required this.signature,
  });

  final Directory dir;
  final ArchiveManifest manifest;
  final List<int> manifestBytes;
  final String signature;

  File get payload => File('${dir.path}/${ArchiveFileEntry.payload}');

  Future<void> discard() async {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException {
      // The app's own temporary folder: cleared again next time.
    }
  }
}

/// Unpacks [path] into [into] and checks the payload against the manifest
/// (size and SHA-256). Throws [CorruptArchiveFileException] /
/// [NewerArchiveFileException]; the folder is removed again on any failure.
Future<ExtractedArchiveFile> extractArchiveFile(
  String path,
  Directory into,
) async {
  await into.create(recursive: true);
  InputFileStream? input;
  try {
    input = InputFileStream(path);
    final Archive archive;
    try {
      archive = ZipDecoder().decodeStream(input, verify: true);
    } on Object {
      throw const CorruptArchiveFileException('not a zip file');
    }
    final manifestEntry = archive.find(ArchiveFileEntry.manifest);
    final signatureEntry = archive.find(ArchiveFileEntry.signature);
    final payloadEntry = archive.find(ArchiveFileEntry.payload);
    if (manifestEntry == null || signatureEntry == null) {
      throw const CorruptArchiveFileException('no manifest');
    }
    final List<int> manifestBytes;
    final String signature;
    try {
      manifestBytes = manifestEntry.readBytes() ?? const [];
      signature = utf8.decode(signatureEntry.readBytes() ?? const []).trim();
    } on Object {
      throw const CorruptArchiveFileException('manifest unreadable');
    }
    final manifest = ArchiveManifest.fromBytes(manifestBytes);
    if (payloadEntry == null || !payloadEntry.isFile) {
      throw const CorruptArchiveFileException('no payload');
    }
    final extracted = ExtractedArchiveFile(
      dir: into,
      manifest: manifest,
      manifestBytes: manifestBytes,
      signature: signature,
    );
    final out = OutputFileStream(extracted.payload.path);
    try {
      payloadEntry.writeContent(out);
    } on Object {
      throw const CorruptArchiveFileException('damaged payload');
    } finally {
      await out.close();
    }
    final actual =
        await describeFile(ArchiveFileEntry.payload, extracted.payload);
    if (actual.size != manifest.payload.sealedSize ||
        actual.sha256 != manifest.payload.sealedSha256) {
      throw const CorruptArchiveFileException('checksum of the payload');
    }
    return extracted;
  } on Object {
    try {
      await input?.close();
      input = null;
      if (await into.exists()) await into.delete(recursive: true);
    } on FileSystemException {
      // Left for the next sweep of the temporary folder.
    }
    rethrow;
  } finally {
    await input?.close();
  }
}
