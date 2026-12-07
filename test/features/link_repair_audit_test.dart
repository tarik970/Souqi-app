import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/core/money/money_format.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/soft_link_repair.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/security/audit_log_screen.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';

/// THE LINE AN UPDATE LEAVES WHEN IT CLEARED OLD LINKS (app 1.4.1;
/// `AuditAction.linkRepair`), as Settings → Activity log shows it: what
/// happened, and how many links — in the three languages.
void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;

  setUp(() async => database = await openTestDb());
  tearDown(() async => database.close());

  Future<void> settle(WidgetTester tester, [int rounds = 12]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await tester.pump();
  }

  Future<void> pump(WidgetTester tester, String language) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(360, 640) * 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(database),
          appLocaleProvider
              .overrideWith(() => AppLocaleNotifier(Locale(language))),
        ],
        child: MaterialApp(
          locale: Locale(language),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(),
          home: const AuditLogScreen(),
        ),
      ),
    );
    await settle(tester);
  }

  for (final language in const ['en', 'ar', 'tr']) {
    testWidgets('the line of a link repair says what was done and how many '
        'links went ($language), and fits a small phone', (tester) async {
      await tester.runAsync(() async {
        await AuditRepository(database.db).log(
          AuditAction.linkRepair,
          details: const LinkRepairResult(
            byKind: {'product': 4, 'batch': 4, 'customer': 2},
            gone: 4,
            wrong: 6,
          ).details,
        );
      });
      await pump(tester, language);
      final l10n = lookupAppLocalizations(Locale(language));

      expect(find.text(l10n.auditLinkRepair), findsOneWidget);
      expect(
        find.textContaining(
          l10n.auditDetailLinks(
            10,
            formatMinor(10, decimals: 0, locale: language),
          ),
        ),
        findsOneWidget,
      );
      // The counts by kind stay in the stored line; the log shows one
      // figure, not six.
      expect(find.textContaining('wrong'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('one link reads as one', (tester) async {
    await tester.runAsync(() async {
      await AuditRepository(database.db).log(
        AuditAction.linkRepair,
        details: const LinkRepairResult(
          byKind: {'batch': 1},
          gone: 0,
          wrong: 1,
        ).details,
      );
    });
    await pump(tester, 'en');
    expect(find.textContaining('1 link'), findsOneWidget);
    expect(find.textContaining('1 links'), findsNothing);
  });
}
