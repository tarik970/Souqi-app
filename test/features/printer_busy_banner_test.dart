import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/core/platform/native_bridge.dart';
import 'package:souqi/core/printing/printer_link.dart';
import 'package:souqi/features/invoice/invoice_providers.dart';
import 'package:souqi/features/invoice/printer_busy_banner.dart';
import 'package:souqi/l10n/generated/app_localizations.dart';

/// A printer another phone is printing on: it cannot be reached.
class _BusyPrinter implements PrinterTransport {
  int attempts = 0;
  final cancelled = <int>[];

  @override
  Future<void> write(
    String address,
    Uint8List bytes, {
    required int chunkSize,
    required int chunkDelayMs,
    required bool keepConnected,
    required int job,
  }) async {
    attempts++;
    throw const OutputException(OutputFailure.printerUnreachable);
  }

  @override
  Future<Uint8List> query(
    String address,
    Uint8List bytes, {
    required int timeoutMs,
    required int job,
  }) async =>
      throw const OutputException(OutputFailure.printerUnreachable);

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> cancel(int job) async => cancelled.add(job);
}

void main() {
  testWidgets('while a print waits for a busy printer the bar says so, and '
      'Cancel stops it', (tester) async {
    final printer = _BusyPrinter();
    final wake = Completer<void>();
    final link = PrinterLink(printer, sleep: (_) => wake.future);
    addTearDown(link.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [printerLinkProvider.overrideWithValue(link)],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => PrinterBusyBanner(child: child!),
          home: const Scaffold(body: Text('Sale')),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('printer-busy-banner')), findsNothing);

    Object? outcome;
    final printing = link
        .session('AA:BB', (s) => s.write(Uint8List(4)))
        .then<Object?>((_) => 'printed', onError: (Object e) => e);
    unawaited(printing.then((value) => outcome = value));
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey('printer-busy-banner')), findsOneWidget);
    expect(
      find.text('The printer is busy with another device — retrying…'),
      findsOneWidget,
    );
    expect(find.text('Sale'), findsOneWidget, reason: 'the screen stays');

    await tester.tap(find.byKey(const ValueKey('printer-busy-cancel')));
    await tester.pump();
    await tester.pump();

    expect(
      outcome,
      isA<OutputException>().having(
          (e) => e.failure, 'failure', OutputFailure.printCancelled),
    );
    expect(printer.attempts, 1);
    expect(find.byKey(const ValueKey('printer-busy-banner')), findsNothing);
  });
}
