import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/region_format.dart';
import 'package:souqi/core/utils/date_ranges.dart';
import 'package:souqi/data/repositories/archive_repository.dart';

/// NUMBER FORMAT, DATE FORMAT, WEEK START (app 1.1.1): each automatic by
/// language until the owner — or the country preset — chooses.
void main() {
  setUpAll(() async {
    for (final language in ['ar', 'en', 'tr']) {
      await initializeDateFormatting(language);
    }
  });
  tearDown(RegionFormats.reset);

  // Thursday 31 December 2026.
  final day = DateTime(2026, 12, 31, 14, 5);

  group('stored settings', () {
    test('a shop from before 1.1.1 has everything automatic', () {
      const format = RegionFormat();
      expect(RegionFormat.fromMap(const {}), format);
      expect(format.numberStyle, NumberStyle.auto);
      expect(format.dateStyle, DateStyle.auto);
      expect(format.weekStart, WeekStart.auto);
      // No default row is seeded: an existing shop is not changed.
      for (final key in [
        SettingsKeys.numberFormat,
        SettingsKeys.dateFormat,
        SettingsKeys.weekStart,
      ]) {
        expect(
          RegionFormat.fromMap({key: SettingsKeys.defaults[key] ?? 'AUTO'}),
          format,
          reason: key,
        );
      }
    });

    test('toMap / fromMap round trip, for every combination', () {
      for (final number in NumberStyle.values) {
        for (final date in DateStyle.values) {
          for (final week in WeekStart.values) {
            final format = RegionFormat(
              numberStyle: number,
              dateStyle: date,
              weekStart: week,
            );
            expect(RegionFormat.fromMap(format.toMap()), format);
          }
        }
      }
    });

    test('a row nobody knows reads as automatic', () {
      final format = RegionFormat.fromMap(const {
        SettingsKeys.numberFormat: 'SPACES',
        SettingsKeys.dateFormat: 'ISO',
        SettingsKeys.weekStart: 'FRIDAY',
      });
      expect(format, const RegionFormat());
    });
  });

  group('the number style of a text', () {
    test('automatic: 1.250,50 in Turkish, 1,250.50 in Arabic and English',
        () {
      expect(RegionFormats.styleFor('tr'), NumberStyle.dotComma);
      expect(RegionFormats.styleFor('en'), NumberStyle.commaDot);
      expect(RegionFormats.styleFor('ar'), NumberStyle.commaDot);
    });

    test('manual: the same for every language', () {
      RegionFormats.apply(
        const RegionFormat(numberStyle: NumberStyle.dotComma),
      );
      for (final language in ['ar', 'en', 'tr']) {
        expect(RegionFormats.styleFor(language), NumberStyle.dotComma);
        expect(RegionFormats.symbolsFor(language).decimal, ',');
        expect(RegionFormats.symbolsFor(language).group, '.');
      }
    });

    test('what is typed is read in the style of the app language', () {
      RegionFormats.apply(const RegionFormat(), appLanguage: 'tr');
      expect(RegionFormats.inputStyle, NumberStyle.dotComma);
      RegionFormats.setAppLanguage('ar');
      expect(RegionFormats.inputStyle, NumberStyle.commaDot);
      // A language code nobody knows is Arabic, as everywhere else.
      RegionFormats.setAppLanguage('xx');
      expect(RegionFormats.appLanguage, 'ar');
    });
  });

  group('dates on a screen', () {
    test('automatic: dd.MM.yyyy in Turkish', () {
      expect(shortDateFormat('tr').format(day), '31.12.2026');
    });

    test('automatic: Arabic and English as before 1.1.1', () {
      expect(shortDateFormat('en').format(day), '12/31/2026');
      // intl's own short Arabic date, whatever it is — not ours to change.
      expect(
        shortDateFormat('ar').format(day),
        isNot(anyOf('31.12.2026', '31/12/2026')),
      );
    });

    test('a chosen format is used for every language', () {
      RegionFormats.apply(const RegionFormat(dateStyle: DateStyle.dmySlash));
      for (final language in ['en', 'tr']) {
        expect(shortDateFormat(language).format(day), '31/12/2026');
      }
      RegionFormats.apply(const RegionFormat(dateStyle: DateStyle.dmyDot));
      for (final language in ['en', 'tr']) {
        expect(shortDateFormat(language).format(day), '31.12.2026');
      }
    });

    test('the time goes on after the date', () {
      expect(shortDateFormat('tr').add_Hm().format(day), '31.12.2026 14:05');
    });
  });

  group('dates on a paper', () {
    test('automatic: 31.12.2026 in Turkish, 2026/12/31 otherwise', () {
      expect(paperDate(day, language: 'tr'), '31.12.2026');
      expect(paperDate(day, language: 'ar'), '2026/12/31');
      expect(paperDate(day, language: 'en'), '2026/12/31');
      expect(paperDateTime(day, language: 'tr'), '31.12.2026 14:05');
      expect(paperDateTime(day, language: 'ar'), '2026/12/31 14:05');
    });

    test('days and months keep their leading zero', () {
      final early = DateTime(2026, 3, 7, 9, 3);
      expect(paperDate(early, language: 'tr'), '07.03.2026');
      expect(paperDateTime(early, language: 'tr'), '07.03.2026 09:03');
    });

    test('a chosen format is used for every invoice language', () {
      RegionFormats.apply(const RegionFormat(dateStyle: DateStyle.dmySlash));
      for (final language in ['ar', 'en', 'tr']) {
        expect(paperDate(day, language: language), '31/12/2026');
      }
      RegionFormats.apply(const RegionFormat(dateStyle: DateStyle.dmyDot));
      for (final language in ['ar', 'en', 'tr']) {
        expect(paperDate(day, language: language), '31.12.2026');
      }
    });
  });

  group('the first day of the week', () {
    // Tuesday 24 November 2026: Saturday the 21st, Sunday the 22nd and
    // Monday the 23rd come before it.
    final tuesday = DateTime(2026, 11, 24, 15, 30);

    test('automatic: Monday in a Turkish app', () {
      RegionFormats.apply(const RegionFormat(), appLanguage: 'tr');
      expect(RegionFormats.firstWeekday, DateTime.monday);
      expect(startOfWeek(tuesday), DateTime(2026, 11, 23));
      // Monday itself starts its own week; Sunday ends the one before.
      expect(startOfWeek(DateTime(2026, 11, 23, 0, 1)), DateTime(2026, 11, 23));
      expect(startOfWeek(DateTime(2026, 11, 22, 23)), DateTime(2026, 11, 16));
    });

    test('automatic: Saturday in an Arabic app — and in an English one', () {
      for (final language in ['ar', 'en']) {
        RegionFormats.apply(const RegionFormat(), appLanguage: language);
        expect(RegionFormats.firstWeekday, DateTime.saturday);
        expect(startOfWeek(tuesday), DateTime(2026, 11, 21), reason: language);
        expect(startOfWeek(DateTime(2026, 11, 20)), DateTime(2026, 11, 14));
      }
    });

    test('chosen: Saturday, Sunday or Monday, whatever the language', () {
      const starts = {
        WeekStart.saturday: 21,
        WeekStart.sunday: 22,
        WeekStart.monday: 23,
      };
      for (final language in ['ar', 'en', 'tr']) {
        starts.forEach((start, dayOfMonth) {
          RegionFormats.apply(
            RegionFormat(weekStart: start),
            appLanguage: language,
          );
          expect(
            startOfWeek(tuesday),
            DateTime(2026, 11, dayOfMonth),
            reason: '$language ${start.db}',
          );
        });
      }
    });

    test('an Arabic shop in Turkey: Monday without changing the language',
        () {
      RegionFormats.apply(
        const RegionFormat(weekStart: WeekStart.monday),
        appLanguage: 'ar',
      );
      expect(startOfWeek(tuesday), DateTime(2026, 11, 23));
    });

    test('"this week" of the archive and the statistics follows it', () {
      RegionFormats.apply(const RegionFormat(), appLanguage: 'tr');
      final turkish = resolvePeriod(ArchivePeriod.thisWeek, now: tuesday)!;
      expect(turkish.from, DateTime(2026, 11, 23));
      expect(turkish.to, DateTime(2026, 11, 25));

      RegionFormats.apply(const RegionFormat(), appLanguage: 'ar');
      final arabic = resolvePeriod(ArchivePeriod.thisWeek, now: tuesday)!;
      expect(arabic.from, DateTime(2026, 11, 21));
      expect(arabic.to, DateTime(2026, 11, 25));
    });

    test('the week is always seven days back from its own start', () {
      for (final start in WeekStart.values) {
        for (final language in ['ar', 'tr']) {
          RegionFormats.apply(
            RegionFormat(weekStart: start),
            appLanguage: language,
          );
          for (var d = 1; d <= 14; d++) {
            final moment = DateTime(2026, 11, d, 12);
            final from = startOfWeek(moment);
            expect(from.weekday, RegionFormats.firstWeekday);
            expect(moment.difference(from).inDays, inInclusiveRange(0, 6));
          }
        }
      }
    });

    test('an explicit first weekday wins over the setting', () {
      expect(
        startOfWeek(tuesday, firstWeekday: DateTime.sunday),
        DateTime(2026, 11, 22),
      );
    });
  });
}
