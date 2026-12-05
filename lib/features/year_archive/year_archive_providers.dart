import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/providers.dart';
import '../../data/backup/year_archive_service.dart';
import '../../data/repositories/year_archive_repository.dart';
import '../customers/customers_providers.dart';

final yearArchiveRepositoryProvider = Provider<YearArchiveRepository>(
  (ref) => YearArchiveRepository(ref.watch(databaseProvider).db),
);

/// The app's own folder for an archive's temporary files: the file being
/// written, and the DECRYPTED copy of an archive that is open in the viewer.
/// Emptied on every start ([YearArchiveService.sweep]).
Future<Directory> appArchiveWorkDir() async {
  final base = await getTemporaryDirectory();
  return Directory(p.join(base.path, 'archive-work'));
}

final archiveWorkDirProvider = Provider<Future<Directory> Function()>(
  (ref) => appArchiveWorkDir,
);

final yearArchiveServiceProvider = Provider<YearArchiveService>(
  (ref) => YearArchiveService(
    factory: ref.watch(databaseFactoryProvider),
    workDir: ref.watch(archiveWorkDirProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// The past years that still have invoices, the oldest first.
final archivableYearsProvider =
    FutureProvider.autoDispose<List<ArchivableYear>>(
  (ref) => ref
      .watch(yearArchiveRepositoryProvider)
      .years(now: ref.watch(clockProvider)()),
);

/// Every archive made on this phone's database, the newest first.
final archiveRunsProvider = FutureProvider.autoDispose<List<ArchiveRun>>(
  (ref) => ref.watch(yearArchiveRepositoryProvider).runs(),
);

/// The archive whose invoices are not all removed yet, with how many are
/// left — null when there is none.
final pendingArchiveProvider =
    FutureProvider.autoDispose<({ArchiveRun run, int left})?>((ref) async {
  final repository = ref.watch(yearArchiveRepositoryProvider);
  final run = await repository.pendingRun();
  if (run == null) return null;
  return (run: run, left: await repository.remaining(run));
});

/// After an archive was made or continued.
void refreshYearArchive(ProviderContainer container) {
  container
    ..invalidate(archivableYearsProvider)
    ..invalidate(archiveRunsProvider)
    ..invalidate(pendingArchiveProvider);
}

/// THE REMOVAL OF AN ARCHIVED PERIOD, chunk by chunk — the loop the
/// housekeeping controller runs under its lock.
///
/// [publish] is told how far the whole run has got (also when it is being
/// continued); [alive] says whether anybody is still there to carry on for.
/// The run is marked finished — and logged — only when none of its invoices
/// is left; a failure leaves it pending, to be continued.
Future<({int deleted, int remaining, Object? error})> removeArchivedInvoices(
  YearArchiveRepository repository,
  ArchiveRun run, {
  required void Function(int done, int total) publish,
  required bool Function() alive,
  required DateTime Function() clock,
}) async {
  var deleted = 0;
  var remaining = 0;
  Object? failure;
  try {
    final decimals = await repository.baseDecimals();
    final left = await repository.remaining(run);
    final total = run.invoiceCount > left ? run.invoiceCount : left;
    final before = total - left;
    publish(before, total);
    while (true) {
      final gone = await repository.removeChunk(run, baseDecimals: decimals);
      if (gone == 0) break;
      deleted += gone;
      publish(before + deleted, total);
      // Hand the frame back between chunks: the progress bar moves.
      await Future<void>.delayed(Duration.zero);
      if (!alive()) break;
    }
    remaining = await repository.remaining(run);
    if (remaining == 0) await repository.complete(run, now: clock());
  } on Object catch (error) {
    failure = error;
    // Each chunk was its own transaction: what is left is consistent.
    try {
      remaining = await repository.remaining(run);
    } on Object {
      remaining = -1;
    }
  }
  return (deleted: deleted, remaining: remaining, error: failure);
}
