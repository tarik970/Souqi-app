import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/utils/shop_clock.dart';

/// SHOP TIME (app 1.4.0): this device's clock plus what it differs from the
/// Hub's by. See `ShopClock` for why, and shop_clock_scan_test.dart for
/// where it is used.
void main() {
  tearDown(ShopClock.reset);

  /// [ShopClock.now] between two readings of the device's clock.
  ({DateTime before, DateTime shop, DateTime after}) reading() {
    final before = DateTime.now();
    final shop = ShopClock.now();
    final after = DateTime.now();
    return (before: before, shop: shop, after: after);
  }

  void expectOffset(Duration offset) {
    final r = reading();
    expect(
      r.shop.isBefore(r.before.add(offset)),
      isFalse,
      reason: 'not earlier than the device clock + $offset',
    );
    expect(
      r.shop.isAfter(r.after.add(offset)),
      isFalse,
      reason: 'not later than the device clock + $offset',
    );
  }

  test('a device on its own (and the Hub): shop time is the device\'s time',
      () {
    expect(ShopClock.offsetMs, 0);
    expectOffset(Duration.zero);
    // Local time, like DateTime.now() — the callers convert with toUtc().
    expect(ShopClock.now().isUtc, isFalse);
  });

  test('the Hub\'s clock is ahead: the offset is added', () {
    ShopClock.apply(3 * 60 * 1000 + 250);
    expect(ShopClock.offsetMs, 180250);
    expectOffset(const Duration(minutes: 3, milliseconds: 250));
    expect(ShopClock.now().isUtc, isFalse);
  });

  test('the Hub\'s clock is behind: the offset is negative', () {
    ShopClock.apply(-26 * 60 * 60 * 1000);
    expectOffset(const Duration(hours: -26));
    // A day behind is another date: what "today" means follows the shop.
    final device = DateTime.now();
    final shop = ShopClock.now();
    expect(
      DateTime(shop.year, shop.month, shop.day)
          .isBefore(DateTime(device.year, device.month, device.day)),
      isTrue,
    );
  });

  test('the last offset given is the one in force', () {
    ShopClock.apply(5000);
    ShopClock.apply(-700);
    expect(ShopClock.offsetMs, -700);
    expectOffset(const Duration(milliseconds: -700));
    ShopClock.apply(0);
    expectOffset(Duration.zero);
  });

  test('reset: back to the device\'s own clock', () {
    ShopClock.apply(86400000);
    ShopClock.reset();
    expect(ShopClock.offsetMs, 0);
    expectOffset(Duration.zero);
  });

  test('the instant is what moves, not only the reading: as UTC '
      'milliseconds — what the rows store — it is shifted by the offset',
      () {
    ShopClock.apply(60000);
    final before = DateTime.now().toUtc().millisecondsSinceEpoch;
    final shop = ShopClock.now().toUtc().millisecondsSinceEpoch;
    final after = DateTime.now().toUtc().millisecondsSinceEpoch;
    expect(shop, greaterThanOrEqualTo(before + 60000));
    expect(shop, lessThanOrEqualTo(after + 60000));
  });
}
