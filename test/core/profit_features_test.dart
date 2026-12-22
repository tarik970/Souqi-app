import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/config/wholesale.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/licensing/license_codec.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';

/// PROFIT & REPORTS (app 1.2.0) is gated like wholesale, three times over:
/// the build has it, the LICENSE has it, and the SHOP switched it on
/// (Settings → Profit & expenses). A shop that never switches it on sees
/// nothing of it — whatever its license says.
void main() {
  setUpAll(sqfliteFfiInit);
  tearDown(FeatureGate.reset);

  group('the license', () {
    test('two new bits; "standard" and "all" have them, "wholesale" does not',
        () {
      expect(licenseFeatureBits['profit'], 1 << 12);
      expect(licenseFeatureBits['dailySummary'], 1 << 13);
      expect(Feature.profit.bit, 1 << 12);
      expect(Feature.profit.wire, 'profit');
      // Version 1.3.0 added two more bits (users, shifts) above them.
      expect(allLicenseFeatures & 0x3FFF, 0x3FFF);
      // Version 2.0.0: inventory, purchases, multiLocation.
      expect(allLicenseFeatures, 0x7FFFF);
      expect(featureMaskOf(['profit']), 1 << 12);
      expect(featureMaskOf(['PROFIT']), 1 << 12);
      expect(featureMaskOf(['standard']) & (1 << 12), 1 << 12);
      expect(featureMaskOf(['all']) & (1 << 12), 1 << 12);
      expect(featureMaskOf(['wholesale']) & (1 << 12), 0);
      expect(featureNamesOf(1 << 12), ['profit']);
      // It needs nothing else.
      expect(Feature.profit.requires, isEmpty);
    });

    test('a license without the bit: unavailable — the switch is not even '
        'offered, and switching changes nothing', () {
      // Every license issued before 1.2.0: nine features, or twelve with
      // wholesale.
      for (final mask in [0x1FF, 0xFFF]) {
        FeatureGate.apply(mask);
        FeatureGate.switchOn([Feature.profit]);
        expect(FeatureGate.isAvailable(Feature.profit), isFalse,
            reason: 'mask $mask');
        expect(featureOn(Feature.profit), isFalse, reason: 'mask $mask');
        // What it did have is untouched.
        expect(featureOn(Feature.debt), isTrue);
        expect(featureOn(Feature.backup), isTrue);
      }
      // Everything but profit.
      FeatureGate.applyWithout([Feature.profit]);
      FeatureGate.switchOn([Feature.profit]);
      expect(featureOn(Feature.profit), isFalse);
      expect(FeatureGate.isAvailable(Feature.dailySummary), isTrue);
    });

    test('licensed on its own', () {
      FeatureGate.apply(featureMaskOf(['debt', 'customers', 'profit']));
      expect(FeatureGate.isAvailable(Feature.profit), isTrue);
      expect(featureOn(Feature.profit), isFalse, reason: 'not switched on');
      FeatureGate.switchOn([Feature.profit]);
      expect(featureOn(Feature.profit), isTrue);
    });
  });

  group('the shop\'s own switch', () {
    test('OFF by default — also with a full license and during a trial', () {
      expect(Feature.profit.optIn, isTrue);
      // The gate as every test and a trial start: everything licensed.
      expect(FeatureGate.mask, allLicenseFeatures);
      expect(FeatureGate.isAvailable(Feature.profit), isTrue);
      expect(featureOn(Feature.profit), isFalse);
      FeatureGate.apply(featureMaskOf(['all']));
      expect(featureOn(Feature.profit), isFalse);
      // The daily summary is not an opt-in feature: it has its own on/off.
      expect(Feature.dailySummary.optIn, isFalse);
      expect(featureOn(Feature.dailySummary), isTrue);
    });

    test('on its own: switching wholesale on does not switch profit on, and '
        'the other way round', () {
      FeatureGate.switchOn(Feature.wholesale);
      expect(featureOn(Feature.profit), isFalse);
      FeatureGate.applySwitches([Feature.profit]);
      expect(featureOn(Feature.profit), isTrue);
      expect(Feature.wholesale.any(featureOn), isFalse);
    });

    test('a switch on a license that lost the feature is off — and on again '
        'when the license has it back', () {
      FeatureGate.switchOn([Feature.profit]);
      expect(featureOn(Feature.profit), isTrue);
      FeatureGate.applyWithout([Feature.profit]);
      expect(featureOn(Feature.profit), isFalse);
      FeatureGate.apply(allLicenseFeatures);
      expect(featureOn(Feature.profit), isTrue);
    });
  });

  group('the switch in the settings', () {
    late AppDatabase database;
    late SettingsRepository settings;

    setUp(() async {
      database = await openTestDb();
      settings = SettingsRepository(database.db);
    });
    tearDown(() => database.close());

    test('has a key of its own among the shop\'s switches', () {
      expect(featureSwitchKeys[Feature.profit], SettingsKeys.profitEnabled);
      // Every opt-in feature of this build has a switch, and nothing else
      // does.
      expect(
        featureSwitchKeys.keys.toSet(),
        {
          for (final feature in Feature.values)
            if (feature.optIn && feature.compiledIn) feature,
        },
      );
      // No two features share a key.
      expect(
        featureSwitchKeys.values.toSet(),
        hasLength(featureSwitchKeys.length),
      );
      // Three wholesale ones, profit, since 1.3.0 the shifts, since 2.0.0
      // stock, since 2.0.1 purchases, and since 2.0.2 several places.
      expect(featureSwitchKeys, hasLength(8));
    });

    test('a fresh shop: off, the setting unset', () async {
      await loadFeatureSwitches(settings);
      expect(featureOn(Feature.profit), isFalse);
      expect(await settings.getBool(SettingsKeys.profitEnabled), isFalse);
      expect(await settings.getBool(SettingsKeys.warnBelowCost), isFalse);
    });

    test('switched on: kept across a restart; switched off again', () async {
      await setFeatureSwitch(settings, Feature.profit, true);
      expect(featureOn(Feature.profit), isTrue);
      expect(await settings.getBool(SettingsKeys.profitEnabled), isTrue);
      // Nothing else came on with it.
      expect(Feature.wholesale.any(featureOn), isFalse);

      // The app starts again: the gate is rebuilt from the settings.
      FeatureGate.reset();
      expect(featureOn(Feature.profit), isFalse);
      await loadFeatureSwitches(settings);
      expect(featureOn(Feature.profit), isTrue);

      await setFeatureSwitch(settings, Feature.profit, false);
      expect(featureOn(Feature.profit), isFalse);
      expect(await settings.getBool(SettingsKeys.profitEnabled), isFalse);
      FeatureGate.reset();
      await loadFeatureSwitches(settings);
      expect(featureOn(Feature.profit), isFalse);
    });

    test('the switch is kept while the license does not have the feature',
        () async {
      await setFeatureSwitch(settings, Feature.profit, true);
      // A license without profit is activated.
      FeatureGate.apply(0xFFF);
      await loadFeatureSwitches(settings);
      expect(featureOn(Feature.profit), isFalse);
      expect(await settings.getBool(SettingsKeys.profitEnabled), isTrue);
      // One that has it: on again without asking the shop twice.
      FeatureGate.apply(allLicenseFeatures);
      await loadFeatureSwitches(settings);
      expect(featureOn(Feature.profit), isTrue);
    });

    test('the shop type "Wholesale" does not switch profit on', () async {
      await applyWholesaleDefaults(settings);
      expect(Feature.wholesale.every(featureOn), isTrue);
      expect(featureOn(Feature.profit), isFalse);
    });
  });
}
