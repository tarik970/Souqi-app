import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/features/customers/customers_providers.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

import '../catalog_test_kit.dart';
import '../invoice_test_utils.dart';

export '../catalog_test_kit.dart' show settle, animated, onDb, reach;
export '../permissions/permissions_test_kit.dart'
    show
        PermShop,
        approve,
        cancelOverride,
        cashierPin,
        managerPin,
        overrideDialog,
        ownerPin;

/// What the SHIFTS widget tests share (app 1.3.0).

/// "Now" on the screens of these tests: Saturday 5 December 2026, 10:30.
final shiftNow = DateTime(2026, 12, 5, 10, 30);

/// A repository whose shifts are opened and closed at [at] (the app's own
/// writes at the machine's time).
ShiftRepository shiftsAt(AppDatabase database, DateTime Function() at) =>
    ShiftRepository(database.db, clock: at);

/// The app's own text, for a finder.
AppLocalizations textsOf(String locale) =>
    lookupAppLocalizations(Locale(locale));

Finder key(String value) => find.byKey(ValueKey(value));

/// 1 USD = 13,000 SYP.
Future<void> rateDollar(AppDatabase database) => database.db.update(
      'currencies',
      {'rate_num': 13000, 'rate_den': 1, 'rate_updated_at': 1},
      where: 'code = ?',
      whereArgs: ['USD'],
    );

/// A plain cash sale of [totalMinor] in [currency], straight into the
/// database: the trigger puts it into the open shift, as it does a sale of
/// the sale screen.
Future<int> seedSale(
  AppDatabase database, {
  required int invoiceNo,
  int totalMinor = 1000,
  String currency = 'SYP',
  int rateNum = 1,
  int? totalBaseMinor,
}) =>
    database.db.insert('invoices', {
      'invoice_no': invoiceNo,
      'created_at': DateTime.now().toUtc().millisecondsSinceEpoch,
      'currency_code': currency,
      'base_currency_code': 'SYP',
      'rate_num': rateNum,
      'rate_den': 1,
      'subtotal_minor': totalMinor,
      'discount_minor': 0,
      'total_minor': totalMinor,
      'total_base_minor': totalBaseMinor ?? totalMinor,
    });

/// Pumps [home] with [userId] signed in ([database] alone: a shop without
/// users), the screens' clock at [now].
Future<ProviderContainer> pumpShifts(
  WidgetTester tester,
  AppDatabase database,
  Widget home, {
  int? userId,
  String locale = 'en',
  Size size = const Size(600, 1300),
  double textScale = 1.0,
  bool realTheme = false,
  DateTime? now,
}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = size * 2;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final session = await onDb(
    tester,
    () => UserSession.load(database.db, keepUserId: userId),
  );
  final clock = now ?? shiftNow;
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        databaseProvider.overrideWithValue(database),
        appLocaleProvider.overrideWith(() => AppLocaleNotifier(Locale(locale))),
        clockProvider.overrideWithValue(() => clock),
        nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
        secretKeyStoreProvider.overrideWithValue(InMemoryKeyStore()),
        userSessionProvider.overrideWith(() => UserSessionNotifier(session)),
      ],
      child: MaterialApp(
        locale: Locale(locale),
        theme: realTheme ? buildTheme(locale) : null,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    ),
  );
  await settle(tester);
  return ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
    listen: false,
  );
}

/// A widget test that takes its app down before it ends, pass or fail (the
/// session's idle timer goes with it).
void shiftTest(
  String description,
  Future<void> Function(WidgetTester tester) body,
) {
  testWidgets(description, (tester) async {
    try {
      await body(tester);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });
}

/// Pumps until [condition] holds (database work takes real time).
Future<void> until(
  WidgetTester tester,
  bool Function() condition, {
  String? what,
}) async {
  for (var i = 0; i < 80 && !condition(); i++) {
    await settle(tester, 4);
  }
  expect(condition(), isTrue, reason: what ?? 'waited for it');
}

/// The text of the widget with [keyName] — itself a [Text], or the last
/// [Text] inside it (the value of a "label … value" row).
String textOf(WidgetTester tester, String keyName) {
  final found = key(keyName);
  expect(found, findsOneWidget, reason: keyName);
  final widget = tester.widget(found);
  if (widget is Text) return widget.data!;
  return tester
      .widgetList<Text>(find.descendant(of: found, matching: find.byType(Text)))
      .last
      .data!;
}

/// Every text inside the widget with [keyName], joined.
String allTextOf(WidgetTester tester, String keyName) => tester
    .widgetList<Text>(
      find.descendant(of: key(keyName), matching: find.byType(Text)),
    )
    .map((text) => text.data ?? '')
    .join(' | ');

/// A bare screen with one button that runs [action] with a context under
/// the navigator.
Widget host(Future<void> Function(BuildContext context) action) => Scaffold(
      body: Center(
        child: Builder(
          builder: (context) => TextButton(
            key: const ValueKey('open-it'),
            onPressed: () => action(context),
            child: const Text('open'),
          ),
        ),
      ),
    );

/// The shifts of [database], oldest first.
Future<List<Shift>> allShifts(AppDatabase database) async =>
    (await ShiftRepository(database.db).list(limit: 1000)).reversed.toList();
