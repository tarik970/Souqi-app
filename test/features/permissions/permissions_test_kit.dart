import 'dart:convert';
import 'dart:io' show Directory;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/core/platform/report_platform.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/debts/report/report_providers.dart';
import 'package:souqi/features/invoice/invoice_output.dart'
    show outputDirectoryProvider;
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

import '../../data/db_test_utils.dart';
import '../catalog_test_kit.dart';
import '../invoice_test_utils.dart';

export '../catalog_test_kit.dart' show settle, animated, onDb, reach;

/// What the PERMISSION tests share (app 1.3.0): a shop with three users —
/// the Owner, a Manager and a Cashier with the preset roles — and the app
/// pumped with one of them signed in.

const ownerPin = '1234';
const managerPin = '2222';
const cashierPin = '5678';

class PermShop {
  PermShop._(this.database, this.owner, this.manager, this.cashier);

  final AppDatabase database;
  final AppUser owner;
  final AppUser manager;
  final AppUser cashier;

  /// Opens a database of its own and seeds the three users. Outside a
  /// widget test's fake clock (`setUp`), or inside `tester.runAsync`.
  static Future<PermShop> open() async {
    final database = await openTestDb();
    await PinRepository(SettingsRepository(database.db)).set(ownerPin);
    final users = UserRepository(database.db);
    // The roles as the app has them from its first start (app 1.4.5:
    // `AppStart.load` writes the presets nobody has yet the new way).
    await users.upgradeRoles();
    final owner = await users.createPrimaryOwner(name: 'Tarek');
    final roles = await users.roles();
    Role preset(String key) => roles.firstWhere((r) => r.presetKey == key);
    final manager = await users.createUser(
      name: 'Mona',
      roleId: preset(RolePreset.manager).id!,
      pin: managerPin,
    );
    final cashier = await users.createUser(
      name: 'Sami',
      roleId: preset(RolePreset.cashier).id!,
      pin: cashierPin,
    );
    return PermShop._(database, owner, manager, cashier);
  }

  Future<void> close() => database.close();

  /// Changes a preset role the way the Owner does in the matrix.
  Future<void> setRole(
    String presetKey, {
    Set<Permission> add = const {},
    Set<Permission> remove = const {},
    int? discountMaxBp,
  }) async {
    final users = UserRepository(database.db);
    final role =
        (await users.roles()).firstWhere((r) => r.presetKey == presetKey);
    await users.saveRole(
      role.copyWith(
        permissions: {...role.permissions, ...add}..removeAll(remove),
        discountMaxBp: discountMaxBp,
      ),
    );
  }

  /// The MANAGER_OVERRIDE lines of the audit log, oldest first, decoded.
  Future<List<Map<String, Object?>>> overrides() async => [
        for (final row in await database.db.query(
          'audit_log',
          where: 'action = ?',
          whereArgs: ['MANAGER_OVERRIDE'],
          orderBy: 'id',
        ))
          {
            ...(jsonDecode(row['details']! as String) as Map)
                .cast<String, Object?>(),
            'created_by_user_id': row['created_by_user_id'],
          },
      ];
}

/// Pumps [home] with [userId] signed in (null on a shop with several users
/// is nobody — a test of gates always names one). [database] alone: a shop
/// without users.
Future<ProviderContainer> pumpAs(
  WidgetTester tester,
  AppDatabase database,
  Widget home, {
  int? userId,
  String locale = 'en',
  Size size = const Size(600, 1300),
  double textScale = 1.0,
  bool realTheme = false,
  ReportPlatform? reports,
  Directory? outputDir,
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
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        databaseProvider.overrideWithValue(database),
        appLocaleProvider.overrideWith(() => AppLocaleNotifier(Locale(locale))),
        nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
        secretKeyStoreProvider.overrideWithValue(InMemoryKeyStore()),
        userSessionProvider.overrideWith(() => UserSessionNotifier(session)),
        if (reports != null) reportPlatformProvider.overrideWithValue(reports),
        if (outputDir != null)
          outputDirectoryProvider.overrideWithValue(() async => outputDir),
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

/// Takes the app off the screen: the session's idle timer goes with it (the
/// test binding refuses a test that leaves one running).
Future<void> unpump(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

/// A widget test that takes its app down before it ends, pass or fail.
void permTest(
  String description,
  Future<void> Function(WidgetTester tester) body,
) {
  testWidgets(description, (tester) async {
    try {
      await body(tester);
    } finally {
      await unpump(tester);
    }
  });
}

// ---- "Ask a manager" -------------------------------------------------------

final overrideDialog = find.byKey(const ValueKey('manager-override-dialog'));

/// The text of the dialog's message ("Sami does not have this permission: …").
String overrideMessage(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const ValueKey('manager-override-message')))
    .data!;

/// Picks [approverName] in the dialog (the first one offered when null),
/// types [pin] and taps Allow.
Future<void> approve(
  WidgetTester tester,
  String pin, {
  String? approverName,
}) async {
  expect(overrideDialog, findsOneWidget);
  if (approverName != null) {
    await tester.tap(find.byKey(const ValueKey('manager-override-approver')));
    await animated(tester);
    await tester.tap(find.textContaining('$approverName ·').last);
    await animated(tester);
  }
  await tester.enterText(
    find.byKey(const ValueKey('manager-override-pin')),
    pin,
  );
  await tester.tap(find.byKey(const ValueKey('manager-override-allow')));
  // The PIN check is a slow hash and a database read.
  for (var i = 0; i < 40; i++) {
    await settle(tester, 6);
    if (overrideDialog.evaluate().isEmpty) break;
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('manager-override-pin')),
    );
    if (field.enabled != false && field.decoration?.errorText != null) break;
  }
  await animated(tester);
}

Future<void> cancelOverride(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('manager-override-cancel')));
  await animated(tester);
}
