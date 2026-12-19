import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/document_number.dart';
import 'package:souqi/core/licensing/license_codec.dart';
import 'package:souqi/core/licensing/license_service.dart';
import 'package:souqi/core/licensing/license_status.dart';
import 'package:souqi/core/licensing/license_store.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/licensing/license_test_kit.dart';
import 'db_test_utils.dart';
import 'quick_database.dart';

/// OFFLINE LICENSING, as the service does it: activation, the device
/// binding, the trial, the clock that cannot be turned back, the build's
/// signature, and the developer's PIN reset codes.
///
/// The "developer" is a key pair made in memory for this run
/// ([TestDeveloper]); the "phone" is a fake identity, an in-memory Keystore
/// and a real sqlite database.
void main() {
  setUpAll(sqfliteFfiInit);

  late TestDeveloper developer;
  late AppDatabase database;
  late InMemoryKeyStore keys;
  late FakeLicensePlatform phone;
  late TestClock clock;

  final t0 = DateTime.utc(2026, 11, 26, 10);

  setUpAll(() async => developer = await TestDeveloper.create());

  setUp(() async {
    database = await openTestDb();
    keys = InMemoryKeyStore();
    phone = FakeLicensePlatform();
    clock = TestClock(t0);
  });

  tearDown(() async => database.close());

  /// ANOTHER database, empty, closed with the test. (`openTestDb` a second
  /// time is the SAME in-memory database: one instance per path.)
  Future<AppDatabase> anotherDb() async {
    final other = await AppDatabase.open(
      factory: quickDatabaseFactory,
      path: inMemoryDatabasePath,
      ownConnection: true,
    );
    addTearDown(other.close);
    return other;
  }

  /// The service as a (new) app start would make it.
  LicenseService service({
    AppDatabase? db,
    InMemoryKeyStore? store,
    FakeLicensePlatform? on,
    TestDeveloper? trusting,
    bool checkSigner = false,
    String expectedSigner = '',
  }) =>
      testLicenseService(
        db: (db ?? database).db,
        keys: store ?? keys,
        platform: on ?? phone,
        clock: clock,
        developer: trusting ?? developer,
        checkSigner: checkSigner,
        expectedSigner: expectedSigner,
      );

  Future<String> licenseFor(
    FakeLicensePlatform device, {
    int id = 1,
    Iterable<Feature>? features,
    DateTime? issuedAt,
    DateTime? expiresAt,
    String shop = 'Al Noor Market',
    int maxDevices = 1,
    TestDeveloper? by,
  }) =>
      (by ?? developer).license(
        device: device.device,
        id: id,
        features: features,
        issuedAt: issuedAt ?? clock.now,
        expiresAt: expiresAt,
        shop: shop,
        maxDevices: maxDevices,
      );

  /// The same code with one bit of its PAYLOAD changed, signature as it was.
  String withChangedPayload(String code, int byte) {
    final parsed = SignedCode.parse(code)!;
    final payload = Uint8List.fromList(parsed.payload)..[byte] ^= 0x01;
    return SignedCode(payload: payload, signature: parsed.signature).text;
  }

  Future<Matcher> refuses(LicensedAction action) async =>
      throwsA(isA<LicenseRequiredException>()
          .having((e) => e.action, 'action', action));

  group('activation', () {
    test('a valid code activates: licensed, stored twice, shop name, audit',
        () async {
      final licensing = service();
      expect((await licensing.start()).mode, LicenseMode.trial);
      expect(licensing.requestCode, phone.requestCode);

      final expires = t0.add(const Duration(days: 365));
      final code = await licenseFor(
        phone,
        id: 41,
        features: [Feature.debt, Feature.barcode],
        expiresAt: expires,
        shop: 'بقالة النور',
      );
      final result = await licensing.activate(code);
      expect(result.ok, isTrue, reason: '${result.error}');
      expect(result.license!.licenseId, 41);

      final status = licensing.status;
      expect(status.mode, LicenseMode.licensed);
      expect(status.canSell, isTrue);
      expect(status.canPrint, isTrue);
      expect(status.shopName, 'بقالة النور');
      expect(status.license!.expiresAt, expires);
      // "debt" brought customers with it.
      expect(
        status.featureMask,
        FeatureGate.maskOf([Feature.debt, Feature.customers, Feature.barcode]),
      );

      // Stored in the Keystore AND in the settings table.
      final plain = SignedCode.parse(code)!.text;
      final settings = SettingsRepository(database.db);
      expect(await settings.getStringOrNull(SettingsKeys.licenseCode), plain);
      expect(
        (jsonDecode(keys.values[LicenseStore.keyName]!) as Map)['code'],
        plain,
      );
      // The shop name every paper carries is the license's.
      expect(await settings.getString(SettingsKeys.shopName), 'بقالة النور');
      // And the activation is in the audit log.
      final log = await AuditRepository(database.db).list();
      expect(log.single.action, 'LICENSE_ACTIVATE');
      expect(log.single.details['shop'], 'بقالة النور');

      // VERIFIED ON EVERY APP START: a new service reads it back.
      final next = service();
      final again = await next.start();
      expect(again.mode, LicenseMode.licensed);
      expect(again.license!.licenseId, 41);
      await next.ensureCanSell();
      await next.ensureCanPrint();
      await next.ensureCanRecordDebt();
    });

    test('the code is read however it is pasted', () async {
      final licensing = service();
      await licensing.start();
      final code = SignedCode.parse(await licenseFor(phone))!.text;
      final messy = StringBuffer();
      for (var i = 0; i < code.length; i++) {
        messy.write(code[i].toLowerCase());
        if (i % 7 == 6) messy.write(i % 2 == 0 ? ' - ' : '\n');
      }
      expect((await licensing.activate('  $messy \r\n')).ok, isTrue);
      expect(licensing.status.isLicensed, isTrue);
    });

    test("another device's code fails", () async {
      final other = FakeLicensePlatform(androidId: 'ffff0000eeee1111');
      expect(other.requestCode, isNot(phone.requestCode));
      final licensing = service();
      await licensing.start();

      final result = await licensing.activate(await licenseFor(other));
      expect(result.ok, isFalse);
      expect(result.error, ActivationError.wrongDevice);
      expect(licensing.status.mode, LicenseMode.trial, reason: 'unchanged');
      expect(
        await SettingsRepository(database.db)
            .getStringOrNull(SettingsKeys.licenseCode),
        isNull,
        reason: 'a refused code is not stored',
      );
      // The same APK under another package name is another device too.
      final renamed = FakeLicensePlatform(packageName: 'com.pirate.souqi');
      expect(renamed.requestCode, isNot(phone.requestCode));
      expect(
        (await licensing.activate(await licenseFor(renamed))).error,
        ActivationError.wrongDevice,
      );
    });

    test('a tampered payload fails', () async {
      final licensing = service();
      await licensing.start();
      final code = await licenseFor(
        phone,
        features: [Feature.barcode],
        expiresAt: t0.add(const Duration(days: 30)),
      );
      // More features, a later expiry, another shop name: each one bit.
      for (final byte in [16, 19, 24, 27, 30]) {
        final result = await licensing.activate(withChangedPayload(code, byte));
        expect(result.error, ActivationError.badSignature, reason: 'byte $byte');
      }
      // The device bytes rewritten to this phone on a stranger's license.
      final other = FakeLicensePlatform(androidId: 'ffff0000eeee1111');
      final foreign = SignedCode.parse(await licenseFor(other))!;
      final rebound = Uint8List.fromList(foreign.payload)
        ..setRange(2, 12, phone.device);
      expect(
        (await licensing.activate(
          SignedCode(payload: rebound, signature: foreign.signature).text,
        ))
            .error,
        ActivationError.badSignature,
      );
      // A changed signature.
      final parsed = SignedCode.parse(code)!;
      final signature = Uint8List.fromList(parsed.signature)..[5] ^= 0x80;
      expect(
        (await licensing.activate(
          SignedCode(payload: parsed.payload, signature: signature).text,
        ))
            .error,
        ActivationError.badSignature,
      );
      // The untouched code is fine.
      expect((await licensing.activate(code)).ok, isTrue);
    });

    test('a code signed by anyone but the developer fails', () async {
      final stranger = await TestDeveloper.create();
      final licensing = service();
      await licensing.start();
      final result =
          await licensing.activate(await licenseFor(phone, by: stranger));
      expect(result.error, ActivationError.badSignature);
      expect(licensing.status.isLicensed, isFalse);
    });

    test('an expired code fails, and a license that runs out stops selling',
        () async {
      final licensing = service();
      await licensing.start();
      final old = await licenseFor(
        phone,
        issuedAt: t0.subtract(const Duration(days: 400)),
        expiresAt: t0.subtract(const Duration(days: 35)),
      );
      expect((await licensing.activate(old)).error, ActivationError.expired);
      expect(licensing.status.mode, LicenseMode.trial);

      final expires = t0.add(const Duration(days: 10));
      expect(
        (await licensing.activate(await licenseFor(phone, expiresAt: expires)))
            .ok,
        isTrue,
      );
      clock.now = expires.subtract(const Duration(minutes: 1));
      await licensing.ensureCanSell();

      clock.now = expires.add(const Duration(minutes: 1));
      await expectLater(
        licensing.ensureCanSell(),
        await refuses(LicensedAction.sell),
      );
      await expectLater(
        licensing.ensureCanPrint(),
        await refuses(LicensedAction.print),
      );
      await expectLater(
        licensing.ensureCanRecordDebt(),
        await refuses(LicensedAction.recordDebt),
      );
      expect(licensing.status.mode, LicenseMode.unlicensed);
      expect(licensing.status.reason, UnlicensedReason.expired);
      // The next start says the same; the shop name stays known.
      final next = await service().start();
      expect(next.reason, UnlicensedReason.expired);
      expect(next.shopName, 'Al Noor Market');
    });

    test('what is not an activation code is refused with its reason',
        () async {
      final licensing = service();
      await licensing.start();
      expect(
        (await licensing.activate('hello')).error,
        ActivationError.malformed,
      );
      expect(
        (await licensing.activate(phone.requestCode)).error,
        ActivationError.malformed,
      );
      final whole = SignedCode.parse(await licenseFor(phone))!.text;
      expect(
        (await licensing.activate(whole.substring(0, whole.length - 8))).error,
        isIn([ActivationError.malformed, ActivationError.badSignature]),
      );
      final reset = await developer.pinReset(device: phone.device, issuedAt: t0);
      expect(
        (await licensing.activate(reset)).error,
        ActivationError.pinResetCode,
      );
    });

    test('without a public key in the app no code is accepted', () async {
      for (final key in ['', '00' * 32, 'ff' * 32, 'abcd']) {
        final licensing = LicenseService(
          db: database.db,
          keys: InMemoryKeyStore(),
          platform: phone,
          clock: clock.call,
          publicKeyHex: key,
          checkSigner: false,
        );
        await licensing.start();
        expect(licensing.configured, isFalse, reason: key);
        expect(
          (await licensing.activate(await licenseFor(phone))).error,
          ActivationError.notConfigured,
          reason: key,
        );
        // A forged "signature" of zeros is not accepted either.
        final forged = SignedCode(
          payload: SignedCode.parse(await licenseFor(phone))!.payload,
          signature: Uint8List(64),
        );
        expect((await licensing.activate(forged.text)).ok, isFalse);
      }
    });

    test('a newer license replaces an older one, not the other way round',
        () async {
      final licensing = service();
      await licensing.start();
      final first = await licenseFor(
        phone,
        id: 1,
        features: [Feature.barcode],
        issuedAt: t0,
      );
      clock.advance(const Duration(days: 30));
      final second = await licenseFor(phone, id: 2, issuedAt: clock.now);

      expect((await licensing.activate(second)).ok, isTrue);
      expect(licensing.status.license!.licenseId, 2);
      expect(
        (await licensing.activate(first)).error,
        ActivationError.olderThanCurrent,
      );
      expect(licensing.status.license!.licenseId, 2);
    });

    test('the license survives the loss of either copy', () async {
      final licensing = service();
      await licensing.start();
      await licensing.activate(await licenseFor(phone));

      // The Keystore lost its entries (an OS update, a new lock screen).
      keys.values.clear();
      final afterKeystore = service();
      expect((await afterKeystore.start()).isLicensed, isTrue);
      expect(keys.values[LicenseStore.keyName], isNotNull,
          reason: 'written back');

      // The settings row is gone (an older database put back).
      await database.db.delete(
        'settings',
        where: 'key IN (?, ?)',
        whereArgs: [SettingsKeys.licenseCode, SettingsKeys.licenseState],
      );
      final afterDatabase = service();
      expect((await afterDatabase.start()).isLicensed, isTrue);
      expect(
        await SettingsRepository(database.db)
            .getStringOrNull(SettingsKeys.licenseCode),
        isNotNull,
        reason: 'written back',
      );
    });

    test('data moved to another phone is not licensed there', () async {
      final licensing = service();
      await licensing.start();
      await licensing.activate(await licenseFor(phone));

      // The same database (with its copy of the code), another device,
      // an empty Keystore — a phone-to-phone transfer, a cloned image.
      final newPhone = FakeLicensePlatform(androidId: '1234567812345678');
      final moved = service(on: newPhone, store: InMemoryKeyStore());
      final status = await moved.start();
      expect(status.isLicensed, isFalse);
      expect(status.storedCodeForOtherDevice, isTrue);
      expect(moved.requestCode, newPhone.requestCode);

      clock.advance(const Duration(days: 8));
      final later = await moved.refresh();
      expect(later.mode, LicenseMode.unlicensed);
      expect(later.reason, UnlicensedReason.wrongDevice);
      await expectLater(
        moved.ensureCanSell(),
        await refuses(LicensedAction.sell),
      );
      // Its own code makes it whole again.
      expect((await moved.activate(await licenseFor(newPhone, id: 2))).ok,
          isTrue);
      expect(moved.status.isLicensed, isTrue);
    });

    test('a phone that cannot say who it is has no request code and takes '
        'no license', () async {
      phone.broken = true;
      final licensing = service();
      final status = await licensing.start();
      expect(licensing.requestCode, isNull);
      expect(status.mode, LicenseMode.trial, reason: 'the trial still runs');
      phone.broken = false;
      final code = await licenseFor(phone);
      phone.broken = true;
      expect(
        (await licensing.activate(code)).error,
        ActivationError.deviceUnknown,
      );
    });

    test('a phone without an ANDROID_ID gets an id of its own that lasts',
        () async {
      phone.androidId = '';
      final first = service();
      await first.start();
      final request = first.requestCode;
      expect(request, isNotNull);
      expect(keys.values[LicenseStore.installIdName], isNotNull);
      final second = service();
      await second.start();
      expect(second.requestCode, request);
    });
  });

  group('the trial', () {
    test('by days: seven, then selling and printing stop', () async {
      final licensing = service();
      final first = await licensing.start();
      expect(first.mode, LicenseMode.trial);
      expect(first.featureMask, allLicenseFeatures, reason: 'all features on');
      expect(first.trialEndsAt, t0.add(const Duration(days: 7)));
      expect(first.trialInvoicesLeft, 30);

      clock.now = t0.add(const Duration(days: 6, hours: 23));
      await licensing.ensureCanSell();
      await licensing.ensureCanPrint();
      await licensing.ensureCanRecordDebt();
      expect(licensing.status.trialDaysLeft(licensing.now), 1);

      clock.now = t0.add(const Duration(days: 7, minutes: 1));
      await expectLater(
        licensing.ensureCanSell(),
        await refuses(LicensedAction.sell),
      );
      await expectLater(
        licensing.ensureCanPrint(),
        await refuses(LicensedAction.print),
      );
      await expectLater(
        licensing.ensureCanRecordDebt(),
        await refuses(LicensedAction.recordDebt),
      );
      expect(licensing.status.reason, UnlicensedReason.trialDaysOver);
      // What the shop made stays readable: nothing is hidden.
      expect(licensing.status.featureMask, allLicenseFeatures);
    });

    test('by invoices: thirty, whichever comes first', () async {
      final licensing = service();
      await licensing.start();
      await setInvoiceCounter(database.db, 29);
      await licensing.ensureCanSell();
      expect(licensing.status.trialInvoicesLeft, 1);

      await setInvoiceCounter(database.db, 30);
      await licensing.saleSaved();
      expect(licensing.status.mode, LicenseMode.unlicensed);
      expect(licensing.status.reason, UnlicensedReason.trialInvoicesOver);
      await expectLater(
        licensing.ensureCanSell(),
        await refuses(LicensedAction.sell),
      );
      // The thirtieth invoice can still be handed to its customer.
      await licensing.ensureCanPrint();
      // Until the seven days are over too.
      clock.advance(const Duration(days: 8));
      await expectLater(
        licensing.ensureCanPrint(),
        await refuses(LicensedAction.print),
      );
    });

    test('deleting invoices does not give the trial back', () async {
      final licensing = service();
      await licensing.start();
      await setInvoiceCounter(database.db, 30);
      // The archive is emptied; the counter of invoices ever made is not.
      await database.db.delete('invoices');
      expect((await licensing.refresh()).reason,
          UnlicensedReason.trialInvoicesOver);
    });

    test('a shop that already had invoices gets thirty more', () async {
      await setInvoiceCounter(database.db, 500);
      final licensing = service();
      expect((await licensing.start()).trialInvoicesLeft, 30);
      await setInvoiceCounter(database.db, 529);
      expect((await licensing.refresh()).trialInvoicesLeft, 1);
      await setInvoiceCounter(database.db, 530);
      expect((await licensing.refresh()).isUnlicensed, isTrue);
    });

    test('closing the app, clearing the Keystore or putting an older '
        'database back does not start the trial again', () async {
      await service().start();
      clock.advance(const Duration(days: 5));

      final nextStart = await service().start();
      expect(nextStart.trialEndsAt, t0.add(const Duration(days: 7)));

      keys.values.clear();
      expect((await service().start()).trialEndsAt,
          t0.add(const Duration(days: 7)));

      await database.db.delete(
        'settings',
        where: 'key = ?',
        whereArgs: [SettingsKeys.licenseState],
      );
      expect((await service().start()).trialEndsAt,
          t0.add(const Duration(days: 7)));

      clock.advance(const Duration(days: 3));
      expect((await service().start()).reason, UnlicensedReason.trialDaysOver);
    });

    test('a license ends the trial for good', () async {
      final licensing = service();
      await licensing.start();
      await licensing.activate(
        await licenseFor(phone, expiresAt: t0.add(const Duration(days: 2))),
      );
      // Day 3: the license is over, and the 7-day trial is not an answer.
      clock.advance(const Duration(days: 3));
      final status = await licensing.refresh();
      expect(status.mode, LicenseMode.unlicensed);
      expect(status.reason, UnlicensedReason.expired);
    });
  });

  // ---- App 1.4.0: several devices in one shop ----------------------------

  group('how many devices (activation payload version 2)', () {
    test('before the first check: one; the trial: two; the trial over: one',
        () async {
      final licensing = service();
      expect(licensing.maxDevices, 1, reason: 'closed until start has run');
      final first = await licensing.start();
      expect(first.mode, LicenseMode.trial);
      expect(first.maxDevices, trialMaxDevices);
      expect(first.maxDevices, 2);
      expect(first.canPairDevices, isTrue);
      expect(licensing.maxDevices, 2);

      // By invoices…
      await setInvoiceCounter(database.db, 30);
      final used = await licensing.refresh();
      expect(used.reason, UnlicensedReason.trialInvoicesOver);
      expect(used.maxDevices, 1);
      expect(licensing.maxDevices, 1);

      // …and, on another phone, by days.
      final other = await anotherDb();
      final late = service(db: other, store: InMemoryKeyStore());
      expect((await late.start()).maxDevices, 2);
      clock.advance(const Duration(days: 8));
      final over = await late.refresh();
      expect(over.reason, UnlicensedReason.trialDaysOver);
      expect(over.maxDevices, 1);
      expect(over.canPairDevices, isFalse);
    });

    test('a code without a device count — every code before 1.4.0 — is one '
        'device: fewer than the trial had', () async {
      final licensing = service();
      expect((await licensing.start()).maxDevices, 2);
      final code = await licenseFor(phone);
      expect(SignedCode.parse(code)!.payload[1], 1, reason: 'version 1');
      final result = await licensing.activate(code);
      expect(result.ok, isTrue, reason: '${result.error}');
      expect(result.license!.maxDevices, 1);
      expect(licensing.status.mode, LicenseMode.licensed);
      expect(licensing.status.maxDevices, 1);
      expect(licensing.status.canPairDevices, isFalse);
      expect(licensing.maxDevices, 1);
    });

    test('a code for three devices: licensed for three — stored, audited, '
        'read back at the next start, and one again once it has expired',
        () async {
      final licensing = service();
      await licensing.start();
      final expires = t0.add(const Duration(days: 365));
      final code = await licenseFor(
        phone,
        id: 77,
        maxDevices: 3,
        expiresAt: expires,
        features: [Feature.debt, Feature.barcode],
      );
      expect(SignedCode.parse(code)!.payload[1], 2, reason: 'version 2');
      final result = await licensing.activate(code);
      expect(result.ok, isTrue, reason: '${result.error}');
      expect(result.license!.maxDevices, 3);

      final status = licensing.status;
      expect(status.mode, LicenseMode.licensed);
      expect(status.maxDevices, 3);
      expect(status.canPairDevices, isTrue);
      expect(licensing.maxDevices, 3);
      // Everything else of the license is what it would be without a count.
      expect(status.license!.licenseId, 77);
      expect(status.license!.expiresAt, expires);
      expect(
        status.featureMask,
        FeatureGate.maskOf([Feature.debt, Feature.customers, Feature.barcode]),
      );

      final log = await AuditRepository(database.db).list();
      expect(log.single.action, 'LICENSE_ACTIVATE');
      expect(log.single.details['devices'], 3);

      // The next app start reads the stored code — from either copy.
      expect((await service().start()).maxDevices, 3);
      keys.values.clear();
      expect((await service().start()).maxDevices, 3);
      await database.db.delete(
        'settings',
        where: 'key = ?',
        whereArgs: [SettingsKeys.licenseCode],
      );
      expect((await service().start()).maxDevices, 3);

      // Past its end it admits nobody new.
      clock.now = expires.add(const Duration(days: 1));
      final expired = await licensing.refresh();
      expect(expired.reason, UnlicensedReason.expired);
      expect(expired.maxDevices, 1);
      expect(expired.license!.maxDevices, 3);
    });

    test('the limits of the count: two and 255', () async {
      for (final count in [2, 255]) {
        final db = await anotherDb();
        final licensing = service(db: db, store: InMemoryKeyStore());
        expect((await licensing.start()).mode, LicenseMode.trial);
        final result = await licensing.activate(
          await licenseFor(phone, maxDevices: count),
        );
        expect(result.ok, isTrue, reason: '$count: ${result.error}');
        expect(licensing.status.maxDevices, count);
      }
    });

    test('a shop that grows: the newer code with more devices replaces the '
        'one-device code, never the other way round', () async {
      final licensing = service();
      await licensing.start();
      final one = await licenseFor(phone, id: 1, issuedAt: t0);
      expect((await licensing.activate(one)).ok, isTrue);
      expect(licensing.status.maxDevices, 1);

      clock.advance(const Duration(days: 30));
      final three =
          await licenseFor(phone, id: 2, issuedAt: clock.now, maxDevices: 3);
      expect((await licensing.activate(three)).ok, isTrue);
      expect(licensing.status.license!.licenseId, 2);
      expect(licensing.status.maxDevices, 3);

      expect(
        (await licensing.activate(one)).error,
        ActivationError.olderThanCurrent,
      );
      expect(licensing.status.maxDevices, 3);
      expect((await service().start()).maxDevices, 3);
    });

    test('the device count is signed: raised after signing, the code fails',
        () async {
      final licensing = service();
      await licensing.start();
      final code = await licenseFor(phone, maxDevices: 2);
      final parsed = SignedCode.parse(code)!;
      expect(parsed.payload[28], 2);
      final raised = SignedCode(
        payload: Uint8List.fromList(parsed.payload)..[28] = 200,
        signature: parsed.signature,
      ).text;
      expect(
        (await licensing.activate(raised)).error,
        ActivationError.badSignature,
      );
      // A one-device code relabelled as version 2 fails the same way.
      final single = SignedCode.parse(await licenseFor(phone))!;
      final relabelled = SignedCode(
        payload: Uint8List.fromList(single.payload)..[1] = 2,
        signature: single.signature,
      ).text;
      expect(
        (await licensing.activate(relabelled)).error,
        ActivationError.badSignature,
      );
      expect(licensing.status.mode, LicenseMode.trial);
    });

    test('a code for several devices on another phone, or signed by someone '
        'else, fails like any other', () async {
      final licensing = service();
      await licensing.start();
      final elsewhere = FakeLicensePlatform(androidId: 'ffffffffffffffff');
      expect(
        (await licensing.activate(await licenseFor(elsewhere, maxDevices: 3)))
            .error,
        ActivationError.wrongDevice,
      );
      final stranger = await TestDeveloper.create();
      expect(
        (await licensing.activate(
          await licenseFor(phone, maxDevices: 3, by: stranger),
        ))
            .error,
        ActivationError.badSignature,
      );
      expect(licensing.status.maxDevices, 2, reason: 'still the trial');
    });

    test('a version the developer has not invented yet is "a newer app is '
        'needed" — what 1.3.0 says to version 2', () async {
      final licensing = service();
      await licensing.start();
      final payload =
          SignedCode.parse(await licenseFor(phone, maxDevices: 2))!.payload;
      for (final version in [3, 9]) {
        final newer = await developer.signRaw(
          Uint8List.fromList(payload)..[1] = version,
        );
        expect(
          (await licensing.activate(newer)).error,
          ActivationError.newerFormat,
          reason: 'version $version',
        );
      }
      // Signed, but saying "one device" in the layout of version 2: no key
      // generator makes it, and it is not a code.
      final odd = await developer.signRaw(
        Uint8List.fromList(payload)..[28] = 1,
      );
      expect((await licensing.activate(odd)).error, ActivationError.malformed);
      expect(licensing.status.mode, LicenseMode.trial);
    });
  });

  group('the trial counts invoices in the device\'s own series (numbers of '
      'app 1.4.0: device × 1,000,000,000 + series)', () {
    Future<LicenseMemory> stored() async => LicenseMemory.fromJson(
          jsonDecode(
            (await SettingsRepository(database.db)
                .getStringOrNull(SettingsKeys.licenseState))!,
          ),
        );

    test('device 0 — every device before 1.4.0, and the main device: the '
        'counter IS the series, nothing changes', () async {
      expect(seriesNumberOf(529), 529);
      await setInvoiceCounter(database.db, 500);
      final licensing = service();
      expect((await licensing.start()).trialInvoicesLeft, 30);
      expect((await stored()).trialInvoiceBase, 500);
      await setInvoiceCounter(database.db, 512);
      expect((await licensing.refresh()).trialInvoicesLeft, 18);
      expect(licensing.trialInvoicesUsed, 12);
    });

    test('a device whose number is not 0 gets thirty invoices, not none: '
        'its first invoice is the first of the trial', () async {
      // Device 3 on its first start with licensing: no invoice yet.
      const base = 3 * deviceNumberSpan;
      await setInvoiceCounter(database.db, base);
      final licensing = service();
      final first = await licensing.start();
      expect(first.mode, LicenseMode.trial);
      expect(first.trialInvoicesLeft, 30);
      expect(licensing.trialInvoicesUsed, 0);
      expect((await stored()).trialInvoiceBase, 0, reason: 'a series number');

      await setInvoiceCounter(database.db, base + 1);
      await licensing.saleSaved();
      expect(licensing.status.trialInvoicesLeft, 29);
      await setInvoiceCounter(database.db, base + 29);
      expect((await licensing.refresh()).trialInvoicesLeft, 1);
      await licensing.ensureCanSell();
      await setInvoiceCounter(database.db, base + 30);
      await licensing.saleSaved();
      expect(licensing.status.reason, UnlicensedReason.trialInvoicesOver);
      await expectLater(
        licensing.ensureCanSell(),
        await refuses(LicensedAction.sell),
      );
      // The next start counts the same way.
      final again = await service().start();
      expect(again.reason, UnlicensedReason.trialInvoicesOver);
    });

    test('a device that is not 0 and already had invoices when the trial '
        'began gets thirty more', () async {
      const base = 7 * deviceNumberSpan;
      await setInvoiceCounter(database.db, base + 500);
      final licensing = service();
      expect((await licensing.start()).trialInvoicesLeft, 30);
      expect((await stored()).trialInvoiceBase, 500);
      await setInvoiceCounter(database.db, base + 529);
      expect((await licensing.refresh()).trialInvoicesLeft, 1);
      await setInvoiceCounter(database.db, base + 530);
      expect((await licensing.refresh()).isUnlicensed, isTrue);
    });

    test('a trial begun before 1.4.0 (its base stored by the old app) goes '
        'on where it was after the update', () async {
      // What 1.3 stored: the counter itself — on device 0, the series.
      await setInvoiceCounter(database.db, 212);
      await LicenseStore.saveDatabase(
        database.db,
        LicenseMemory(
          trialStartMs: t0.millisecondsSinceEpoch,
          trialInvoiceBase: 200,
        ),
      );
      clock.advance(const Duration(days: 2));
      final status = await service().start();
      expect(status.mode, LicenseMode.trial);
      expect(status.trialInvoicesLeft, 18);
      expect(status.trialEndsAt, t0.add(const Duration(days: 7)));
    });
  });

  group('joining a shop does not give the trial its invoices back '
      '(rebaseTrialInvoices)', () {
    /// What joining does to this phone's numbers: the database is replaced
    /// and the invoice counter starts at the base of its new device number.
    Future<int> join(int deviceNo, {AppDatabase? db}) async {
      final counter = deviceNo * deviceNumberSpan;
      await setInvoiceCounter((db ?? database).db, counter);
      return counter;
    }

    Future<LicenseMemory> stored() async => LicenseMemory.fromJson(
          jsonDecode(
            (await SettingsRepository(database.db)
                .getStringOrNull(SettingsKeys.licenseState))!,
          ),
        );

    test('twelve used before, twelve used after — then thirteen after one '
        'more sale, and thirty is still the end', () async {
      final licensing = service();
      await licensing.start();
      await setInvoiceCounter(database.db, 12);
      await licensing.saleSaved();
      expect(licensing.status.trialInvoicesLeft, 18);
      expect(licensing.trialInvoicesUsed, 12);
      final endsAt = licensing.status.trialEndsAt;

      // WITHOUT the call the trial would be new again: this is the hole.
      final counter = await join(3);
      expect(seriesNumberOf(counter), 0);
      expect(seriesNumberOf(counter) - (await stored()).trialInvoiceBase, 0);

      final after = await licensing.rebaseTrialInvoices(counter);
      expect(after.mode, LicenseMode.trial);
      expect(after.trialInvoicesLeft, 18, reason: 'twelve are still used');
      expect(licensing.status, after);
      expect(licensing.trialInvoicesUsed, 12);
      expect(after.trialEndsAt, endsAt, reason: 'the days are not touched');
      expect((await licensing.refresh()).trialInvoicesLeft, 18);

      // One more sale on the new numbers.
      await setInvoiceCounter(database.db, counter + 1);
      await licensing.saleSaved();
      expect(licensing.trialInvoicesUsed, 13);
      expect(licensing.status.trialInvoicesLeft, 17);

      // And the thirtieth ends it.
      await setInvoiceCounter(database.db, counter + 17);
      expect((await licensing.refresh()).trialInvoicesLeft, 1);
      await setInvoiceCounter(database.db, counter + 18);
      await licensing.saleSaved();
      expect(licensing.status.reason, UnlicensedReason.trialInvoicesOver);
      expect(licensing.trialInvoicesUsed, 30);
    });

    test('it is stored in both places: the next start, and a start that '
        'lost either copy, count the same twelve', () async {
      final licensing = service();
      await licensing.start();
      await setInvoiceCounter(database.db, 12);
      await licensing.refresh();
      final counter = await join(5);
      await licensing.rebaseTrialInvoices(counter);

      expect((await stored()).trialInvoiceBase, -12);
      expect(
        (jsonDecode(keys.values[LicenseStore.keyName]!) as Map)['base'],
        -12,
      );
      expect((await stored()).trialStartMs, t0.millisecondsSinceEpoch);

      expect((await service().start()).trialInvoicesLeft, 18);
      // The Keystore lost its entry.
      final saved = Map.of(keys.values);
      keys.values.clear();
      expect((await service().start()).trialInvoicesLeft, 18);
      // The database lost its row (the Keystore has its copy back).
      keys.values
        ..clear()
        ..addAll(saved);
      await database.db.delete(
        'settings',
        where: 'key = ?',
        whereArgs: [SettingsKeys.licenseState],
      );
      expect((await service().start()).trialInvoicesLeft, 18);
    });

    test('a shop that had invoices before its trial: 500 then, 512 now — '
        'twelve used, before and after', () async {
      await setInvoiceCounter(database.db, 500);
      final licensing = service();
      await licensing.start();
      await setInvoiceCounter(database.db, 512);
      await licensing.saleSaved();
      expect(licensing.status.trialInvoicesLeft, 18);

      final counter = await join(2);
      final after = await licensing.rebaseTrialInvoices(counter);
      expect(after.trialInvoicesLeft, 18);
      await setInvoiceCounter(database.db, counter + 1);
      expect((await licensing.refresh()).trialInvoicesLeft, 17);
    });

    test('a trial that was used up stays used up', () async {
      final licensing = service();
      await licensing.start();
      await setInvoiceCounter(database.db, 30);
      await licensing.saleSaved();
      expect(licensing.status.reason, UnlicensedReason.trialInvoicesOver);

      final after = await licensing.rebaseTrialInvoices(await join(4));
      expect(after.mode, LicenseMode.unlicensed);
      expect(after.reason, UnlicensedReason.trialInvoicesOver);
      expect(after.canSell, isFalse);
      await expectLater(
        licensing.ensureCanSell(),
        await refuses(LicensedAction.sell),
      );
      expect((await service().start()).reason,
          UnlicensedReason.trialInvoicesOver);
    });

    test('a fresh trial that joins has used none and still has thirty',
        () async {
      final licensing = service();
      await licensing.start();
      final counter = await join(1);
      final after = await licensing.rebaseTrialInvoices(counter);
      expect(after.trialInvoicesLeft, 30);
      expect((await stored()).trialInvoiceBase, 0);
      await setInvoiceCounter(database.db, counter + 1);
      await licensing.saleSaved();
      expect(licensing.status.trialInvoicesLeft, 29);
    });

    test('called twice, or again after sales, it never gives one back',
        () async {
      final licensing = service();
      await licensing.start();
      await setInvoiceCounter(database.db, 12);
      await licensing.refresh();
      final counter = await join(3);
      await licensing.rebaseTrialInvoices(counter);
      expect((await licensing.rebaseTrialInvoices(counter)).trialInvoicesLeft,
          18);
      expect((await stored()).trialInvoiceBase, -12);

      // Two sales, then the device joins another shop (device 9 there).
      await setInvoiceCounter(database.db, counter + 2);
      await licensing.saleSaved();
      expect(licensing.status.trialInvoicesLeft, 16);
      final second = await join(9);
      expect(
        (await licensing.rebaseTrialInvoices(second)).trialInvoicesLeft,
        16,
      );
      expect((await stored()).trialInvoiceBase, -14);
    });

    test('a service made AFTER the swap is told how many were used '
        '(usedBefore) — and a count is never lowered by it', () async {
      final before = service();
      await before.start();
      await setInvoiceCounter(database.db, 12);
      await before.refresh();
      final used = before.trialInvoicesUsed;
      expect(used, 12);

      // The swap: another database file, the same phone and Keystore.
      final swapped = await anotherDb();
      expect(
        await SettingsRepository(swapped.db)
            .getStringOrNull(SettingsKeys.licenseState),
        isNull,
        reason: 'really another database',
      );
      final counter = await join(6, db: swapped);
      final after = service(db: swapped);
      final unaware = await after.start();
      expect(unaware.trialInvoicesLeft, 30, reason: 'it cannot know');
      final told = await after.rebaseTrialInvoices(counter, usedBefore: used);
      expect(told.trialInvoicesLeft, 18);
      expect(told.trialEndsAt, t0.add(const Duration(days: 7)));
      await setInvoiceCounter(swapped.db, counter + 1);
      await after.saleSaved();
      expect(after.status.trialInvoicesLeft, 17);
      expect((await service(db: swapped).start()).trialInvoicesLeft, 17);

      // A smaller number than what the service itself counted is ignored.
      expect(
        (await after.rebaseTrialInvoices(counter + 1, usedBefore: 3))
            .trialInvoicesLeft,
        17,
      );
    });

    test('a LICENSED device is unaffected: licensed before, licensed after, '
        'the same status — and its trial count is kept for later', () async {
      final licensing = service();
      await licensing.start();
      await setInvoiceCounter(database.db, 12);
      await licensing.saleSaved();
      final expires = t0.add(const Duration(days: 60));
      expect(
        (await licensing.activate(
          await licenseFor(phone, maxDevices: 3, expiresAt: expires),
        ))
            .ok,
        isTrue,
      );
      await setInvoiceCounter(database.db, 80);
      await licensing.saleSaved();
      final before = licensing.status;
      expect(before.mode, LicenseMode.licensed);

      final counter = await join(2);
      final after = await licensing.rebaseTrialInvoices(counter);
      expect(after, before);
      expect(after.mode, LicenseMode.licensed);
      expect(after.canSell, isTrue);
      expect(after.maxDevices, 3);
      expect(after.trialInvoicesLeft, isNull);
      await licensing.ensureCanSell();
      await setInvoiceCounter(database.db, counter + 5);
      await licensing.saleSaved();
      expect(licensing.status, before);
      // The stored code is untouched.
      expect((await service().start()).mode, LicenseMode.licensed);
      // What was sold is still counted: 80 before, 5 since.
      expect(licensing.trialInvoicesUsed, 85);
    });

    test('before the first check it starts the service itself', () async {
      await setInvoiceCounter(database.db, 4 * deviceNumberSpan);
      final licensing = service();
      final status =
          await licensing.rebaseTrialInvoices(4 * deviceNumberSpan);
      expect(status.mode, LicenseMode.trial);
      expect(status.trialInvoicesLeft, 30);
    });
  });

  group('the clock', () {
    test('rollback is detected, said, and does not lengthen the trial',
        () async {
      final licensing = service();
      await licensing.start();
      clock.now = t0.add(const Duration(days: 5));
      expect((await licensing.refresh()).clockWentBack, isFalse);

      // The date is set back a month.
      clock.now = t0.subtract(const Duration(days: 25));
      final rolled = await licensing.refresh();
      expect(rolled.clockWentBack, isTrue);
      expect(rolled.mode, LicenseMode.trial);
      // Two days left, as before the rollback — not thirty-two.
      expect(rolled.trialDaysLeft(licensing.now), 2);

      // Three days of use on the wrong date: the trial is over.
      for (var day = 0; day < 3; day++) {
        clock.advance(const Duration(days: 1));
        await licensing.refresh();
      }
      expect(licensing.status.mode, LicenseMode.unlicensed);
      expect(licensing.status.reason, UnlicensedReason.trialDaysOver);
      expect(licensing.status.clockWentBack, isTrue);
    });

    test('rollback does not bring an expired license back', () async {
      final licensing = service();
      await licensing.start();
      final expires = t0.add(const Duration(days: 10));
      final code = await licenseFor(phone, expiresAt: expires);
      await licensing.activate(code);
      clock.now = expires.add(const Duration(days: 1));
      expect((await licensing.refresh()).reason, UnlicensedReason.expired);

      // Back to before the expiry.
      clock.now = t0.add(const Duration(days: 1));
      final status = await licensing.refresh();
      expect(status.mode, LicenseMode.unlicensed);
      expect(status.reason, UnlicensedReason.expired);
      expect(status.clockWentBack, isTrue);
      await expectLater(
        licensing.ensureCanSell(),
        await refuses(LicensedAction.sell),
      );
      // Entering the same code again changes nothing.
      expect((await licensing.activate(code)).error, ActivationError.expired);
      expect(licensing.status.reason, UnlicensedReason.expired);
    });

    test('the latest time seen is kept in the Keystore and in the database',
        () async {
      final licensing = service();
      await licensing.start();
      clock.now = t0.add(const Duration(days: 4));
      await licensing.refresh();
      final mark = clock.now.millisecondsSinceEpoch;

      Map<String, Object?> secure() =>
          (jsonDecode(keys.values[LicenseStore.keyName]!) as Map)
              .cast<String, Object?>();
      Future<Map<String, Object?>> stored() async => (jsonDecode(
            (await SettingsRepository(database.db)
                .getStringOrNull(SettingsKeys.licenseState))!,
          ) as Map)
              .cast<String, Object?>();
      expect(secure()['latest'], mark);
      expect((await stored())['latest'], mark);

      // The clock goes back, the app is closed, and either copy is wiped:
      // the next start still knows.
      clock.now = t0.subtract(const Duration(days: 60));
      keys.values.clear();
      expect((await service().start()).clockWentBack, isTrue);

      await database.db.delete(
        'settings',
        where: 'key = ?',
        whereArgs: [SettingsKeys.licenseState],
      );
      expect((await service().start()).clockWentBack, isTrue);
    });

    test('a clock corrected by a few hours is not tampering', () async {
      final licensing = service();
      await licensing.start();
      clock.now = t0.add(const Duration(days: 2));
      await licensing.refresh();
      clock.now = t0.add(const Duration(days: 1));
      final status = await licensing.refresh();
      expect(status.clockWentBack, isFalse);
      expect(status.mode, LicenseMode.trial);
    });

    test('a NEW license from the developer lets go of a date that was once '
        'wrong', () async {
      final licensing = service();
      await licensing.start();
      await licensing.activate(
        await licenseFor(phone, expiresAt: t0.add(const Duration(days: 365))),
      );
      // The phone showed 2062 for a day, then the right date again.
      clock.now = DateTime.utc(2062);
      await licensing.refresh();
      clock.now = t0.add(const Duration(days: 20));
      expect((await licensing.refresh()).reason, UnlicensedReason.expired);

      // The same code again: no.
      expect(
        (await licensing.activate(
          await licenseFor(phone,
              issuedAt: t0, expiresAt: t0.add(const Duration(days: 365))),
        ))
            .ok,
        isFalse,
      );
      // A code issued today: yes, and the warning is gone.
      final fresh = await licenseFor(
        phone,
        id: 2,
        issuedAt: clock.now,
        expiresAt: clock.now.add(const Duration(days: 365)),
      );
      expect((await licensing.activate(fresh)).ok, isTrue);
      expect(licensing.status.isLicensed, isTrue);
      expect(licensing.status.clockWentBack, isFalse);
    });
  });

  group("the build's signature", () {
    const developerCert =
        'AB:CD:EF:01:23:45:67:89:AB:CD:EF:01:23:45:67:89:'
        'AB:CD:EF:01:23:45:67:89:AB:CD:EF:01:23:45:67:89';
    final developerHex = developerCert.replaceAll(':', '').toLowerCase();

    test('the developer\'s APK sells', () async {
      phone.signers = [developerHex];
      final licensing =
          service(checkSigner: true, expectedSigner: developerCert);
      expect((await licensing.start()).mode, LicenseMode.trial);
      expect((await licensing.activate(await licenseFor(phone))).ok, isTrue);
      await licensing.ensureCanSell();
    });

    test('an APK signed by someone else does not, even with a valid license',
        () async {
      // Licensed while it was the real app.
      phone.signers = [developerHex];
      final real = service(checkSigner: true, expectedSigner: developerCert);
      await real.start();
      await real.activate(await licenseFor(phone));

      // The same data under a re-signed copy.
      phone.signers = ['11' * 32];
      final copy = service(checkSigner: true, expectedSigner: developerCert);
      final status = await copy.start();
      expect(status.mode, LicenseMode.unlicensed);
      expect(status.reason, UnlicensedReason.modifiedApp);
      await expectLater(
        copy.ensureCanSell(),
        await refuses(LicensedAction.sell),
      );
      await expectLater(
        copy.ensureCanPrint(),
        await refuses(LicensedAction.print),
      );
      expect(
        (await copy.activate(await licenseFor(phone, id: 2))).error,
        ActivationError.modifiedApp,
      );
    });

    test('a release build without its fingerprint filled in says so',
        () async {
      phone.signers = [developerHex];
      final unsealed = service(checkSigner: true);
      final status = await unsealed.start();
      expect(status.reason, UnlicensedReason.unsealedBuild);
      expect(status.canSell, isFalse);
      expect(
        (await unsealed.activate(await licenseFor(phone))).error,
        ActivationError.unsealedBuild,
      );
    });

    test('only a debug build skips the check', () async {
      // The tests run in debug mode: the default is "skip".
      final byDefault = LicenseService(
        db: database.db,
        keys: keys,
        platform: phone,
        clock: clock.call,
        publicKeyHex: developer.publicKeyHex,
      );
      expect((await byDefault.start()).mode, LicenseMode.trial);
    });
  });

  group('the developer\'s PIN reset code', () {
    late PinRepository pins;

    setUp(() => pins = PinRepository(SettingsRepository(database.db)));

    test('resets the PIN once, and only once', () async {
      await pins.set('1234');
      final licensing = service();
      await licensing.start();
      final code = await developer.pinReset(device: phone.device, issuedAt: t0);

      expect(await licensing.pinReset.verify(code), isTrue);
      final recovery = await pins.resetWithSignedCode(
        code: code,
        newPin: '5678',
        authority: licensing.pinReset,
      );
      expect(recovery, isNotNull);
      expect(await pins.verify('5678'), isA<PinCorrect>());

      // SINGLE USE: the same code again.
      expect(await licensing.checkPinReset(code), PinResetCheck.alreadyUsed);
      expect(await licensing.pinReset.verify(code), isFalse);
      expect(
        await pins.resetWithSignedCode(
          code: code,
          newPin: '0000',
          authority: licensing.pinReset,
        ),
        isNull,
      );
      expect(await pins.verify('5678'), isA<PinCorrect>(), reason: 'unchanged');

      // Not after the app was closed, and not after either copy was wiped.
      expect(await service().pinReset.verify(code), isFalse);
      keys.values.clear();
      expect(await service().pinReset.verify(code), isFalse);
    });

    test('lives 48 hours', () async {
      final licensing = service();
      await licensing.start();
      final code = await developer.pinReset(device: phone.device, issuedAt: t0);

      clock.now = t0.add(const Duration(hours: 47, minutes: 59));
      expect(await licensing.checkPinReset(code), PinResetCheck.ok);
      clock.now = t0.add(const Duration(hours: 48, minutes: 1));
      expect(await licensing.checkPinReset(code), PinResetCheck.expired);
      expect(await licensing.pinReset.verify(code), isFalse);

      // Setting the date back does not bring it back.
      clock.now = t0.subtract(const Duration(days: 10));
      expect(await licensing.checkPinReset(code), PinResetCheck.expired);
    });

    test('is bound to the device and to the developer', () async {
      final licensing = service();
      await licensing.start();
      final other = FakeLicensePlatform(androidId: 'ffff0000eeee1111');
      expect(
        await licensing.checkPinReset(
          await developer.pinReset(device: other.device, issuedAt: t0),
        ),
        PinResetCheck.wrongDevice,
      );
      final stranger = await TestDeveloper.create();
      expect(
        await licensing.checkPinReset(
          await stranger.pinReset(device: phone.device, issuedAt: t0),
        ),
        PinResetCheck.badSignature,
      );
      // A changed payload (a later expiry).
      final code = await developer.pinReset(device: phone.device, issuedAt: t0);
      expect(
        await licensing.checkPinReset(withChangedPayload(code, 22)),
        PinResetCheck.badSignature,
      );
      // An activation code is not a reset code, nor is a recovery code.
      expect(
        await licensing.checkPinReset(await licenseFor(phone)),
        PinResetCheck.malformed,
      );
      expect(await licensing.pinReset.verify('7K3M-9QXA-2B4D'), isFalse);
      expect(await licensing.pinReset.verify(''), isFalse);
    });

    test('works on a phone that is not licensed: the shop\'s data is its own',
        () async {
      await pins.set('1234');
      final licensing = service();
      await licensing.start();
      clock.advance(const Duration(days: 30));
      expect((await licensing.refresh()).isUnlicensed, isTrue);
      final code =
          await developer.pinReset(device: phone.device, issuedAt: clock.now);
      expect(
        await pins.resetWithSignedCode(
          code: code,
          newPin: '4321',
          authority: licensing.pinReset,
        ),
        isNotNull,
      );
    });

    test('two codes are two uses', () async {
      final licensing = service();
      await licensing.start();
      final first =
          await developer.pinReset(device: phone.device, id: 1, issuedAt: t0);
      final second =
          await developer.pinReset(device: phone.device, id: 2, issuedAt: t0);
      await licensing.consumePinReset(first);
      expect(await licensing.checkPinReset(first), PinResetCheck.alreadyUsed);
      expect(await licensing.checkPinReset(second), PinResetCheck.ok);
    });
  });
}
