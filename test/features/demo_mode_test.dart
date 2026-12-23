import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/app.dart';
import 'package:souqi/app_root.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/config/wholesale.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/licensing/license_service.dart';
import 'package:souqi/core/licensing/license_status.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/activity_alerts.dart';
import 'package:souqi/data/repositories/schema14_followup.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/features/backup/backup_screen.dart';
import 'package:souqi/features/debts/report/debt_report_settings_screen.dart';
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/demo/demo_catalog.dart';
import 'package:souqi/features/demo/demo_mode.dart';
import 'package:souqi/features/demo/demo_sheet.dart';
import 'package:souqi/features/home/home_screen.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/license/license_providers.dart';
import 'package:souqi/features/license/license_screen.dart';
import 'package:souqi/features/sale/sale_screen.dart';
import 'package:souqi/features/settings/about_screen.dart';
import 'package:souqi/features/settings/retention_tile.dart';
import 'package:souqi/features/settings/settings_screen.dart';
import 'package:souqi/features/settings/storage_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/licensing/license_test_kit.dart';
import '../data/db_test_utils.dart';
import '../data/quick_database.dart';
import '../settle.dart';
import 'invoice_test_utils.dart';
import 'report_test_utils.dart';

/// What the shop's own database is at one moment: every row of every table,
/// and the file itself.
class _Snapshot {
  _Snapshot(this.rows, this.fileLength, this.fileHash, this.modified);

  final String rows;
  final int fileLength;
  final int fileHash;
  final DateTime modified;

  @override
  String toString() => 'file of $fileLength bytes (#$fileHash), '
      'written $modified, ${rows.length} characters of rows';
}

/// DEMO MODE (app 1.2.0) through the real top of the app, `SouqiRoot`: the
/// shop's own database is a FILE here, and the demo is the file beside it.
///
/// - the shop's file is not written by entering, selling in, or leaving a
///   demo — row by row and byte by byte;
/// - what the shop's license and its own switches turn on is back exactly;
/// - no licensing in a demo, even when the shop itself is locked;
/// - the banner is on every screen and above a dialog, and one tap leaves;
/// - no backup, no activation, no retention and no daily job from a demo.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late TestDeveloper developer;
  late Directory dir;
  late String realPath;
  late String demoPath;
  late AppDatabase real;
  late InMemoryKeyStore keys;
  late FakeLicensePlatform phone;
  late TestClock clock;
  late FakeNativeBridge realBridge;
  late FakeNativeBridge demoBridge;
  late FakeReportPlatform realJobs;

  final t0 = DateTime.utc(2026, 11, 26, 10);

  const banner = ValueKey('demo-banner');

  Future<void> settle(WidgetTester tester, [int rounds = 12]) =>
      settleRounds(tester, rounds);

  Future<void> animated(WidgetTester tester) => settle(tester, 30);

  /// Pumps until [done] — for work whose length is the database's.
  Future<void> until(
    WidgetTester tester,
    bool Function() done, {
    required String what,
  }) async {
    final watch = Stopwatch()..start();
    while (!done()) {
      if (watch.elapsed > const Duration(seconds: 90)) {
        fail('never happened: $what');
      }
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
    }
    await settle(tester);
  }

  Future<T> db<T extends Object>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    final result = await tester.runAsync(
      () => action().timeout(const Duration(seconds: 60)),
    );
    if (result == null) throw StateError('runAsync returned no result');
    return result;
  }

  /// Runs [action] from the test's own zone and pumps until it is done.
  ///
  /// For everything asked while the app is on screen: its providers load in
  /// the test's zone, and work that waits for them (or for a database lock
  /// they hold) never ends inside `runAsync`, where nothing is pumped.
  Future<T> pumped<T>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    T? result;
    Object? error;
    StackTrace? trace;
    var done = false;
    unawaited(
      action().then<void>(
        (value) {
          result = value;
          done = true;
        },
        onError: (Object e, StackTrace s) {
          error = e;
          trace = s;
          done = true;
        },
      ),
    );
    await until(tester, () => done, what: 'an action of the test');
    if (error != null) Error.throwWithStackTrace(error!, trace!);
    return result as T;
  }

  void window(WidgetTester tester, {bool tall = false}) {
    // Tall enough for the whole settings list of a shop with every feature
    // (it grew in 1.4.5): its last row, "About", is built only when it is
    // near the screen.
    tester.view.physicalSize = Size(1200, tall ? 14000 : 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  Future<LicenseService> startService(WidgetTester tester) => db(tester, () async {
        final service = testLicenseService(
          db: real.db,
          keys: keys,
          platform: phone,
          clock: clock,
          developer: developer,
        );
        await service.start();
        return service;
      });

  /// The whole app from its root, as `main` starts it — on the shop's own
  /// database file, with [service] as the license check of this start.
  Future<void> pumpRoot(
    WidgetTester tester,
    LicenseService service, {
    bool tall = false,
  }) async {
    window(tester, tall: tall);
    // What `AppStart.load` puts in force.
    final start = await pumped(tester, () async {
      FeatureGate.apply(service.status.featureMask);
      final settings = SettingsRepository(real.db);
      await loadFeatureSwitches(settings);
      final language = await settings.getString(SettingsKeys.appLanguage);
      RegionFormats.apply(
        RegionFormat.fromMap(await settings.getAll()),
        appLanguage: language,
      );
      return AppStart(
        database: real,
        license: service,
        locale: Locale(language),
        setupDone: true,
        keys: keys,
        platform: phone,
      );
    });
    await tester.pumpWidget(
      SouqiRoot(
        key: UniqueKey(),
        start: start,
        demoFactory: databaseFactoryFfi,
        testOverrides: [
          platformBridgeProvider.overrideWithValue(realBridge),
          reportPlatformProvider.overrideWithValue(realJobs),
          secretKeyStoreProvider.overrideWithValue(keys),
        ],
        demoTestOverrides: [
          platformBridgeProvider.overrideWithValue(demoBridge),
        ],
      ),
    );
    await settle(tester, 30);
  }

  ProviderContainer scope(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(SouqiApp)));

  bool inDemo() => find.byKey(banner).evaluate().isNotEmpty;

  /// Enters the demo the way the sheet does (`DemoController.enter`).
  Future<void> enterDemo(
    WidgetTester tester,
    DemoShopType type,
    String language,
  ) async {
    final controller = scope(tester).read(demoControllerProvider)!;
    expect(controller.active, isFalse);
    await pumped(
      tester,
      () => controller.enter(DemoRequest(type: type, language: language)),
    );
    await until(tester, inDemo, what: 'the demo shop is on screen');
    await settle(tester, 30);
    expect(find.byKey(banner), findsOneWidget);
  }

  /// One tap on the banner, and the app is back on the shop's own data.
  Future<void> leaveByBanner(WidgetTester tester) async {
    await tester.tap(find.byKey(banner));
    await until(tester, () => !inDemo(), what: 'the banner is gone');
    await until(
      tester,
      () => !File(demoPath).existsSync(),
      what: 'the demo file is deleted',
    );
    await settle(tester, 30);
  }

  Future<_Snapshot> snapshot(WidgetTester tester) => pumped(tester, () async {
        final out = StringBuffer();
        final tables = await real.db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name",
        );
        for (final table in tables) {
          final name = table['name']! as String;
          final rows = await real.db.rawQuery('SELECT * FROM "$name"');
          out.writeln('== $name: ${rows.length}');
          for (final row in rows) {
            out.writeln([
              for (final value in row.values)
                value is List<int> ? base64Encode(value) : '$value',
            ].join('|'));
          }
        }
        final file = File(realPath);
        final bytes = file.readAsBytesSync();
        var hash = 0x811c9dc5;
        for (final byte in bytes) {
          hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
        }
        return _Snapshot(
          out.toString(),
          bytes.length,
          hash,
          file.lastModifiedSync(),
        );
      });

  void expectUntouched(_Snapshot now, _Snapshot before, String when) {
    expect(now.rows, before.rows, reason: 'rows of the real database, $when');
    expect(now.fileLength, before.fileLength, reason: 'file length, $when');
    expect(now.fileHash, before.fileHash, reason: 'file bytes, $when');
    expect(now.modified, before.modified, reason: 'file written, $when');
    // And nothing of sqlite's is left beside it: no write is under way.
    for (final suffix in const ['-journal', '-wal']) {
      expect(File('$realPath$suffix').existsSync(), isFalse, reason: when);
    }
  }

  Future<int> count(WidgetTester tester, Database database, String table) =>
      pumped(tester, () async {
        final rows = await database.rawQuery('SELECT COUNT(*) FROM $table');
        return rows.first.values.first! as int;
      });

  /// A cash sale of one product of the shop in [container]'s scope, saved
  /// the way the sale screen saves it.
  Future<Invoice> sellOne(WidgetTester tester, ProviderContainer container) =>
      pumped(tester, () async {
        final database = container.read(databaseProvider).db;
        final base = await SettingsRepository(database)
            .getString(SettingsKeys.baseCurrencyCode);
        final product = (await database.query(
          'products',
          where: "kind = 'GOODS' AND currency_code = ?",
          whereArgs: [base],
          orderBy: 'id',
          limit: 1,
        ))
            .single;
        final currencies = [
          for (final row in await database.query('currencies'))
            Currency.fromMap(row),
        ];
        final cart = const Cart().add(CartLine(
          productId: product['id']! as int,
          name: product['name']! as String,
          unitPriceMinor: product['price_minor']! as int,
          priceCurrencyCode: base,
          qtyThousandths: 2000,
        ));
        final draft = Invoice.fromCart(
          cart: cart,
          ctx: CurrencyContext.of(currencies, baseCode: base),
          createdAt: DateTime.now(),
        );
        return container.read(invoiceRepositoryProvider).save(
              draft,
              payment: SalePayment(paidMinor: draft.totalMinor),
            );
      });

  setUpAll(() async => developer = await TestDeveloper.create());

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('souqi_demo_test_');
    realPath = p.join(dir.path, 'souqi.db');
    demoPath = p.join(dir.path, demoDatabaseFileName);
    real = await AppDatabase.open(factory: quickDatabaseFactory, path: realPath);
    // A shop of its own: a name, a product, a customer and a sale.
    final settings = SettingsRepository(real.db);
    await settings.setString(SettingsKeys.appLanguage, 'en');
    await settings.setString(SettingsKeys.shopName, 'Al Noor Market');
    await settings.setString(SettingsKeys.setupDone, '1');
    await settings.setString(SettingsKeys.numberFormat, 'DOT_COMMA');
    await insertProduct(real.db, name: 'Real Sugar');
    await insertCustomer(real.db, name: 'Real Ahmad');
    await insertInvoice(real.db, invoiceNo: 1);

    keys = InMemoryKeyStore();
    phone = FakeLicensePlatform();
    clock = TestClock(t0);
    realBridge = FakeNativeBridge();
    demoBridge = FakeNativeBridge();
    realJobs = FakeReportPlatform();
  });

  tearDown(() async {
    FeatureGate.reset();
    RegionFormats.reset();
    await real.close();
    try {
      await databaseFactoryFfi.deleteDatabase(demoPath);
      dir.deleteSync(recursive: true);
    } on Object {
      // A file still held on this platform: the temp folder is swept later.
    }
  });

  /// The app is taken down, and a demo it still ran is closed and deleted.
  Future<void> takeDown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await until(
      tester,
      () => !File(demoPath).existsSync(),
      what: 'the demo file is deleted with the app',
    );
  }

  testWidgets(
      'Settings → About → Demo mode starts a demo shop on its own file; '
      'the real database is not written; one tap on the banner goes back',
      (tester) async {
    final service = await startService(tester);
    await pumpRoot(tester, service, tall: true);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byKey(banner), findsNothing);
    expect(File(demoPath).existsSync(), isFalse);
    final before = await snapshot(tester);

    // Settings → About → Demo mode.
    await tester.tap(find.byKey(const ValueKey('home-nav-settings')));
    await animated(tester);
    await tester.tap(find.text('About Souqi'));
    await animated(tester);
    expect(find.byType(AboutScreen), findsOneWidget);
    final tile = find.byKey(const ValueKey('demo-tile'));
    await tester.ensureVisible(tile);
    await settle(tester, 4);
    await tester.tap(tile);
    await animated(tester);
    expect(find.byType(DemoSheet), findsOneWidget);
    expect(find.text('Demo mode'), findsWidgets);

    // A card shop, in Turkish.
    await tester.tap(find.byKey(const ValueKey('demo-type-cards')));
    await settle(tester, 4);
    await tester.tap(find.byKey(const ValueKey('demo-language-tr')));
    await settle(tester, 4);
    await tester.tap(find.byKey(const ValueKey('demo-start')));
    await tester.pump();
    expect(find.byKey(const ValueKey('demo-progress')), findsOneWidget);
    expect(find.byKey(const ValueKey('demo-start')), findsNothing);
    await until(tester, inDemo, what: 'the demo shop is on screen');

    // The demo: its own home screen, in its language, on its own file.
    expect(tester.takeException(), isNull);
    expect(find.byType(DemoSheet), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('demo-banner-label'))).data,
      'DEMO MODU',
    );
    expect(find.text('Verilerime dön'), findsOneWidget);
    final demo = scope(tester);
    expect(demo.read(demoModeProvider), isTrue);
    expect(demo.read(appLocaleProvider).languageCode, 'tr');
    final demoDb = demo.read(databaseProvider);
    expect(identical(demoDb, real), isFalse);
    expect(p.equals(demoDb.path, demoPath), isTrue);
    expect(File(demoPath).existsSync(), isTrue);
    expect(
      await pumped(
        tester,
        () => SettingsRepository(demoDb.db).getString(SettingsKeys.shopType),
      ),
      'CARDS',
    );
    expect(
      await pumped(
        tester,
        () => SettingsRepository(demoDb.db).getString(SettingsKeys.shopName),
      ),
      demoShopName(DemoShopType.cards, 'tr'),
    );
    expect(await count(tester, demoDb.db, 'invoices'), greaterThan(1000));
    expect(await count(tester, demoDb.db, 'voucher_codes'), greaterThan(100));
    expectUntouched(await snapshot(tester), before, 'while the demo runs');

    // One tap: the shop's own data, on its home screen, in its language.
    await leaveByBanner(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(banner), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Sale'), findsOneWidget);
    final back = scope(tester);
    expect(back.read(demoModeProvider), isFalse);
    expect(identical(back.read(databaseProvider), real), isTrue);
    expect(back.read(appLocaleProvider).languageCode, 'en');
    for (final suffix in const ['', '-journal', '-wal', '-shm']) {
      expect(File('$demoPath$suffix').existsSync(), isFalse, reason: suffix);
    }
    expectUntouched(await snapshot(tester), before, 'after leaving');
    await takeDown(tester);
  });

  testWidgets(
      'a locked shop (trial over) can try the demo and SELL in it; the sale '
      'is in the demo file only, and the shop is locked as before afterwards',
      (tester) async {
    final service = await startService(tester);
    clock.advance(const Duration(days: 8));
    await db(tester, service.refresh);
    expect(service.status.isUnlicensed, isTrue);

    await pumpRoot(tester, service);
    expect(find.byType(LicenseScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    final before = await snapshot(tester);
    final maskBefore = FeatureGate.mask;

    // "Try the demo" on the activation screen opens the same sheet.
    final button = find.byKey(const ValueKey('license-demo'));
    await tester.ensureVisible(button);
    await settle(tester, 4);
    await tester.tap(button);
    await animated(tester);
    expect(find.byType(DemoSheet), findsOneWidget);

    await enterDemo(tester, DemoShopType.grocery, 'en');
    expect(find.byType(DemoSheet), findsNothing);
    expect(find.byType(LicenseScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('license-banner')), findsNothing);
    final demo = scope(tester);
    expect(demo.read(licenseServiceProvider), isNull);
    expect(demo.read(licenseProvider).isUnlicensed, isFalse);
    expect(demo.read(requestCodeProvider), isNull);

    // The sale screen is open for selling.
    await tester.tap(find.byKey(const ValueKey('home-nav-sale')));
    await animated(tester);
    expect(find.byType(SaleScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('license-locked')), findsNothing);
    expect(find.byKey(banner), findsOneWidget);
    expect(tester.takeException(), isNull);

    // And a sale is saved — in the demo.
    final demoDb = demo.read(databaseProvider).db;
    final invoicesBefore = await count(tester, demoDb, 'invoices');
    final sold = await sellOne(tester, demo);
    expect(sold.id, isNotNull);
    expect(sold.invoiceNo, invoicesBefore + 1);
    expect(await count(tester, demoDb, 'invoices'), invoicesBefore + 1);
    expect(await count(tester, real.db, 'invoices'), 1);
    expectUntouched(await snapshot(tester), before, 'after a demo sale');
    // The trial was not counted on either.
    expect(service.status.isUnlicensed, isTrue);

    // Back: the activation screen again, and selling there is refused.
    await leaveByBanner(tester);
    expect(find.byType(LicenseScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    expect(FeatureGate.mask, maskBefore);
    final back = scope(tester);
    expect(identical(back.read(licenseServiceProvider), service), isTrue);
    expect(back.read(licenseProvider).isUnlicensed, isTrue);
    Object? refused;
    await pumped(tester, () async {
      try {
        final database = real.db;
        final currencies = [
          for (final row in await database.query('currencies'))
            Currency.fromMap(row),
        ];
        final draft = Invoice.fromCart(
          cart: const Cart().add(const CartLine(
            name: 'Real Sugar',
            unitPriceMinor: 1000,
            priceCurrencyCode: 'SYP',
            qtyThousandths: 1000,
          )),
          ctx: CurrencyContext.of(currencies, baseCode: 'SYP'),
          createdAt: DateTime.now(),
        );
        await back.read(invoiceRepositoryProvider).save(
              draft,
              payment: SalePayment(paidMinor: draft.totalMinor),
            );
      } on Object catch (error) {
        refused = error;
      }
    });
    expect(refused, isA<LicenseRequiredException>());
    expectUntouched(await snapshot(tester), before, 'after leaving');
    await takeDown(tester);
  });

  testWidgets(
      'a trial is neither counted on nor given back by a demo (app 1.4.5): '
      'the demo\'s sale and its many invoices leave the count, the '
      'Keystore and the shop\'s database as they were', (tester) async {
    final service = await startService(tester);
    // Eleven invoices of the trial are used, and written down.
    await db(tester, () async {
      await setInvoiceCounter(real.db, 11);
      await service.saleSaved();
      return true;
    });
    expect(service.trialInvoicesUsed, 11);
    expect(service.status.trialInvoicesLeft, 19);

    await pumpRoot(tester, service);
    expect(find.byType(HomeScreen), findsOneWidget);
    final before = await snapshot(tester);
    final keystoreBefore = Map.of(keys.values);

    // A demo shop — with more invoices of its own than a whole trial has —
    // and one more sold in it.
    await enterDemo(tester, DemoShopType.grocery, 'en');
    final demo = scope(tester);
    expect(demo.read(licenseServiceProvider), isNull);
    final demoDb = demo.read(databaseProvider).db;
    final demoInvoices = await count(tester, demoDb, 'invoices');
    expect(demoInvoices, greaterThan(30));
    final sold = await sellOne(tester, demo);
    expect(sold.invoiceNo, demoInvoices + 1);

    // Not counted on: the count, the Keystore's copy, every byte of the
    // shop's own file.
    expect(service.trialInvoicesUsed, 11);
    expect(keys.values, keystoreBefore);
    expectUntouched(await snapshot(tester), before, 'after a demo sale');

    // And not given back: leaving finds the trial where it stood.
    await leaveByBanner(tester);
    final back = scope(tester);
    expect(identical(back.read(licenseServiceProvider), service), isTrue);
    expect(back.read(licenseProvider).trialInvoicesLeft, 19);
    expect(
      (await pumped(tester, service.refresh)).trialInvoicesLeft,
      19,
    );
    expect(service.trialInvoicesUsed, 11);
    expect(keys.values, keystoreBefore);
    expectUntouched(await snapshot(tester), before, 'after leaving');

    // A start on the shop's data after the demo counts the same eleven.
    final again = await pumped(tester, () async {
      final next = testLicenseService(
        db: real.db,
        keys: keys,
        platform: phone,
        clock: clock,
        developer: developer,
      );
      await next.start();
      return next;
    });
    expect(again.trialInvoicesUsed, 11);
    expect(again.status.trialInvoicesLeft, 19);
    await takeDown(tester);
  });

  testWidgets(
      'what the license and the shop\'s own switches turn on is put back '
      'exactly on leaving: features, number format, language',
      (tester) async {
    final service = await startService(tester);
    // A license without card codes, backup and the daily report.
    final code = await db(
      tester,
      () => developer.license(
        device: phone.device,
        features: const [Feature.debt, Feature.customers, Feature.discount],
        issuedAt: clock.now,
        shop: 'Al Noor Market',
      ),
    );
    await db(tester, () => service.activate(code));
    expect(service.status.isLicensed, isTrue);

    await pumpRoot(tester, service);
    expect(find.byType(HomeScreen), findsOneWidget);
    Map<Feature, bool> switches() =>
        {for (final feature in Feature.values) feature: featureOn(feature)};
    final maskBefore = FeatureGate.mask;
    final onBefore = switches();
    final formatBefore = RegionFormats.current;
    expect(onBefore[Feature.vouchers], isFalse);
    expect(onBefore[Feature.backup], isFalse);
    expect(onBefore[Feature.priceLevels], isFalse);
    expect(onBefore[Feature.profit], isFalse);
    expect(formatBefore.numberStyle, NumberStyle.dotComma);
    expect(RegionFormats.appLanguage, 'en');
    final before = await snapshot(tester);

    // A wholesale demo in Arabic: everything is on there.
    await enterDemo(tester, DemoShopType.wholesale, 'ar');
    expect(FeatureGate.mask, isNot(maskBefore));
    for (final feature in const [
      Feature.debt,
      Feature.customers,
      Feature.vouchers,
      Feature.multiCurrency,
      Feature.priceLevels,
      Feature.packages,
      Feature.a4,
      Feature.profit,
    ]) {
      expect(featureOn(feature), isTrue, reason: feature.name);
    }
    expect(RegionFormats.appLanguage, 'ar');
    expect(RegionFormats.current, isNot(formatBefore));
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('demo-banner-label'))).data,
      'وضع العرض',
    );
    // The papers of the demo are the demo shop's, with no license line.
    final paper = await pumped(
      tester,
      () => scope(tester).read(invoiceRenderContextProvider.future),
    );
    expect(paper.settings.demoNotice, isTrue);
    expect(paper.settings.trialNotice, isFalse);
    expect(paper.settings.shopName, demoShopName(DemoShopType.wholesale, 'ar'));
    expect(paper.settings.shopName, isNot(contains('Al Noor')));

    await leaveByBanner(tester);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(FeatureGate.mask, maskBefore);
    expect(switches(), onBefore);
    expect(RegionFormats.current, formatBefore);
    expect(RegionFormats.appLanguage, 'en');
    expect(service.status.isLicensed, isTrue);
    expect(service.status.shopName, 'Al Noor Market');
    final back = scope(tester);
    final realPaper = await pumped(
      tester,
      () => back.read(invoiceRenderContextProvider.future),
    );
    expect(realPaper.settings.demoNotice, isFalse);
    expect(realPaper.settings.shopName, 'Al Noor Market');
    expectUntouched(await snapshot(tester), before, 'after leaving');
    await takeDown(tester);
  });

  testWidgets(
      'the banner is on the home, sale, settings and about screens and '
      'above a dialog; activation, backup, retention and the daily report '
      'are not offered; one tap leaves from under a dialog',
      (tester) async {
    final service = await startService(tester);
    await pumpRoot(tester, service, tall: true);

    // The shop's own settings do offer them.
    await tester.tap(find.byKey(const ValueKey('home-nav-settings')));
    await animated(tester);
    expect(find.byType(LicenseSettingsTile), findsOneWidget);
    expect(find.byType(BackupSettingsTile), findsOneWidget);
    expect(find.byType(RetentionTile), findsOneWidget);
    expect(find.byType(DebtReportTile), findsOneWidget);
    expect(find.byKey(const ValueKey('demo-settings-note')), findsNothing);
    await tester.pageBack();
    await animated(tester);

    await enterDemo(tester, DemoShopType.grocery, 'en');
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byKey(banner), findsOneWidget);
    expect(find.text('DEMO'), findsOneWidget);
    expect(find.text('Back to my data'), findsOneWidget);
    // The banner has its own room: the home screen starts under it.
    final bannerBox = tester.getRect(find.byKey(banner));
    expect(bannerBox.top, 0);
    expect(bannerBox.width, 600);
    expect(
      tester.getRect(find.byType(HomeScreen)).top,
      greaterThanOrEqualTo(bannerBox.bottom),
    );

    // Sale.
    await tester.tap(find.byKey(const ValueKey('home-nav-sale')));
    await animated(tester);
    expect(find.byType(SaleScreen), findsOneWidget);
    expect(find.byKey(banner), findsOneWidget);
    await tester.pageBack();
    await animated(tester);

    // Settings: no activation, no backup, no retention, no daily report.
    await tester.tap(find.byKey(const ValueKey('home-nav-settings')));
    await animated(tester);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.byKey(banner), findsOneWidget);
    expect(find.byKey(const ValueKey('demo-settings-note')), findsOneWidget);
    expect(find.byType(LicenseSettingsTile), findsNothing);
    expect(find.byKey(const ValueKey('setting-license')), findsNothing);
    expect(find.byType(BackupReminderBanner), findsNothing);
    expect(find.byType(BackupSettingsTile), findsNothing);
    expect(find.byType(RetentionTile), findsNothing);
    expect(find.byType(DebtReportTile), findsNothing);
    expect(tester.takeException(), isNull);

    // About: no license line; "Leave demo mode" instead of "Demo mode".
    await tester.tap(find.text('About Souqi'));
    await animated(tester);
    expect(find.byType(AboutScreen), findsOneWidget);
    expect(find.byKey(banner), findsOneWidget);
    expect(find.byKey(const ValueKey('about-license')), findsNothing);
    expect(find.byKey(const ValueKey('demo-tile')), findsNothing);
    expect(find.byKey(const ValueKey('demo-leave-tile')), findsOneWidget);
    expect(find.text('Leave demo mode'), findsOneWidget);

    // A dialog: the banner is above it, not dimmed away, and still one tap.
    unawaited(showDialog<void>(
      context: tester.element(find.byType(AboutScreen)),
      builder: (_) => const AlertDialog(
        key: ValueKey('some-dialog'),
        title: Text('A dialog'),
      ),
    ));
    await animated(tester);
    expect(find.byKey(const ValueKey('some-dialog')), findsOneWidget);
    expect(find.byKey(banner), findsOneWidget);
    expect(
      tester.getRect(find.byType(ModalBarrier).last).top,
      greaterThanOrEqualTo(tester.getRect(find.byKey(banner)).bottom),
    );

    await leaveByBanner(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('some-dialog')), findsNothing);
    expect(find.byKey(banner), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(AboutScreen), findsNothing);
    await takeDown(tester);
  });

  testWidgets('"Leave demo mode" in About goes back too', (tester) async {
    final service = await startService(tester);
    await pumpRoot(tester, service, tall: true);
    await enterDemo(tester, DemoShopType.cards, 'ar');
    await tester.tap(find.byKey(const ValueKey('home-nav-settings')));
    await animated(tester);
    await tester.tap(find.text('حول سوقي'));
    await animated(tester);
    final leave = find.byKey(const ValueKey('demo-leave-tile'));
    await tester.ensureVisible(leave);
    await settle(tester, 4);
    await tester.tap(leave);
    await until(tester, () => !inDemo(), what: 'the banner is gone');
    await until(
      tester,
      () => !File(demoPath).existsSync(),
      what: 'the demo file is deleted',
    );
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(identical(scope(tester).read(databaseProvider), real), isTrue);
    expect(tester.takeException(), isNull);
    await takeDown(tester);
  });

  testWidgets(
      'nothing is planned, cancelled, written or shown by a demo: its daily '
      'job has no Android side, and its start-up sweep does not run',
      (tester) async {
    final service = await startService(tester);
    await pumpRoot(tester, service);
    final before = await snapshot(tester);
    final schedules = realJobs.schedules.length;
    final cancels = realJobs.cancels;
    final notices = realJobs.notices.length;
    final files = realJobs.folders.toString();
    final status = realJobs.status.toString();
    // The shop's own start did ask its Android side about the daily run.
    expect(schedules + cancels, greaterThan(0));

    await enterDemo(tester, DemoShopType.grocery, 'tr');
    final demo = scope(tester);
    expect(demo.read(reportPlatformProvider), isA<DemoReportPlatform>());
    expect(demo.read(housekeepingOnStartProvider), isFalse);
    // Asked outright, as a settings page or an app start would.
    await pumped(tester, () async {
      await replanDailyJob(demo);
      await debtReportOnAppStart(demo);
      await demo.read(housekeepingProvider.notifier).applyRetentionDaily();
    });
    await settle(tester);
    expect(realJobs.schedules, hasLength(schedules));
    expect(realJobs.cancels, cancels);
    expect(realJobs.notices, hasLength(notices));
    expect(realJobs.folders.toString(), files);
    expect(realJobs.status.toString(), status);
    // The demo's texts go out marked, through the demo's own bridge.
    await pumped(
      tester,
      () => demo.read(nativeBridgeProvider).shareText('Merhaba'),
    );
    expect(realBridge.sharedTexts, isEmpty);
    expect(demoBridge.sharedTexts.single.text, startsWith('[DEMO] Demo modu'));
    expect(demoBridge.sharedTexts.single.text, endsWith('\nMerhaba'));
    expectUntouched(await snapshot(tester), before, 'while the demo runs');

    await leaveByBanner(tester);
    // Coming back is not a new start either: the planned run of the shop
    // is neither planned again nor cancelled.
    await settle(tester, 40);
    expect(realJobs.schedules, hasLength(schedules));
    expect(realJobs.cancels, cancels);
    expect(realJobs.notices, hasLength(notices));
    expect(realJobs.status.toString(), status);
    expect(scope(tester).read(backFromDemoProvider), isTrue);
    expect(scope(tester).read(housekeepingOnStartProvider), isTrue);
    // The shop's own texts are its own again.
    await pumped(
      tester,
      () => scope(tester).read(nativeBridgeProvider).shareText('Hello'),
    );
    expect(realBridge.sharedTexts.single.text, 'Hello');
    expectUntouched(await snapshot(tester), before, 'after leaving');
    await takeDown(tester);
  });

  testWidgets(
      'a demo is never remembered: an app killed in a demo starts on the '
      'shop\'s own data, and the file it left is deleted first',
      (tester) async {
    final service = await startService(tester);
    // The shop has been opened before: what a database is asked ONCE after
    // schema 14 (`Schema14Followup`, app 1.4.1) is settled, so the start
    // below has nothing of its own to write.
    await pumped(tester, () async {
      final followup = Schema14Followup(real.db);
      await followup.repairLinksOnce();
      await followup.vacuumOnce(
        databaseBytes: () async => 0,
        freeBytes: () async => null,
        vacuum: () async => false,
      );
      // …and so is where the notifications of the alerts begin (app 2.0.5).
      await SettingsRepository(real.db).setInt(
        SettingsKeys.alertNotified,
        await ActivityAlerts(real.db).newestLine(),
      );
    });
    final before = await snapshot(tester);

    // What a killed app leaves: the demo file, and sqlite's files beside it.
    await tester.runAsync(() async {
      final session = await openDemoSession(
        real: real,
        request: const DemoRequest(type: DemoShopType.cards, language: 'en'),
        factory: databaseFactoryFfi,
      );
      await session.database.close();
      File('$demoPath-journal').writeAsStringSync('half a transaction');
      File('$demoPath-wal').writeAsStringSync('x');
      File('$demoPath-shm').writeAsStringSync('x');
    });
    expect(File(demoPath).existsSync(), isTrue);
    expect(File(demoPath).lengthSync(), greaterThan(100000));
    expectUntouched(await snapshot(tester), before, 'after the kill');

    // The next start, as `main` does it: the leftover goes first…
    await tester.runAsync(() async {
      final path = await demoDatabasePath(
        realPath,
        factory: databaseFactoryFfi,
      );
      expect(p.equals(path, demoPath), isTrue);
      await deleteDemoDatabase(path, factory: databaseFactoryFfi);
      // …and only ever a demo file, whatever it is handed.
      await deleteDemoDatabase(realPath, factory: databaseFactoryFfi);
    });
    for (final suffix in const ['', '-journal', '-wal', '-shm']) {
      expect(File('$demoPath$suffix').existsSync(), isFalse, reason: suffix);
    }
    expect(File(realPath).existsSync(), isTrue);

    // …then the app, on the shop's own data, with no banner.
    await pumpRoot(tester, service);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byKey(banner), findsNothing);
    final container = scope(tester);
    expect(container.read(demoModeProvider), isFalse);
    expect(identical(container.read(databaseProvider), real), isTrue);
    expect(await count(tester, real.db, 'invoices'), 1);
    expectUntouched(await snapshot(tester), before, 'after the next start');
    await takeDown(tester);
  });

  testWidgets(
      'an app taken down inside a demo closes it and deletes its file; '
      'entering again starts from a fresh shop', (tester) async {
    final service = await startService(tester);
    await pumpRoot(tester, service);
    final before = await snapshot(tester);

    await enterDemo(tester, DemoShopType.grocery, 'en');
    final first = scope(tester);
    final seeded = await count(tester, first.read(databaseProvider).db, 'invoices');
    await sellOne(tester, first);
    expect(
      await count(tester, first.read(databaseProvider).db, 'invoices'),
      seeded + 1,
    );
    await takeDown(tester);
    expect(File(demoPath).existsSync(), isFalse);

    // Again: the sale made in the first demo is not there.
    await pumpRoot(tester, service);
    expect(find.byKey(banner), findsNothing);
    await enterDemo(tester, DemoShopType.grocery, 'en');
    final second = scope(tester).read(databaseProvider).db;
    final again = await count(tester, second, 'invoices');
    expect(again, inInclusiveRange(seeded - 40, seeded + 40));
    expect(
      await pumped(tester, () async {
        final rows = await second.rawQuery(
          'SELECT COUNT(*) FROM invoices WHERE created_at > ?',
          [DateTime.now().millisecondsSinceEpoch + 1],
        );
        return rows.first.values.first! as int;
      }),
      0,
    );
    expectUntouched(await snapshot(tester), before, 'in the second demo');
    await leaveByBanner(tester);
    expectUntouched(await snapshot(tester), before, 'after leaving');
    await takeDown(tester);
  });

  test(
      'the daily job never plans or cancels from a demo scope, whatever '
      'its Android side is', () async {
    final database = await openTestDb();
    addTearDown(database.close);
    for (final demo in [true, false]) {
      final jobs = FakeReportPlatform();
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(database),
          reportPlatformProvider.overrideWithValue(jobs),
          demoModeProvider.overrideWithValue(demo),
        ],
      );
      addTearDown(container.dispose);
      await debtReportOnAppStart(container);
      await replanDailyJob(container);
      if (demo) {
        // Nothing is on in this shop: outside a demo that cancels the run.
        expect(jobs.cancels, 0);
        expect(jobs.schedules, isEmpty);
        expect(jobs.notices, isEmpty);
        expect(jobs.status, isNull);
      } else {
        expect(jobs.cancels + jobs.schedules.length, 2);
      }
    }
  });

  test('the leftover demo file of the phone\'s own folder is deleted at start',
      () async {
    final folder = await databaseFactoryFfi.getDatabasesPath();
    Directory(folder).createSync(recursive: true);
    final leftover = File(p.join(folder, demoDatabaseFileName))
      ..writeAsStringSync('left by a killed app');
    final journal = File('${leftover.path}-journal')..writeAsStringSync('x');
    await deleteLeftoverDemo(factory: databaseFactoryFfi);
    expect(leftover.existsSync(), isFalse);
    expect(journal.existsSync(), isFalse);
    // With nothing there it is as quiet.
    await deleteLeftoverDemo(factory: databaseFactoryFfi);
  });
}
