import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/config/wholesale.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/licensing/license_codec.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/features/license/license_text.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:souqi/l10n/generated/app_localizations_ar.dart';
import 'package:souqi/l10n/generated/app_localizations_en.dart';
import 'package:souqi/l10n/generated/app_localizations_tr.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';

/// USERS and SHIFTS (app 1.3.0) are two license features of their own.
///
/// - USERS is licensed or not; there is no switch — it shows when the shop
///   HAS users (that part is tested with the session and the screens).
/// - SHIFTS is gated three times over, like profit: the build has it, the
///   LICENSE has it, and the SHOP switched it on (Settings → "Use shifts").
///
/// A code issued before 1.3.0 has neither, whatever it was issued with: see
/// also licensing/license_compat_test.dart.
void main() {
  setUpAll(sqfliteFfiInit);
  tearDown(FeatureGate.reset);

  group('the license', () {
    test('two new bits; "standard" and "all" have them, "wholesale" does not',
        () {
      expect(licenseFeatureBits['users'], 1 << 14);
      expect(licenseFeatureBits['shifts'], 1 << 15);
      expect(Feature.users.bit, 1 << 14);
      expect(Feature.shifts.bit, 1 << 15);
      expect(allLicenseFeatures, 0x7FFFF);
      for (final bit in [1 << 14, 1 << 15]) {
        expect(featureMaskOf(['standard']) & bit, bit);
        expect(featureMaskOf(['all']) & bit, bit);
        expect(featureMaskOf(['wholesale']) & bit, 0);
      }
      expect(featureNamesOf(1 << 14), ['users']);
      expect(featureNamesOf(1 << 15), ['shifts']);
      expect(featureNamesOf((1 << 14) | (1 << 15)), ['users', 'shifts']);
    });

    test('the trial — and every test that sets nothing — has both licensed: '
        'users is on, shifts waits for the shop\'s switch', () {
      expect(FeatureGate.mask, allLicenseFeatures);
      expect(Feature.users.optIn, isFalse);
      expect(Feature.shifts.optIn, isTrue);
      expect(FeatureGate.isAvailable(Feature.users), isTrue);
      expect(featureOn(Feature.users), isTrue);
      expect(FeatureGate.isAvailable(Feature.shifts), isTrue);
      expect(featureOn(Feature.shifts), isFalse);
      FeatureGate.switchOn([Feature.shifts]);
      expect(featureOn(Feature.shifts), isTrue);
    });

    test('a license without the bits: neither is there — the shifts switch '
        'is not even offered, and switching changes nothing', () {
      // Every license issued before 1.3.0: nine features, twelve with
      // wholesale, fourteen with profit and the daily summary.
      for (final mask in [0x1FF, 0xFFF, 0x3FFF, 0x31FF]) {
        FeatureGate.apply(mask);
        FeatureGate.switchOn([Feature.shifts]);
        expect(featureOn(Feature.users), isFalse, reason: 'mask $mask');
        expect(FeatureGate.isAvailable(Feature.users), isFalse);
        expect(featureOn(Feature.shifts), isFalse, reason: 'mask $mask');
        expect(FeatureGate.isAvailable(Feature.shifts), isFalse);
        // What it did have is untouched.
        expect(featureOn(Feature.debt), isTrue);
        expect(featureOn(Feature.backup), isTrue);
      }
    });

    test('each is licensed on its own', () {
      FeatureGate.apply(featureMaskOf(['debt', 'customers', 'users']));
      FeatureGate.switchOn([Feature.shifts]);
      expect(featureOn(Feature.users), isTrue);
      expect(featureOn(Feature.shifts), isFalse);
      expect(FeatureGate.isAvailable(Feature.shifts), isFalse);

      FeatureGate.reset();
      FeatureGate.apply(featureMaskOf(['debt', 'customers', 'shifts']));
      expect(featureOn(Feature.users), isFalse);
      expect(FeatureGate.isAvailable(Feature.shifts), isTrue);
      expect(featureOn(Feature.shifts), isFalse, reason: 'not switched on');
      FeatureGate.switchOn([Feature.shifts]);
      expect(featureOn(Feature.shifts), isTrue);
    });

    test('everything but users / everything but shifts', () {
      FeatureGate.applyWithout([Feature.users]);
      FeatureGate.switchOn([Feature.shifts]);
      expect(featureOn(Feature.users), isFalse);
      expect(featureOn(Feature.shifts), isTrue);

      FeatureGate.reset();
      FeatureGate.applyWithout([Feature.shifts]);
      FeatureGate.switchOn([Feature.shifts]);
      expect(featureOn(Feature.users), isTrue);
      expect(featureOn(Feature.shifts), isFalse);
    });

    test('a switch on a license that lost shifts is off — and on again when '
        'the license has it back', () {
      FeatureGate.switchOn([Feature.shifts]);
      expect(featureOn(Feature.shifts), isTrue);
      FeatureGate.applyWithout([Feature.shifts]);
      expect(featureOn(Feature.shifts), isFalse);
      FeatureGate.apply(allLicenseFeatures);
      expect(featureOn(Feature.shifts), isTrue);
    });

    test('shifts on its own: wholesale and profit do not switch it on, and '
        'the other way round', () {
      FeatureGate.switchOn([...Feature.wholesale, Feature.profit]);
      expect(featureOn(Feature.shifts), isFalse);
      FeatureGate.applySwitches([Feature.shifts]);
      expect(featureOn(Feature.shifts), isTrue);
      expect(Feature.wholesale.any(featureOn), isFalse);
      expect(featureOn(Feature.profit), isFalse);
    });
  });

  group('the "Use shifts" switch in the settings', () {
    late AppDatabase database;
    late SettingsRepository settings;

    setUp(() async {
      database = await openTestDb();
      settings = SettingsRepository(database.db);
    });
    tearDown(() => database.close());

    test('has a key of its own; users has no switch at all', () {
      expect(featureSwitchKeys[Feature.shifts], SettingsKeys.shiftsEnabled);
      expect(featureSwitchKeys.containsKey(Feature.users), isFalse);
    });

    test('a fresh shop: off, the setting unset', () async {
      await loadFeatureSwitches(settings);
      expect(featureOn(Feature.shifts), isFalse);
      expect(await settings.getBool(SettingsKeys.shiftsEnabled), isFalse);
    });

    test('switched on: kept across a restart; switched off again', () async {
      await setFeatureSwitch(settings, Feature.shifts, true);
      expect(featureOn(Feature.shifts), isTrue);
      expect(await settings.getBool(SettingsKeys.shiftsEnabled), isTrue);
      // Nothing else came on with it.
      expect(Feature.wholesale.any(featureOn), isFalse);
      expect(featureOn(Feature.profit), isFalse);

      // The app starts again: the gate is rebuilt from the settings.
      FeatureGate.reset();
      expect(featureOn(Feature.shifts), isFalse);
      await loadFeatureSwitches(settings);
      expect(featureOn(Feature.shifts), isTrue);

      await setFeatureSwitch(settings, Feature.shifts, false);
      expect(featureOn(Feature.shifts), isFalse);
      FeatureGate.reset();
      await loadFeatureSwitches(settings);
      expect(featureOn(Feature.shifts), isFalse);
    });

    test('the switch is kept while the license does not have the feature',
        () async {
      await setFeatureSwitch(settings, Feature.shifts, true);
      // A code from before 1.3.0 is in force.
      FeatureGate.apply(0x3FFF);
      await loadFeatureSwitches(settings);
      expect(featureOn(Feature.shifts), isFalse);
      expect(await settings.getBool(SettingsKeys.shiftsEnabled), isTrue);
      // A new code that has it: on again without asking the shop twice.
      FeatureGate.apply(allLicenseFeatures);
      await loadFeatureSwitches(settings);
      expect(featureOn(Feature.shifts), isTrue);
    });

    test('the shop type "Wholesale" does not switch shifts on', () async {
      await applyWholesaleDefaults(settings);
      expect(Feature.wholesale.every(featureOn), isTrue);
      expect(featureOn(Feature.shifts), isFalse);
    });
  });

  group('what a license says it has', () {
    test('both features have a name in the three languages', () {
      final all = <AppLocalizations>[
        AppLocalizationsAr(),
        AppLocalizationsEn(),
        AppLocalizationsTr(),
      ];
      for (final l10n in all) {
        final users = featureLabel(l10n, Feature.users);
        final shifts = featureLabel(l10n, Feature.shifts);
        expect(users.trim(), isNotEmpty, reason: l10n.localeName);
        expect(shifts.trim(), isNotEmpty, reason: l10n.localeName);
        expect(users, isNot(shifts), reason: l10n.localeName);
        // Every feature has a label, and no two share one.
        final labels = {
          for (final feature in Feature.values)
            featureLabel(l10n, feature),
        };
        expect(labels, hasLength(Feature.values.length),
            reason: l10n.localeName);
      }
      expect(featureLabel(AppLocalizationsEn(), Feature.users),
          AppLocalizationsEn().licenseFeatureUsers);
      expect(featureLabel(AppLocalizationsEn(), Feature.shifts),
          AppLocalizationsEn().licenseFeatureShifts);
    });
  });
}
