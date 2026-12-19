import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/features/sync/sync_providers.dart';

/// THE CHIP THAT STAYED ON "CONNECTING…" (found on phones with app 1.4.5,
/// fixed in 1.4.6). While "Who is selling?" covers the app, everything under
/// it stands still (`TickerMode` off), and Riverpod stops listening for it:
/// what the sync said in that time — "connected", "everything is here" — was
/// lost, and the chip showed the last thing it had heard until the sync had
/// something new to say (a sale on the main device).
class _Runtime extends SyncRuntime {
  _Runtime()
      : super(const SyncStatus(
          role: DeviceRole.client,
          phase: SyncPhase.searching,
        ));

  final _out = StreamController<SyncStatus>.broadcast();
  SyncStatus _now = const SyncStatus(
    role: DeviceRole.client,
    phase: SyncPhase.searching,
  );

  void say(SyncPhase phase) {
    _now = _now.copyWith(phase: phase);
    _out.add(_now);
  }

  @override
  SyncStatus get status => _now;

  @override
  Stream<SyncStatus> get changes => _out.stream;

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}
}

class _Chip extends ConsumerWidget {
  const _Chip();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Text(
        '${ref.watch(syncStatusProvider).value?.phase.name}',
        textDirection: TextDirection.ltr,
      );
}

void main() {
  late _Runtime runtime;
  final covered = ValueNotifier(false);

  Future<void> open(WidgetTester tester, {required bool coveredAtStart}) async {
    runtime = _Runtime();
    covered.value = coveredAtStart;
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [syncRuntimeProvider.overrideWith((ref) => runtime)],
        child: ValueListenableBuilder(
          valueListenable: covered,
          child: const _Chip(),
          builder: (context, value, child) =>
              TickerMode(enabled: !value, child: child!),
        ),
      ),
    );
  }

  Future<void> frames(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  testWidgets('connected while the sign-in screen covers the app: once it is '
      'gone the chip says so, without the sync having to speak again',
      (tester) async {
    await open(tester, coveredAtStart: true);
    await frames(tester);
    runtime
      ..say(SyncPhase.connecting)
      ..say(SyncPhase.syncing)
      ..say(SyncPhase.upToDate);
    await frames(tester);
    covered.value = false;
    await frames(tester);
    expect(find.text('upToDate'), findsOneWidget);
  });

  testWidgets('covered later, and many times over', (tester) async {
    await open(tester, coveredAtStart: false);
    await frames(tester);
    for (final phase in [
      SyncPhase.upToDate,
      SyncPhase.offline,
      SyncPhase.upToDate,
    ]) {
      covered.value = true;
      await frames(tester);
      runtime
        ..say(SyncPhase.searching)
        ..say(phase);
      await frames(tester);
      covered.value = false;
      await frames(tester);
      expect(find.text(phase.name), findsOneWidget);
    }
  });

  testWidgets('said in the very moment the chip begins to listen',
      (tester) async {
    await open(tester, coveredAtStart: false);
    runtime.say(SyncPhase.upToDate);
    await frames(tester);
    expect(find.text('upToDate'), findsOneWidget);
  });
}
