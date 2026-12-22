import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/licensing/license_codec.dart';
import 'package:souqi/core/licensing/license_keys.dart';
import 'package:souqi/core/licensing/license_service.dart';
import 'package:souqi/core/licensing/license_status.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../data/db_test_utils.dart';
import 'license_test_kit.dart';

/// OLD LICENSES KEEP WORKING — FOREVER.
///
/// Version 1.1.0 added three feature bits (priceLevels, packages, a4) to the
/// license and changed nothing else in the code format. Every code issued
/// before that — by the 1.0.x key generator — must still be accepted, with
/// exactly the features it was issued with, by this app and by every later
/// one. These are FIXED codes: never regenerate them, never edit them. A
/// change that breaks one of them breaks a shop in the field.
///
/// - A real code from the field (issued.csv, license no. 1), signed with the
///   developer's production key.
/// - Two codes made by the 1.0.x key generator program itself (the copy kept
///   from before 1.1.0), signed with a throwaway key made for this test, for
///   the test phone — so the whole activation can be run here.
/// - Version 1.2.0 added two more bits (profit, dailySummary) the same way:
///   a real 1.1.x code from the field and the 1.1.x test vectors
///   (license_vectors_1_1.json) are pinned at the end of this file.
/// - Version 1.3.0 added two more (users, shifts): the 1.2.x test vectors
///   (license_vectors_1_2.json) are pinned the same way, and no code issued
///   before 1.3.0 has either feature.
/// - The test vectors as they were in 1.0.x (license_vectors_1_0.json, the
///   same file is in the key generator's tests).
/// - Version 1.4.0 added NO bit but a second payload version (2 = version 1
///   plus one byte, "max devices"): the 1.3.x test vectors
///   (license_vectors_1_3.json) are pinned the same way. Every code issued
///   before 1.4.0 — all of the above — is version 1 and is ONE device.
/// - Version 2.0.0 added three bits (inventory, purchases, multiLocation):
///   the 1.4.x test vectors (license_vectors_1_4.json) are pinned the same
///   way, and no code issued before 2.0.0 has any of them.
void main() {
  setUpAll(sqfliteFfiInit);
  tearDown(FeatureGate.reset);

  /// The nine features a 1.0.x license could carry.
  const v1Features = [
    'debt',
    'customers',
    'accounts',
    'vouchers',
    'barcode',
    'discount',
    'multiCurrency',
    'dailyReport',
    'backup',
  ];
  const v1All = 0x1FF;

  Future<bool> signedWith(SignedCode code, String publicKeyHex) =>
      Ed25519().verify(
        code.payload,
        signature: Signature(
          code.signature,
          publicKey: SimplePublicKey([
            for (var i = 0; i < publicKeyHex.length; i += 2)
              int.parse(publicKeyHex.substring(i, i + 2), radix: 16),
          ], type: KeyPairType.ed25519),
        ),
      );

  group('a real code from the field (1.0.x, the production key)', () {
    // issued.csv, license no. 1, 2026-11-26 — as the customer received it.
    const fieldCode =
        'A00YQYRDTM709868BKDG0000040000FZDC3TYDG0000005ESGQCAXP5JV6321P57V62'
        'DHBPRPZCRNP58864JQXZKRMJ5BQ7GBTCWG31HCZKJ3F31CWFCF7BANZFFPACT9EHYQS'
        '82JQ8EKH4MP6ZJ4GB0BN36H7MVHAYZMBMZ9K232D91PMM3T20';

    test(
      'the production key signed it, and it reads as it was issued',
      () async {
        final code = SignedCode.parse(fieldCode)!;
        expect(code.isActivation, isTrue);
        expect(await signedWith(code, licensePublicKeyHex), isTrue);

        final license = LicensePayload.decode(code.payload);
        expect(license.licenseId, 1);
        expect(license.shopName, 'مخزن الخطيب');
        expect(formatRequestCode(license.deviceHash), 'XFXG-VN8E-0JGC-GQ6V');
        expect(license.features, v1All);
        expect(featureNamesOf(license.features), v1Features);
        expect(license.issuedAt, DateTime.utc(2026, 11, 26, 4, 1, 58));
        expect(license.expiresAt, isNull, reason: 'lifetime');
        expect(license.maxDevices, 1, reason: 'one device, as it was sold');
        // Read back, the payload is byte for byte the one that was signed.
        expect(license.encode(), code.payload);
      },
    );

    test('the app takes it all the way to the phone check: only another '
        'phone stops it', () async {
      final database = await openTestDb();
      addTearDown(database.close);
      LicenseService on(FakeLicensePlatform phone) => LicenseService(
        db: database.db,
        keys: InMemoryKeyStore(),
        platform: phone,
        clock: TestClock(DateTime.utc(2026, 12, 6)).call,
        publicKeyHex: licensePublicKeyHex,
        checkSigner: false,
      );
      // Signature, kind, format version and fields are checked BEFORE the
      // phone: "wrong device" means every one of them passed.
      final result = await on(FakeLicensePlatform()).activate(fieldCode);
      expect(result.error, ActivationError.wrongDevice);

      // One character changed: the signature check is what stops it.
      final changed = fieldCode.replaceRange(
        40,
        41,
        fieldCode[40] == 'A' ? 'B' : 'A',
      );
      expect(
        (await on(FakeLicensePlatform()).activate(changed)).error,
        ActivationError.badSignature,
      );
    });
  });

  group('codes made by the 1.0.x key generator program', () {
    // `dart run bin/keygen.dart init` + `issue` of the generator as it was
    // before 1.1.0, with a throwaway key made only for this test.
    const oldKeygenPublicKeyHex =
        '3468a7453e4125c819e45ddd4dc22c90038b568f6b97d67c9326656f42fcd96b';
    // issue --request E7MH-831T-FCB7-P46F --shop "عميل قديم" --features all
    //       --lifetime
    const allFeatures =
        'A00Q3-T8M1G-X7P5K-V237G-00000-40000-FZDC9-MWA00-00000-4ERQ7-CRBPC-'
        'AV622-1PC2V-2QXK2-PSGPT-1KKFB-53F73-FKT3J-9ZCC8-FYCSK-4TVDC-KJJDJ-'
        'E7704-J01J3-M20PP-EJ9D5-4SE10-B86WN-FAJDD-7F904-2XQ0F-4W379-3RHKQ-'
        'AF4TA-X4SMG-3';
    // issue --request E7MH-831T-FCB7-P46F --shop "Old Debt Shop"
    //       --features debt,barcode --expires 2030-12-31
    const debtAndBarcode =
        'A00Q3-T8M1G-X7P5K-V237G-00000-80000-0KDC9-MWAKJ-QM5ZY-3AFDH-J20H3-'
        '5C9T2-0MV8D-XR1PH-MZEN7-99E9H-PGESY-RNGE6-JPFYE-73KXY-1KSGX-NQDS4-'
        'S0MN4-H68DE-EEZP2-JT3F1-76FD6-7GVZZ-K5XBK-2TS0F-WN72S-5KGFB-F8SV3-'
        'TX70R';

    // The test phone of the vectors: request code E7MH-831T-FCB7-P46F.
    FakeLicensePlatform phone() =>
        FakeLicensePlatform(androidId: '9774d56d682e549c');

    late AppDatabase database;
    late InMemoryKeyStore keys;
    final clock = TestClock(DateTime.utc(2026, 12, 6));
    setUp(() async {
      database = await openTestDb();
      keys = InMemoryKeyStore();
    });
    tearDown(() => database.close());

    LicenseService service() => LicenseService(
      db: database.db,
      keys: keys,
      platform: phone(),
      clock: clock.call,
      publicKeyHex: oldKeygenPublicKeyHex,
      checkSigner: false,
    );

    test('"--features all" of 1.0.x activates on 1.1.0 with the nine '
        'features it had — and none of the wholesale ones', () async {
      expect(phone().requestCode, 'E7MH-831T-FCB7-P46F');
      final licensing = service();
      await licensing.start();
      final result = await licensing.activate(allFeatures);
      expect(result.ok, isTrue, reason: '${result.error}');
      expect(result.license!.shopName, 'عميل قديم');
      expect(result.license!.expiresAt, isNull);

      final status = licensing.status;
      expect(status.mode, LicenseMode.licensed);
      expect(status.canSell, isTrue);
      expect(status.featureMask, v1All);
      expect(featureNamesOf(status.featureMask), v1Features);
      // One device: a code from before 1.4.0 pairs nothing.
      expect(result.license!.maxDevices, 1);
      expect(status.maxDevices, 1);
      expect(licensing.maxDevices, 1);

      // What the app shows, as app_root puts the license in force.
      FeatureGate.apply(status.featureMask);
      for (final feature in Feature.values) {
        // What it was issued with is on; the wholesale switches, the
        // features of 1.2.0 (profit, the daily summary) and those of 1.3.0
        // (users, shifts) are not even offered: a new code is needed.
        final had = v1Features.contains(feature.wire);
        expect(
          had,
          !feature.optIn &&
              feature != Feature.dailySummary &&
              feature != Feature.users,
          reason: feature.name,
        );
        expect(featureOn(feature), had, reason: feature.name);
        expect(FeatureGate.isAvailable(feature), had, reason: feature.name);
      }
      FeatureGate.switchOn(Feature.wholesale);
      for (final feature in Feature.wholesale) {
        expect(featureOn(feature), isFalse, reason: feature.name);
      }
    });

    test('a phone activated on 1.0.x is still licensed after the update '
        '(the stored code read again at start)', () async {
      expect((await service().activate(allFeatures)).ok, isTrue);
      // The next app start: a new service over the same database and
      // Keystore — what an update to 1.1.0 does.
      final after = service();
      final status = await after.start();
      expect(status.mode, LicenseMode.licensed);
      expect(status.featureMask, v1All);
      expect(status.shopName, 'عميل قديم');
      expect(status.maxDevices, 1);
    });

    test('a limited 1.0.x code with an end date keeps its features and its '
        'date', () async {
      final licensing = service();
      final result = await licensing.activate(debtAndBarcode);
      expect(result.ok, isTrue, reason: '${result.error}');
      expect(featureNamesOf(licensing.status.featureMask), [
        'debt',
        'customers',
        'barcode',
      ], reason: 'debt brings the customers it requires');
      // "--expires 2030-12-31" means to the end of that day.
      expect(result.license!.expiresAt, DateTime.utc(2030, 12, 31, 23, 59, 59));
      expect(licensing.status.maxDevices, 1);
    });
  });

  group('the 1.0.x test vectors, as they were', () {
    late Map<String, Object?> v1;
    setUpAll(() {
      v1 = (jsonDecode(
        File('test/core/licensing/license_vectors_1_0.json').readAsStringSync(),
      ) as Map).cast<String, Object?>();
    });
    List<Map<String, Object?>> list(String name) => [
      for (final entry in v1[name]! as List)
        (entry as Map).cast<String, Object?>(),
    ];

    test('every 1.0.x feature bit means today what it meant then', () {
      final bits = (v1['featureBits']! as Map).cast<String, int>();
      expect(bits.keys, v1Features);
      for (final MapEntry(key: name, value: bit) in bits.entries) {
        expect(licenseFeatureBits[name], bit, reason: name);
      }
    });

    test('every 1.0.x license verifies and decodes to its fields', () async {
      final key = v1['testPublicKeyHex']! as String;
      for (final v in list('licenses')) {
        final name = '${v['name']}';
        final code = SignedCode.parse(v['code']! as String)!;
        expect(await signedWith(code, key), isTrue, reason: name);
        expect(SignedCode.parse(v['display']! as String)!.text, v['code']);
        final license = LicensePayload.decode(code.payload);
        expect(formatRequestCode(license.deviceHash), v['requestCode']);
        expect(license.licenseId, v['licenseId'], reason: name);
        expect(license.features, v['featureMask'], reason: name);
        expect(featureNamesOf(license.features), v['features'], reason: name);
        expect(license.shopName, v['shopName'], reason: name);
        expect(license.maxDevices, 1, reason: name);
        expect(
          license.issuedAt.millisecondsSinceEpoch ~/ 1000,
          v['issuedAt'],
          reason: name,
        );
        expect(
          license.expiresAt == null
              ? null
              : license.expiresAt!.millisecondsSinceEpoch ~/ 1000,
          v['expiresAt'],
          reason: name,
        );
      }
      for (final v in list('pinResets')) {
        final code = SignedCode.parse(v['code']! as String)!;
        expect(await signedWith(code, key), isTrue, reason: '${v['name']}');
        expect(PinResetPayload.decode(code.payload).resetId, v['resetId']);
      }
    });

    test('the 1.0.x codes that were refused are still refused', () async {
      final key = v1['testPublicKeyHex']! as String;
      for (final v in list('rejected')) {
        final code = SignedCode.parse(v['code']! as String);
        if (code == null) continue;
        expect(await signedWith(code, key), isFalse, reason: '${v['name']}');
      }
    });

    test('the same file is pinned in the key generator', () {
      final theirs = File(
        '../souqi_keygen/test/vectors/license_vectors_1_0.json',
      );
      if (!theirs.existsSync()) {
        markTestSkipped('the key generator is not next to this project');
        return;
      }
      String text(File f) => f.readAsStringSync().replaceAll('\r\n', '\n');
      expect(
        text(theirs),
        text(File('test/core/licensing/license_vectors_1_0.json')),
      );
    });
  });

  // ---- 1.1.x: twelve features (wholesale), before profit & daily summary --

  /// The twelve features a 1.1.x license could carry.
  const v11Features = [...v1Features, 'priceLevels', 'packages', 'a4'];
  const v11All = 0xFFF;

  group('a real code from the field (1.1.x, "--features all")', () {
    // issued.csv, license no. 4, 2026-12-04 — as the customer received it.
    const fieldCode =
        'A00QWZ5MKM2FAQ09XZRG00000G0003ZZDC9MTKR0000004ESGQCAXP5JV6321P5QV2K'
        'XHCESGA26VVK862VT5TEKCJWJMQ7E92WCW931J6JWXZCZ4E65D4B4E3ZJ6E0Z8NAZR0'
        'HVVC7X5KJ1V3P7X6WG3HSF7ME6DMXW8N5AW8V1YA8F';

    test('the production key signed it, and it reads as it was issued: '
        'twelve features', () async {
      final code = SignedCode.parse(fieldCode)!;
      expect(code.isActivation, isTrue);
      expect(await signedWith(code, licensePublicKeyHex), isTrue);

      final license = LicensePayload.decode(code.payload);
      expect(license.licenseId, 4);
      expect(formatRequestCode(license.deviceHash), 'FSYB-9784-YNE0-KVZH');
      expect(license.features, v11All);
      expect(featureNamesOf(license.features), v11Features);
      expect(license.expiresAt, isNull, reason: 'lifetime');
      expect(license.maxDevices, 1, reason: 'one device, as it was sold');
      expect(license.encode(), code.payload);
    });

    test('on 1.2.0 it turns on exactly what it had: everything of 1.1.x, '
        'and neither the profit reports nor the daily summary', () {
      final license =
          LicensePayload.decode(SignedCode.parse(fieldCode)!.payload);
      // As app_root puts a license in force; the shop switched its opt-in
      // features on.
      FeatureGate.apply(license.features);
      FeatureGate.switchOn(Feature.values.where((f) => f.optIn));
      for (final feature in Feature.values) {
        final had = v11Features.contains(feature.wire);
        expect(featureOn(feature), had, reason: feature.name);
        expect(FeatureGate.isAvailable(feature), had, reason: feature.name);
      }
      expect(featureOn(Feature.profit), isFalse);
      expect(FeatureGate.isAvailable(Feature.profit), isFalse,
          reason: 'the switch is not even offered');
      expect(featureOn(Feature.dailySummary), isFalse);
      // What needs no license feature is not a question of the code at all.
      expect(featureOn(Feature.backup), isTrue,
          reason: 'archiving a year is part of the backup');
    });

    test('the app takes it all the way to the phone check: only another '
        'phone stops it', () async {
      final database = await openTestDb();
      addTearDown(database.close);
      final licensing = LicenseService(
        db: database.db,
        keys: InMemoryKeyStore(),
        platform: FakeLicensePlatform(),
        clock: TestClock(DateTime.utc(2026, 12, 6)).call,
        publicKeyHex: licensePublicKeyHex,
        checkSigner: false,
      );
      expect(
        (await licensing.activate(fieldCode)).error,
        ActivationError.wrongDevice,
      );
    });
  });

  /// The fourteen features a 1.2.x license could carry.
  const v12Features = [...v11Features, 'profit', 'dailySummary'];
  const v12All = 0x3FFF;

  group('1.2.0: two new bits, nothing moved', () {
    test('profit and dailySummary are bits 12 and 13; "all" and "standard" '
        'carry them from then on, "wholesale" is what it was', () {
      expect(licenseFeatureBits['profit'], 1 << 12);
      expect(licenseFeatureBits['dailySummary'], 1 << 13);
      expect(Feature.profit.bit, 1 << 12);
      expect(Feature.dailySummary.bit, 1 << 13);
      // What "all" and "standard" were in 1.2.x is still inside what they
      // are today (1.3.0 added bits 14 and 15 above them).
      expect(featureMaskOf(['all']) & v12All, v12All);
      expect(
        featureMaskOf(['standard']) & v12All,
        v1All | (1 << 12) | (1 << 13),
      );
      expect(featureMaskOf(['wholesale']), v11All & ~v1All);
      expect(
        featureMaskOf(['standard', 'wholesale', 'stock']),
        allLicenseFeatures,
      );
      expect(featureNamesOf(v12All), v12Features);
    });

    test('a code with the two new bits: profit is offered and waits for the '
        "shop's switch, the daily summary is licensed", () {
      FeatureGate.apply(featureMaskOf(['standard']));
      expect(FeatureGate.isAvailable(Feature.profit), isTrue);
      expect(featureOn(Feature.profit), isFalse, reason: 'opt-in');
      FeatureGate.switchOn([Feature.profit]);
      expect(featureOn(Feature.profit), isTrue);
      expect(featureOn(Feature.dailySummary), isTrue);
      expect(Feature.wholesale.any(FeatureGate.isAvailable), isFalse);
    });

    test('one without them, issued today feature by feature', () {
      FeatureGate.apply(featureMaskOf(['debt', 'backup']));
      FeatureGate.switchOn([Feature.profit]);
      expect(featureOn(Feature.profit), isFalse);
      expect(featureOn(Feature.dailySummary), isFalse);
      expect(featureOn(Feature.debt), isTrue);
    });
  });

  // ---- 1.3.0: users & shifts ---------------------------------------------

  group('1.3.0: two new bits, nothing moved', () {
    test('users and shifts are bits 14 and 15; "all" and "standard" carry '
        'them from then on, "wholesale" is what it was', () {
      expect(licenseFeatureBits['users'], 1 << 14);
      expect(licenseFeatureBits['shifts'], 1 << 15);
      expect(Feature.users.bit, 1 << 14);
      expect(Feature.shifts.bit, 1 << 15);
      expect(Feature.users.wire, 'users');
      expect(Feature.shifts.wire, 'shifts');
      // (2.0.0 added bits 16 to 18 above them.)
      expect(allLicenseFeatures & 0xFFFF, 0xFFFF);
      expect(featureMaskOf(['all']) & 0xFFFF, 0xFFFF);
      expect(
        featureMaskOf(['standard']),
        v1All | (1 << 12) | (1 << 13) | (1 << 14) | (1 << 15),
      );
      expect(featureMaskOf(['wholesale']), v11All & ~v1All);
      expect(featureMaskOf(['standard', 'wholesale']), 0xFFFF);
      expect(
        featureNamesOf(0xFFFF),
        [...v12Features, 'users', 'shifts'],
      );
      // Each on its own, however it is typed; neither needs another.
      expect(featureMaskOf(['users']), 1 << 14);
      expect(featureMaskOf(['USERS']), 1 << 14);
      expect(featureMaskOf(['Shifts']), 1 << 15);
      expect(Feature.users.requires, isEmpty);
      expect(Feature.shifts.requires, isEmpty);
      expect(FeatureGate.maskOf(Feature.values), allLicenseFeatures);
    });

    test('every code issued before 1.3.0 — nine, twelve or fourteen '
        'features, also "all" and "standard" — has neither users nor '
        'shifts: a code never gains a feature', () {
      for (final mask in [v1All, v11All, v12All, 0x31FF]) {
        FeatureGate.apply(mask);
        FeatureGate.switchOn(Feature.values.where((f) => f.optIn));
        expect(featureOn(Feature.users), isFalse, reason: 'mask $mask');
        expect(FeatureGate.isAvailable(Feature.users), isFalse);
        expect(featureOn(Feature.shifts), isFalse, reason: 'mask $mask');
        expect(FeatureGate.isAvailable(Feature.shifts), isFalse,
            reason: 'the switch is not even offered');
        // What it had is what it has.
        for (final feature in Feature.values) {
          if (feature == Feature.users || feature == Feature.shifts) continue;
          expect(featureOn(feature), mask & feature.bit != 0,
              reason: '${feature.name} of mask $mask');
        }
      }
    });
  });

  // ---- 2.0.0: inventory, purchases, several locations ---------------------

  group('2.0.0: three new bits, nothing moved', () {
    test('bits 16 to 18; "all" and "stock" carry them, "standard" and '
        '"wholesale" are what they were; two of them need the first', () {
      expect(licenseFeatureBits['inventory'], 1 << 16);
      expect(licenseFeatureBits['purchases'], 1 << 17);
      expect(licenseFeatureBits['multiLocation'], 1 << 18);
      expect(Feature.inventory.bit, 1 << 16);
      expect(Feature.purchases.bit, 1 << 17);
      expect(Feature.multiLocation.bit, 1 << 18);
      expect(allLicenseFeatures, 0x7FFFF);
      expect(featureMaskOf(['all']), 0x7FFFF);
      expect(featureMaskOf(['stock']), 0x70000);
      expect(featureMaskOf(['standard']), 0xF1FF);
      expect(featureMaskOf(['wholesale']), 0xE00);
      expect(
        featureMaskOf(['standard', 'wholesale', 'stock']),
        allLicenseFeatures,
      );
      expect(featureMaskOf(['inventory']), 1 << 16);
      expect(featureMaskOf(['purchases']), (1 << 17) | (1 << 16));
      expect(featureMaskOf(['multiLocation']), (1 << 18) | (1 << 16));
      expect(Feature.purchases.requires, [Feature.inventory]);
      expect(Feature.multiLocation.requires, [Feature.inventory]);
      expect(FeatureGate.maskOf(Feature.values), allLicenseFeatures);
    });

    test('a code with "stock": stock is offered and waits for the shop\'s '
        'switch; so are purchases and several places', () {
      FeatureGate.apply(featureMaskOf(['standard', 'stock']));
      expect(FeatureGate.isAvailable(Feature.inventory), isTrue);
      expect(featureOn(Feature.inventory), isFalse, reason: 'opt-in');
      FeatureGate.switchOn(Feature.values.where((f) => f.optIn));
      expect(featureOn(Feature.inventory), isTrue);
      // ("stock" is the three of them; purchases since app 2.0.1, several
      // places since app 2.0.2.)
      expect(featureOn(Feature.purchases), isTrue, reason: '2.0.1');
      expect(featureOn(Feature.multiLocation), isTrue, reason: '2.0.2');

      // Purchases (app 2.0.1) the same — and they need stock kept.
      FeatureGate.reset();
      FeatureGate.apply(featureMaskOf(['standard', 'purchases']));
      expect(FeatureGate.isAvailable(Feature.purchases), isTrue);
      FeatureGate.switchOn([Feature.purchases]);
      expect(featureOn(Feature.purchases), isFalse, reason: 'stock is off');
      FeatureGate.switchOn([Feature.inventory, Feature.purchases]);
      expect(featureOn(Feature.purchases), isTrue);
    });

    test('the 1.4.x test vectors, as they were: every code reads as it did '
        '— "all" of 1.4.x included — and has nothing of stock', () async {
      Map<String, Object?> read(String path) =>
          (jsonDecode(File(path).readAsStringSync()) as Map)
              .cast<String, Object?>();
      List<Map<String, Object?>> list(Map<String, Object?> of, String name) =>
          [
            for (final entry in of[name]! as List)
              (entry as Map).cast<String, Object?>(),
          ];
      final v14 = read('test/core/licensing/license_vectors_1_4.json');
      final today = read('test/core/licensing/license_vectors.json');
      final key = v14['testPublicKeyHex']! as String;
      expect(
        (v14['featureBits']! as Map).cast<String, int>().keys,
        [...v12Features, 'users', 'shifts'],
      );
      final licenses = list(v14, 'licenses');
      expect(licenses.map((v) => v['version']), containsAll([1, 2]));
      expect(licenses.map((v) => v['featureMask']), contains(0xFFFF));
      for (final v in licenses) {
        final name = '${v['name']}';
        final code = SignedCode.parse(v['code']! as String)!;
        expect(await signedWith(code, key), isTrue, reason: name);
        final license = LicensePayload.decode(code.payload);
        expect(license.features, v['featureMask'], reason: name);
        expect(featureNamesOf(license.features), v['features'], reason: name);
        expect(license.maxDevices, v['maxDevices'], reason: name);
        expect(license.encode(), code.payload, reason: name);
        FeatureGate.apply(license.features);
        FeatureGate.switchOn(Feature.values.where((f) => f.optIn));
        expect(FeatureGate.isAvailable(Feature.inventory), isFalse,
            reason: '$name: the switch is not even offered');
        for (final feature in Feature.values) {
          expect(
            featureOn(feature),
            (v['features']! as List).contains(feature.wire),
            reason: '$name: ${feature.name}',
          );
        }
      }
      // Codes that did not say "all" are still made the same.
      final now = {for (final v in list(today, 'licenses')) v['code']};
      for (final v in licenses) {
        if (v['featureMask'] == 0xFFFF) continue;
        expect(now, contains(v['code']), reason: '${v['name']}');
      }
    });

    test('the same file is pinned in the key generator', () {
      final theirs = File(
        '../souqi_keygen/test/vectors/license_vectors_1_4.json',
      );
      if (!theirs.existsSync()) {
        markTestSkipped('the key generator is not next to this project');
        return;
      }
      String text(File f) => f.readAsStringSync().replaceAll('\r\n', '\n');
      expect(
        text(theirs),
        text(File('test/core/licensing/license_vectors_1_4.json')),
      );
    });
  });

  // ---- 1.4.0: a second payload version, no new bit ----------------------

  group('the 1.3.x test vectors, as they were (1.4.0 reads them as one '
      'device each)', () {
    const v13All = 0xFFFF;
    late Map<String, Object?> v13;
    late Map<String, Object?> today;
    Map<String, Object?> read(String path) =>
        (jsonDecode(File(path).readAsStringSync()) as Map)
            .cast<String, Object?>();
    setUpAll(() {
      v13 = read('test/core/licensing/license_vectors_1_3.json');
      // (As 1.4 had them: in 2.0.0 "all" became more than sixteen.)
      today = read('test/core/licensing/license_vectors_1_4.json');
    });
    List<Map<String, Object?>> list(String name, [Map<String, Object?>? of]) =>
        [
          for (final entry in (of ?? v13)[name]! as List)
            (entry as Map).cast<String, Object?>(),
        ];

    /// A database of its own for every code (`openTestDb` twice is the SAME
    /// in-memory database: one instance per path).
    Future<AppDatabase> freshDb() async {
      final database = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
        ownConnection: true,
      );
      addTearDown(database.close);
      return database;
    }

    /// The two test phones of the vectors, by request code.
    FakeLicensePlatform phoneOf(String requestCode) {
      for (final androidId in ['9774d56d682e549c', '0123456789abcdef']) {
        final phone = FakeLicensePlatform(androidId: androidId);
        if (phone.requestCode == requestCode) return phone;
      }
      throw StateError('no test phone has the request code $requestCode');
    }

    test('1.4.0 added no feature bit: each of the sixteen of 1.3.x means '
        'what it meant', () {
      final bits = (v13['featureBits']! as Map).cast<String, int>();
      expect(bits.keys, [...v12Features, 'users', 'shifts']);
      expect(
        {for (final name in bits.keys) name: licenseFeatureBits[name]},
        bits,
      );
    });

    test('every 1.3.x license verifies and decodes to its fields — version '
        '1, ONE device, exactly the features it had', () async {
      final key = v13['testPublicKeyHex']! as String;
      final licenses = list('licenses');
      expect(licenses, isNotEmpty);
      for (final v in licenses) {
        final name = '${v['name']}';
        final code = SignedCode.parse(v['code']! as String)!;
        expect(await signedWith(code, key), isTrue, reason: name);
        expect(SignedCode.parse(v['display']! as String)!.text, v['code']);
        expect(code.payload[1], 1, reason: name);
        final license = LicensePayload.decode(code.payload);
        expect(formatRequestCode(license.deviceHash), v['requestCode']);
        expect(license.licenseId, v['licenseId'], reason: name);
        expect(license.features, v['featureMask'], reason: name);
        expect(featureNamesOf(license.features), v['features'], reason: name);
        expect(license.shopName, v['shopName'], reason: name);
        expect(license.maxDevices, 1, reason: name);
        expect(license.formatVersion, 1, reason: name);
        expect(
          license.issuedAt.millisecondsSinceEpoch ~/ 1000,
          v['issuedAt'],
          reason: name,
        );
        expect(
          license.expiresAt == null
              ? null
              : license.expiresAt!.millisecondsSinceEpoch ~/ 1000,
          v['expiresAt'],
          reason: name,
        );
        // The same fields make the same bytes, today: a code for one
        // device is still written as version 1.
        expect(license.encode(), code.payload, reason: name);
        // In force: what it had, nothing more.
        FeatureGate.apply(license.features);
        FeatureGate.switchOn(Feature.values.where((f) => f.optIn));
        for (final feature in Feature.values) {
          expect(
            featureOn(feature),
            (v['features']! as List).contains(feature.wire),
            reason: '$name: ${feature.name}',
          );
        }
      }
      // "all" of 1.3.x really is in the file.
      expect(licenses.map((v) => v['featureMask']), contains(v13All));
      for (final v in list('pinResets')) {
        final code = SignedCode.parse(v['code']! as String)!;
        expect(await signedWith(code, key), isTrue, reason: '${v['name']}');
        final reset = PinResetPayload.decode(code.payload);
        expect(reset.resetId, v['resetId']);
        expect(reset.encode(), code.payload);
      }
    });

    test('the 1.3.x codes that were refused are still refused', () async {
      final key = v13['testPublicKeyHex']! as String;
      for (final v in list('rejected')) {
        final code = SignedCode.parse(v['code']! as String);
        if (code == null) continue;
        expect(await signedWith(code, key), isFalse, reason: '${v['name']}');
      }
    });

    test('every 1.3.x code activates on 1.4.0 as it did: licensed, its '
        'features, ONE device — nothing can be paired with it', () async {
      final clock = TestClock(DateTime.utc(2026, 12, 6));
      var activated = 0;
      for (final v in list('licenses')) {
        final name = '${v['name']}';
        final database = await freshDb();
        final licensing = LicenseService(
          db: database.db,
          keys: InMemoryKeyStore(),
          platform: phoneOf(v['requestCode']! as String),
          clock: clock.call,
          publicKeyHex: v13['testPublicKeyHex']! as String,
          checkSigner: false,
        );
        // Before any code: the trial, which may pair one device.
        expect((await licensing.start()).maxDevices, trialMaxDevices);
        final result = await licensing.activate(v['code']! as String);
        final expiresAt = v['expiresAt'] as int?;
        if (expiresAt != null &&
            expiresAt * 1000 <= clock.now.millisecondsSinceEpoch) {
          expect(result.error, ActivationError.expired, reason: name);
          continue;
        }
        expect(result.ok, isTrue, reason: '$name: ${result.error}');
        activated++;
        final status = licensing.status;
        expect(status.mode, LicenseMode.licensed, reason: name);
        expect(status.featureMask, v['featureMask'], reason: name);
        expect(status.shopName, v['shopName'], reason: name);
        expect(result.license!.maxDevices, 1, reason: name);
        expect(status.maxDevices, 1, reason: name);
        expect(status.canPairDevices, isFalse, reason: name);
        expect(licensing.maxDevices, 1, reason: name);
      }
      expect(activated, greaterThanOrEqualTo(3));
    });

    test("the vectors of 1.4 still hold every 1.3.x code, unchanged; what is "
        'new in them is version 2', () {
      List<Object?> codes(Map<String, Object?> file, String name) =>
          [for (final v in list(name, file)) v['code']];
      for (final name in ['licenses', 'pinResets', 'rejected']) {
        expect(codes(today, name), containsAll(codes(v13, name)), reason: name);
      }
      final old = codes(v13, 'licenses').toSet();
      final added = [
        for (final v in list('licenses', today))
          if (!old.contains(v['code'])) v,
      ];
      expect(added, isNotEmpty);
      for (final v in added) {
        expect(v['version'], 2, reason: '${v['name']}');
        expect(v['maxDevices']! as int, greaterThan(1));
      }
    });

    test('a version-2 code of today activates on 1.4.0 with ITS device '
        'count — the bytes app 1.3.0 refuses as "a newer version"', () async {
      final clock = TestClock(DateTime.utc(2026, 12, 6));
      final seen = <int>{};
      for (final v in list('licenses', today)) {
        if (v['version'] != 2) continue;
        final name = '${v['name']}';
        final code = SignedCode.parse(v['code']! as String)!;
        // What 1.3.0 looks at: the version byte is not 1.
        expect(code.payload[1], 2, reason: name);
        final database = await freshDb();
        final licensing = LicenseService(
          db: database.db,
          keys: InMemoryKeyStore(),
          platform: phoneOf(v['requestCode']! as String),
          clock: clock.call,
          publicKeyHex: today['testPublicKeyHex']! as String,
          checkSigner: false,
        );
        final result = await licensing.activate(v['code']! as String);
        expect(result.ok, isTrue, reason: '$name: ${result.error}');
        expect(licensing.status.mode, LicenseMode.licensed, reason: name);
        expect(licensing.status.featureMask, v['featureMask'], reason: name);
        expect(licensing.status.shopName, v['shopName'], reason: name);
        expect(licensing.status.maxDevices, v['maxDevices'], reason: name);
        expect(licensing.status.canPairDevices, isTrue, reason: name);
        seen.add(v['maxDevices']! as int);
        // And on the wrong phone it is the phone that stops it.
        final other = LicenseService(
          db: database.db,
          keys: InMemoryKeyStore(),
          platform: FakeLicensePlatform(),
          clock: clock.call,
          publicKeyHex: today['testPublicKeyHex']! as String,
          checkSigner: false,
        );
        expect(
          (await other.activate(v['code']! as String)).error,
          ActivationError.wrongDevice,
          reason: name,
        );
      }
      expect(seen, containsAll([2, 3, 255]));
    });

    test('the same file is pinned in the key generator', () {
      final theirs = File(
        '../souqi_keygen/test/vectors/license_vectors_1_3.json',
      );
      if (!theirs.existsSync()) {
        markTestSkipped('the key generator is not next to this project');
        return;
      }
      String text(File f) => f.readAsStringSync().replaceAll('\r\n', '\n');
      expect(
        text(theirs),
        text(File('test/core/licensing/license_vectors_1_3.json')),
      );
    });
  });

  group('the 1.2.x test vectors, as they were', () {
    late Map<String, Object?> v12;
    setUpAll(() {
      v12 = (jsonDecode(
        File('test/core/licensing/license_vectors_1_2.json').readAsStringSync(),
      ) as Map).cast<String, Object?>();
    });
    List<Map<String, Object?>> list(String name) => [
      for (final entry in v12[name]! as List)
        (entry as Map).cast<String, Object?>(),
    ];

    test('every 1.2.x feature bit means today what it meant then', () {
      final bits = (v12['featureBits']! as Map).cast<String, int>();
      expect(bits.keys, v12Features);
      for (final MapEntry(key: name, value: bit) in bits.entries) {
        expect(licenseFeatureBits[name], bit, reason: name);
      }
    });

    test('every 1.2.x license verifies and decodes to its fields — "all" of '
        '1.2.x stays fourteen features: no users, no shifts', () async {
      final key = v12['testPublicKeyHex']! as String;
      final licenses = list('licenses');
      expect(licenses, isNotEmpty);
      for (final v in licenses) {
        final name = '${v['name']}';
        final code = SignedCode.parse(v['code']! as String)!;
        expect(await signedWith(code, key), isTrue, reason: name);
        expect(SignedCode.parse(v['display']! as String)!.text, v['code']);
        final license = LicensePayload.decode(code.payload);
        expect(formatRequestCode(license.deviceHash), v['requestCode']);
        expect(license.licenseId, v['licenseId'], reason: name);
        expect(license.features, v['featureMask'], reason: name);
        expect(featureNamesOf(license.features), v['features'], reason: name);
        expect(license.features & ~v12All, 0, reason: name);
        expect(license.shopName, v['shopName'], reason: name);
        expect(license.maxDevices, 1, reason: name);
        expect(
          license.issuedAt.millisecondsSinceEpoch ~/ 1000,
          v['issuedAt'],
          reason: name,
        );
        expect(
          license.expiresAt == null
              ? null
              : license.expiresAt!.millisecondsSinceEpoch ~/ 1000,
          v['expiresAt'],
          reason: name,
        );
        // The same fields make the same bytes, today.
        expect(license.encode(), code.payload, reason: name);
        // In force: neither of the two features of 1.3.0.
        FeatureGate.apply(license.features);
        FeatureGate.switchOn(Feature.values.where((f) => f.optIn));
        expect(featureOn(Feature.users), isFalse, reason: name);
        expect(featureOn(Feature.shifts), isFalse, reason: name);
      }
      // "all" of 1.2.x really is in the file.
      expect(licenses.map((v) => v['featureMask']), contains(v12All));
      for (final v in list('pinResets')) {
        final code = SignedCode.parse(v['code']! as String)!;
        expect(await signedWith(code, key), isTrue, reason: '${v['name']}');
        expect(PinResetPayload.decode(code.payload).resetId, v['resetId']);
      }
    });

    test('the 1.2.x codes that were refused are still refused', () async {
      final key = v12['testPublicKeyHex']! as String;
      for (final v in list('rejected')) {
        final code = SignedCode.parse(v['code']! as String);
        if (code == null) continue;
        expect(await signedWith(code, key), isFalse, reason: '${v['name']}');
      }
    });

    test('the same file is pinned in the key generator', () {
      final theirs = File(
        '../souqi_keygen/test/vectors/license_vectors_1_2.json',
      );
      if (!theirs.existsSync()) {
        markTestSkipped('the key generator is not next to this project');
        return;
      }
      String text(File f) => f.readAsStringSync().replaceAll('\r\n', '\n');
      expect(
        text(theirs),
        text(File('test/core/licensing/license_vectors_1_2.json')),
      );
    });
  });

  group('the 1.1.x test vectors, as they were', () {
    late Map<String, Object?> v11;
    setUpAll(() {
      v11 = (jsonDecode(
        File('test/core/licensing/license_vectors_1_1.json').readAsStringSync(),
      ) as Map).cast<String, Object?>();
    });
    List<Map<String, Object?>> list(String name) => [
      for (final entry in v11[name]! as List)
        (entry as Map).cast<String, Object?>(),
    ];

    test('every 1.1.x feature bit means today what it meant then', () {
      final bits = (v11['featureBits']! as Map).cast<String, int>();
      expect(bits.keys, v11Features);
      for (final MapEntry(key: name, value: bit) in bits.entries) {
        expect(licenseFeatureBits[name], bit, reason: name);
      }
    });

    test('every 1.1.x license verifies and decodes to its fields — "all" of '
        '1.1.x stays twelve features', () async {
      final key = v11['testPublicKeyHex']! as String;
      for (final v in list('licenses')) {
        final name = '${v['name']}';
        final code = SignedCode.parse(v['code']! as String)!;
        expect(await signedWith(code, key), isTrue, reason: name);
        expect(SignedCode.parse(v['display']! as String)!.text, v['code']);
        final license = LicensePayload.decode(code.payload);
        expect(formatRequestCode(license.deviceHash), v['requestCode']);
        expect(license.licenseId, v['licenseId'], reason: name);
        expect(license.features, v['featureMask'], reason: name);
        expect(featureNamesOf(license.features), v['features'], reason: name);
        expect(license.features & ~v11All, 0, reason: name);
        expect(license.shopName, v['shopName'], reason: name);
        expect(license.maxDevices, 1, reason: name);
        expect(
          license.issuedAt.millisecondsSinceEpoch ~/ 1000,
          v['issuedAt'],
          reason: name,
        );
        expect(
          license.expiresAt == null
              ? null
              : license.expiresAt!.millisecondsSinceEpoch ~/ 1000,
          v['expiresAt'],
          reason: name,
        );
      }
      for (final v in list('pinResets')) {
        final code = SignedCode.parse(v['code']! as String)!;
        expect(await signedWith(code, key), isTrue, reason: '${v['name']}');
        expect(PinResetPayload.decode(code.payload).resetId, v['resetId']);
      }
    });

    test('the 1.1.x codes that were refused are still refused', () async {
      final key = v11['testPublicKeyHex']! as String;
      for (final v in list('rejected')) {
        final code = SignedCode.parse(v['code']! as String);
        if (code == null) continue;
        expect(await signedWith(code, key), isFalse, reason: '${v['name']}');
      }
    });

    test('the same file is pinned in the key generator', () {
      final theirs = File(
        '../souqi_keygen/test/vectors/license_vectors_1_1.json',
      );
      if (!theirs.existsSync()) {
        markTestSkipped('the key generator is not next to this project');
        return;
      }
      String text(File f) => f.readAsStringSync().replaceAll('\r\n', '\n');
      expect(
        text(theirs),
        text(File('test/core/licensing/license_vectors_1_1.json')),
      );
    });
  });
}
