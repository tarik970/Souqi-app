import 'package:flutter/services.dart';

/// KEEPS THE SCREEN ON while a screen that is meant to be looked at, not
/// touched, is open — the full-screen price checker of a counter device
/// (app 1.2.0). The Android half is `keepScreenOn` in MainActivity.kt: a
/// window flag, no permission, and it ends with the activity.
///
/// Never throws: on a phone (or in a test) without the method the screen
/// simply dims as it always did.
Future<void> keepScreenAwake(bool on) async {
  try {
    await const MethodChannel('souqi/native')
        .invokeMethod<void>('keepScreenOn', {'on': on});
  } on MissingPluginException {
    // No Android side (a test, another platform).
  } on PlatformException {
    // Not worth a message: the checker works without it.
  }
}
