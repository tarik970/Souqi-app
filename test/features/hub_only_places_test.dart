import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/vouchers/code_import.dart';
import 'package:souqi/core/widgets/hub_only_notice.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/currency_repository.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/features/archive/archive_screen.dart';
import 'package:souqi/features/archive/invoice_detail_screen.dart';
import 'package:souqi/features/backup/backup_screen.dart';
import 'package:souqi/features/customers/customer_detail_screen.dart';
import 'package:souqi/features/customers/customer_picker_screen.dart';
import 'package:souqi/features/customers/customer_widgets.dart';
import 'package:souqi/features/invoice/invoice_settings_screen.dart';
import 'package:souqi/features/products/product_form_screen.dart';
import 'package:souqi/features/products/products_screen.dart';
import 'package:souqi/features/sale/rates_sheet.dart';
import 'package:souqi/features/sale/sale_providers.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/security/pin_dialogs.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/features/shifts/shift_detail_screen.dart';
import 'package:souqi/features/vouchers/voucher_providers.dart';
import 'package:souqi/features/year_archive/year_archive_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'hub_only_test_kit.dart';

/// THE SWITCHES OF THE SETTINGS PAGE A CLIENT STILL MOVES: this device's
/// own (`SettingsKeys.deviceKeys`) and nothing of the shop's.
const _settingsSwitchesOfTheDevice = <String>[
  'Switch[setting-cash-received]', // SettingsKeys.showCashReceived
  'Switch[setting-price-check]', // SettingsKeys.priceCheckEnabled
  'Switch[setting-ask-pin-on-open]', // SettingsKeys.askPinOnOpen (app 1.4.5)
  // (In its place in a shop with users: 'setting-ask-who-every-time',
  // SettingsKeys.askWhoEveryTime, app 1.4.6.)
  // (Not the daily summary's, although it is this device's own: the summary
  // runs on the main device, and a client shows the switch OFF and still —
  // test/features/client_jobs_notes_test.dart.)
];

/// The same for the invoice settings: the fields and switches of how THIS
/// device prints and shares (the printer's paper, its margins and density,
/// the width of a shared image), by a piece of their name.
const _invoiceControlsOfTheDevice = <String>[
  'paper-custom-mm',
  'side-margin-',
  'printer-dpi',
  'dots-override',
  'share-width-mm',
];

/// "CHANGED ON THE MAIN DEVICE ONLY" WHERE IT IS ONE PART OF A PAGE (app
/// 1.4.1): the settings, the invoice settings, the product form, a
/// customer's accounts, the sale screen's cards and rates, the menus, the
/// PIN — on a client the shop's part is greyed and says so up front, the
/// device's own part works; on the main device and on a shop with one
/// device nothing is locked.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late SecretKeyStore keys;
  final en = textsOf('en');

  setUp(() async {
    database = await openTestDb();
    keys = InMemoryKeyStore();
    FeatureGate.switchOn(
      [...Feature.wholesale, Feature.profit, Feature.shifts],
    );
  });

  tearDown(() async {
    DeviceGate.reset();
    FeatureGate.reset();
    await database.close();
  });

  /// What the database itself says the device is: a client, the way the
  /// join puts it (the repositories and the database's own guard read it
  /// from here, never from `DeviceGate`).
  Future<void> joinAsClient(WidgetTester tester) => onDb(tester, () async {
        await database.db.update(
          'local_state',
          {
            'role': 'C',
            'device_no': 1,
            'ro_mask': SyncSchema.clientReadOnlyMask,
          },
          where: 'id = 1',
        );
        return true;
      });

  const everyone = [As.client, As.hub, As.standalone];
  const notAClient = [As.hub, As.standalone];
  String named(As device) => switch (device) {
        As.client => 'a client',
        As.hub => 'the main device',
        As.standalone => 'a shop with one device',
      };

  // ---- The lock itself ------------------------------------------------------

  group('HubOnly', () {
    Widget host({bool? locked}) => Scaffold(
          body: Column(
            children: [
              HubOnly(
                banner: true,
                locked: locked,
                child: SwitchListTile(
                  key: const ValueKey('a-switch'),
                  title: const Text('Something of the shop'),
                  value: true,
                  onChanged: (_) {},
                ),
              ),
            ],
          ),
        );

    hubOnlyTest('on a client: greyed, inert, and a tap says why',
        (tester) async {
      await pumpAs(tester, database, As.client, host(), size: phoneTall);

      expect(isLocked(tester, key('a-switch')), isTrue);
      expect(find.text(en.hubOnlyBanner), findsOneWidget);
      expect(openControls(tester), isEmpty);

      await tester.tap(key('a-switch'), warnIfMissed: false);
      await animated(tester);
      // Still on, and the sentence is said once more, where the thumb is.
      expect(tester.widget<SwitchListTile>(key('a-switch')).value, isTrue);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text(en.hubOnlyBanner),
        ),
        findsOneWidget,
      );
    });

    for (final device in notAClient) {
      hubOnlyTest('on ${named(device)}: the child, as it is', (tester) async {
        await pumpAs(tester, database, device, host(), size: phoneTall);
        expect(find.byType(HubOnlyLocked), findsNothing);
        expect(find.text(en.hubOnlyBanner), findsNothing);
        expect(openControls(tester), isNotEmpty);
      });
    }

    hubOnlyTest('"locked" decides when the page knows better than the role',
        (tester) async {
      await pumpAs(
        tester,
        database,
        As.standalone,
        host(locked: true),
        size: phoneTall,
      );
      expect(isLocked(tester, key('a-switch')), isTrue);

      await pumpAs(
        tester,
        database,
        As.client,
        host(locked: false),
        size: phoneTall,
      );
      expect(find.byType(HubOnlyLocked), findsNothing);
    });
  });

  // ---- Settings -------------------------------------------------------------

  group('the settings page', () {
    const page = Size(600, 9000);

    // The shop's: what every device of the shop shares.
    const ofTheShop = [
      'setting-shop-type-dropdown',
      'setting-save-new-items',
      'setting-update-prices',
      'setting-auto-favorites',
    ];
    // This device's own.
    const ofTheDevice = ['setting-cash-received'];

    hubOnlyTest('on a client: the banner on top, the shop\'s settings greyed, '
        'this device\'s own open', (tester) async {
      await pumpAs(
        tester,
        database,
        As.client,
        const SettingsScreen(),
        size: page,
      );

      expect(key('settings-hub-only'), findsOneWidget);
      expect(find.text(en.hubOnlyBanner), findsOneWidget);
      expect(find.text(en.hubOnlySettingsDetail), findsOneWidget);
      for (final name in ofTheShop) {
        expect(isLocked(tester, key(name)), isTrue, reason: name);
      }
      for (final name in ofTheDevice) {
        expect(isLocked(tester, key(name)), isFalse, reason: name);
      }
      // EVERY switch that still moves is one of this device's own.
      expect(
        openControls(tester)
            .where((name) => name.startsWith('Switch'))
            .map((name) => name.split(' "').first),
        unorderedEquals(_settingsSwitchesOfTheDevice),
      );
      // The shop's own, tile by tile — each greyed where it is on the page.
      for (final name in const [
        'setting-auto-delete',
        'setting-due-soon',
        'setting-reminder-text',
        'setting-pin',
        'setting-admin-require-pin',
        'setting-pin-auto-lock',
        'setting-debt-due-days',
        'setting-debt-require-pin',
        'setting-debt-reminder',
        'setting-profit',
        'setting-shifts',
      ]) {
        if (key(name).evaluate().isEmpty) continue;
        expect(isLocked(tester, key(name)), isTrue, reason: name);
      }
      // …and what opens a page to be read, or is this device's own, is not.
      for (final name in const [
        'setting-price-check',
        'setting-daily-summary',
        'setting-backup',
        'setting-region',
        'setting-audit-log',
      ]) {
        if (key(name).evaluate().isEmpty) continue;
        expect(isLocked(tester, key(name)), isFalse, reason: name);
      }
      expect(tester.takeException(), isNull);
    });

    hubOnlyTest('on a client: a tap on a greyed setting says where it is '
        'changed, and nothing moves', (tester) async {
      await pumpAs(
        tester,
        database,
        As.client,
        const SettingsScreen(),
        size: page,
      );
      final before = tester
          .widget<SwitchListTile>(key('setting-save-new-items'))
          .value;

      await tester.tap(key('setting-save-new-items'), warnIfMissed: false);
      await animated(tester);

      expect(
        tester.widget<SwitchListTile>(key('setting-save-new-items')).value,
        before,
      );
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text(en.hubOnlyBanner),
        ),
        findsOneWidget,
      );
      expect(find.text(en.hubOnlyMessage), findsNothing);
    });

    hubOnlyTest('on a client: every switch that still moves is SAVED — none '
        'is refused after the tap', (tester) async {
      await joinAsClient(tester);
      await pumpAs(
        tester,
        database,
        As.client,
        const SettingsScreen(),
        size: page,
      );
      final count = openSwitches().evaluate().length;
      expect(count, greaterThan(0));

      for (var index = 0; index < count; index++) {
        await pumpAs(
          tester,
          database,
          As.client,
          const SettingsScreen(),
          size: page,
        );
        final toggle = openSwitches().at(index);
        final before = tester.widget<Switch>(toggle).value;
        await tester.tap(toggle);
        await animated(tester);

        expect(find.text(en.hubOnlyMessage), findsNothing, reason: '$index');
        expect(find.text(en.saveFailedGeneric), findsNothing,
            reason: '$index');
        // It moved and stayed — unless it asked something first, or (app
        // 1.4.5, "Ask for a PIN when the app opens" in a shop that has no
        // PIN yet) said where the PIN is chosen.
        final saidWhy = find.text(en.hubOnlyPinChoose).evaluate().isNotEmpty;
        if (!saidWhy &&
            find.byType(Dialog).evaluate().isEmpty &&
            find.byType(BottomSheet).evaluate().isEmpty) {
          expect(
            tester.widget<Switch>(openSwitches().at(index)).value,
            !before,
            reason: 'switch $index did not stay',
          );
        }
      }
    });

    for (final device in notAClient) {
      hubOnlyTest('on ${named(device)}: no banner, nothing greyed',
          (tester) async {
        await pumpAs(
          tester,
          database,
          device,
          const SettingsScreen(),
          size: page,
        );
        expect(find.text(en.hubOnlyBanner), findsNothing);
        expect(find.text(en.hubOnlySettingsDetail), findsNothing);
        expect(find.byType(HubOnlyLocked), findsNothing);
        for (final name in [...ofTheShop, ...ofTheDevice]) {
          expect(isLocked(tester, key(name)), isFalse, reason: name);
        }
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the invoice settings', () {
    const page = Size(600, 9000);

    // What the invoice SAYS: the shop's.
    const ofTheShop = [
      'shop-name',
      'header-text',
      'footer-text',
      'invoice-language',
      'toggle-item-code',
      'toggle-paid-amount',
      'currency-display',
      'country-code',
    ];
    // How THIS device prints and shares.
    const ofTheDevice = ['output-mode', 'paper-width'];

    hubOnlyTest('on a client: what the invoice says is greyed, how this '
        'device prints is open', (tester) async {
      await pumpAs(
        tester,
        database,
        As.client,
        const InvoiceSettingsScreen(),
        size: page,
      );

      expect(key('invoice-settings-hub-only'), findsOneWidget);
      expect(find.text(en.hubOnlyBanner), findsOneWidget);
      for (final name in ofTheShop) {
        expect(isLocked(tester, key(name)), isTrue, reason: name);
      }
      for (final name in ofTheDevice) {
        expect(isLocked(tester, key(name)), isFalse, reason: name);
      }
      // EVERY switch and field that still reacts is the device's own.
      final open = openControls(tester)
          .where(
            (name) =>
                name.startsWith('Switch') || name.startsWith('TextField'),
          )
          .toList();
      expect(open, isNotEmpty);
      final ofThisDevice = [
        ..._invoiceControlsOfTheDevice,
        // The printer's cutter, and "a shared image as wide as the paper".
        en.cutPaperLabel,
        en.shareWidthLabel,
      ];
      for (final name in open) {
        expect(
          ofThisDevice.any(name.contains),
          isTrue,
          reason: '$name still reacts on a client',
        );
      }
      expect(tester.takeException(), isNull);
    });

    hubOnlyTest('on a client: every switch that still moves is SAVED',
        (tester) async {
      await joinAsClient(tester);
      await pumpAs(
        tester,
        database,
        As.client,
        const InvoiceSettingsScreen(),
        size: page,
      );
      final count = openSwitches().evaluate().length;
      for (var index = 0; index < count; index++) {
        await pumpAs(
          tester,
          database,
          As.client,
          const InvoiceSettingsScreen(),
          size: page,
        );
        await tester.tap(openSwitches().at(index));
        await animated(tester);
        expect(find.text(en.hubOnlyMessage), findsNothing, reason: '$index');
        expect(find.text(en.saveFailedGeneric), findsNothing,
            reason: '$index');
      }
    });

    for (final device in notAClient) {
      hubOnlyTest('on ${named(device)}: no banner, nothing greyed',
          (tester) async {
        await pumpAs(
          tester,
          database,
          device,
          const InvoiceSettingsScreen(),
          size: page,
        );
        expect(find.text(en.hubOnlyBanner), findsNothing);
        expect(find.byType(HubOnlyLocked), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  });

  // ---- Products -------------------------------------------------------------

  group('the product form', () {
    Future<Widget> cardForm(WidgetTester tester) => onDb(tester, () async {
          final id = await insertProduct(
            database.db,
            name: 'Card 5000',
            code: '301',
            kind: 'SERVICE',
            soldFromCodeStock: 1,
          );
          final card = await ProductRepository(database.db).getById(id);
          return ProductFormScreen(product: card);
        });

    hubOnlyTest('on a client: "sold from code stock" and its warning are '
        'greyed under their own line — the product itself is edited',
        (tester) async {
      final form = await cardForm(tester);
      await pumpAs(tester, database, As.client, form);

      expect(key('product-code-stock-hub-only'), findsOneWidget);
      expect(find.text(en.hubOnlyCardCodes), findsOneWidget);
      expect(isLocked(tester, key('product-code-stock')), isTrue);
      expect(isLocked(tester, key('product-low-stock')), isTrue);
      // The product's own fields and Save are this device's.
      final open = openControls(tester);
      expect(open.where((name) => name.startsWith('TextField')), isNotEmpty);
      expect(open.where((name) => name.contains(en.save)), isNotEmpty);
      // Nothing else of the form is locked.
      expect(find.byType(HubOnlyLocked), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    for (final device in notAClient) {
      hubOnlyTest('on ${named(device)}: the whole form', (tester) async {
        final form = await cardForm(tester);
        await pumpAs(tester, database, device, form);
        expect(find.text(en.hubOnlyCardCodes), findsNothing);
        expect(find.byType(HubOnlyLocked), findsNothing);
        expect(isLocked(tester, key('product-code-stock')), isFalse);
      });
    }
  });

  group('the products menu', () {
    for (final device in everyone) {
      hubOnlyTest('on ${named(device)}: the bulk changes and the merge are '
          '${device.isClient ? 'greyed, with the reason' : 'offered'}',
          (tester) async {
        await pumpAs(
          tester,
          database,
          device,
          const ProductsScreen(),
          size: phoneTall,
        );
        await tester.tap(find.byType(PopupMenuButton<void>).first);
        await animated(tester);

        for (final name in const [
          'products-bulk-price',
          'products-bulk-cost',
          'products-merge-duplicates',
        ]) {
          final entry = tester.widget<PopupMenuItem<void>>(key(name));
          expect(entry.enabled, !device.isClient, reason: name);
          expect(
            find.descendant(
              of: key(name),
              matching: find.text(en.hubOnlyBanner),
            ),
            device.isClient ? findsOneWidget : findsNothing,
            reason: name,
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the archive menu', () {
    for (final device in everyone) {
      hubOnlyTest('on ${named(device)}: "delete a period" is '
          '${device.isClient ? 'greyed, with the reason' : 'offered'}',
          (tester) async {
        await pumpAs(
          tester,
          database,
          device,
          const ArchiveScreen(),
          size: phoneTall,
        );
        await tester.tap(find.byType(PopupMenuButton<void>).first);
        await animated(tester);

        final entry = tester
            .widget<PopupMenuItem<void>>(key('archive-delete-range'));
        expect(entry.enabled, !device.isClient);
        expect(
          find.descendant(
            of: key('archive-delete-range'),
            matching: find.text(en.hubOnlyBanner),
          ),
          device.isClient ? findsOneWidget : findsNothing,
        );
      });

      hubOnlyTest('on ${named(device)}: "delete" on an invoice is '
          '${device.isClient ? 'greyed' : 'offered'}', (tester) async {
        final id = await onDb(
          tester,
          () => insertInvoice(database.db, invoiceNo: 1),
        );
        await pumpAs(
          tester,
          database,
          device,
          InvoiceDetailScreen(invoiceId: id),
          size: phoneTall,
        );

        final delete = tester.widget<IconButton>(key('archive-delete-invoice'));
        expect(delete.onPressed == null, device.isClient);
        expect(
          delete.tooltip,
          device.isClient ? en.hubOnlyDeleteInvoices : en.delete,
        );
      });
    }
  });

  // ---- Customers ------------------------------------------------------------

  group('a customer\'s cards and accounts', () {
    Future<int> customerWithAccount(WidgetTester tester) =>
        onDb(tester, () async {
          final customers = CustomerRepository(database.db);
          final id = await customers.insert(const Customer(name: 'Ahmad'));
          await customers.insertAccount(
            CustomerAccount(
              customerId: id,
              accountNumber: '0011-2233',
              provider: 'MTN',
              renewalDays: 30,
              nextDueAt: DateTime(2026, 12, 4),
            ),
          );
          return id;
        });

    for (final device in everyone) {
      // App 1.4.3: accounts and renewals are every device's.
      hubOnlyTest('on ${named(device)}: "Add" and "Renew" are offered',
          (tester) async {
        final id = await customerWithAccount(tester);
        await pumpAs(
          tester,
          database,
          device,
          CustomerDetailScreen(customerId: id),
        );

        final add = tester.widget<TextButton>(key('customer-add-account'));
        expect(add.onPressed, isNotNull);
        expect(find.text(en.hubOnlyRenewal), findsNothing);
        final renews = tester.widgetList<ButtonStyleButton>(
          find.descendant(
            of: find.byType(RenewButton),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        );
        expect(renews, isNotEmpty);
        for (final renew in renews) {
          expect(renew.onPressed, isNotNull);
        }
        expect(tester.takeException(), isNull);
      });
    }

    hubOnlyTest('"Renew" works on a client wherever it is shown (app 1.4.3)',
        (tester) async {
      var taps = 0;
      Widget host() => Scaffold(
            body: Center(child: RenewButton(onPressed: () => taps++)),
          );
      await pumpAs(tester, database, As.client, host(), size: phoneTall);
      await tester.tap(find.byType(RenewButton));
      expect(taps, 1);

      await pumpAs(tester, database, As.standalone, host(), size: phoneTall);
      await tester.tap(find.byType(RenewButton));
      expect(taps, 2);
    });

    for (final device in everyone) {
      hubOnlyTest('on ${named(device)}: the customer picker says nothing '
          'about the main device, and a picked account goes into the sale',
          (tester) async {
        await customerWithAccount(tester);
        final container = await pumpAs(
          tester,
          database,
          device,
          const CustomerPickerScreen(),
          size: phoneTall,
        );
        expect(find.text(en.hubOnlyRenewal), findsNothing);

        container.read(saleCustomerProvider.notifier).attach(
              const SaleCustomer(
                customerId: 1,
                name: 'Ahmad',
                accountId: 1,
                accountNumber: '0011-2233',
                accountProvider: 'MTN',
              ),
              reprice: false,
            );
        final attached = container.read(saleCustomerProvider)!;
        expect(attached.customerId, 1);
        expect(attached.name, 'Ahmad');
        expect(attached.accountId, 1);
        expect(attached.accountNumber, '0011-2233');
      });
    }
  });

  // ---- The sale screen ------------------------------------------------------

  group('the sale screen', () {
    Future<int> cardInStock(WidgetTester tester) => onDb(tester, () async {
          final now = DateTime.now().millisecondsSinceEpoch;
          final id = await database.db.insert('products', {
            'name': 'Card 5000',
            'name_norm': 'card 5000',
            'code': '301',
            'kind': 'SERVICE',
            'price_minor': 5000,
            'currency_code': 'SYP',
            'is_favorite': 1,
            'sold_from_code_stock': 1,
            'created_at': now,
            'updated_at': now,
          });
          await VoucherRepository(database.db, CodeCipher(keys)).addBatch(
            productId: id,
            parsed: parseCodeList(
              '1111222233334444\n5555666677778888',
              columns: CodeColumns.codeOnly,
            ),
          );
          return id;
        });

    /// What the main device's hand-over leaves on a counter (app 1.4.2):
    /// the database is a client's, [mine] of the two codes are its own and
    /// their secrets are kept under this device's own key.
    Future<void> counterWith(WidgetTester tester, int mine) => onDb(
          tester,
          () async {
            final codes = await database.db.query('voucher_codes', orderBy: 'id');
            await database.db.update('voucher_codes', {'reserved_device_id': '0'});
            for (final code in codes.take(mine)) {
              await database.db.update(
                'voucher_codes',
                {'reserved_device_id': '${clientDevice.deviceNo}'},
                where: 'id = ?',
                whereArgs: [code['id']],
              );
            }
            await database.db.update(
              'local_state',
              {
                'role': 'C',
                'shop_id': Uint8List.fromList(List<int>.filled(16, 9)),
                'device_no': clientDevice.deviceNo,
              },
              where: 'id = 1',
            );
            final kept = await CodeLeases(database.db).store(
              {
                for (final code in codes.take(mine))
                  SyncSchema.uuidText(code['uuid']): '1111222233334444',
              },
              CodeCipher(keys),
            );
            expect(kept, mine);
            return true;
          },
        );

    hubOnlyTest('on a client: the cards it was handed are sold like '
        'anything else — the count is what THIS device holds',
        (tester) async {
      final card = await cardInStock(tester);
      await counterWith(tester, 1);
      final container = await pumpAs(
        tester,
        database,
        As.client,
        const SaleScreen(),
        size: phoneTall,
        keyStore: keys,
      );

      // Nothing is greyed, nothing says "the main device's".
      expect(find.text(en.hubOnlyCardCodes), findsNothing);
      expect(
        find.descendant(
          of: key('favorite-stock-$card'),
          matching: find.text('1'),
        ),
        findsOneWidget,
        reason: 'one of the two cards of the shop is on this device',
      );
      await tester.enterText(key('sale-search-field'), 'card');
      await animated(tester);
      expect(find.textContaining('In stock: 1'), findsOneWidget);
      await tester.tap(key('search-row-detail-$card'));
      await animated(tester);
      // The quantity sheet counts what this device holds, too: one goes
      // into the sale, two do not.
      final add = find.widgetWithText(FilledButton, en.addToCart);
      expect(tester.widget<Text>(key('qty-stock')).data, 'In stock: 1');
      await tester.tap(key('qty-preset-2000'));
      await settle(tester);
      expect(tester.widget<Text>(key('qty-stock')).data, 'Only 1 in stock');
      expect(tester.widget<FilledButton>(add).onPressed, isNull);
      await tester.tap(key('qty-preset-1000'));
      await settle(tester);
      await tester.tap(add);
      await animated(tester);
      expect(container.read(cartProvider).lines, hasLength(1));
      expect(container.read(cartProvider).codeStockQuantities[card], 1);
      // With that one in the sale, there is none left to add.
      await tester.enterText(key('sale-search-field'), 'card');
      await animated(tester);
      await tester.tap(key('search-row-detail-$card'));
      await animated(tester);
      expect(
        tester.widget<Text>(key('qty-stock')).data,
        en.leaseNoneHereShort,
      );
      expect(tester.widget<FilledButton>(add).onPressed, isNull);
      // What a scan or a Save that comes too late says, on a counter.
      expect(
        cardStockShortText(en, 'Card 5000', '2', '1'),
        en.leaseShortHere('Card 5000', '2', '1'),
      );
      expect(tester.takeException(), isNull);
    });

    hubOnlyTest('on a client that holds none: "no cards left on this '
        'device" — not "out of stock", the shop has them', (tester) async {
      final card = await cardInStock(tester);
      await counterWith(tester, 0);
      final container = await pumpAs(
        tester,
        database,
        As.client,
        const SaleScreen(),
        size: phoneTall,
        keyStore: keys,
      );

      await tester.enterText(key('sale-search-field'), 'card');
      await animated(tester);
      expect(
        tester.widget<Text>(key('search-row-detail-$card')).data,
        contains(en.leaseNoneHereShort),
      );
      await tester.tap(key('search-row-detail-$card'));
      await animated(tester);
      // The sheet opens, says the same and adds nothing.
      expect(
        tester.widget<Text>(key('qty-stock')).data,
        en.leaseNoneHereShort,
      );
      expect(find.text('Out of stock'), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, en.addToCart),
            )
            .onPressed,
        isNull,
      );
      expect(container.read(cartProvider).lines, isEmpty);
      // What a scan of its barcode says, on a counter.
      expect(cardStockOutText(en, 'Card 5000'), en.leaseNoneHere('Card 5000'));
      expect(
        cardStockOutText(en, 'Card 5000'),
        isNot(en.stockOutWarning('Card 5000')),
      );
      expect(tester.takeException(), isNull);
    });

    for (final device in notAClient) {
      hubOnlyTest('on ${named(device)}: a card is sold as always',
          (tester) async {
        final card = await cardInStock(tester);
        await pumpAs(
          tester,
          database,
          device,
          const SaleScreen(),
          size: phoneTall,
          keyStore: keys,
        );
        expect(key('favorite-stock-$card'), findsOneWidget);
        expect(find.text(en.hubOnlyCardCodes), findsNothing);

        await tester.enterText(key('sale-search-field'), 'card');
        await animated(tester);
        expect(find.textContaining('In stock: 2'), findsOneWidget);
      });
    }

    Widget ratesHost() => Consumer(
          builder: (context, ref, _) => Scaffold(
            body: Center(
              child: FilledButton(
                key: const ValueKey('open-rates'),
                onPressed: () async {
                  final currencies = await CurrencyRepository(
                    database.db,
                    SettingsRepository(database.db),
                  ).list();
                  if (!context.mounted) return;
                  await openRatesQuickAction(
                    context,
                    baseCode: 'SYP',
                    currencies: currencies,
                  );
                },
                child: const Text('Rates'),
              ),
            ),
          ),
        );

    Future<void> openRates(WidgetTester tester) async {
      await tester.tap(key('open-rates'));
      for (var i = 0; i < 6; i++) {
        await animated(tester);
      }
    }

    hubOnlyTest('on a client: the rates are read under the banner — no row '
        'opens the rate dialog', (tester) async {
      await pumpAs(tester, database, As.client, ratesHost(), size: phoneTall);
      await openRates(tester);

      expect(find.byType(RatesSheet), findsOneWidget);
      expect(find.text(en.hubOnlyBanner), findsOneWidget);
      expect(
        openControls(tester, within: find.byType(RatesSheet)),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    });

    hubOnlyTest('on a shop with one device: the rate is changed from the '
        'sale screen as always', (tester) async {
      await pumpAs(
        tester,
        database,
        As.standalone,
        ratesHost(),
        size: phoneTall,
      );
      await openRates(tester);
      expect(find.text(en.hubOnlyBanner), findsNothing);
      // One other currency: straight to its dialog; several: the list,
      // whose rows open it.
      final sheet = find.byType(RatesSheet);
      if (sheet.evaluate().isEmpty) {
        expect(find.byType(Dialog), findsOneWidget);
      } else {
        expect(openControls(tester, within: sheet), isNotEmpty);
      }
    });
  });

  // ---- The PIN --------------------------------------------------------------

  group('the shop\'s PIN', () {
    bool? answer;
    Widget host() => Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => FilledButton(
                key: const ValueKey('ask-pin'),
                onPressed: () async =>
                    answer = await requirePin(context, reason: 'To do it'),
                child: const Text('Ask'),
              ),
            ),
          ),
        );

    setUp(() => answer = null);

    Future<void> ask(WidgetTester tester) async {
      await tester.tap(key('ask-pin'));
      for (var i = 0; i < 4; i++) {
        await animated(tester);
      }
    }

    hubOnlyTest('on a client without a PIN: "Choose a PIN" does not open — '
        'it says the PIN is chosen on the main device', (tester) async {
      await pumpAs(tester, database, As.client, host(), size: phoneTall);
      await ask(tester);

      expect(key('pin-set-dialog'), findsNothing);
      expect(key('pin-entry-dialog'), findsNothing);
      expect(find.text(en.hubOnlyPinChoose), findsOneWidget);
      expect(answer, isFalse);
    });

    hubOnlyTest('on a shop with one device without a PIN: "Choose a PIN" '
        'opens', (tester) async {
      await pumpAs(tester, database, As.standalone, host(), size: phoneTall);
      await ask(tester);
      expect(key('pin-set-dialog'), findsOneWidget);
      expect(find.text(en.hubOnlyPinChoose), findsNothing);
    });

    for (final device in everyone) {
      hubOnlyTest('on ${named(device)} with a PIN: the PIN is asked, '
          '${device.isClient ? 'and "Forgot PIN?" is a line that says where '
              'it is reset' : 'with "Forgot PIN?"'}', (tester) async {
        await onDb(tester, () async {
          await PinRepository(SettingsRepository(database.db)).set('2580');
          return true;
        });
        await pumpAs(tester, database, device, host(), size: phoneTall);
        await ask(tester);

        expect(key('pin-entry-dialog'), findsOneWidget);
        expect(
          key('pin-forgot-hub-only'),
          device.isClient ? findsOneWidget : findsNothing,
        );
        expect(
          find.text(en.hubOnlyPinForgot),
          device.isClient ? findsOneWidget : findsNothing,
        );
        expect(
          key('pin-forgot'),
          device.isClient ? findsNothing : findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  // ---- Shifts ---------------------------------------------------------------

  group('a shift', () {
    /// A shift opened on device [deviceNo] of the shop.
    Future<int> shiftOf(WidgetTester tester, int deviceNo) =>
        onDb(tester, () async {
          final shift = await ShiftRepository(
            database.db,
            clock: () => hubOnlyNow,
          ).open();
          await database.db.update(
            'shifts',
            {'opened_device_id': '$deviceNo'},
            where: 'id = ?',
            whereArgs: [shift.id],
          );
          return shift.id;
        });

    hubOnlyTest('on a client: a shift opened on ANOTHER device is read under '
        'the banner — "Close" is greyed', (tester) async {
      final id = await shiftOf(tester, 0);
      await pumpAs(
        tester,
        database,
        As.client,
        ShiftDetailScreen(shiftId: id),
      );

      expect(key('shift-detail-hub-only'), findsOneWidget);
      expect(find.text(en.hubOnlyBanner), findsOneWidget);
      expect(
        tester.widget<ButtonStyleButton>(key('shift-detail-close')).onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
    });

    hubOnlyTest('on a client: ITS OWN shift is closed here', (tester) async {
      final id = await shiftOf(tester, clientDevice.deviceNo);
      await pumpAs(
        tester,
        database,
        As.client,
        ShiftDetailScreen(shiftId: id),
      );

      expect(find.text(en.hubOnlyBanner), findsNothing);
      expect(
        tester.widget<ButtonStyleButton>(key('shift-detail-close')).onPressed,
        isNotNull,
      );
    });

    for (final device in notAClient) {
      hubOnlyTest('on ${named(device)}: any shift is closed here',
          (tester) async {
        final id = await shiftOf(tester, 3);
        await pumpAs(
          tester,
          database,
          device,
          ShiftDetailScreen(shiftId: id),
        );
        expect(find.text(en.hubOnlyBanner), findsNothing);
        expect(
          tester
              .widget<ButtonStyleButton>(key('shift-detail-close'))
              .onPressed,
          isNotNull,
        );
      });
    }
  });

  // ---- A shop with several devices, whichever this one is -------------------

  group('archiving a year and restoring a backup', () {
    for (final device in everyone) {
      // Since 1.4.3 the main device archives and restores; a counter not.
      final shared = device == As.client;
      hubOnlyTest('on ${named(device)}: archiving a year is '
          '${shared ? 'greyed, and the page says why at the top' : 'offered'}',
          (tester) async {
        await pumpAs(tester, database, device, const YearArchiveScreen());

        expect(
          key('archive-year-paired'),
          shared ? findsOneWidget : findsNothing,
        );
        expect(
          find.text(en.archCounterNotice),
          shared ? findsOneWidget : findsNothing,
        );
        expect(
          tester.widget<ListTile>(key('archive-year-custom')).enabled,
          !shared,
        );
        // An archive file is opened and read on every device.
        expect(
          tester.widget<ListTile>(key('archive-file-open')).enabled,
          isTrue,
        );
        expect(tester.takeException(), isNull);
      });

      hubOnlyTest('on ${named(device)}: "Restore" is '
          '${shared ? 'greyed, and says why' : 'offered'}', (tester) async {
        await pumpAs(tester, database, device, const BackupScreen());

        expect(
          key('backup-restore-paired'),
          shared ? findsOneWidget : findsNothing,
        );
        expect(
          find.text(en.pairedNoRestore),
          shared ? findsOneWidget : findsNothing,
        );
        expect(
          tester.widget<ButtonStyleButton>(key('backup-restore')).onPressed ==
              null,
          shared,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });
}

/// A phone, tall enough that nothing a test taps is below the fold.
const phoneTall = Size(600, 1300);
