import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../config/device_gate.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/format/region_format.dart';
import '../../core/l10n/languages.dart';
import '../../core/platform/native_bridge.dart';
import '../../core/providers.dart';
import '../../core/reports/xlsx_writer.dart';
import '../../core/utils/shop_clock.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/sideways.dart';
import '../../data/repositories/stock_reports.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart' show clockProvider;
import '../debts/debt_providers.dart' show baseMoneyProvider;
import '../invoice/invoice_output.dart';
import '../invoice/invoice_providers.dart' show nativeBridgeProvider;
import '../invoice/output_messages.dart';
import '../sync/sync_providers.dart';
import '../sync/sync_text.dart';

/// WHAT THE REPORTS OF STOCK AND PURCHASES SHARE (app 2.0.6,
/// docs/inventory-design.md §19.1): the page with its "as of" line on a
/// counter, and the Excel file.

final stockReportsProvider = Provider<StockReports>(
  (ref) => StockReports(ref.watch(databaseProvider).db),
);

/// A table on its way to Excel: what is on the screen, all of it.
class ReportTable {
  const ReportTable({
    required this.title,
    required this.fileName,
    required this.columns,
    required this.rows,
    this.about = '',
  });

  final String title;

  /// "slow-movers": the day and ".xlsx" are added.
  final String fileName;

  /// The period, the day, the product.
  final String about;
  final List<String> columns;
  final List<List<XlsxCell?>> rows;
}

/// [table] as a workbook: the title, what it is about, when it was made,
/// then the columns.
Uint8List reportWorkbook(
  ReportTable table, {
  required String shopName,
  required String language,
  required int decimals,
  required String symbol,
  required String dateFormat,
  required DateTime madeAt,
}) {
  // (A sheet's name has at most 31 characters, none of these.)
  final name = table.title.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
  return XlsxWorkbook(
    moneyDecimals: decimals,
    moneySymbol: symbol,
    dateFormat: dateFormat,
    sheets: [
      XlsxSheet(
        name: name.length > 31 ? name.substring(0, 31) : name,
        rightToLeft: isRtlLanguage(language),
        frozenRows: 4,
        rows: [
          [
            XlsxText(
              shopName.trim().isEmpty
                  ? table.title
                  : '${shopName.trim()} — ${table.title}',
              style: XlsxStyle.title,
            ),
          ],
          [
            XlsxDate(madeAt.toLocal(), withTime: true),
            if (table.about.isNotEmpty) XlsxText(table.about),
          ],
          const [],
          [
            for (final column in table.columns)
              XlsxText(column, style: XlsxStyle.header),
          ],
          ...table.rows,
        ],
      ),
    ],
  ).encode();
}

/// The Excel files of the reports: licensed like every paper, packed beside
/// the screen.
class ReportExporter {
  ReportExporter(this._ref);

  final Ref _ref;

  Future<void> share(ReportTable table) async {
    await ensureLicensedOutput(_ref);
    final money = _ref.read(baseMoneyProvider);
    final language = _ref.read(appLocaleProvider).languageCode;
    final shopName = await _ref
        .read(settingsRepositoryProvider)
        .getString(SettingsKeys.shopName);
    final now = ShopClock.now();
    final bytes = await _packed(
      table,
      shopName: shopName,
      language: language,
      decimals: money.decimals,
      symbol: money.symbol.isEmpty ? money.code : money.symbol,
      dateFormat: spreadsheetDateFormat(language),
      madeAt: now,
    );
    final directory = await _ref.read(outputDirectoryProvider)();
    String two(int n) => '$n'.padLeft(2, '0');
    final day = now.toLocal();
    final path = p.join(
      directory.path,
      '${table.fileName}-${day.year}-${two(day.month)}-${two(day.day)}.xlsx',
    );
    await File(path).writeAsBytes(bytes, flush: true);
    await _ref.read(nativeBridgeProvider).shareFile(
          filePath: path,
          mimeType: XlsxWorkbook.mimeType,
          text: '$shopName ${table.title}'.trim(),
        );
  }
}

// (Not a closure of the class: it would take the whole app into the isolate.)
Future<Uint8List> _packed(
  ReportTable table, {
  required String shopName,
  required String language,
  required int decimals,
  required String symbol,
  required String dateFormat,
  required DateTime madeAt,
}) =>
    Isolate.run(
      () => reportWorkbook(
        table,
        shopName: shopName,
        language: language,
        decimals: decimals,
        symbol: symbol,
        dateFormat: dateFormat,
        madeAt: madeAt,
      ),
    );

final reportExporterProvider =
    Provider<ReportExporter>((ref) => ReportExporter(ref));

/// "Export to Excel" on top of a report; null [table] = nothing to export.
class ReportExportButton extends ConsumerStatefulWidget {
  const ReportExportButton({super.key, required this.table});

  final ReportTable Function()? table;

  @override
  ConsumerState<ReportExportButton> createState() => _ReportExportButtonState();
}

class _ReportExportButtonState extends ConsumerState<ReportExportButton> {
  bool _busy = false;

  Future<void> _export() async {
    final table = widget.table;
    if (_busy || table == null) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    setState(() => _busy = true);
    say(l10n.actExportWorking);
    try {
      await ref.read(reportExporterProvider).share(table());
      messenger.hideCurrentSnackBar();
    } on OutputException catch (problem) {
      say(outputFailureMessage(l10n, problem));
    } on Object {
      say(l10n.actExportFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
        key: const ValueKey('report-export'),
        tooltip: AppLocalizations.of(context).actExportExcel,
        icon: const Icon(Icons.ios_share),
        onPressed: _busy || widget.table == null ? null : _export,
      );
}

/// ONE REPORT: what is chosen on top, then its lines. On a counter it says
/// as of when.
class ReportPage<T> extends ConsumerWidget {
  const ReportPage({
    super.key,
    required this.title,
    required this.value,
    required this.isEmpty,
    required this.lines,
    this.table,
    this.controls = const [],
    this.head,
    this.empty,
    this.hint,
  });

  final String title;
  final AsyncValue<T> value;
  final bool Function(T data) isEmpty;

  /// How many lines [data] has, and the one at a place.
  final (int, Widget Function(int index)) Function(T data) lines;
  final ReportTable Function(T data)? table;

  /// Rows of chips above the list.
  final List<Widget> controls;
  final Widget? Function(T data)? head;
  final String? empty;
  final String? hint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final data = value.value;
    final hint = this.hint;
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (table != null)
            ReportExportButton(
              table: data == null || value.isLoading || isEmpty(data)
                  ? null
                  : () => table!(data),
            ),
        ],
      ),
      body: FoldingColumn(
        children: [
          ...controls,
          if (DeviceGate.isClient)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: SizedBox(
                width: double.infinity,
                child: Text(
                  syncLastSyncedText(
                    l10n,
                    ref.watch(syncStatusProvider).value?.lastSyncAt,
                    now: ref.watch(clockProvider)(),
                    locale: locale,
                  ),
                  key: const ValueKey('report-as-of'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
          Expanded(
            child: value.when(
              skipLoadingOnReload: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: LoadErrorView.new,
              data: (data) {
                final (count, line) = lines(data);
                final top = head?.call(data);
                final none = isEmpty(data);
                return ListView.builder(
                  key: const ValueKey('report-list'),
                  padding: EdgeInsets.only(
                    top: 4,
                    bottom: 16 + MediaQuery.paddingOf(context).bottom,
                  ),
                  itemCount: count + 1,
                  itemBuilder: (context, index) {
                    if (index > 0) return line(index - 1);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (hint != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                            child: Text(hint, style: theme.textTheme.bodySmall),
                          ),
                        ?top,
                        if (none)
                          Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              empty ?? l10n.locReportNothing,
                              key: const ValueKey('report-empty'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: theme.colorScheme.outline,
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// A row of chips over a report, of which one is chosen.
class ReportChips<T> extends StatelessWidget {
  const ReportChips({
    super.key,
    required this.choices,
    required this.selected,
    required this.onSelected,
    required this.nameOf,
  });

  final List<(T, String)> choices;
  final T selected;
  final ValueChanged<T> onSelected;

  /// "slow-30": the key of a chip.
  final String Function(T choice) nameOf;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            children: [
              for (final (choice, label) in choices)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    key: ValueKey(nameOf(choice)),
                    label: Text(label),
                    selected: choice == selected,
                    onSelected: (_) => onSelected(choice),
                  ),
                ),
            ],
          ),
        ),
      );
}

/// The amount at the end of a line: at most a good third of it.
class ReportAmount extends StatelessWidget {
  const ReportAmount(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.4,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(text, style: Theme.of(context).textTheme.titleSmall),
        ),
      );
}

/// The name of a unit from its two names; '' = it has none.
String reportUnit(String? ar, String? en, String language) =>
    ar == null && en == null
        ? ''
        : localizedName(ar: ar ?? en!, en: en ?? ar!, languageCode: language);
