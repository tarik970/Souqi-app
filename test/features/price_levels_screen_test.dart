import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/pricing_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/domain/models/pricing.dart';
import 'package:souqi/features/pricing/price_levels_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'catalog_test_kit.dart';

/// Settings → "Price level settings": the five slots, their names, which
/// are on, and the rule of each level above Retail — every change behind
/// the PIN and in the audit log.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    WidgetController.hitTestWarningShouldBeFatal = true;
  });
  tearDownAll(() => WidgetController.hitTestWarningShouldBeFatal = false);

  late AppDatabase database;

  setUp(() async => database = await openTestDb());
  tearDown(() async => database.close());

  Future<PriceLevel> level(WidgetTester tester, int id) => onDb(
        tester,
        () async => (await PricingRepository(database.db).levelById(id))!,
      );

  Future<List<Map<String, Object?>>> audit(WidgetTester tester) => onDb(
        tester,
        () => database.db.query('audit_log', orderBy: 'id ASC'),
      );

  Finder tile(int id) => find.byKey(ValueKey('price-level-$id'));
  Finder toggle(int id) => find.byKey(ValueKey('price-level-on-$id'));
  final dialog = find.byKey(const ValueKey('price-level-dialog'));
  final save = find.byKey(const ValueKey('price-level-save'));

  testWidgets('the five slots, as they are seeded; Retail cannot be off',
      (tester) async {
    await pumpCatalog(tester, database, const PriceLevelsScreen());

    for (final (id, name, other) in [
      (1, 'Retail', 'مفرق'),
      (2, 'Wholesale', 'جملة'),
      (3, 'Half wholesale', 'نص جملة'),
      (4, 'Distributor', 'موزع'),
      (5, 'Level 5', 'مستوى 5'),
    ]) {
      expect(
        find.descendant(of: tile(id), matching: find.text(name)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tile(id), matching: find.textContaining(other)),
        findsOneWidget,
      );
    }
    expect(tester.widget<Switch>(toggle(1)).value, isTrue);
    expect(tester.widget<Switch>(toggle(1)).onChanged, isNull);
    expect(tester.widget<Switch>(toggle(2)).value, isTrue);
    expect(tester.widget<Switch>(toggle(3)).value, isFalse);
    expect(tester.widget<Switch>(toggle(3)).onChanged, isNotNull);
    // Shown in Arabic, the names swap places.
    await pumpCatalog(tester, database, const PriceLevelsScreen(),
        locale: 'ar');
    expect(
      find.descendant(of: tile(2), matching: find.text('جملة')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a level is switched on and off — saved, and logged',
      (tester) async {
    await pumpCatalog(tester, database, const PriceLevelsScreen());

    await tester.tap(toggle(3));
    await animated(tester);
    expect((await level(tester, 3)).isActive, isTrue);
    expect(tester.widget<Switch>(toggle(3)).value, isTrue);
    var log = await audit(tester);
    expect(log.single['action'], 'PRICE_LEVEL_CHANGE');
    expect(log.single['entity_id'], 3);

    await tester.tap(toggle(2));
    await animated(tester);
    expect((await level(tester, 2)).isActive, isFalse);
    expect(tester.widget<Switch>(toggle(2)).value, isFalse);
    log = await audit(tester);
    expect(log, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the dialog renames a level and gives it a rule',
      (tester) async {
    await pumpCatalog(tester, database, const PriceLevelsScreen());

    await tester.tap(tile(2));
    await animated(tester);
    expect(dialog, findsOneWidget);
    // No rule yet: nothing to type a percentage into.
    expect(find.byKey(const ValueKey('price-level-percent')), findsNothing);
    await tester.enterText(
        find.byKey(const ValueKey('price-level-name-ar')), 'جملة كبيرة');
    await tester.enterText(
        find.byKey(const ValueKey('price-level-name-en')), 'Big wholesale');
    await tester.tap(find.byKey(const ValueKey('price-level-rule-lower')));
    await settle(tester, 4);
    await tester.enterText(
        find.byKey(const ValueKey('price-level-percent')), '7.5');
    await tester.tap(save);
    await animated(tester);

    expect(dialog, findsNothing);
    final saved = await level(tester, 2);
    expect(saved.nameAr, 'جملة كبيرة');
    expect(saved.nameEn, 'Big wholesale');
    expect(saved.ruleBasisPoints, -750);
    expect(saved.isActive, isTrue);
    expect(
      find.descendant(of: tile(2), matching: find.text('Big wholesale')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tile(2), matching: find.textContaining('−7.5 %')),
      findsOneWidget,
    );
    expect((await audit(tester)).single['action'], 'PRICE_LEVEL_CHANGE');

    // Opened again it shows the rule; "Retail + %" turns it round, and
    // "Retail price" takes it away.
    await tester.tap(tile(2));
    await animated(tester);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('price-level-percent')))
          .controller!
          .text,
      '7.5',
    );
    await tester.tap(find.byKey(const ValueKey('price-level-rule-higher')));
    await settle(tester, 4);
    await tester.tap(save);
    await animated(tester);
    expect((await level(tester, 2)).ruleBasisPoints, 750);

    await tester.tap(tile(2));
    await animated(tester);
    await tester.tap(find.byKey(const ValueKey('price-level-rule-same')));
    await settle(tester, 4);
    await tester.tap(save);
    await animated(tester);
    expect((await level(tester, 2)).ruleBasisPoints, isNull);
    expect(await audit(tester), hasLength(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Retail has names but no rule; what is not a name or a '
      'percentage is not saved', (tester) async {
    await pumpCatalog(tester, database, const PriceLevelsScreen());

    await tester.tap(tile(1));
    await animated(tester);
    expect(find.byKey(const ValueKey('price-level-rule-lower')), findsNothing);
    await tester.enterText(
        find.byKey(const ValueKey('price-level-name-en')), '   ');
    await tester.tap(save);
    await animated(tester);
    expect(dialog, findsOneWidget);
    expect(find.text('This field is required'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('price-level-name-en')), 'Shop price');
    await tester.tap(save);
    await animated(tester);
    expect(dialog, findsNothing);
    expect((await level(tester, 1)).nameEn, 'Shop price');
    // The rule's words follow the new name of level 1.
    expect(find.textContaining('Shop price price'), findsWidgets);

    // Lowering by 100 % or more, or by nothing, is not a rule.
    await tester.tap(tile(3));
    await animated(tester);
    await tester.tap(find.byKey(const ValueKey('price-level-rule-lower')));
    await settle(tester, 4);
    for (final bad in ['', '0', '100', 'abc']) {
      await tester.enterText(
          find.byKey(const ValueKey('price-level-percent')), bad);
      await tester.tap(save);
      await animated(tester);
      expect(dialog, findsOneWidget, reason: '"$bad"');
      expect(find.textContaining('Enter a percentage'), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('price-level-cancel')));
    await animated(tester);
    expect((await level(tester, 3)).ruleBasisPoints, isNull);
    expect(await audit(tester), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('with a PIN set, every change asks for it', (tester) async {
    await onDb(tester, () async {
      await PinRepository(SettingsRepository(database.db)).set('2580');
      return true;
    });
    await pumpCatalog(tester, database, const PriceLevelsScreen());

    // Cancelled: nothing is saved, nothing is logged.
    await tester.tap(toggle(3));
    await animated(tester);
    expect(find.byKey(const ValueKey('pin-entry-dialog')), findsOneWidget);
    expect(find.text('Enter the PIN to change the price levels.'),
        findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await animated(tester);
    expect((await level(tester, 3)).isActive, isFalse);
    expect(tester.widget<Switch>(toggle(3)).value, isFalse);
    expect(await audit(tester), isEmpty);

    // With the PIN: saved.
    await tester.tap(toggle(3));
    await animated(tester);
    await tester.enterText(
        find.byKey(const ValueKey('pin-entry-field')), '2580');
    await tester.tap(find.byKey(const ValueKey('pin-entry-ok')));
    await animated(tester);
    expect((await level(tester, 3)).isActive, isTrue);
    expect(
      (await audit(tester)).map((row) => row['action']),
      contains('PRICE_LEVEL_CHANGE'),
    );

    // The dialog's Save goes through the same door.
    await tester.tap(tile(4));
    await animated(tester);
    await tester.enterText(
        find.byKey(const ValueKey('price-level-name-en')), 'Agent');
    await tester.tap(save);
    await animated(tester);
    // The PIN was just entered: whether it is asked again is the PIN
    // session's rule, not this screen's — answer it if it is.
    if (find.byKey(const ValueKey('pin-entry-dialog')).evaluate().isNotEmpty) {
      await tester.enterText(
          find.byKey(const ValueKey('pin-entry-field')), '2580');
      await tester.tap(find.byKey(const ValueKey('pin-entry-ok')));
      await animated(tester);
    }
    expect((await level(tester, 4)).nameEn, 'Agent');
    expect(tester.takeException(), isNull);
  });
}
