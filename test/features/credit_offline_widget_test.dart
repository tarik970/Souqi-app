import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/sale/credit_offline.dart';
import 'package:souqi/features/sale/payment_sheet.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/correction_test_kit.dart';
import 'hub_only_test_kit.dart';
import 'turkish_test_kit.dart' show loadAppFonts;
import 'users/users_test_kit.dart' show seedOwner, seedUser;

/// SELLING ON CREDIT ON A DEVICE THAT IS OUT OF TOUCH, IN THE PAYMENT SHEET
/// (app 1.4.1; design §9.2, Q8): the one line that says how old the balance
/// is, and — with the shop's strict rule — the approval a sale over the
/// limit needs. The rule itself is in `test/data/credit_offline_test.dart`.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
  });

  late TestShop shop;
  late int omar;
  PaymentChoice? chosen;
  var closed = false;

  setUp(() async {
    shop = await TestShop.open();
    chosen = null;
    closed = false;
    // Ahmad may owe up to 50,000; Omar has no limit.
    await shop.db.update(
      'customers',
      {'credit_limit_base_minor': 50000},
      where: 'id = ?',
      whereArgs: [shop.ahmad],
    );
    omar = await shop.customers.insert(const Customer(name: 'Omar'));
  });

  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    await shop.close();
  });

  Database db() => shop.db;

  /// The shop's rule (written while the device is still on its own, as it
  /// would arrive from the main device).
  Future<void> strict(WidgetTester tester) => onDb(tester, () async {
        await SettingsRepository(db()).setString(
          SettingsKeys.creditOfflineRule,
          SettingsKeys.creditOfflineStrict,
        );
        return true;
      });

  /// What the DATABASE says: a client that last synced [synced] ago and is
  /// [connected] right now, or not.
  Future<DateTime> joined(
    WidgetTester tester, {
    required Duration synced,
    bool connected = false,
  }) =>
      onDb(tester, () async {
        await db().update(
          'local_state',
          {
            'role': 'C',
            'device_no': 1,
            'ro_mask': SyncSchema.clientReadOnlyMask,
          },
          where: 'id = 1',
        );
        for (final name in const ['invoice_no', 'return_no', 'receipt_no']) {
          final rows = await db()
              .query('counters', where: 'name = ?', whereArgs: [name]);
          if (rows.isEmpty) {
            await db().insert(
              'counters',
              {'name': name, 'value': SyncSchema.numberSpan},
            );
          } else {
            await db().update(
              'counters',
              {'value': SyncSchema.numberSpan},
              where: 'name = ?',
              whereArgs: [name],
            );
          }
        }
        final now = DateTime.now().toUtc();
        final at = now.subtract(synced);
        final store = SyncStore(db());
        await store.write(SyncStore.lastSyncAt, at.millisecondsSinceEpoch);
        await store.write(
          SyncStore.hubLiveAt,
          connected ? now.millisecondsSinceEpoch : 0,
        );
        return at;
      });

  CartTotals totals() =>
      computeCartTotals(const Cart().add(shop.sugar()), shop.ctx);

  SaleCustomer ahmad() =>
      SaleCustomer(customerId: shop.ahmad, name: 'Ahmad');

  /// A page with one button that opens the sheet the way the sale does.
  Widget host(SaleCustomer? customer) => Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                chosen = await showModalBottomSheet<PaymentChoice>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  showDragHandle: true,
                  builder: (_) =>
                      PaymentSheet(totals: totals(), customer: customer),
                );
                closed = true;
              },
              child: const Text('open it'),
            ),
          ),
        ),
      );

  Future<void> until(
    WidgetTester tester,
    bool Function() condition, {
    required String what,
  }) async {
    for (var i = 0; i < 80 && !condition(); i++) {
      await settle(tester, 4);
    }
    expect(condition(), isTrue, reason: what);
  }

  bool shown(String name) => key(name).evaluate().isNotEmpty;

  /// Opens the sheet and waits for the customer's balance.
  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('open it'));
    await until(
      tester,
      () => shown('pay-customer-balance'),
      what: 'the sheet, with the balance',
    );
    await settle(tester, 8);
  }

  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(key('pay-save'));
    await settle(tester, 4);
    await tester.tap(key('pay-save'));
  }

  String saveLabel(WidgetTester tester) => tester
      .widget<Text>(
        find.descendant(of: key('pay-save'), matching: find.byType(Text)),
      )
      .data!;

  const offlineWords = {
    'en': 'this device is offline',
    'tr': 'bu cihaz bağlı değil',
    'ar': 'هذا الجهاز غير متصل',
  };

  for (final locale in const ['ar', 'en', 'tr']) {
    hubOnlyTest('[$locale] warn (the default): a client that is offline '
        'says how old the balance is — one line, on a small phone — and '
        'saving on credit is still one tap, nothing asked', (tester) async {
      final l10n = textsOf(locale);
      final at = await joined(tester, synced: const Duration(hours: 3));
      await pumpAs(
        tester,
        shop.database,
        As.client,
        host(ahmad()),
        locale: locale,
        size: const Size(360, 640),
        textScale: 1.3,
        realTheme: true,
      );
      await open(tester);
      expect(tester.takeException(), isNull);

      final line = tester.widget<Text>(key('pay-offline-balance')).data!;
      expect(line, contains(offlineWords[locale]));
      expect(
        line,
        creditOfflineText(
          l10n,
          CreditOffline(offline: true, lastSyncAt: at),
          now: DateTime.now(),
          locale: locale,
        ),
      );
      // Nothing else is different: no approval, the button says "Save".
      expect(key('pay-offline-approval'), findsNothing);
      expect(saveLabel(tester), l10n.save);

      await save(tester);
      await until(tester, () => closed, what: 'saved with one tap');
      expect(key('credit-limit-confirm'), findsNothing);
      expect(key('pin-entry-dialog'), findsNothing);
      expect(chosen!.payment.paidMinor, 0);
      expect(chosen!.payment.overrideCreditLimit, isFalse);
      expect(tester.takeException(), isNull);
    });

    hubOnlyTest('[$locale] strict, out of touch for over an hour: the sheet '
        'says a manager is needed and asks before it saves', (tester) async {
      final l10n = textsOf(locale);
      await strict(tester);
      await joined(tester, synced: const Duration(hours: 2));
      await pumpAs(
        tester,
        shop.database,
        As.client,
        host(ahmad()),
        locale: locale,
        size: const Size(360, 640),
        textScale: 1.3,
        realTheme: true,
      );
      await open(tester);
      await until(
        tester,
        () => shown('pay-offline-approval'),
        what: 'the notice',
      );
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: key('pay-offline-approval'),
          matching: find.text(l10n.creditOfflineApprovalNotice),
        ),
        findsOneWidget,
      );
      expect(key('pay-offline-balance'), findsOneWidget);
      expect(saveLabel(tester), l10n.creditOfflineApproveAndSave);
      // Within the limit this device knows: it is not the over-limit box.
      expect(key('pay-limit-warning'), findsNothing);

      // No PIN in this shop: a plain, explicit confirmation.
      await save(tester);
      await until(
        tester,
        () => shown('credit-limit-confirm'),
        what: 'asked to confirm',
      );
      expect(find.text(l10n.creditOfflineConfirmTitle), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text(l10n.cancel));
      await animated(tester);
      expect(closed, isFalse, reason: 'not approved: nothing is saved');
      expect(find.byType(PaymentSheet), findsOneWidget);

      await save(tester);
      await until(
        tester,
        () => shown('credit-limit-confirm'),
        what: 'asked again',
      );
      await tester.tap(key('credit-limit-confirm-yes'));
      await until(tester, () => closed, what: 'approved and closed');
      expect(chosen!.payment.overrideCreditLimit, isTrue);
    });
  }

  hubOnlyTest('strict: the approved payment saves, and the audit log has a '
      'credit-limit override marked "offline"; the unapproved one is '
      'refused by the sale itself', (tester) async {
    await strict(tester);
    await joined(tester, synced: const Duration(hours: 2));
    await pumpAs(tester, shop.database, As.client, host(ahmad()));
    await open(tester);
    await save(tester);
    await until(
      tester,
      () => shown('credit-limit-confirm'),
      what: 'asked to confirm',
    );
    await tester.tap(key('credit-limit-confirm-yes'));
    await until(tester, () => closed, what: 'approved');

    Invoice draft() => Invoice.fromCart(
          cart: const Cart().add(shop.sugar()),
          ctx: shop.ctx,
          createdAt: TestShop.saleTime.toUtc(),
          customerId: shop.ahmad,
          customerName: 'Ahmad',
        );
    final refused = await onDb(tester, () async {
      try {
        await shop.invoices
            .save(draft(), payment: const SalePayment(paidMinor: 0));
        return 'saved';
      } on CreditOfflineApprovalException {
        return 'refused';
      }
    });
    expect(refused, 'refused');
    final saved = await onDb(
      tester,
      () => shop.invoices.save(draft(), payment: chosen!.payment),
    );
    final lines = await onDb(tester, () => shop.audit('CREDIT_LIMIT_OVERRIDE'));
    expect(lines, hasLength(1));
    final details = jsonDecode(lines.single['details']! as String) as Map;
    expect(details['offline'], 1);
    expect(details['invoice_no'], saved.invoiceNo);
  });

  hubOnlyTest('strict, with the shop\'s PIN: the PIN is asked, and says why',
      (tester) async {
    await onDb(tester, () => PinRepository(SettingsRepository(db())).set('1234'));
    await strict(tester);
    await joined(tester, synced: const Duration(hours: 2));
    await pumpAs(tester, shop.database, As.client, host(ahmad()));
    await open(tester);
    await save(tester);
    await until(tester, () => shown('pin-entry-dialog'), what: 'PIN asked');
    expect(find.text(textsOf('en').creditOfflinePinReason), findsOneWidget);
    await tester.enterText(key('pin-entry-field'), '1234');
    await tester.tap(key('pin-entry-ok'));
    await until(tester, () => closed, what: 'approved with the PIN');
    expect(chosen!.payment.overrideCreditLimit, isTrue);
  });

  hubOnlyTest('strict, in a shop with users: a cashier who may not manage '
      'customers asks a manager — whose PIN, chosen on the main device, is '
      'checked on this device', (tester) async {
    await onDb(tester, () => seedOwner(shop.database, name: 'Rami'));
    await onDb(
      tester,
      () => seedUser(shop.database, 'Mona',
          presetKey: RolePreset.manager, pin: '2222'),
    );
    final sami = await onDb(
      tester,
      () => seedUser(shop.database, 'Sami', pin: '3333'),
    );
    await strict(tester);
    await joined(tester, synced: const Duration(hours: 2));
    final container = await pumpAs(
      tester,
      shop.database,
      As.client,
      host(ahmad()),
      userId: sami.id,
      size: const Size(400, 800),
    );
    final mayHimself = container
        .read(userSessionProvider)
        .allows(Permission.manageCustomers);
    await open(tester);
    await save(tester);
    if (mayHimself) {
      // (A cashier role that manages customers approves it themselves —
      // the same rule as for a sale over the limit.)
      await until(tester, () => closed, what: 'allowed by his own role');
    } else {
      await until(
        tester,
        () => shown('manager-override-dialog'),
        what: 'ask a manager',
      );
      await tester.enterText(key('manager-override-pin'), '1234');
      await tester.tap(key('manager-override-allow'));
      await until(tester, () => closed, what: 'the manager allowed it');
      final overrides = await onDb(
        tester,
        () => shop.audit('MANAGER_OVERRIDE'),
      );
      expect(overrides, hasLength(1));
    }
    expect(chosen!.payment.overrideCreditLimit, isTrue);
  });

  hubOnlyTest('strict asks nothing of a customer without a limit, of a sale '
      'paid in full, or on a device that is connected', (tester) async {
    await strict(tester);
    await joined(tester, synced: const Duration(hours: 2));

    // Omar has no limit.
    await pumpAs(tester, shop.database, As.client,
        host(SaleCustomer(customerId: omar, name: 'Omar')));
    await open(tester);
    expect(key('pay-offline-balance'), findsOneWidget);
    expect(key('pay-offline-approval'), findsNothing);
    expect(saveLabel(tester), textsOf('en').save);
    await save(tester);
    await until(tester, () => closed, what: 'saved');
    expect(chosen!.payment.overrideCreditLimit, isFalse);

    // Ahmad pays all of it now.
    closed = false;
    await pumpAs(tester, shop.database, As.client, host(ahmad()));
    await open(tester);
    await until(tester, () => shown('pay-offline-approval'), what: 'credit');
    await tester.tap(key('pay-mode-full'));
    await settle(tester, 6);
    expect(key('pay-offline-approval'), findsNothing);
    expect(saveLabel(tester), textsOf('en').save);
    await save(tester);
    await until(tester, () => closed, what: 'saved');
    expect(chosen!.payment.overrideCreditLimit, isFalse);
    expect(chosen!.payment.paidMinor, 8000);
    expect(key('credit-limit-confirm'), findsNothing);

    // Connected right now: no line, no notice.
    closed = false;
    await joined(tester, synced: const Duration(days: 2), connected: true);
    await pumpAs(tester, shop.database, As.client, host(ahmad()));
    await open(tester);
    expect(key('pay-offline-balance'), findsNothing);
    expect(key('pay-offline-approval'), findsNothing);
    await save(tester);
    await until(tester, () => closed, what: 'saved');
    expect(chosen!.payment.overrideCreditLimit, isFalse);
  });

  // ---- App 1.4.6: the rule is about EVERY sale over the limit --------------

  for (final device in const [As.client, As.hub]) {
    hubOnlyTest('strict, over the limit, ${device.name} — connected, nothing '
        'old about its balance: the shop\'s PIN, or no sale', (tester) async {
      await onDb(tester, () async {
        await PinRepository(SettingsRepository(db())).set('1234');
        await db().update(
          'customers',
          {'credit_limit_base_minor': 5000},
          where: 'id = ?',
          whereArgs: [shop.ahmad],
        );
        return true;
      });
      await strict(tester);
      if (device.isClient) {
        await joined(tester, synced: Duration.zero, connected: true);
      }
      await pumpAs(tester, shop.database, device, host(ahmad()));
      await open(tester);
      expect(key('pay-offline-balance'), findsNothing);
      expect(key('pay-limit-warning'), findsOneWidget);
      await save(tester);
      await until(tester, () => shown('pin-entry-dialog'), what: 'PIN asked');
      expect(closed, isFalse);
      await tester.enterText(key('pin-entry-field'), '1234');
      await tester.tap(key('pin-entry-ok'));
      await until(tester, () => closed, what: 'approved with the PIN');
      expect(chosen!.payment.overrideCreditLimit, isTrue);
    });

    hubOnlyTest('strict, over the limit, ${device.name}, a shop with users: a '
        'cashier asks a manager; a manager confirms, and is not asked for a '
        'PIN', (tester) async {
      await onDb(tester, () => seedOwner(shop.database, name: 'Rami'));
      final mona = await onDb(
        tester,
        () => seedUser(shop.database, 'Mona',
            presetKey: RolePreset.manager, pin: '2222'),
      );
      final sami = await onDb(
        tester,
        () async {
          final user = await seedUser(shop.database, 'Sami', pin: '3333');
          await db().update(
            'customers',
            {'credit_limit_base_minor': 5000},
            where: 'id = ?',
            whereArgs: [shop.ahmad],
          );
          return user;
        },
      );
      await strict(tester);
      if (device.isClient) {
        await joined(tester, synced: Duration.zero, connected: true);
      }
      await pumpAs(tester, shop.database, device, host(ahmad()),
          userId: sami.id);
      await open(tester);
      await save(tester);
      await until(
        tester,
        () => shown('manager-override-dialog'),
        what: 'ask a manager',
      );
      await tester.tap(key('manager-override-cancel'));
      await animated(tester);
      expect(closed, isFalse, reason: 'not allowed: nothing is saved');

      await pumpAs(tester, shop.database, device, host(ahmad()),
          userId: mona.id);
      await open(tester);
      await save(tester);
      await until(
        tester,
        () => shown('credit-limit-confirm'),
        what: 'she is told, and says yes',
      );
      await tester.tap(key('credit-limit-confirm-yes'));
      await until(tester, () => closed, what: 'approved');
      expect(chosen!.payment.overrideCreditLimit, isTrue);
    });
  }

  hubOnlyTest('the main device and a device on its own show nothing of it',
      (tester) async {
    await strict(tester);
    await onDb(tester, () async {
      await SyncStore(db()).write(SyncStore.lastSyncAt, 1);
      return true;
    });
    for (final device in const [As.hub, As.standalone]) {
      closed = false;
      await pumpAs(tester, shop.database, device, host(ahmad()));
      await open(tester);
      expect(key('pay-offline-balance'), findsNothing, reason: '$device');
      expect(key('pay-offline-approval'), findsNothing, reason: '$device');
      await save(tester);
      await until(tester, () => closed, what: 'saved on $device');
      expect(chosen!.payment.overrideCreditLimit, isFalse);
    }
  });
}
