import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/core/logging/error_log.dart';
import 'package:souqi/core/widgets/hub_only_notice.dart';
import 'package:souqi/core/widgets/save_guard.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/permission.dart';
import 'package:souqi/features/users/authorize.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

/// What the database's own guard looks like to a screen: sqflite's
/// exception, with the trigger's text in it. (That a REAL one is recognised
/// is in `test/data/client_mode_test.dart`.)
class _GuardError implements Exception {
  @override
  String toString() =>
      'DatabaseException(souqi:hub_only (code 1811 SQLITE_CONSTRAINT_TRIGGER)) '
      "sql 'INSERT INTO products (name) VALUES (?)' args [Salt]";
}

const _client = DeviceIdentity(
  deviceId: 'test-device',
  deviceNo: 1,
  role: DeviceRole.client,
);

/// A CLIENT'S "NO" ON SCREEN (app 1.4a): whatever a client is asked to change
/// that only the Hub changes ends in one plain sentence — never in "could not
/// be saved", never in the error log.
void main() {
  late Directory logDir;

  setUp(() {
    logDir = Directory.systemTemp.createTempSync('souqi-client-widget-');
    ErrorLog.instance.init(directory: logDir, appVersion: 'test');
  });

  tearDown(() {
    DeviceGate.reset();
    DeviceRefusalNotice.listen(null);
    try {
      logDir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  });

  final en = lookupAppLocalizations(const Locale('en'));

  /// The app's frame: the messenger of `MaterialApp`, and — as in `app.dart`
  /// — the last net below it. Returns a context of the screen.
  Future<BuildContext> pumpApp(WidgetTester tester, {bool host = true}) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) =>
              host ? DeviceRefusalHost(child: child!) : child!,
          home: const Scaffold(body: SizedBox.expand()),
        ),
      ),
    );
    return tester.element(find.byType(Scaffold));
  }

  /// What the error log holds ('' = nothing was written).
  Future<String> logged(WidgetTester tester) async {
    await tester.runAsync(ErrorLog.instance.flush);
    final file = ErrorLog.instance.currentFile!;
    return file.existsSync() ? file.readAsStringSync() : '';
  }

  group('runSave', () {
    final refusals = <String, (Object, String)>{
      'the typed refusal': (const HubOnlyException(), en.hubOnlyMessage),
      'a refusal with a reason': (
        const HubOnlyException(HubOnlyReason.credit),
        en.hubOnlyCredit,
      ),
      'the database guard': (_GuardError(), en.hubOnlyMessage),
      'a paired device asked to restore': (
        const PairedDeviceException(PairedRefusal.restore),
        en.pairedNoRestore,
      ),
    };
    for (final MapEntry(key: name, value: (error, text)) in refusals.entries) {
      for (final host in const [true, false]) {
        testWidgets(
            '$name is said in plain words, returns null and is not logged '
            '(${host ? 'in the app' : 'on a bare screen'})', (tester) async {
          final context = await pumpApp(tester, host: host);

          final result = await tester.runAsync(
            () => runSave<int>(
              context,
              () async => throw error,
              what: 'test save',
            ),
          );
          await tester.pumpAndSettle();

          expect(result, isNull);
          expect(find.text(text), findsOneWidget);
          expect(find.text(en.saveFailedGeneric), findsNothing);
          expect(await logged(tester), isEmpty);
        });
      }
    }

    testWidgets('anything else is still "could not be saved" and is logged',
        (tester) async {
      final context = await pumpApp(tester);

      final result = await tester.runAsync(
        () => runSave<int>(
          context,
          () async => throw StateError('disk full'),
          what: 'test save',
        ),
      );
      await tester.pumpAndSettle();

      expect(result, isNull);
      expect(find.text(en.saveFailedGeneric), findsOneWidget);
      expect(find.text(en.hubOnlyMessage), findsNothing);
      final log = await logged(tester);
      expect(log, contains('disk full'));
      expect(log, contains('test save'));
    });

    testWidgets('a save that works returns its result and says nothing',
        (tester) async {
      final context = await pumpApp(tester);
      final result = await tester.runAsync(
        () => runSave<int>(context, () async => 7, what: 'test save'),
      );
      await tester.pumpAndSettle();
      expect(result, 7);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('the last net (reportError and the screens without a handler)', () {
    testWidgets('a refusal a screen only reported is said, not logged',
        (tester) async {
      await pumpApp(tester);

      reportError(
        const HubOnlyException(HubOnlyReason.cardStock),
        StackTrace.current,
        context: 'some screen',
      );
      await tester.pumpAndSettle();

      expect(find.text(en.hubOnlyCardStock), findsOneWidget);
      expect(await logged(tester), isEmpty);
    });

    testWidgets('the screen\'s own "could not be saved" is replaced by it',
        (tester) async {
      final context = await pumpApp(tester);

      // What a screen with a catch-all of its own does.
      reportError(_GuardError(), StackTrace.current, context: 'some screen');
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(en.saveFailedGeneric)));
      await tester.pumpAndSettle();

      expect(find.text(en.hubOnlyMessage), findsOneWidget);
      expect(find.text(en.saveFailedGeneric), findsNothing);
      expect(await logged(tester), isEmpty);
    });

    testWidgets('of two in one go the one with a reason is said',
        (tester) async {
      await pumpApp(tester);

      reportError(
        const HubOnlyException(HubOnlyReason.otherDevice),
        null,
        context: 'a',
      );
      reportError(_GuardError(), null, context: 'b');
      await tester.pumpAndSettle();

      expect(find.text(en.hubOnlyOtherDevice), findsOneWidget);
      expect(find.text(en.hubOnlyMessage), findsNothing);
    });

    testWidgets('an error that is no refusal is logged and not said',
        (tester) async {
      await pumpApp(tester);

      await tester.runAsync(() async {
        reportError(StateError('printer gone'), null, context: 'some screen');
      });
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
      expect(await logged(tester), contains('printer gone'));
    });

    testWidgets('with no screen to say it on (the background engine) a '
        'refusal is written to the log like any error', (tester) async {
      expect(DeviceRefusalNotice.listener, isNull);

      await tester.runAsync(() async {
        reportError(_GuardError(), null, context: 'daily job');
      });

      final log = await logged(tester);
      expect(log, contains('souqi:hub_only'));
      // …without the values of the statement.
      expect(log, isNot(contains('Salt')));
    });

    testWidgets('the net is taken down with the app', (tester) async {
      await pumpApp(tester);
      expect(DeviceRefusalNotice.listener, isNotNull);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(DeviceRefusalNotice.listener, isNull);
    });
  });

  group('in front of an action', () {
    testWidgets('refusedOnClient: nothing on a standalone device or the Hub, '
        'the sentence on a client', (tester) async {
      final context = await pumpApp(tester);

      expect(refusedOnClient(context), isFalse);
      DeviceGate.apply(
        const DeviceIdentity(deviceId: 'hub', role: DeviceRole.hub),
      );
      expect(refusedOnClient(context), isFalse);
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);

      DeviceGate.apply(_client);
      expect(refusedOnClient(context, HubOnlyReason.deleteInvoices), isTrue);
      await tester.pumpAndSettle();
      expect(find.text(en.hubOnlyDeleteInvoices), findsOneWidget);
    });

    testWidgets('authorize: a client is told and refused for what only the '
        'Hub changes — a screen it may look at still opens, selling is '
        'untouched', (tester) async {
      final context = await pumpApp(tester);

      // A shop without users on a standalone device: nothing is asked.
      for (final permission in Permission.values) {
        expect(await authorize(context, permission), isTrue,
            reason: 'standalone: $permission');
      }
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);

      DeviceGate.apply(_client);
      // What rewrites the whole shop stays the main device's (1.4.1).
      expect(await authorize(context, Permission.manageUsers), isFalse);
      await tester.pumpAndSettle();
      expect(find.text(en.hubOnlyMessage), findsOneWidget);

      expect(await authorize(context, Permission.bulkPriceCost), isFalse);
      await tester.pumpAndSettle();
      expect(find.text(en.hubOnlyMessage), findsOneWidget);

      expect(await authorize(context, Permission.deleteInvoices), isFalse);
      await tester.pumpAndSettle();
      expect(find.text(en.hubOnlyDeleteInvoices), findsOneWidget);
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      await tester.pumpAndSettle();

      // What 1.4.0 kept from a client and 1.4.1 gives back: its work goes
      // up to the main device.
      for (final permission in const [
        Permission.sellOnCredit,
        Permission.debtPayments,
        Permission.debtAdjust,
        Permission.manageProducts,
        Permission.manageCustomers,
        Permission.expenses,
        Permission.shifts,
        Permission.cashInOut,
        Permission.manageShifts,
      ]) {
        expect(await authorize(context, permission), isTrue,
            reason: 'client, since 1.4.1: $permission');
      }
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);

      // The PIN gate in front of the debts, the expenses, the users.
      expect(
        await authorize(context, Permission.debtPayments, opensAScreen: true),
        isTrue,
      );
      expect(
        await authorize(context, Permission.manageUsers, opensAScreen: true),
        isTrue,
      );
      // What a client does itself.
      for (final permission in const [
        Permission.voidInvoices,
        Permission.returns,
        Permission.discount,
        Permission.sell,
        Permission.changePrice,
        Permission.viewStatistics,
        Permission.viewArchive,
        Permission.backupRestore,
        Permission.settings,
      ]) {
        expect(await authorize(context, permission), isTrue,
            reason: 'client: $permission');
      }
    });
  });

  test('every refusal has its own sentence in the three languages, and '
      'names the main device', () {
    final refusals = <Object>[
      for (final reason in HubOnlyReason.values) HubOnlyException(reason),
      for (final what in PairedRefusal.values) PairedDeviceException(what),
    ];
    for (final (code, hub) in const [
      ('en', 'main device'),
      ('ar', 'الجهاز الرئيسي'),
      ('tr', 'ana cihaz'),
    ]) {
      final l10n = lookupAppLocalizations(Locale(code));
      final texts = [for (final r in refusals) deviceRefusalText(l10n, r)];
      expect(texts.toSet(), hasLength(refusals.length), reason: code);
      for (final reason in HubOnlyReason.values) {
        // (1.4.2) The one refusal that is not the main device's doing:
        // another counter holds the entry.
        if (reason == HubOnlyReason.beingCorrected) continue;
        expect(
          deviceRefusalText(l10n, HubOnlyException(reason)).toLowerCase(),
          contains(hub),
          reason: '$code: ${reason.name}',
        );
      }
      // The database's guard has no reason of its own.
      expect(deviceRefusalText(l10n, _GuardError()), l10n.hubOnlyMessage);
    }
  });
}
