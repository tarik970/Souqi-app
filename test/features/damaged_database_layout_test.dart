import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/backup/backup_service.dart';
import 'package:souqi/data/db/database_health.dart';
import 'package:souqi/features/startup/damaged_database_app.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'turkish_test_kit.dart' show loadAppFonts;

/// A flow that touches no file: "Try again" finds the file as it was.
class _StillDamaged extends DamagedDatabaseFlow {
  _StillDamaged(this.trouble, {this.latest})
      : super(
          health: DatabaseHealth(
            dbPath: 'nowhere/souqi.db',
            factory: databaseFactoryFfi,
          ),
          backups: BackupService(
            factory: databaseFactoryFfi,
            keys: InMemoryKeyStore(),
            workDir: () async => Directory.systemTemp,
          ),
          openDatabase: () => throw StateError('not in this test'),
          startApp: (database, notice) async {},
          startAgain: () async {},
          pickBackup: () async => null,
          shareLog: () async => false,
        );

  final DatabaseTrouble trouble;

  /// The last automatic backup, as Android remembers it.
  final ({DateTime at, String? where})? latest;

  @override
  Future<({DateTime at, String? where})?> latestBackup() async => latest;

  @override
  Future<DatabaseTrouble?> tryAgain() async => trouble;
}

/// THE DAMAGED-DATABASE SCREEN (app 1.4.5) ON THE SMALLEST PHONE AT THE
/// LARGEST FONT — 360×640, font 1.3, the real fonts and the app's theme, in
/// Arabic, English and Turkish: what a phone on its own, a counter and the
/// main device of a shop are shown, the file that is gone, "still damaged",
/// and the second confirmation of "Start with an empty shop". Nothing
/// overflows; every button can be reached and tapped.
void main() {
  setUpAll(loadAppFonts);

  const phone = Size(360, 640);
  const buttons = [
    'damaged-restore',
    'damaged-retry',
    'damaged-share-log',
    'damaged-start-empty',
  ];

  DatabaseTrouble trouble(String role, {bool lost = false}) => DatabaseTrouble(
        lost: lost,
        // The longest the check writes: SQLite's own words, cut at 240.
        reason: 'quick_check: *** in database main ***; Tree 41 page 41: '
            'btreeInitPage() returns error code 11; Tree 12 page 12 cell 3: '
            'invalid page number 218103808',
        role: role,
        atMs: 1,
        keptAs: lost ? null : 'souqi.damaged-20261213-100000-2.db',
      );

  Future<void> pumpPhone(
    WidgetTester tester,
    DatabaseTrouble shown, {
    required String locale,
    ({DateTime at, String? where})? latest,
  }) async {
    const dpr = 2.0;
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = phone * dpr;
    tester.view.padding = const FakeViewPadding(top: 24 * dpr, bottom: 48 * dpr);
    tester.view.viewPadding = tester.view.padding;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      DamagedDatabaseApp(
        key: UniqueKey(),
        trouble: shown,
        flow: _StillDamaged(shown, latest: latest),
        locale: Locale(locale),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.takeException(), isNull, reason: 'first frame, $locale');
  }

  /// [key] is on screen and can be tapped (scrolled to when needed), and is
  /// not wider than the phone.
  Future<void> reachable(WidgetTester tester, String key) async {
    final target = find.byKey(ValueKey(key));
    expect(target, findsOneWidget, reason: key);
    await tester.ensureVisible(target);
    await tester.pump();
    final box = tester.getRect(target);
    expect(box.top, greaterThanOrEqualTo(24), reason: key);
    expect(box.bottom, lessThanOrEqualTo(phone.height - 48), reason: key);
    expect(box.left, greaterThanOrEqualTo(0), reason: key);
    expect(box.right, lessThanOrEqualTo(phone.width), reason: key);
    expect(tester.takeException(), isNull, reason: key);
  }

  for (final locale in ['ar', 'en', 'tr']) {
    for (final (who, role) in [
      ('a phone on its own', 'S'),
      ('a counter', 'C'),
      ('the main device', 'H'),
    ]) {
      testWidgets('$who, $locale', (tester) async {
        final l10n = await AppLocalizations.delegate.load(Locale(locale));
        await pumpPhone(tester, trouble(role), locale: locale);
        expect(find.text(l10n.grdDamagedTitle), findsOneWidget);
        expect(
          find.byKey(const ValueKey('damaged-device-note')),
          role == 'S' ? findsNothing : findsOneWidget,
        );
        for (final key in buttons) {
          await reachable(tester, key);
        }
        await reachable(tester, 'damaged-reason');
        // The whole column is as wide as the phone allows, no wider.
        for (final key in ['damaged-title', 'damaged-body', 'damaged-kept']) {
          final box = tester.getRect(find.byKey(ValueKey(key)));
          expect(box.left, greaterThanOrEqualTo(0), reason: key);
          expect(box.right, lessThanOrEqualTo(phone.width), reason: key);
        }
      });
    }

    testWidgets('the latest backup and where it is, $locale', (tester) async {
      final l10n = await AppLocalizations.delegate.load(Locale(locale));
      await pumpPhone(tester, trouble('S'), locale: locale);
      expect(find.byKey(const ValueKey('damaged-latest-backup')), findsNothing,
          reason: 'no automatic backup was ever made');

      const where = 'Download/Souqi/backups of the whole shop/'
          'souqi-auto-backup-20261218-233000.souqi';
      await pumpPhone(
        tester,
        trouble('H'),
        locale: locale,
        latest: (at: DateTime(2026, 12, 18, 23, 30), where: where),
      );
      await reachable(tester, 'damaged-latest-backup');
      final said = tester
          .widget<Text>(find.byKey(const ValueKey('damaged-latest-backup')))
          .data!;
      expect(said, contains(l10n.grdDamagedLatestWhere(where)));
      for (final key in buttons) {
        await reachable(tester, key);
      }
    });

    testWidgets('the file is gone, $locale', (tester) async {
      final l10n = await AppLocalizations.delegate.load(Locale(locale));
      await pumpPhone(tester, trouble('H', lost: true), locale: locale);
      expect(find.text(l10n.grdLostTitle), findsOneWidget);
      expect(find.byKey(const ValueKey('damaged-kept')), findsNothing);
      for (final key in buttons) {
        await reachable(tester, key);
      }
    });

    testWidgets('"still damaged" after "Try again", $locale', (tester) async {
      final l10n = await AppLocalizations.delegate.load(Locale(locale));
      await pumpPhone(tester, trouble('C'), locale: locale);
      await reachable(tester, 'damaged-retry');
      await tester.tap(find.byKey(const ValueKey('damaged-retry')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text(l10n.grdDamagedStill), findsOneWidget);
      await reachable(tester, 'damaged-still');
      for (final key in buttons) {
        await reachable(tester, key);
      }
    });

    testWidgets('the second confirmation of "Start with an empty shop", '
        '$locale', (tester) async {
      final l10n = await AppLocalizations.delegate.load(Locale(locale));
      await pumpPhone(tester, trouble('H'), locale: locale);
      await reachable(tester, 'damaged-start-empty');
      await tester.tap(find.byKey(const ValueKey('damaged-start-empty')));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('start-empty-dialog')), findsOneWidget);
      expect(find.text(l10n.grdStartEmptyTitle), findsOneWidget);
      final dialog =
          tester.getRect(find.byKey(const ValueKey('start-empty-dialog')));
      expect(dialog.top, greaterThanOrEqualTo(24));
      expect(dialog.bottom, lessThanOrEqualTo(phone.height - 48));
      expect(dialog.left, greaterThanOrEqualTo(0));
      expect(dialog.right, lessThanOrEqualTo(phone.width));
      // The tick, then both buttons — inside the dialog, on the phone.
      await reachable(tester, 'start-empty-check');
      await reachable(tester, 'start-empty-confirm');
      final confirm = find.byKey(const ValueKey('start-empty-confirm'));
      expect(tester.widget<ButtonStyleButton>(confirm).enabled, isFalse);
      await tester.tap(find.byKey(const ValueKey('start-empty-check')));
      await tester.pump();
      await reachable(tester, 'start-empty-confirm');
      expect(tester.widget<ButtonStyleButton>(confirm).enabled, isTrue);
      final cancel = find.text(l10n.cancel);
      expect(cancel, findsOneWidget);
      expect(tester.getRect(cancel).bottom,
          lessThanOrEqualTo(phone.height - 48));
      expect(tester.takeException(), isNull);
    });
  }
}
