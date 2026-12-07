import 'package:flutter/services.dart';

/// HOW MUCH STORAGE IS FREE where [directory] lives, in bytes (app 1.4.1) —
/// asked once, before the database file is rewritten after schema 14: the
/// rewrite needs room for two more copies of the file
/// (`Schema14Followup.vacuumOnce`).
///
/// The Android half is `freeBytes` in MainActivity.kt (the usable space of
/// that directory's volume; no permission). Null when it cannot be read —
/// no Android side (a test, another platform), or the system did not say —
/// and then nothing is rewritten.
///
/// Never throws.
Future<int?> freeStorageBytes(String directory) async {
  try {
    final bytes = await const MethodChannel('souqi/native')
        .invokeMethod<int>('freeBytes', {'path': directory});
    return bytes == null || bytes <= 0 ? null : bytes;
  } on Object {
    // No Android side, an answer of another shape, a platform error: all
    // the same to the caller — unknown.
    return null;
  }
}
