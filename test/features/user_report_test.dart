import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/app.dart';
import 'package:souqi/config/features.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/security/audit_log_screen.dart';
import 'package:souqi/features/stats/stats_screen.dart';
import 'package:souqi/features/stats/stats_user_card.dart';
import 'package:souqi/features/users/permission_labels.dart';
import 'package:souqi/features/users/user_session.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';
import 'package:souqi/l10n/generated/app_localizations_en.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import '../settle.dart';
import 'invoice_test_utils.dart';
import 'stats_test_utils.dart';
import 'turkish_test_kit.dart' show loadAppFonts;

/// WHO DID WHAT, ON THE SCREENS (app 1.3.0):
///
/// - the statistics' "By user" card: sales, returns, discounts, voids and —
///   with shifts — over/short for each user; not there at all in a shop
///   without users, and behind "view statistics" like the rest of the page;
/// - the audit log: every line says who was signed in, the lines of users,
///   roles, manager overrides, shifts and cash read as sentences, and the
///   list can be narrowed to one user;
/// - both on a 360×640 phone at text scale 1.3, in Arabic, English and
///   Turkish, with the app's own fonts: nothing overflows.
void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadAppFonts();
  });

  late AppDatabase database;
  late Database db;
  late SyncRepository sync;
  late AppUser owner;
  late AppUser cashier;
  var invoiceNo = 0;
  var returnNo = 0;

  const phone = Size(360, 640);
  final en = AppLocalizationsEn();

  setUp(() async {
    database = await openTestDb();
    db = database.db;
    sync = SyncRepository(db);
    invoiceNo = 0;
    returnNo = 0;
  });
  tearDown(() async {
    FeatureGate.reset();
    await database.close();
  });

  Future<void> settle(WidgetTester tester, [int rounds = 12]) =>
      settleRounds(tester, rounds);

  Future<T> onDb<T extends Object>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    final result = await tester.runAsync(action);
    if (result == null) throw StateError('runAsync returned no result');
    return result;
  }

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    String locale = 'en',
    Size size = const Size(600, 1500),
    double textScale = 1.0,
    bool realTheme = false,
    UserSession? session,
  }) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = size * 2;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          databaseProvider.overrideWithValue(database),
          appLocaleProvider
              .overrideWith(() => AppLocaleNotifier(Locale(locale))),
          nativeBridgeProvider.overrideWithValue(FakeNativeBridge()),
          secretKeyStoreProvider.overrideWithValue(InMemoryKeyStore()),
          if (session != null)
            userSessionProvider
                .overrideWith(() => UserSessionNotifier(session)),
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
  }

  /// Down a list to its end, a screenful at a time: nothing may overflow on
  /// the way.
  Future<void> scrollThrough(WidgetTester tester, Finder list) async {
    expect(tester.takeException(), isNull);
    for (var i = 0; i < 80; i++) {
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first,
          )
          .position;
      if (position.pixels >= position.maxScrollExtent) return;
      await tester.drag(list, const Offset(0, -220));
      await settle(tester, 3);
      expect(tester.takeException(), isNull);
    }
    fail('the list never ended');
  }

  bool there(String key) =>
      find.byKey(ValueKey(key), skipOffstage: false).evaluate().isNotEmpty;

  String textOf(WidgetTester tester, String key) => tester
      .widget<Text>(find.byKey(ValueKey(key), skipOffstage: false))
      .data!;

  // ---- The shop -----------------------------------------------------------

  Future<void> makeUsers({
    String ownerName = 'Tarek',
    String cashierName = 'Sami',
  }) async {
    final users = UserRepository(db);
    await PinRepository(SettingsRepository(db)).set('1234');
    owner = await users.createPrimaryOwner(name: ownerName);
    final role =
        (await users.roles()).firstWhere((r) => r.presetKey == 'CASHIER');
    cashier = await users.createUser(
      name: cashierName,
      roleId: role.id!,
      pin: '5678',
    );
  }

  Future<int> sale(AppUser? by, {int subtotal = 1000, int discount = 0}) async {
    await sync.setCurrentUser(by?.id);
    return insertInvoice(
      db,
      invoiceNo: ++invoiceNo,
      createdAt: DateTime.now(),
      subtotalMinor: subtotal,
      discountMinor: discount,
    );
  }

  Future<void> voidInvoice(AppUser? by, int id) async {
    await sync.setCurrentUser(by?.id);
    await db.update(
      'invoices',
      {
        'voided_at': DateTime.now().toUtc().millisecondsSinceEpoch,
        'void_reason': 'test',
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> giveBack(AppUser? by, int invoiceId, int refund) async {
    await sync.setCurrentUser(by?.id);
    await db.insert('invoice_returns', {
      'return_no': ++returnNo,
      'invoice_id': invoiceId,
      'invoice_no': invoiceId,
      'created_at': DateTime.now().toUtc().millisecondsSinceEpoch,
      'currency_code': 'SYP',
      'base_currency_code': 'SYP',
      'rate_num': 1,
      'rate_den': 1,
      'refund_minor': refund,
      'refund_base_minor': refund,
      'refund_method': 'CASH',
      'cash_minor': refund,
    });
  }

  /// Today, in a shop with two users: Tarek sells 5,000 and 2,000 less 250,
  /// and voids one of Sami's; Sami sells 1,000 and gives 300 back from
  /// Tarek's sale; one sale is from before there were users.
  Future<void> aDay({int scale = 1}) async {
    await sale(null, subtotal: 700 * scale);
    await makeUsers();
    final big = await sale(owner, subtotal: 5000 * scale);
    await sale(owner, subtotal: 2000 * scale, discount: 250 * scale);
    await sale(cashier, subtotal: 1000 * scale);
    final mistake = await sale(cashier, subtotal: 4000 * scale);
    await giveBack(cashier, big, 300 * scale);
    await voidInvoice(owner, mistake);
    await sync.setCurrentUser(null);
  }

  /// Sami's shift of today: 5,000 in the drawer, one sale of 1,000, counted
  /// 100 short.
  Future<void> aShortShift() async {
    await sync.setCurrentUser(cashier.id);
    final shifts = ShiftRepository(db);
    final shift = await shifts.open(openingMinor: {'SYP': 5000});
    await sale(cashier, subtotal: 1000);
    await shifts.close(
      shift.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 5900)],
    );
    await sync.setCurrentUser(null);
  }

  group('the statistics, per user', () {
    testWidgets('a shop without users: no card, nothing asked but "is there '
        'a user?"', (tester) async {
      await onDb(tester, () async {
        await sale(null);
        return true;
      });
      await pump(tester, const StatsScreen());
      await statsLoaded(tester);
      expect(there('stats-total-value'), isTrue);
      expect(there('stats-users'), isFalse);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(StatsScreen)),
      );
      expect(container.read(userReportProvider).value, isNull);
    });

    testWidgets('users without the licence for them: no card', (tester) async {
      await onDb(tester, () async {
        await aDay();
        return true;
      });
      FeatureGate.applyWithout([Feature.users]);
      await pump(tester, const StatsScreen());
      await statsLoaded(tester);
      expect(there('stats-total-value'), isTrue);
      expect(there('stats-users'), isFalse);
    });

    testWidgets('each user\'s sales, returns, discounts and voids — the line '
        'without a user last', (tester) async {
      await onDb(tester, () async {
        await aDay();
        return true;
      });
      await pump(tester, const StatsScreen());
      await statsLoaded(tester);

      expect(there('stats-users'), isTrue);
      expect(find.text(en.userReportTitle, skipOffstage: false), findsOneWidget);
      final tarek = 'stats-user-${owner.id}';
      final sami = 'stats-user-${cashier.id}';
      expect(there(tarek), isTrue);
      expect(there(sami), isTrue);
      expect(there('stats-user-none'), isTrue);
      expect(find.text('Tarek', skipOffstage: false), findsOneWidget);
      expect(find.text('Sami', skipOffstage: false), findsOneWidget);
      expect(find.text(en.userReportNoUser, skipOffstage: false),
          findsOneWidget);

      // Tarek: 5,000 + 1,750; one discount of 250; voided one of 4,000.
      expect(textOf(tester, '$tarek-sales'), contains('6,750'));
      expect(textOf(tester, '$tarek-count'), en.statsInvoicesCount(2, '2'));
      expect(textOf(tester, '$tarek-discounts'), contains('250'));
      expect(textOf(tester, '$tarek-voids'), contains('4,000'));
      expect(there('$tarek-returns'), isFalse);
      // Sami: the 1,000 that was not voided; gave 300 back.
      expect(textOf(tester, '$sami-sales'), contains('1,000'));
      expect(textOf(tester, '$sami-count'), en.statsInvoicesCount(1, '1'));
      expect(textOf(tester, '$sami-returns'), contains('300'));
      expect(there('$sami-voids'), isFalse);
      expect(there('$sami-discounts'), isFalse);
      // From before the users.
      expect(textOf(tester, 'stats-user-none-sales'), contains('700'));
      // Shifts are not used: nothing about them.
      expect(there('$sami-shifts'), isFalse);

      // The order on the page: Tarek, Sami, nobody.
      double top(String key) => tester
          .getTopLeft(find.byKey(ValueKey(key), skipOffstage: false))
          .dy;
      expect(top(tarek), lessThan(top(sami)));
      expect(top(sami), lessThan(top('stats-user-none')));
      expect(tester.takeException(), isNull);
    });

    testWidgets('with shifts in use: how each user\'s closed shifts came out',
        (tester) async {
      await onDb(tester, () async {
        await aDay();
        await aShortShift();
        return true;
      });
      FeatureGate.switchOn([Feature.shifts]);
      await pump(tester, const StatsScreen());
      await statsLoaded(tester);
      final sami = 'stats-user-${cashier.id}';
      final line = textOf(tester, '$sami-shifts');
      expect(line, contains(en.userReportShifts(1, '1')));
      expect(line, contains('100'));
      expect(line, contains(en.userReportShort('').trim()));
      // Tarek closed no shift: no such line for him.
      expect(there('stats-user-${owner.id}-shifts'), isFalse);
    });

    testWidgets('shifts licensed but switched off: no over/short line',
        (tester) async {
      await onDb(tester, () async {
        await aDay();
        await aShortShift();
        return true;
      });
      await pump(tester, const StatsScreen());
      await statsLoaded(tester);
      expect(there('stats-user-${cashier.id}'), isTrue);
      expect(there('stats-user-${cashier.id}-shifts'), isFalse);
    });

    testWidgets('a period with nothing in it says so', (tester) async {
      await onDb(tester, () async {
        await makeUsers();
        return true;
      });
      await pump(tester, const StatsScreen());
      await statsLoaded(tester);
      expect(there('stats-users'), isTrue);
      expect(there('stats-users-empty'), isTrue);
    });

    testWidgets('behind "view statistics": a cashier sees none of it, the '
        'owner does', (tester) async {
      late UserSession asCashier;
      late UserSession asOwner;
      await onDb(tester, () async {
        await aDay();
        asCashier = await UserSession.load(db, keepUserId: cashier.id);
        return true;
      });
      expect(asCashier.multiUser, isTrue);
      expect(asCashier.allows(Permission.viewStatistics), isFalse);
      await pump(tester, const StatsScreen(), session: asCashier);
      await settle(tester, 30);
      expect(there('stats-total-value'), isFalse);
      expect(there('stats-users'), isFalse);
      final locked = ProviderScope.containerOf(
        tester.element(find.byType(StatsScreen)),
      );
      expect(locked.read(userReportProvider.exists), isFalse,
          reason: 'not even asked for');

      await onDb(tester, () async {
        asOwner = await UserSession.load(db, keepUserId: owner.id);
        return true;
      });
      expect(asOwner.allows(Permission.viewStatistics), isTrue);
      await pump(tester, const StatsScreen(), session: asOwner);
      await statsLoaded(tester);
      expect(there('stats-users'), isTrue);
      expect(there('stats-user-${cashier.id}'), isTrue);
    });
  });

  // ---- The audit log ------------------------------------------------------

  /// Users, a role, a rename, a shift with cash out and a short count, and
  /// a manager's override — each written by whoever did it.
  Future<void> anEventfulDay({
    String ownerName = 'Tarek',
    String cashierName = 'Sami',
    String reason = 'tea',
  }) async {
    final users = UserRepository(db);
    final audit = AuditRepository(db);
    await audit.log(AuditAction.backupCreate);
    await makeUsers(ownerName: ownerName, cashierName: cashierName);

    await sync.setCurrentUser(owner.id);
    await users.saveRole(const Role(
      name: 'Supervisor',
      permissions: {Permission.sell, Permission.discount, Permission.returns},
      discountMaxBp: 1250,
    ));

    await sync.setCurrentUser(cashier.id);
    final shifts = ShiftRepository(db);
    final shift = await shifts.open(openingMinor: {'SYP': 5000, 'USD': 2000});
    await shifts.cashOut(
      shiftId: shift.id,
      amountMinor: 250,
      currencyCode: 'SYP',
      reason: reason,
      approvedByUserId: owner.id,
    );
    await audit.log(
      AuditAction.managerOverride,
      entityType: 'user',
      entityId: cashier.id,
      details: {
        'permission': Permission.voidInvoices.wire,
        'user': cashierName,
        'approved_by': ownerName,
      },
    );
    await shifts.close(
      shift.id,
      counts: const [
        ShiftCount(currencyCode: 'SYP', countedMinor: 4700),
        ShiftCount(currencyCode: 'USD', countedMinor: 2000),
      ],
    );
    await sync.setCurrentUser(null);
  }

  /// The one tile whose title is [title].
  String tileText(WidgetTester tester, String title) {
    final tile = find.ancestor(
      of: find.text(title, skipOffstage: false),
      matching: find.byType(ListTile, skipOffstage: false),
    );
    expect(tile, findsOneWidget, reason: title);
    return tester
        .widgetList<Text>(
          find.descendant(
            of: tile,
            matching: find.byType(Text, skipOffstage: false),
          ),
        )
        .map((t) => t.data ?? '')
        .join('\n');
  }

  group('the audit log says who', () {
    testWidgets('a shop without users: no name, no filter — the log as it '
        'was', (tester) async {
      await onDb(tester, () async {
        await AuditRepository(db).log(
          AuditAction.invoiceVoid,
          details: {'invoice_no': 7},
        );
        return true;
      });
      await pump(tester, const AuditLogScreen());
      expect(find.text(en.auditInvoiceVoid), findsOneWidget);
      expect(there('audit-user-filter'), isFalse);
      expect(find.textContaining(en.auditUserBy('').trim()), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('every line carries its user; users, roles, overrides, '
        'shifts and cash read as sentences', (tester) async {
      await onDb(tester, () async {
        await anEventfulDay();
        return true;
      });
      await pump(tester, const AuditLogScreen());

      // Who.
      final close = tileText(tester, en.auditShiftClose);
      expect(close, contains(en.auditUserBy('Sami')));
      final role = tileText(tester, en.auditRoleChange);
      expect(role, contains(en.auditUserBy('Tarek')));
      // From before the users: when, and nobody.
      final backup = tileText(tester, en.auditBackupCreate);
      expect(backup, isNot(contains(en.auditUserBy('').trim())));

      // The role: new, what it may do, its highest discount.
      expect(role, contains(en.auditUserRoleAdded));
      expect(role, contains(en.auditUserRole('Supervisor')));
      expect(role, contains(permissionLabel(en, Permission.sell)));
      expect(role, contains(permissionLabel(en, Permission.returns)));
      expect(role, contains(en.auditUserDiscountMax('12.50')));

      // The override: what, for whom, by whom.
      final override = tileText(tester, en.auditManagerOverride);
      expect(override, contains(permissionLabel(en, Permission.voidInvoices)));
      expect(override, contains(en.auditUserFor('Sami')));
      expect(override, contains(en.auditUserApprovedBy('Tarek')));

      // The shift: its number, the opening cash in both currencies.
      final open = tileText(tester, en.auditShiftOpen);
      expect(open, contains(en.auditUserShiftNo('1')));
      expect(open, contains('5,000'));
      expect(open, contains('20.00'));
      // Cash out: the amount, the reason, who allowed it.
      final cashOut = tileText(tester, en.auditCashOut);
      expect(cashOut, contains('250'));
      expect(cashOut, contains(en.auditDetailReason('tea')));
      expect(cashOut, contains(en.auditUserApprovedBy('Tarek')));
      // Closing: 50 short in pounds; the dollars matched and are named only
      // as what was counted (app 2.0.4).
      expect(close, contains('−'));
      expect(close, contains('50'));
      expect('20.00'.allMatches(close), hasLength(1));
      expect(close, contains('4,700'));
      expect(close, isNot(contains(en.userReportBalanced)));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a shift counted to the last note says the cash matched',
        (tester) async {
      await onDb(tester, () async {
        await makeUsers();
        await sync.setCurrentUser(cashier.id);
        final shifts = ShiftRepository(db);
        final shift = await shifts.open(openingMinor: {'SYP': 1000});
        await shifts.close(
          shift.id,
          counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 1000)],
        );
        return true;
      });
      await pump(tester, const AuditLogScreen());
      expect(
        tileText(tester, en.auditShiftClose),
        contains(en.userReportBalanced),
      );
    });

    testWidgets('narrowed to one user, and back to everybody', (tester) async {
      await onDb(tester, () async {
        await anEventfulDay();
        return true;
      });
      await pump(tester, const AuditLogScreen());
      expect(there('audit-user-filter'), isTrue);
      expect(there('audit-user-all'), isTrue);
      expect(find.text(en.auditRoleChange), findsOneWidget);
      expect(find.text(en.auditShiftClose), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('audit-user-${cashier.id}')));
      await settle(tester, 20);
      expect(find.text(en.auditShiftClose), findsOneWidget);
      expect(find.text(en.auditCashOut), findsOneWidget);
      expect(find.text(en.auditRoleChange), findsNothing);
      expect(find.text(en.auditBackupCreate), findsNothing);

      await tester.tap(find.byKey(ValueKey('audit-user-${owner.id}')));
      await settle(tester, 20);
      expect(find.text(en.auditRoleChange), findsOneWidget);
      expect(find.text(en.auditShiftClose), findsNothing);

      await tester.tap(find.byKey(const ValueKey('audit-user-all')));
      await settle(tester, 20);
      expect(find.text(en.auditRoleChange), findsOneWidget);
      expect(find.text(en.auditShiftClose), findsOneWidget);
      expect(find.text(en.auditBackupCreate), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  // ---- On a small phone ---------------------------------------------------

  const longOwner = 'عبد الرحمن محمد الأحمد الحسن الطويل';
  const longCashier = 'Abdurrahman Süleymanoğlu Kasiyer Yardımcısı';
  const longReason =
      'دفع أجرة توصيل البضاعة إلى المستودع مع إكرامية السائق والحمّال';

  for (final language in ['ar', 'en', 'tr']) {
    group('360×640 at 1.3, $language', () {
      testWidgets('the statistics with the users\' card, amounts in the '
          'hundreds of millions', (tester) async {
        await onDb(tester, () async {
          await sale(null, subtotal: 700123456);
          await makeUsers(ownerName: longOwner, cashierName: longCashier);
          final big = await sale(owner, subtotal: 987654321);
          await sale(owner, subtotal: 876543210, discount: 123456789);
          await sale(cashier, subtotal: 765432109, discount: 98765432);
          final mistake = await sale(cashier, subtotal: 654321098);
          await giveBack(cashier, big, 345678901);
          await giveBack(owner, big, 234567890);
          await voidInvoice(owner, mistake);
          // Both with a closed shift: one short, one over.
          for (final (user, counted) in [(cashier, 4000), (owner, 987654)]) {
            await sync.setCurrentUser(user.id);
            final shifts = ShiftRepository(db);
            final shift = await shifts.open(openingMinor: {'SYP': 5000});
            await shifts.close(
              shift.id,
              counts: [ShiftCount(currencyCode: 'SYP', countedMinor: counted)],
            );
          }
          await sync.setCurrentUser(null);
          return true;
        });
        FeatureGate.switchOn([Feature.shifts]);
        await pump(
          tester,
          const StatsScreen(),
          locale: language,
          size: phone,
          textScale: 1.3,
          realTheme: true,
        );
        await statsLoaded(tester);
        expect(tester.takeException(), isNull);
        await scrollThrough(
          tester,
          find.byWidgetPredicate(
            (w) => w is ListView && w.scrollDirection == Axis.vertical,
          ),
        );
        // The card was really on the way, with every kind of line.
        expect(there('stats-users'), isTrue);
        for (final user in [owner, cashier]) {
          final key = 'stats-user-${user.id}';
          expect(there('$key-sales'), isTrue, reason: key);
          expect(there('$key-returns'), isTrue, reason: key);
          expect(there('$key-discounts'), isTrue, reason: key);
          expect(there('$key-shifts'), isTrue, reason: key);
        }
        expect(there('stats-user-${owner.id}-voids'), isTrue);
        expect(there('stats-user-none'), isTrue);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the audit log with names, the user filter and every new '
          'kind of line', (tester) async {
        await onDb(tester, () async {
          await anEventfulDay(
            ownerName: longOwner,
            cashierName: longCashier,
            reason: longReason,
          );
          // A rename with a new role, a PIN, off and on again.
          await sync.setCurrentUser(owner.id);
          final users = UserRepository(db);
          final manager = (await users.roles())
              .firstWhere((r) => r.presetKey == 'MANAGER');
          await users.updateUser(
            cashier.id!,
            name: '$longCashier 2',
            roleId: manager.id!,
          );
          await users.setPin(cashier.id!, '4321');
          await users.setActive(cashier.id!, false);
          await users.setActive(cashier.id!, true);
          await sync.setCurrentUser(null);
          return true;
        });
        await pump(
          tester,
          const AuditLogScreen(),
          locale: language,
          size: phone,
          textScale: 1.3,
          realTheme: true,
        );
        expect(tester.takeException(), isNull);
        expect(there('audit-user-filter'), isTrue);
        expect(find.byType(ListTile, skipOffstage: false), findsWidgets);
        await scrollThrough(tester, find.byKey(const ValueKey('audit-list')));

        // One user's lines, on the same small screen (the row of users goes
        // up with the list: back to the top).
        await tester.drag(
          find.byKey(const ValueKey('audit-list')),
          const Offset(0, 100000),
        );
        await settle(tester, 20);
        final chip = find.byKey(ValueKey('audit-user-${owner.id}'));
        await tester.ensureVisible(chip);
        await settle(tester, 3);
        await tester.tap(chip);
        await settle(tester, 20);
        expect(tester.takeException(), isNull);
        await scrollThrough(tester, find.byKey(const ValueKey('audit-list')));
      });
    });
  }
}
