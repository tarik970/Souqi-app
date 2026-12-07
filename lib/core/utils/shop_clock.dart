/// SHOP TIME (app 1.4.0): the one clock every device of a shop stamps its
/// rows with — the Hub's.
///
/// WHY. Several phones write the same shop's data, and no two phones agree
/// on the time: one is three minutes fast, another came back from a flat
/// battery a day behind. Rows stamped with each phone's own clock would put
/// a sale before the shift it was made in, a payment before its debt, and
/// "today's" report would mean a different day on every counter. So a
/// device that joined a shop learns how far its clock is from the Hub's
/// (`local_state.clock_offset_ms`, measured at every sync) and adds that to
/// every BUSINESS timestamp it writes: `created_at`, `sold_at`,
/// `recorded_at`, `voided_at`, a due date worked out from "now", the start
/// of "the last 30 days". The database's own triggers do the same
/// (`SyncSchema.shopNowSql`); this class is the Dart half, and the two must
/// read the same offset.
///
/// On a device that is alone, and on the Hub itself, the offset is 0 and
/// [now] IS `DateTime.now()` — nothing changes for them.
///
/// WHAT STAYS ON THE DEVICE'S OWN CLOCK (`DateTime.now()`): whatever is
/// about THIS device and not about the shop's books — file names, how long
/// something took, the lock-out timers of a PIN, the license and trial
/// clock, the time of a backup, the cut-off of the change log.
/// test/core/shop_clock_scan_test.dart lists every `DateTime.now` left in
/// lib/data/repositories, so a new stamp is a choice somebody made.
///
/// WHO SETS IT: the sync runtime, where it starts and after every sync
/// ([apply] with `local_state.clock_offset_ms`). It is process-wide on
/// purpose — a repository is built in many places and all of them must
/// tell the same time. Tests that set it call [reset] in a tear-down.
abstract final class ShopClock {
  /// What is added to this device's clock to get shop time, in
  /// milliseconds: positive when the Hub's clock is ahead of this one.
  /// 0 on a standalone device and on the Hub.
  static int offsetMs = 0;

  /// The time of the shop, now. Local time, like `DateTime.now()`.
  static DateTime now() => offsetMs == 0
      ? DateTime.now()
      : DateTime.now().add(Duration(milliseconds: offsetMs));

  /// Takes the offset of this device (`local_state.clock_offset_ms`).
  static void apply(int offsetMs) => ShopClock.offsetMs = offsetMs;

  /// Back to the device's own clock: a device that left its shop, a
  /// restored database, the end of a test.
  static void reset() => offsetMs = 0;
}
