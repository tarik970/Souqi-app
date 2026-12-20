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
/// derivation, the same seal, the same signature. (Since app 2.0.0 the
/// database of a backup is sealed the same way: `sealed_file.dart`.)
///
/// Only these three names are ever read out of the zip, each to a fixed file
/// name: nothing in a crafted file can choose where it lands.
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';

import 'backup_crypto.dart';
import 'backup_file.dart';
import 'sealed_file.dart';

const String archiveFileExtension = 'souqi-archive';
const String archiveFileMimeType = 'application/octet-stream';

const String archiveFormatName = 'souqi-archive';
const int archiveFormatVersion = 1;

abstract final class ArchiveFileEntry {
  static const manifest = 'manifest.json';
  static const signature = 'manifest.sig';
  static const payload = 'archive.bin';
}

/// See `sealed_file.dart`, which holds the sealing itself since app 2.0.0
/// (a backup's database is sealed the same way).
const int archiveChunkSize = sealedChunkSize;
const int archiveMaxSealedChunk = sealedMaxChunk;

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
typedef ArchivePayloadInfo = SealedFileInfo;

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

/// What the chunks are bound to. NEVER CHANGE IT: every archive file made
/// since app 1.2.0 opens only with it.
const String _archiveSealLabel = '$archiveFormatName-v1';

/// Compresses and seals [plain] into [sealed] with [key], a chunk at a time.
Future<ArchivePayloadInfo> sealArchivePayload({
  required File plain,
  required File sealed,
  required BackupKey key,
}) =>
    sealFile(plain: plain, sealed: sealed, key: key, label: _archiveSealLabel);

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
  try {
    await openSealedFile(
      sealed: sealed,
      plain: plain,
      key: key,
      info: info,
      label: _archiveSealLabel,
    );
  } on CorruptSealedFileException catch (error) {
    throw CorruptArchiveFileException(error.detail);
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
