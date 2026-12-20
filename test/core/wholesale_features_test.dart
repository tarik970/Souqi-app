import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/config/wholesale.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/licensing/license_codec.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';

/// WHOLESALE is gated three times over: the build has it, the LICENSE has
/// it, and the shop switched it on. A grocery or a cards shop never switches
/// anything on, so it sees none of it — whatever its license says.
void main() {
  setUpAll(sqfliteFfiInit);
  tearDown(FeatureGate.reset);

  const wholesale = [Feature.priceLevels, Feature.packages, Feature.a4];
  final others = [
    for (final feature in Feature.values)
      // Profit (1.2.0) and shifts (1.3.0) are switches of the shop's own
      // too — tested in profit_features_test.dart and
      // users_shifts_features_test.dart.
      if (!wholesale.contains(feature) &&
          feature != Feature.profit &&
          feature != Feature.shifts &&
          // Stock (2.0.0) too, and it is in no license issued before.
          feature != Feature.inventory &&
          feature != Feature.purchases &&
          feature != Feature.multiLocation)
        feature,
  ];

  group('the license', () {
    test('three new bits; "wholesale" is the three, "standard" everything a '
        'shop had before, "all" both', () {
      expect(licenseFeatureBits['priceLevels'], 1 << 9);
      expect(licenseFeatureBits['packages'], 1 << 10);
      expect(licenseFeatureBits['a4'], 1 << 11);
      // Version 1.2.0 added two more bits (profit, dailySummary), version
      // 1.3.0 two more (users, shifts), version 2.0.0 three more (stock).
      expect(allLicenseFeatures, 0x7FFFF);

      final bundle = featureMaskOf(['wholesale']);
      expect(bundle, (1 << 9) | (1 << 10) | (1 << 11));
      expect(featureNamesOf(bundle), ['priceLevels', 'packages', 'a4']);
      // What every license issued before 1.1.0 holds.
      expect(featureMaskOf(['standard']) & 0xFFF, 0x1FF);
      expect(featureMaskOf(['standard', 'wholesale']), 0xFFFF);
      expect(featureMaskOf(['standard', 'wholesale', 'stock']),
          allLicenseFeatures);
      expect(featureMaskOf(['all']), allLicenseFeatures);
      expect(featureMaskOf(['Wholesale', 'debt']),
          bundle | featureMaskOf(['debt']));
      // One of the three by its own name, however it is typed.
      expect(featureMaskOf(['price-levels']), 1 << 9);
      expect(featureMaskOf(['PACKAGES']), 1 << 10);
      expect(featureMaskOf(['A4']), 1 << 11);
      expect(() => featureMaskOf(['retail']), throwsFormatException);
      // The app's own table agrees with the shared codec.
      expect(Feature.wholesale, wholesale);
      expect(FeatureGate.maskOf(Feature.wholesale), bundle);
      expect(FeatureGate.maskOf(Feature.values), allLicenseFeatures);
    });

    test('a license from before 1.1.0 does not have wholesale: the switch '
        'is not even offered, and switching changes nothing', () {
      FeatureGate.apply(featureMaskOf(['standard']));
      FeatureGate.switchOn(wholesale);
      for (final feature in wholesale) {
        expect(FeatureGate.isAvailable(feature), isFalse, reason: '$feature');
        expect(featureOn(feature), isFalse, reason: '$feature');
      }
      // Everything it did have is untouched.
      for (final feature in others) {
        expect(featureOn(feature), isTrue, reason: '$feature');
      }
    });

    test('each of the three is licensed on its own', () {
      FeatureGate.apply(featureMaskOf(['standard', 'packages']));
      FeatureGate.switchOn(wholesale);
      expect(featureOn(Feature.packages), isTrue);
      expect(featureOn(Feature.priceLevels), isFalse);
      expect(featureOn(Feature.a4), isFalse);
      expect(FeatureGate.isAvailable(Feature.packages), isTrue);
      expect(FeatureGate.isAvailable(Feature.a4), isFalse);
    });
  });

  group('the shop\'s own switch', () {
    test('licensed but not switched on = off: the default of every shop',
        () {
      // A full license (and the trial): all three are there to switch on…
      for (final feature in wholesale) {
        expect(feature.optIn, isTrue);
        expect(FeatureGate.isAvailable(feature), isTrue);
        // …and off.
        expect(featureOn(feature), isFalse, reason: '$feature');
      }
      // Nothing else asks the shop first.
      for (final feature in others) {
        expect(feature.optIn, isFalse, reason: '$feature');
        expect(featureOn(feature), isTrue, reason: '$feature');
      }
    });

    test('switched on one by one; applySwitches replaces the whole set', () {
      FeatureGate.switchOn([Feature.packages]);
      expect(featureOn(Feature.packages), isTrue);
      expect(featureOn(Feature.priceLevels), isFalse);
      FeatureGate.switchOn([Feature.a4]);
      expect(featureOn(Feature.packages), isTrue);
      expect(featureOn(Feature.a4), isTrue);

      FeatureGate.applySwitches([Feature.priceLevels]);
      expect(featureOn(Feature.priceLevels), isTrue);
      expect(featureOn(Feature.packages), isFalse);
      expect(featureOn(Feature.a4), isFalse);

      FeatureGate.reset();
      expect(wholesale.any(featureOn), isFalse);
    });

    test('a switch on a feature the license lost is off again', () {
      FeatureGate.switchOn(wholesale);
      expect(wholesale.every(featureOn), isTrue);
      FeatureGate.applyWithout([Feature.a4]);
      expect(featureOn(Feature.a4), isFalse);
      expect(featureOn(Feature.priceLevels), isTrue);
      // The license comes back (a new code): the shop's switch was kept.
      FeatureGate.apply(allLicenseFeatures);
      expect(featureOn(Feature.a4), isTrue);
    });
  });

  group('the switches in the settings', () {
    late AppDatabase database;
    late SettingsRepository settings;

    setUp(() async {
      database = await openTestDb();
      settings = SettingsRepository(database.db);
    });
    tearDown(() => database.close());

    test('a fresh shop: nothing is on, every document is thermal', () async {
      await loadFeatureSwitches(settings);
      expect(wholesale.any(featureOn), isFalse);
      for (final kind in DocumentKind.values) {
        expect(await documentFormatOf(settings, kind), DocumentFormat.thermal);
      }
    });

    test('one switch at a time, kept across a restart', () async {
      await setFeatureSwitch(settings, Feature.packages, true);
      expect(featureOn(Feature.packages), isTrue);
      expect(featureOn(Feature.priceLevels), isFalse);
      expect(await settings.getBool(SettingsKeys.wholesalePackages), isTrue);

      // The app starts again: the gate is rebuilt from the settings.
      FeatureGate.reset();
      expect(featureOn(Feature.packages), isFalse);
      await loadFeatureSwitches(settings);
      expect(featureOn(Feature.packages), isTrue);

      await setFeatureSwitch(settings, Feature.packages, false);
      expect(featureOn(Feature.packages), isFalse);
      await expectLater(
        setFeatureSwitch(settings, Feature.debt, true),
        throwsArgumentError,
      );
    });

    test('the shop type "Wholesale": all three on, invoices and statements '
        'on A4, returns and receipts still on the receipt printer', () async {
      await applyWholesaleDefaults(settings);
      expect(wholesale.every(featureOn), isTrue);
      expect(await documentFormatOf(settings, DocumentKind.invoice),
          DocumentFormat.a4);
      expect(await documentFormatOf(settings, DocumentKind.statement),
          DocumentFormat.a4);
      expect(await documentFormatOf(settings, DocumentKind.saleReturn),
          DocumentFormat.thermal);
      expect(await documentFormatOf(settings, DocumentKind.receipt),
          DocumentFormat.thermal);

      // A4 switched off (or not licensed): thermal, whatever was chosen.
      await setFeatureSwitch(settings, Feature.a4, false);
      expect(await documentFormatOf(settings, DocumentKind.invoice),
          DocumentFormat.thermal);
      FeatureGate.apply(featureMaskOf(['standard']));
      await loadFeatureSwitches(settings);
      expect(wholesale.any(featureOn), isFalse);
    });
  });
}
