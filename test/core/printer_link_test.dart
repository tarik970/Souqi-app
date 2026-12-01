import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/platform/native_bridge.dart';
import 'package:souqi/core/printing/printer_link.dart';

/// A printer that two phones share: what the transport was asked to do,
/// and a queue of answers for the next attempts.
class FakeTransport implements PrinterTransport {
  final calls = <String>[];

  /// Failures for the next attempts, in order; null = the attempt works.
  final failures = <OutputFailure?>[];

  /// When set, the next attempt waits for it (a connection in progress).
  Completer<void>? hold;

  final cancelled = <int>[];
  final jobs = <int>[];

  Future<void> _attempt(String name, int job) async {
    jobs.add(job);
    calls.add(name);
    final gate = hold;
    if (gate != null) {
      hold = null;
      await gate.future;
    }
    final failure = failures.isEmpty ? null : failures.removeAt(0);
    if (failure != null) throw OutputException(failure);
  }

  @override
  Future<void> write(
    String address,
    Uint8List bytes, {
    required int chunkSize,
    required int chunkDelayMs,
    required bool keepConnected,
    required int job,
  }) =>
      _attempt('write(keep: $keepConnected)', job);

  @override
  Future<Uint8List> query(
    String address,
    Uint8List bytes, {
    required int timeoutMs,
    required int job,
  }) async {
    await _attempt('query', job);
    return Uint8List(0);
  }

  @override
  Future<void> disconnect() async => calls.add('disconnect');

  @override
  Future<void> cancel(int job) async {
    cancelled.add(job);
    calls.add('cancel');
  }
}

void main() {
  late FakeTransport transport;
  late Duration clock;
  late List<Duration> sleeps;
  late PrinterLink link;

  /// Sleeping moves the fake clock; a connection attempt costs [attemptCost].
  PrinterLink makeLink({
    Duration window = PrinterLink.defaultRetryWindow,
    Duration attemptCost = Duration.zero,
    Future<void> Function(Duration)? sleep,
  }) =>
      PrinterLink(
        transport,
        retryWindow: window,
        now: () {
          final now = clock;
          clock += attemptCost;
          return now;
        },
        sleep: sleep ??
            (delay) async {
              sleeps.add(delay);
              clock += delay;
            },
      );

  final job = Uint8List.fromList([1, 2, 3]);

  setUp(() {
    transport = FakeTransport();
    clock = Duration.zero;
    sleeps = [];
    link = makeLink();
  });

  group('the connection lifecycle', () {
    test('connect → print → let go: the printer is released after the job',
        () async {
      await link.session('AA:BB', (s) => s.write(job));
      expect(transport.calls, ['write(keep: false)', 'disconnect']);
      expect(link.state.value, PrinterLinkState.idle);
    });

    test('also after a test print or a detection, and after a failure',
        () async {
      await link.session('AA:BB', (s) async {
        await s.query(Uint8List(1));
        await s.query(Uint8List(1));
      });
      expect(transport.calls, ['query', 'query', 'disconnect']);

      transport.calls.clear();
      transport.failures.add(OutputFailure.printerWriteFailed);
      await expectLater(
        link.session('AA:BB', (s) => s.write(job)),
        throwsA(isA<OutputException>().having(
            (e) => e.failure, 'failure', OutputFailure.printerWriteFailed)),
      );
      expect(transport.calls, ['write(keep: false)', 'disconnect'],
          reason: 'a dropped connection is not retried: the receipt may be '
              'half out');
    });

    test('"keep the printer connected" keeps it (one phone only)', () async {
      await link.session(
        'AA:BB',
        keepConnected: true,
        (s) => s.write(job),
      );
      expect(transport.calls, ['write(keep: true)']);
    });

    test('sessions run one at a time', () async {
      final gate = Completer<void>();
      transport.hold = gate;
      final first = link.session('AA:BB', (s) => s.write(job));
      final second = link.session('AA:BB', (s) => s.write(job));
      await Future<void>.delayed(Duration.zero);
      expect(transport.calls, ['write(keep: false)']);
      gate.complete();
      await Future.wait([first, second]);
      expect(transport.calls, [
        'write(keep: false)',
        'disconnect',
        'write(keep: false)',
        'disconnect',
      ]);
    });
  });

  group('a busy printer', () {
    test('is retried with a growing pause, and the job prints', () async {
      transport.failures.addAll([
        OutputFailure.printerUnreachable,
        OutputFailure.printerUnreachable,
        OutputFailure.printerUnreachable,
      ]);
      final states = <PrinterLinkState>[];
      link.state.addListener(() => states.add(link.state.value));

      await link.session('AA:BB', (s) => s.write(job));

      expect(transport.calls, [
        'write(keep: false)',
        'write(keep: false)',
        'write(keep: false)',
        'write(keep: false)',
        'disconnect',
      ]);
      expect(sleeps, const [
        Duration(milliseconds: 500),
        Duration(milliseconds: 1000),
        Duration(milliseconds: 1500),
      ]);
      expect(states, const [
        PrinterLinkState(PrinterLinkPhase.working),
        PrinterLinkState(PrinterLinkPhase.waitingForPrinter, attempt: 1),
        PrinterLinkState(PrinterLinkPhase.waitingForPrinter, attempt: 2),
        PrinterLinkState(PrinterLinkPhase.waitingForPrinter, attempt: 3),
        PrinterLinkState.idle,
      ]);
      // Every attempt is a job of its own (for the cancel).
      expect(transport.jobs.toSet(), hasLength(4));
    });

    test('gives up after about 12 seconds with a clear error', () async {
      link = makeLink(attemptCost: const Duration(seconds: 1));
      transport.failures
          .addAll(List.filled(20, OutputFailure.printerUnreachable));
      await expectLater(
        link.session('AA:BB', (s) => s.write(job)),
        throwsA(isA<OutputException>().having(
            (e) => e.failure, 'failure', OutputFailure.printerUnreachable)),
      );
      final attempts =
          transport.calls.where((c) => c.startsWith('write')).length;
      expect(attempts, greaterThan(2));
      // The fake clock also moves 1 s per look at it: about 12 s of trying.
      expect(clock, lessThan(const Duration(seconds: 16)));
      expect(clock, greaterThan(const Duration(seconds: 8)));
      expect(transport.calls.last, 'disconnect');
      expect(link.state.value, PrinterLinkState.idle);
    });

    test('a window of zero fails at once, without waiting', () async {
      link = makeLink(window: Duration.zero);
      transport.failures.add(OutputFailure.printerUnreachable);
      await expectLater(
        link.session('AA:BB', (s) => s.write(job)),
        throwsA(isA<OutputException>()),
      );
      expect(sleeps, isEmpty);
      expect(transport.calls, ['write(keep: false)', 'disconnect']);
    });

    test('Cancel while waiting: no further attempt, the job is cancelled',
        () async {
      final paused = Completer<void>();
      final wake = Completer<void>();
      link = makeLink(
        sleep: (delay) {
          paused.complete();
          return wake.future;
        },
      );
      transport.failures.addAll([
        OutputFailure.printerUnreachable,
        OutputFailure.printerUnreachable,
      ]);
      final printing = link.session('AA:BB', (s) => s.write(job));
      await paused.future;
      expect(link.state.value.phase, PrinterLinkPhase.waitingForPrinter);

      link.cancel();
      await expectLater(
        printing,
        throwsA(isA<OutputException>().having(
            (e) => e.failure, 'failure', OutputFailure.printCancelled)),
      );
      wake.complete();
      await Future<void>.delayed(Duration.zero);
      expect(
        transport.calls.where((c) => c.startsWith('write')),
        hasLength(1),
        reason: 'nothing is tried after Cancel',
      );
      expect(transport.calls.last, 'disconnect');
      expect(link.state.value, PrinterLinkState.idle);
    });

    test('Cancel while an attempt is still connecting tells the platform not '
        'to print it, and returns at once', () async {
      transport.failures.add(OutputFailure.printerUnreachable);
      final printing = link.session('AA:BB', (s) => s.write(job));
      // The second attempt hangs (connecting to the busy printer).
      transport.hold = Completer<void>();
      final connecting = transport.hold!;
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(transport.calls.where((c) => c.startsWith('write')), hasLength(2));

      link.cancel();
      await expectLater(
        printing,
        throwsA(isA<OutputException>().having(
            (e) => e.failure, 'failure', OutputFailure.printCancelled)),
      );
      expect(transport.cancelled, [transport.jobs.last]);
      // The abandoned attempt finishing later changes nothing.
      connecting.complete();
      await Future<void>.delayed(Duration.zero);
      expect(link.state.value, PrinterLinkState.idle);
    });

    test('the next session after a Cancel starts afresh', () async {
      link.cancel(); // nothing running: ignored
      await link.session('AA:BB', (s) => s.write(job));
      expect(transport.calls, ['write(keep: false)', 'disconnect']);
    });
  });
}
