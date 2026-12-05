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
/// - The test vectors as they were in 1.0.x (license_vectors_1_0.json, the
///   same file is in the key generator's tests).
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

      // What the app shows, as app_root puts the license in force.
      FeatureGate.apply(status.featureMask);
      for (final feature in Feature.values) {
        expect(featureOn(feature), !feature.optIn, reason: feature.name);
        // The wholesale switches are not even offered: a new code is needed.
        expect(
          FeatureGate.isAvailable(feature),
          !feature.optIn,
          reason: feature.name,
        );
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
}
