/// THIS DEVICE WAS REMOVED FROM ITS SHOP (app 1.4.3) and is asked to write
/// something that belongs to the shop: a sale, a return, a void, a ledger
/// entry, an expense, a shift.
///
/// A removed device hands in what it had not sent and is then retired
/// (`lib/data/sync/hand_in.dart`); from the moment it learns that it was
/// removed its own database refuses every write to a shop table, and the
/// app says THIS before it tries — "This phone was removed from the shop.
/// Use it on its own (Leave the shop) or join the shop again." Reading,
/// printing and the backup stay.
class DeviceRemovedException implements Exception {
  const DeviceRemovedException();

  @override
  String toString() => 'DeviceRemovedException';
}
