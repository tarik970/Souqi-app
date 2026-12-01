/// THE CONNECTION LIFECYCLE of the Bluetooth printer: connect → print →
/// let go.
///
/// A classic Bluetooth (RFCOMM) printer accepts ONE connection at a time.
/// Up to 1.0.1 the app kept its socket open between jobs, so in a shop with
/// two phones the second could not print until the first app was closed.
/// Now every job — an invoice, a test print, the language detection — runs
/// in a [PrinterLink.session] that releases the printer as soon as it is
/// done, unless the shop turned on "keep the printer connected" (one phone
/// only: it saves the second or so a connection costs).
///
/// A printer that cannot be reached is usually BUSY — the other phone is
/// printing on it — so a failed connection is retried with a growing pause
/// for up to [PrinterLink.defaultRetryWindow]; while it waits, [state] says
/// so (the app shows "The printer is busy with another device — retrying…"
/// with Cancel) and [PrinterLink.cancel] stops it.
///
/// No widgets, no plugin: it runs over a [PrinterTransport], so the lifecycle
/// is unit-tested with a fake one (test/core/printer_link_test.dart).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../platform/native_bridge.dart';

/// What a session needs from the platform. [job] identifies one attempt,
/// so an attempt still connecting when the seller cancels can be told not
/// to print after all.
abstract class PrinterTransport {
  /// Connects (or reuses an open connection) and writes [bytes]. With
  /// [keepConnected] false the platform closes the connection right after
  /// the job, once the bytes have had time to leave the phone.
  Future<void> write(
    String address,
    Uint8List bytes, {
    required int chunkSize,
    required int chunkDelayMs,
    required bool keepConnected,
    required int job,
  });

  /// Asks a status question; the connection stays open for the next one.
  Future<Uint8List> query(
    String address,
    Uint8List bytes, {
    required int timeoutMs,
    required int job,
  });

  /// Closes the connection, if any — the socket fully closed.
  Future<void> disconnect();

  /// [job] must not start printing if it has not yet.
  Future<void> cancel(int job);
}

/// The real transport: the Android side ([NativeBridge]).
class NativePrinterTransport implements PrinterTransport {
  NativePrinterTransport(this._bridge);

  /// Read at each call: tests replace the bridge.
  final NativeBridge Function() _bridge;

  @override
  Future<void> write(
    String address,
    Uint8List bytes, {
    required int chunkSize,
    required int chunkDelayMs,
    required bool keepConnected,
    required int job,
  }) =>
      _bridge().printBytes(
        address,
        bytes,
        chunkSize: chunkSize,
        chunkDelayMs: chunkDelayMs,
        keepConnected: keepConnected,
        job: job,
      );

  @override
  Future<Uint8List> query(
    String address,
    Uint8List bytes, {
    required int timeoutMs,
    required int job,
  }) =>
      _bridge().queryPrinter(address, bytes, timeoutMs: timeoutMs, job: job);

  @override
  Future<void> disconnect() => _bridge().disconnectPrinter();

  @override
  Future<void> cancel(int job) => _bridge().cancelPrinterJob(job);
}

enum PrinterLinkPhase {
  /// No job.
  idle,

  /// A job is connecting or printing.
  working,

  /// The printer could not be reached (most likely another phone is
  /// printing on it); the job is waiting to try again.
  waitingForPrinter,
}

@immutable
class PrinterLinkState {
  const PrinterLinkState(this.phase, {this.attempt = 0});

  static const idle = PrinterLinkState(PrinterLinkPhase.idle);

  final PrinterLinkPhase phase;

  /// How many attempts failed so far (waitingForPrinter only).
  final int attempt;

  @override
  bool operator ==(Object other) =>
      other is PrinterLinkState &&
      other.phase == phase &&
      other.attempt == attempt;

  @override
  int get hashCode => Object.hash(phase, attempt);

  @override
  String toString() => 'PrinterLinkState(${phase.name}, $attempt)';
}

/// What one session can do with the printer it is connected to.
class PrinterSession {
  PrinterSession._(this._link, this.address, this.keepConnected);

  final PrinterLink _link;
  final String address;
  final bool keepConnected;

  Future<void> write(
    Uint8List bytes, {
    int chunkSize = defaultPrintChunkSize,
    int chunkDelayMs = defaultPrintChunkDelayMs,
  }) =>
      _link._withRetry(
        (job) => _link._transport.write(
          address,
          bytes,
          chunkSize: chunkSize,
          chunkDelayMs: chunkDelayMs,
          keepConnected: keepConnected,
          job: job,
        ),
      );

  Future<Uint8List> query(Uint8List bytes, {int timeoutMs = 400}) =>
      _link._withRetry(
        (job) => _link._transport.query(
          address,
          bytes,
          timeoutMs: timeoutMs,
          job: job,
        ),
      );
}

class PrinterLink {
  PrinterLink(
    this._transport, {
    this.retryWindow = defaultRetryWindow,
    Duration Function()? now,
    Future<void> Function(Duration delay)? sleep,
  })  : _now = now ?? _stopwatch().call,
        _sleep = sleep ?? _delay;

  /// How long a busy or unreachable printer is retried before giving up.
  static const Duration defaultRetryWindow = Duration(seconds: 12);

  /// The pause before each new attempt: short at first (the other phone's
  /// receipt is often done in a second), then every two seconds.
  static const List<Duration> backoff = [
    Duration(milliseconds: 500),
    Duration(milliseconds: 1000),
    Duration(milliseconds: 1500),
    Duration(milliseconds: 2000),
  ];

  static Duration Function() _stopwatch() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  static Future<void> _delay(Duration delay) => Future<void>.delayed(delay);

  final PrinterTransport _transport;
  final Duration retryWindow;
  final Duration Function() _now;
  final Future<void> Function(Duration delay) _sleep;

  /// What the printer connection is doing right now, for the UI.
  final ValueNotifier<PrinterLinkState> state =
      ValueNotifier(PrinterLinkState.idle);

  int _nextJob = 1;
  int? _currentJob;
  Completer<void>? _cancelled;

  /// The session running now (null while idle — a finished future is never
  /// kept to chain on, see `ErrorLog._queue`).
  Future<void>? _tail;

  /// Runs [body] with the printer at [address], one session at a time.
  /// Afterwards the printer is released — the connection closed — unless
  /// [keepConnected]. Throws [OutputException] (printerUnreachable after
  /// the retries, printCancelled when the seller cancelled).
  Future<T> session<T>(
    String address,
    Future<T> Function(PrinterSession session) body, {
    bool keepConnected = false,
  }) async {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    try {
      if (previous != null) await previous;
      _cancelled = Completer<void>();
      _set(const PrinterLinkState(PrinterLinkPhase.working));
      try {
        return await body(PrinterSession._(this, address, keepConnected));
      } finally {
        if (!keepConnected) {
          // Not awaited: the platform closes the socket once the last bytes
          // are out, and the seller need not wait for that.
          unawaited(_transport.disconnect().catchError((Object _) {}));
        }
      }
    } finally {
      _cancelled = null;
      _currentJob = null;
      _set(PrinterLinkState.idle);
      done.complete();
      if (identical(_tail, done.future)) _tail = null;
    }
  }

  /// Stops the job waiting for a busy printer: no further attempt is made,
  /// an attempt still connecting does not print, and the session throws
  /// [OutputFailure.printCancelled].
  void cancel() {
    final cancelled = _cancelled;
    if (cancelled == null || cancelled.isCompleted) return;
    cancelled.complete();
    final job = _currentJob;
    if (job != null) {
      unawaited(_transport.cancel(job).catchError((Object _) {}));
    }
  }

  bool get _isCancelled => _cancelled?.isCompleted ?? false;

  void _set(PrinterLinkState next) {
    if (state.value != next) state.value = next;
  }

  /// [attempt] until it works, the printer cannot be reached for
  /// [retryWindow], or the seller cancels. Only "cannot be reached" is
  /// retried: nothing was printed then. A connection that DROPPED while
  /// printing is not — the receipt may be half out.
  Future<R> _withRetry<R>(Future<R> Function(int job) attempt) async {
    final started = _now();
    var failures = 0;
    while (true) {
      if (_isCancelled) {
        throw const OutputException(OutputFailure.printCancelled);
      }
      final job = _nextJob++;
      _currentJob = job;
      try {
        return await _orCancelled(attempt(job));
      } on OutputException catch (e) {
        if (e.failure != OutputFailure.printerUnreachable) rethrow;
        final pause = backoff[failures < backoff.length ? failures : backoff.length - 1];
        failures++;
        if (_now() - started + pause > retryWindow) rethrow;
        _set(PrinterLinkState(
          PrinterLinkPhase.waitingForPrinter,
          attempt: failures,
        ));
        await _orCancelled(_sleep(pause));
      } finally {
        if (_currentJob == job) _currentJob = null;
      }
    }
  }

  /// [work], unless the seller cancels first: then [work] is left to finish
  /// on its own (its outcome ignored) and printCancelled is thrown.
  Future<R> _orCancelled<R>(Future<R> work) {
    final cancelled = _cancelled;
    if (cancelled == null) return work;
    if (cancelled.isCompleted) {
      work.ignore();
      throw const OutputException(OutputFailure.printCancelled);
    }
    final result = Completer<R>();
    work.then(
      (value) {
        if (!result.isCompleted) result.complete(value);
      },
      onError: (Object error, StackTrace stack) {
        if (!result.isCompleted) result.completeError(error, stack);
      },
    );
    cancelled.future.then((_) {
      if (!result.isCompleted) {
        result.completeError(
          const OutputException(OutputFailure.printCancelled),
        );
      }
    });
    return result.future;
  }

  void dispose() {
    cancel();
    state.dispose();
  }
}
