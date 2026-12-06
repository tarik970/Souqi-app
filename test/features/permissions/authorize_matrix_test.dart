import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/security/pin_dialogs.dart';
import 'package:souqi/features/users/authorize.dart';
import 'package:souqi/features/users/permission_labels.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import 'permissions_test_kit.dart';

/// THE PERMISSION CHECK ITSELF, for every permission and every preset role
/// (app 1.3.0): who is let through without a word, who is told to ask a
/// manager, what a manager's PIN does and what the audit log keeps of it.
/// The gates of the screens are in `gate_sites_test.dart` (each call names
/// the right permission) and in the screen tests beside this file.
void main() {
  setUpAll(sqfliteFfiInit);

  // ONE database at a time: the in-memory database of the tests is one and
  // the same for everybody who opens it. A shop with users and a shop
  // without are therefore two groups, each opening its own.
  late PermShop shop;

  final l10n = lookupAppLocalizations(const Locale('en'));

  BuildContext host(WidgetTester tester) =>
      tester.element(find.byKey(const ValueKey('host')));

  const home = Scaffold(key: ValueKey('host'), body: SizedBox.expand());

  /// Asks for [permission] and tells what happened: true / false when it
  /// was answered without a dialog, null while "Ask a manager" is showing.
  Future<({bool? answer, Future<bool> future})> ask(
    WidgetTester tester,
    Permission? permission,
  ) async {
    bool? answer;
    final future = authorize(host(tester), permission)
      ..then((value) => answer = value);
    await settle(tester, 4);
    if (overrideDialog.evaluate().isNotEmpty) await animated(tester);
    return (answer: answer, future: future);
  }

  group('a shop with users', () {
  setUp(() async => shop = await PermShop.open());
  tearDown(() => shop.close());

  for (final (role, allowed) in [
    (RolePreset.cashier, defaultCashierPermissions),
    (RolePreset.manager, defaultManagerPermissions),
    (RolePreset.owner, Permission.values.toSet()),
  ]) {
    permTest('$role: every permission of the default matrix — let through '
        'without a word, or told to ask a manager', (tester) async {
      final user = switch (role) {
        RolePreset.cashier => shop.cashier,
        RolePreset.manager => shop.manager,
        _ => shop.owner,
      };
      await pumpAs(tester, shop.database, home, userId: user.id);
      for (final permission in Permission.values) {
        final asked = await ask(tester, permission);
        if (allowed.contains(permission)) {
          expect(asked.answer, isTrue, reason: '$role ${permission.wire}');
          expect(overrideDialog, findsNothing, reason: permission.wire);
        } else {
          expect(asked.answer, isNull, reason: '$role ${permission.wire}');
          expect(overrideDialog, findsOneWidget, reason: permission.wire);
          expect(
            overrideMessage(tester),
            l10n.overrideMessage(user.name, permissionLabel(l10n, permission)),
          );
          await cancelOverride(tester);
          expect(await asked.future, isFalse, reason: permission.wire);
        }
      }
      // An action without a permission of its own is an Owner's.
      final ownerOnly = await ask(tester, null);
      if (role == RolePreset.owner) {
        expect(ownerOnly.answer, isTrue);
      } else {
        expect(overrideDialog, findsOneWidget);
        expect(overrideMessage(tester), l10n.overrideOwnerOnly);
        // Only the Owner is offered: the Manager cannot allow it.
        expect(find.textContaining('Tarek ·'), findsOneWidget);
        expect(find.textContaining('Mona ·'), findsNothing);
        await cancelOverride(tester);
        expect(await ownerOnly.future, isFalse);
      }
      // Nothing was allowed by anybody: nothing is in the audit log.
      expect(await onDb(tester, shop.overrides), isEmpty);
    });
  }

  permTest('the Owner changes the matrix: the gate follows at once',
      (tester) async {
    final container =
        await pumpAs(tester, shop.database, home, userId: shop.cashier.id);
    expect((await ask(tester, Permission.sell)).answer, isTrue);
    final returns = await ask(tester, Permission.returns);
    expect(overrideDialog, findsOneWidget);
    await cancelOverride(tester);
    expect(await returns.future, isFalse);

    await tester.runAsync(
      () => shop.setRole(
        RolePreset.cashier,
        add: {Permission.returns},
        remove: {Permission.sell},
      ),
    );
    await tester.runAsync(
      () => container.read(userSessionProvider.notifier).reload(),
    );
    await settle(tester);
    expect((await ask(tester, Permission.returns)).answer, isTrue);
    final sell = await ask(tester, Permission.sell);
    expect(overrideDialog, findsOneWidget);
    await cancelOverride(tester);
    expect(await sell.future, isFalse);
  });

  permTest('a manager\'s PIN lets ONE action through, and the audit log '
      'names both; the next time it is asked again', (tester) async {
    await pumpAs(tester, shop.database, home, userId: shop.cashier.id);

    var asked = await ask(tester, Permission.voidInvoices);
    expect(overrideDialog, findsOneWidget);
    // Whoever could allow it: the Owner and the Manager — never the asker.
    await tester.tap(find.byKey(const ValueKey('manager-override-approver')));
    await animated(tester);
    expect(find.textContaining('Tarek ·'), findsWidgets);
    expect(find.textContaining('Mona ·'), findsWidgets);
    expect(find.textContaining('Sami ·'), findsNothing);
    await tester.tap(find.textContaining('Mona ·').last);
    await animated(tester);
    await approve(tester, managerPin);
    expect(overrideDialog, findsNothing);
    expect(await asked.future, isTrue);

    var log = await onDb(tester, shop.overrides);
    expect(log, hasLength(1));
    expect(log.single['permission'], 'voidInvoices');
    expect(log.single['user'], 'Sami');
    expect(log.single['approved_by'], 'Mona');
    // The line is the cashier's: it is who was signed in.
    expect(log.single['created_by_user_id'], shop.cashier.id);

    // Once is once.
    asked = await ask(tester, Permission.voidInvoices);
    expect(asked.answer, isNull);
    expect(overrideDialog, findsOneWidget);
    await approve(tester, ownerPin, approverName: 'Tarek');
    expect(await asked.future, isTrue);
    log = await onDb(tester, shop.overrides);
    expect(log, hasLength(2));
    expect(log.last['approved_by'], 'Tarek');
  });

  permTest('a wrong PIN allows nothing and counts against the APPROVER; '
      'a PIN that is no PIN is not even tried', (tester) async {
    await pumpAs(tester, shop.database, home, userId: shop.cashier.id);
    final asked = await ask(tester, Permission.returns);

    await approve(tester, '12');
    expect(find.text(l10n.pinInvalid), findsOneWidget);

    // The cashier's own PIN is not the manager's.
    await approve(tester, cashierPin, approverName: 'Mona');
    expect(overrideDialog, findsOneWidget);
    expect(find.textContaining('Wrong PIN'), findsOneWidget);
    Future<int> failed(int userId) async {
      final rows = await shop.database.db.query(
        'user_pin_guards',
        where: 'user_id = ?',
        whereArgs: [userId],
      );
      return rows.isEmpty ? 0 : rows.first['failed_attempts']! as int;
    }

    expect(await onDb(tester, () => failed(shop.manager.id!)), 1);
    expect(await onDb(tester, () => failed(shop.cashier.id!)), 0);
    expect(await onDb(tester, shop.overrides), isEmpty);

    await approve(tester, managerPin);
    expect(await asked.future, isTrue);
    expect(await onDb(tester, () => failed(shop.manager.id!)), 0);
  });

  permTest('a discount is allowed by whoever\'s own maximum covers it',
      (tester) async {
    await tester.runAsync(() async {
      await shop.setRole(RolePreset.manager, discountMaxBp: 2000);
      await shop.setRole(
        RolePreset.cashier,
        add: {Permission.discount},
        discountMaxBp: 500,
      );
    });
    await pumpAs(tester, shop.database, home, userId: shop.cashier.id);
    final context = host(tester);

    // Within the cashier's own 5 %: nothing is asked.
    expect(
      await authorize(context, Permission.discount, discountBp: 500),
      isTrue,
    );
    expect(overrideDialog, findsNothing);

    // 15 %: the Manager (20 %) or the Owner.
    bool? answer;
    var future = authorize(
      context,
      Permission.discount,
      discountBp: 1500,
      detail: 'Discount 15%',
    )..then((value) => answer = value);
    await animated(tester);
    expect(answer, isNull);
    expect(find.text('Discount 15%'), findsOneWidget);
    await approve(tester, managerPin, approverName: 'Mona');
    expect(await future, isTrue);
    final log = await onDb(tester, shop.overrides);
    expect(log.single['permission'], 'discount');
    expect(log.single['discount_bp'], 1500);
    expect(log.single['approved_by'], 'Mona');

    // 30 %: above the Manager's own maximum — only the Owner is offered.
    future = authorize(context, Permission.discount, discountBp: 3000);
    await animated(tester);
    await tester.tap(find.byKey(const ValueKey('manager-override-approver')));
    await animated(tester);
    expect(find.textContaining('Tarek ·'), findsWidgets);
    expect(find.textContaining('Mona ·'), findsNothing);
    await tester.tap(find.textContaining('Tarek ·').last);
    await animated(tester);
    await cancelOverride(tester);
    expect(await future, isFalse);
  });

  permTest('ONE user (the Owner alone) is not a multi-user shop: the shop '
      'PIN is asked where it always was, and no manager', (tester) async {
    // Two of the three can no longer sign in.
    await tester.runAsync(() async {
      for (final user in [shop.manager, shop.cashier]) {
        await shop.database.db.update(
          'users',
          {'is_active': 0},
          where: 'id = ?',
          whereArgs: [user.id],
        );
      }
    });
    final container = await pumpAs(tester, shop.database, home);
    expect(container.read(multiUserProvider), isFalse);
    expect(container.read(userSessionProvider).currentId, shop.owner.id);
    expect(await authorize(host(tester), Permission.manageUsers), isTrue);

    bool? answer;
    requirePinIfSet(
      host(tester),
      reason: 'Backup',
      permission: Permission.backupRestore,
    ).then((value) => answer = value);
    await animated(tester);
    // The PIN dialog of 1.2.0 — not "Ask a manager".
    expect(overrideDialog, findsNothing);
    expect(find.byType(PinEntryDialog), findsOneWidget);
    expect(answer, isNull);
    await tester.tap(find.text(l10n.cancel));
    await animated(tester);
    expect(answer, isFalse);
  });
  });

  group('a shop without users is asked nothing', () {
    late AppDatabase database;
    setUp(() async => database = await openTestDb());
    tearDown(() => database.close());

    permTest('no users at all: every permission, and the Owner\'s actions',
        (tester) async {
      final container = await pumpAs(tester, database, home);
      expect(container.read(multiUserProvider), isFalse);
      for (final permission in [...Permission.values, null]) {
        expect(await authorize(host(tester), permission), isTrue);
        expect(overrideDialog, findsNothing);
      }
      expect(await authorize(host(tester), Permission.discount,
          discountBp: fullDiscountBp), isTrue);
    });

    permTest('no PIN set: the old gates ask nothing, as in 1.2.0',
        (tester) async {
      await pumpAs(tester, database, home);
      bool? answer;
      requirePinIfSet(
        host(tester),
        permission: Permission.backupRestore,
      ).then((value) => answer = value);
      await animated(tester);
      expect(answer, isTrue);
      expect(find.byType(AlertDialog), findsNothing);
    });
  });
}
