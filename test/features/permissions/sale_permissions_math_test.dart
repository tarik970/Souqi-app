import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/sale/sale_permissions.dart';
import 'package:souqi/features/users/user_session.dart';

/// The arithmetic behind "give discount (max % per role)" (app 1.3.0).
void main() {
  group('an amount discount in basis points of the subtotal, rounded UP', () {
    test('exactly the maximum is the maximum; a hair above is above', () {
      expect(amountDiscountBp(discountMinor: 100, subtotalMinor: 1000), 1000);
      expect(amountDiscountBp(discountMinor: 101, subtotalMinor: 1000), 1010);
      // 10.001 % of a large total is not "up to 10 %".
      expect(
        amountDiscountBp(discountMinor: 100001, subtotalMinor: 1000000),
        1001,
      );
      expect(amountDiscountBp(discountMinor: 1, subtotalMinor: 3), 3334);
    });

    test('nothing, everything, and a subtotal of nothing', () {
      expect(amountDiscountBp(discountMinor: 0, subtotalMinor: 1000), 0);
      expect(amountDiscountBp(discountMinor: 1000, subtotalMinor: 1000), 10000);
      expect(amountDiscountBp(discountMinor: 5000, subtotalMinor: 1000), 10000);
      expect(amountDiscountBp(discountMinor: 5, subtotalMinor: 0), 10000);
    });
  });

  test('an approval covers THAT discount, up to the size it had', () {
    const approved = ApprovedDiscount(Discount.amount(400), 1000);
    expect(approved.covers(const Discount.amount(400), 1000), isTrue);
    expect(approved.covers(const Discount.amount(400), 800), isTrue);
    // The cart shrank: the same amount is now a larger part of it.
    expect(approved.covers(const Discount.amount(400), 4000), isFalse);
    // Another discount, or none.
    expect(approved.covers(const Discount.amount(401), 1000), isFalse);
    expect(approved.covers(const Discount.percent(400), 400), isFalse);
    expect(approved.covers(null, 0), isFalse);
  });

  group('who can allow a discount', () {
    const owner = Role(id: 1, presetKey: RolePreset.owner);
    const manager = Role(
      id: 2,
      presetKey: RolePreset.manager,
      permissions: {Permission.discount, Permission.sell},
      discountMaxBp: 2000,
    );
    const senior = Role(
      id: 3,
      name: 'Senior',
      permissions: {Permission.discount},
      discountMaxBp: 1000,
    );
    const cashier = Role(
      id: 4,
      presetKey: RolePreset.cashier,
      permissions: {Permission.sell, Permission.discount},
      discountMaxBp: 500,
    );
    AppUser user(int id, String name, Role role) => AppUser(
          id: id,
          name: name,
          roleId: role.id!,
          hasOwnPin: id != 1,
        );
    final session = UserSession(
      users: [
        user(1, 'Tarek', owner),
        user(2, 'Mona', manager),
        user(3, 'Rami', senior),
        user(4, 'Sami', cashier),
      ],
      roles: {1: owner, 2: manager, 3: senior, 4: cashier},
      currentId: 4,
    );
    List<String> names(int? bp) => [
          for (final u in session.approversFor(
            Permission.discount,
            discountBp: bp,
          ))
            u.name,
        ];

    test('the signed-in user\'s own maximum', () {
      expect(session.multiUser, isTrue);
      expect(session.maxDiscountBp, 500);
      expect(session.withCurrent(1).maxDiscountBp, fullDiscountBp);
      // Without users there is no limit at all.
      expect(UserSession.none.maxDiscountBp, fullDiscountBp);
    });

    test('only those whose own maximum covers it — never the asker', () {
      expect(names(null), ['Tarek', 'Mona', 'Rami']);
      expect(names(800), ['Tarek', 'Mona', 'Rami']);
      expect(names(1500), ['Tarek', 'Mona']);
      expect(names(2001), ['Tarek']);
      expect(names(fullDiscountBp), ['Tarek']);
    });
  });
}
