import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../config/features.dart';
import '../../core/format/region_format.dart';
import '../../core/logging/error_log.dart';
import '../../core/money/money_format.dart';
import '../../core/platform/native_bridge.dart';
import '../../core/platform/screen_awake.dart';
import '../../core/providers.dart';
import '../../core/reports/xlsx_reader.dart';
import '../../core/reports/xlsx_writer.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/repositories/import_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/product_import.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_widgets.dart' show formatDay;
import '../invoice/invoice_output.dart' show outputDirectoryProvider;
import '../invoice/invoice_providers.dart' show nativeBridgeProvider;
import '../invoice/output_messages.dart';
import '../purchases/purchase_providers.dart';
import '../security/pin_dialogs.dart';
import '../stock/location_providers.dart';
import '../stock/stock_providers.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import 'bulk_price_screen.dart' show refreshPrices;
import 'cost_providers.dart';
import 'import_text.dart';
import 'product_groups.dart';
import 'products_providers.dart';

/// Products → "Import products from Excel" (app 2.0.6,
/// docs/inventory-design.md, Q20) — behind `manageProducts`, on the main
/// device. What it does to the prices takes `bulkPriceCost` on top, like
/// every change of many prices at once.
Future<void> openProductImport(BuildContext context) async {
  if (refusedOnClient(context)) return;
  final navigator = Navigator.of(context);
  if (!await authorize(
    context,
    Permission.manageProducts,
    opensAScreen: true,
  )) {
    return;
  }
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => const ProductImportScreen()),
  );
}

final importRepositoryProvider = Provider<ImportRepository>(
  (ref) => ImportRepository(ref.watch(databaseProvider).db),
);

/// The import that can still be taken back.
final lastImportProvider = FutureProvider.autoDispose<ImportRun?>(
  (ref) => ref.watch(importRepositoryProvider).last(),
);

/// What a file is checked against, for the rules on the page.
final _bookProvider = FutureProvider.autoDispose<ImportBook>(
  (ref) => ref.watch(importRepositoryProvider).book(
        language: ref.watch(appLocaleProvider).languageCode,
      ),
);

/// What the signed-in person may fill in: costs only who sees them, opening
/// stock only who may count.
final importScopeProvider =
    FutureProvider.autoDispose<ImportScope>((ref) async {
  final l10n = lookupAppLocalizations(ref.watch(appLocaleProvider));
  final places = await ref.watch(stockRepositoryProvider).locations();
  return ImportScope(
    places: {
      for (final place in places)
        if (place.isActive && !place.isTransit) place.id: placeName(l10n, place),
    },
    costs: ref.watch(allowsProvider(Permission.viewCostProfit)),
    suppliers: featureOn(Feature.purchases),
    stock: ref.watch(allowsProvider(Permission.adjustStock)),
  );
});

/// Everything an import touches is read again.
void refreshAfterImport(ProviderContainer container) {
  refreshPrices(container);
  refreshCosts(container);
  refreshProductGroups(container);
  refreshStockData(container);
  refreshPurchaseData(container);
  container.invalidate(lastImportProvider);
}

/// Reads and checks a file beside the screen.
// (Not a closure of a class: it would take the whole app into the isolate.)
Future<ImportCheck> _checkFile(
  String path, {
  required Map<String, ImportColumn> headers,
  required ImportBook book,
  required RegionFormat format,
  required String language,
}) =>
    Isolate.run(() {
      // (An isolate starts with none of what the app has set.)
      RegionFormats.apply(format, appLanguage: language);
      final file = File(path);
      if (file.lengthSync() > xlsxMaxBytes) {
        throw const XlsxReadException(XlsxProblem.tooLarge);
      }
      return checkImport(
        readXlsx(file.readAsBytesSync()),
        headers: headers,
        book: book,
      );
    });

// ---- The run -------------------------------------------------------------------

/// The import that is running, or how the last one of this start ended.
class ImportState {
  const ImportState({
    this.busy = false,
    this.undoing = false,
    this.count = 0,
    this.total = 0,
    this.finished,
    this.undone,
    this.failed = false,
  });

  final bool busy;
  final bool undoing;

  /// Rows through — or, while [undoing], still left.
  final int count;
  final int total;

  /// The run that came to its end.
  final int? finished;
  final ImportUndoResult? undone;

  /// A step went wrong: what was done stays, and it can go on.
  final bool failed;

  double? get part => total <= 0
      ? null
      : ((undoing ? total - count : count) / total).clamp(0.0, 1.0);
}

/// RUNS AN IMPORT, WHATEVER PAGE IS OPEN: the seller goes on selling while
/// the rows come in, 10 at a time.
class ImportRunner extends Notifier<ImportState> {
  @override
  ImportState build() => const ImportState();

  ImportRepository get _repository => ref.read(importRepositoryProvider);

  /// Imports what [options] takes of [check]. A refusal — this is no main
  /// device any more — is thrown before anything is written.
  Future<void> start(
    ImportCheck check, {
    required ImportOptions options,
    required String fileName,
  }) async {
    if (state.busy) return;
    final total = check.rows.where((row) => options.takes(row.kind)).length;
    state = ImportState(busy: true, total: total);
    final int id;
    try {
      id = await _repository.prepare(
        check,
        options: options,
        fileName: fileName,
      );
    } on Object {
      state = const ImportState();
      rethrow;
    }
    await _import(id, 0, total);
  }

  /// Goes on with an import that stopped half-way.
  Future<void> resume(ImportRun run) async {
    if (state.busy) return;
    await _import(run.id, run.done, run.rows);
  }

  Future<void> _import(int id, int done, int total) => _run(
        ImportState(busy: true, count: done, total: total),
        (say) async {
          await _repository.resume(id, onProgress: say);
          return ImportState(finished: id);
        },
      );

  /// Takes [run] back — or goes on with that.
  Future<void> undo(ImportRun run) async {
    if (state.busy) return;
    await _run(
      ImportState(busy: true, undoing: true, count: run.done, total: run.done),
      (say) async =>
          ImportState(undone: await _repository.undo(run.id, onProgress: say)),
    );
  }

  Future<void> _run(
    ImportState first,
    Future<ImportState> Function(void Function(int count) say) work,
  ) async {
    final container = ref.container;
    state = first;
    unawaited(keepScreenAwake(true));
    try {
      final last = await work((count) {
        if (!ref.mounted) return;
        state = ImportState(
          busy: true,
          undoing: first.undoing,
          count: count,
          total: first.total,
        );
      });
      if (ref.mounted) state = last;
    } on Object catch (error, stack) {
      if (!isDeviceRefusal(error)) {
        reportError(error, stack, context: 'product import');
      }
      if (ref.mounted) state = const ImportState(failed: true);
    } finally {
      unawaited(keepScreenAwake(false));
      if (ref.mounted) refreshAfterImport(container);
    }
  }
}

final importRunnerProvider =
    NotifierProvider<ImportRunner, ImportState>(ImportRunner.new);

// ---- The page ------------------------------------------------------------------

/// PRODUCTS FROM AN EXCEL FILE: the template, the file, what every row of it
/// would do — and only then "Import".
class ProductImportScreen extends ConsumerStatefulWidget {
  const ProductImportScreen({super.key});

  @override
  ConsumerState<ProductImportScreen> createState() =>
      _ProductImportScreenState();
}

class _ProductImportScreenState extends ConsumerState<ProductImportScreen> {
  bool _reading = false;
  bool _saving = false;
  bool _starting = false;
  String? _error;

  ImportCheck? _check;
  String _fileName = '';
  Map<int, String> _places = const {};
  ImportKind _shown = ImportKind.fresh;
  bool _create = true;
  bool _update = true;

  ProviderContainer get _container =>
      ProviderScope.containerOf(context, listen: false);

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _template() async {
    if (_saving) return;
    final container = _container;
    final l10n = AppLocalizations.of(context);
    final language = ref.read(appLocaleProvider).languageCode;
    setState(() => _saving = true);
    try {
      final bytes = importTemplate(
        l10n,
        await container.read(importScopeProvider.future),
        language: language,
        book: await container.read(_bookProvider.future),
      );
      const name = 'souqi-products.xlsx';
      final directory = await container.read(outputDirectoryProvider)();
      final path = p.join(directory.path, name);
      await File(path).writeAsBytes(bytes, flush: true);
      final where = await container.read(nativeBridgeProvider).saveToDownloads(
            filePath: path,
            fileName: name,
            mimeType: XlsxWorkbook.mimeType,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.savedToPhone(where)),
            // (It is filled in on a computer, as a rule.)
            action: SnackBarAction(
              label: l10n.exportShare,
              onPressed: () => unawaited(_shareTemplate(container, path)),
            ),
          ),
        );
    } on OutputException catch (problem) {
      _say(outputFailureMessage(l10n, problem));
    } on Object catch (error, stack) {
      reportError(error, stack, context: 'import template');
      _say(l10n.saveFailedGeneric);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static Future<void> _shareTemplate(
    ProviderContainer container,
    String path,
  ) async {
    try {
      await container.read(nativeBridgeProvider).shareFile(
            filePath: path,
            mimeType: XlsxWorkbook.mimeType,
          );
    } on Object {
      // The file is in Downloads all the same.
    }
  }

  Future<void> _pick() async {
    if (_reading) return;
    final container = _container;
    final l10n = AppLocalizations.of(context);
    final language = ref.read(appLocaleProvider).languageCode;
    setState(() {
      _reading = true;
      _error = null;
    });
    try {
      final file = await container.read(nativeBridgeProvider).pickFile();
      if (file == null || !mounted) return;
      final scope = await container.read(importScopeProvider.future);
      final check = await _checkFile(
        file.path,
        headers: importHeaders(scope),
        // (Read again: the shop may have changed since the page opened.)
        book: await container
            .read(importRepositoryProvider)
            .book(language: language),
        format: RegionFormats.current,
        language: RegionFormats.appLanguage,
      );
      if (!mounted) return;
      setState(() {
        if (check.rows.isEmpty) {
          _error = l10n.impErrEmpty;
          return;
        }
        _check = check;
        _fileName = file.name.trim().isEmpty ? p.basename(file.path) : file.name;
        _places = scope.places;
        _create = _update = true;
        // What needs a look comes first.
        _shown = const [
          ImportKind.error,
          ImportKind.fresh,
          ImportKind.update,
          ImportKind.same,
        ].firstWhere((kind) => check.count(kind) > 0);
      });
    } on OutputException catch (problem) {
      if (mounted) setState(() => _error = outputFailureMessage(l10n, problem));
    } on Object catch (error, stack) {
      final known = importErrorText(l10n, error, locale: language);
      if (known == null) reportError(error, stack, context: 'import file');
      if (mounted) setState(() => _error = known ?? l10n.impErrNot);
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _start() async {
    final check = _check;
    if (check == null || _starting) return;
    final container = _container;
    final l10n = AppLocalizations.of(context);
    final options = ImportOptions(create: _create, update: _update);
    final count = check.rows.where((row) => options.takes(row.kind)).length;
    if (count == 0) return;
    setState(() => _starting = true);
    try {
      final before = await container.read(lastImportProvider.future);
      if (!mounted) return;
      final sure = await showDialog<bool>(
        context: context,
        builder: (_) => ImportSureDialog(count: count, forgets: before != null),
      );
      if (sure != true || !mounted) return;
      if (!await requirePinIfSet(
        context,
        reason: l10n.impPinReason,
        permission: Permission.bulkPriceCost,
      )) {
        return;
      }
      if (!mounted) return;
      final runner = container.read(importRunnerProvider.notifier);
      // (Not waited for by the page: it runs on when this one is left.)
      final running = runSave(
        context,
        () async {
          await runner.start(check, options: options, fileName: _fileName);
          return true;
        },
        what: 'product import',
      );
      setState(() => _check = null);
      unawaited(running);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _undo(ImportRun run) async {
    if (_starting) return;
    final container = _container;
    final l10n = AppLocalizations.of(context);
    setState(() => _starting = true);
    try {
      if (run.status != ImportStatus.undoing) {
        final sure = await showDialog<bool>(
          context: context,
          builder: (_) => const ImportUndoDialog(),
        );
        if (sure != true || !mounted) return;
      }
      if (!await requirePinIfSet(
        context,
        reason: l10n.impPinReason,
        permission: Permission.bulkPriceCost,
      )) {
        return;
      }
      unawaited(container.read(importRunnerProvider.notifier).undo(run));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _resume(ImportRun run) async {
    if (_starting) return;
    final container = _container;
    final l10n = AppLocalizations.of(context);
    setState(() => _starting = true);
    try {
      if (!await requirePinIfSet(
        context,
        reason: l10n.impPinReason,
        permission: Permission.bulkPriceCost,
      )) {
        return;
      }
      unawaited(container.read(importRunnerProvider.notifier).resume(run));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final running = ref.watch(importRunnerProvider);
    final check = running.busy ? null : _check;
    final options = ImportOptions(create: _create, update: _update);
    final count =
        check?.rows.where((row) => options.takes(row.kind)).length ?? 0;
    return PopScope(
      // Back from what the file says is back to the page before it.
      canPop: check == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _check = null);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.impTitle)),
        body: check != null
            ? ImportPreview(
                check: check,
                fileName: _fileName,
                places: _places,
                shown: _shown,
                create: _create,
                update: _update,
                onShown: (kind) => setState(() => _shown = kind),
                onCreate: (on) => setState(() => _create = on),
                onUpdate: (on) => setState(() => _update = on),
              )
            : ListView(
                key: const ValueKey('import-page'),
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  24 + MediaQuery.paddingOf(context).bottom,
                ),
                children: running.busy
                    ? [_Running(running)]
                    : [
                        ..._ended(running),
                        ..._choose(),
                        _last(running),
                      ],
              ),
        bottomNavigationBar: check == null
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: FilledButton(
                    key: const ValueKey('import-start'),
                    onPressed: count == 0 || _starting ? null : _start,
                    child: Text(
                      count == 0 ? l10n.impNothing : l10n.impStart(count),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  /// How an undo of this visit ended, or that something went wrong.
  List<Widget> _ended(ImportState state) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    String n(int value) => formatMinor(value, decimals: 0, locale: locale);
    final undone = state.undone;
    return [
      if (undone != null)
        Card(
          key: const ValueKey('import-undone'),
          child: ListTile(
            leading: const Icon(Icons.undo),
            title: Text(l10n.impUndone),
            subtitle: Text([
              l10n.impUndoneMany(
                n(undone.deleted),
                n(undone.switchedOff),
                n(undone.restored),
              ),
              if (undone.kept > 0) l10n.impUndoKept(undone.kept),
            ].join('\n')),
          ),
        ),
      if (state.failed)
        Padding(
          key: const ValueKey('import-failed'),
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            l10n.impFailedText,
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ),
    ];
  }

  List<Widget> _choose() {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scope = ref.watch(importScopeProvider).value;
    final book = ref.watch(_bookProvider).value;
    final error = _error;
    return [
      Text(l10n.impIntro),
      const SizedBox(height: 12),
      if (scope != null && book != null)
        for (final rule in importRules(
          l10n,
          scope,
          unit: book.unitNames[book.defaultUnitId] ?? '',
          currency: book.baseCurrency,
        ))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('•  '),
                Expanded(
                  child: Text(rule, style: theme.textTheme.bodySmall),
                ),
              ],
            ),
          ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        key: const ValueKey('import-template'),
        onPressed: _saving ? null : _template,
        icon: const Icon(Icons.download),
        label: Text(l10n.impTemplate),
      ),
      const SizedBox(height: 8),
      FilledButton.icon(
        key: const ValueKey('import-pick'),
        onPressed: _reading ? null : _pick,
        icon: _reading
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.upload_file_outlined),
        label: Text(_reading ? l10n.impReading : l10n.impPick),
      ),
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            error,
            key: const ValueKey('import-error'),
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ),
      const SizedBox(height: 20),
    ];
  }

  Widget _last(ImportState state) {
    final run = ref.watch(lastImportProvider).value;
    if (run == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    String n(int value) => formatMinor(value, decimals: 0, locale: locale);
    final facts = [
      if (run.created > 0) l10n.impFactCreated(n(run.created)),
      if (run.updated > 0) l10n.impFactUpdated(n(run.updated)),
      if (run.counted > 0) l10n.impFactCounted(n(run.counted)),
      if (run.failed > 0) l10n.impFactFailed(n(run.failed)),
    ];
    final stopped = switch (run.status) {
      ImportStatus.running => l10n.impStopped(n(run.done), n(run.rows)),
      ImportStatus.undoing => l10n.impUndoStopped,
      _ => null,
    };
    return Card(
      key: const ValueKey('import-last'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              state.finished == run.id ? l10n.impDone : l10n.impLast,
              style: theme.textTheme.titleMedium,
            ),
            Text(
              '${run.fileName} · ${formatDay(run.createdAt, locale)}',
              style: theme.textTheme.bodySmall,
            ),
            if (facts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  facts.join('\n'),
                  key: const ValueKey('import-facts'),
                ),
              ),
            if (stopped != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  stopped,
                  key: const ValueKey('import-stopped'),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            const SizedBox(height: 8),
            if (run.status == ImportStatus.running)
              FilledButton(
                key: const ValueKey('import-resume'),
                onPressed: _starting ? null : () => _resume(run),
                child: Text(l10n.impResume),
              ),
            OutlinedButton(
              key: const ValueKey('import-undo'),
              onPressed: _starting ? null : () => _undo(run),
              child: Text(
                run.status == ImportStatus.undoing
                    ? l10n.impUndoResume
                    : l10n.impUndo,
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Running extends ConsumerWidget {
  const _Running(this.state);

  final ImportState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    String n(int value) => formatMinor(value, decimals: 0, locale: locale);
    return Column(
      key: const ValueKey('import-running'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Text(
          state.undoing
              ? l10n.impUndoing(n(state.count))
              : l10n.impRunning(n(state.count), n(state.total)),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        LinearProgressIndicator(value: state.part),
        const SizedBox(height: 12),
        Text(l10n.impMeanwhile),
      ],
    );
  }
}

/// WHAT THE FILE WOULD DO, row by row.
class ImportPreview extends ConsumerWidget {
  const ImportPreview({
    super.key,
    required this.check,
    required this.fileName,
    required this.places,
    required this.shown,
    required this.create,
    required this.update,
    required this.onShown,
    required this.onCreate,
    required this.onUpdate,
  });

  final ImportCheck check;
  final String fileName;
  final Map<int, String> places;
  final ImportKind shown;
  final bool create;
  final bool update;
  final ValueChanged<ImportKind> onShown;
  final ValueChanged<bool> onCreate;
  final ValueChanged<bool> onUpdate;

  static const int _named = 8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final currencies =
        ref.watch(currencyMapProvider).value ?? const <String, Currency>{};
    final rows = [
      for (final row in check.rows)
        if (row.kind == shown) row,
    ];
    final fresh = check.count(ImportKind.fresh);
    final changed = check.count(ImportKind.update);
    final errors = check.count(ImportKind.error);
    String names(List<String> all) {
      final shown = all.take(_named).map((name) => '\u2068$name\u2069');
      final text = shown.join(isRtl(context) ? '، ' : ', ');
      return all.length <= _named
          ? text
          : l10n.impAndMore(
              text,
              formatMinor(all.length - _named, decimals: 0, locale: locale),
            );
    }

    Widget note(String name, String text, {Color? color}) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text(
            text,
            key: ValueKey(name),
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        );

    final head = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(fileName, style: theme.textTheme.titleSmall),
        ),
        if (errors > 0)
          note(
            'import-errors',
            l10n.impErrorsSkipped(errors),
            color: theme.colorScheme.error,
          ),
        if (check.ignoredColumns.isNotEmpty)
          note('import-ignored', l10n.impIgnored(names(check.ignoredColumns))),
        if (fresh > 0)
          SwitchListTile(
            key: const ValueKey('import-create'),
            title: Text(l10n.impCreate),
            subtitle: create ? null : Text(l10n.impSkipHint),
            value: create,
            onChanged: onCreate,
          ),
        if (changed > 0)
          SwitchListTile(
            key: const ValueKey('import-update'),
            title: Text(l10n.impUpdate),
            subtitle: update ? null : Text(l10n.impSkipHint),
            value: update,
            onChanged: onUpdate,
          ),
        if (check.newGroups.isNotEmpty)
          note('import-groups', l10n.impNewGroups(names(check.newGroups))),
        if (check.newSuppliers.isNotEmpty)
          note(
            'import-suppliers',
            l10n.impNewSuppliers(names(check.newSuppliers)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final (kind, label) in [
                (ImportKind.error, l10n.impCountError),
                (ImportKind.fresh, l10n.impCountNew),
                (ImportKind.update, l10n.impCountUpdate),
                (ImportKind.same, l10n.impCountSame),
              ])
                if (check.count(kind) case final count when count > 0)
                  ChoiceChip(
                    key: ValueKey('import-show-${kind.name}'),
                    label: Text(
                      label(formatMinor(count, decimals: 0, locale: locale)),
                    ),
                    selected: shown == kind,
                    onSelected: (_) => onShown(kind),
                  ),
            ],
          ),
        ),
      ],
    );
    return ListView.builder(
      key: const ValueKey('import-rows'),
      itemCount: rows.length + 1,
      itemBuilder: (context, index) => index == 0
          ? head
          : _RowTile(
              rows[index - 1],
              places: places,
              currencies: currencies,
              locale: locale,
            ),
    );
  }

  static bool isRtl(BuildContext context) =>
      Directionality.of(context) == TextDirection.rtl;
}

class _RowTile extends StatelessWidget {
  const _RowTile(
    this.row, {
    required this.places,
    required this.currencies,
    required this.locale,
  });

  final ImportRow row;
  final Map<int, String> places;
  final Map<String, Currency> currencies;
  final String locale;

  /// What a new product will be, said like a change from nothing.
  List<ImportChange> get _fresh {
    final values = row.values;
    ImportChange? of(ImportField field, Object? value, [int index = 0]) =>
        value == null
            ? null
            : ImportChange(importColumn(field, index), null, value);
    return [
      ?of(ImportField.price, values.priceMinor),
      ?of(ImportField.barcode, values.barcode),
      ?of(ImportField.cost, values.costMinor),
      ?of(ImportField.group, values.group),
      for (final e in values.stock.entries)
        ?of(ImportField.stock, e.value, e.key),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final lines = [
      if (row.switchesOn) l10n.impOnAgain,
      for (final change
          in row.kind == ImportKind.fresh ? _fresh : row.changes)
        importChangeText(
          l10n,
          row,
          change,
          places: places,
          currencies: currencies,
          locale: locale,
        ),
      if (row.stockKept.isNotEmpty) l10n.impStockKept,
    ];
    return ListTile(
      key: ValueKey('import-row-${row.number}'),
      title: Text(row.name.isEmpty ? '–' : row.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final issue in row.issues)
            Text(
              importIssueText(l10n, issue, places: places, locale: locale),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          if (lines.isNotEmpty) Text(lines.join('\n')),
        ],
      ),
      // (Excel's own number: found there without counting.)
      trailing: Text(
        l10n.impRow(formatMinor(row.number, decimals: 0, locale: locale)),
      ),
    );
  }
}

/// "Import 40 products?" — pops true to go ahead.
class ImportSureDialog extends StatelessWidget {
  const ImportSureDialog({
    super.key,
    required this.count,
    required this.forgets,
  });

  final int count;

  /// An earlier import can be taken back until now.
  final bool forgets;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('import-sure-dialog'),
      scrollable: true,
      title: Text(l10n.impStart(count)),
      content: Text(
        [l10n.impSureText, if (forgets) l10n.impSureOld].join('\n\n'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('import-sure'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.impStart(count)),
        ),
      ],
    );
  }
}

/// "Take the whole import back?" — pops true to go ahead.
class ImportUndoDialog extends StatelessWidget {
  const ImportUndoDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('import-undo-dialog'),
      scrollable: true,
      title: Text(l10n.impUndo),
      content: Text(l10n.impUndoText),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('import-undo-sure'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.impUndo),
        ),
      ],
    );
  }
}
