import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:souqi/core/backup/backup_crypto.dart';
import 'package:souqi/data/backup/year_archive_service.dart';
import 'package:souqi/data/repositories/profit_repository.dart';
import 'package:souqi/data/repositories/stats_repository.dart';
import 'package:souqi/data/repositories/year_archive_repository.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/tax.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'correction_test_kit.dart';
import 'profit_test_kit.dart';

/// THREE YEARS OF A SHOP, for the tests of "archive a year": 2025 is the
/// year that gets archived, and it holds one of everything the figures of
/// the statistics and of the profit are made of.
///
/// | when         | invoice                                            |
/// |--------------|----------------------------------------------------|
/// | 30 Dec 2024  | sugar — half of it RETURNED on 3 Jan 2025          |
/// | 10 Jan 2025  | Ahmad: 2 kg sugar + tea, 1,000 off                 |
/// | 5 Mar 2025   | sugar in DOLLARS, 10 % off                         |
/// | 1 Jun 2025   | 3 tea WITH TAX (20 %, inside the price)            |
/// | 7 Jul 2025   | sugar — VOIDED the same day                        |
/// | 1 Aug 2025   | Ahmad: 3 kg sugar, 10,000 paid, the rest a DEBT;   |
/// |              | 1 kg returned on 3 Aug, taken off the debt         |
/// | 9 Sep 2025   | two CARDS from the code stock                      |
/// | 10 Oct 2025  | Ahmad's ADSL account renewed                       |
/// | 2 Nov 2025   | tea + a "bag" that is no product (NO COST)         |
/// | 31 Dec 2025  | tea, 23:30 — RETURNED on 2 Jan 2026 (another year) |
/// | 1 Feb 2026   | sugar                                              |
/// | 20 Feb 2026  | Ahmad: tea, nothing paid (a debt)                  |
///
/// Sugar costs 6,000, tea 2,500, the ADSL package 30,000.
class ArchiveYears {
  ArchiveYears._();

  late final Invoice older;
  late final Invoice discounted;
  late final Invoice dollars;
  late final Invoice taxed;
  late final Invoice voided;
  late final Invoice debt;
  late final Invoice cards;
  late final Invoice renewal;
  late final Invoice bag;
  late final Invoice late_;
  late final Invoice thisYear;
  late final InvoiceReturn debtReturn;
  late final InvoiceReturn lateReturn;

  /// "Now" of the tests: December 2026 — 2025 is a past year.
  static final now = DateTime(2026, 12, 1, 10);

  static final from = DateTime(2025);
  static final to = DateTime(2026);

  /// The invoices of 2025, the voided one too.
  static const invoices2025 = 9;

  static Future<ArchiveYears> seed(TestShop shop) async {
    final y = ArchiveYears._();
    await ProfitScenario.setCost(shop, shop.sugarId, 6000);
    await ProfitScenario.setCost(shop, shop.teaId, 2500);
    await ProfitScenario.setCost(shop, shop.packageId, 30000);
    await shop.loadCodes('1111222233334444\n5555666677778888');

    y.older = await shop.sell([shop.sugar()], at: DateTime(2024, 12, 30, 12));
    await shop.corrections.saveReturn(
      returnOfLine(y.older, 0, 500),
      now: DateTime(2025, 1, 3, 10),
    );

    y.discounted = await shop.sell(
      [shop.sugar(qty: 2000), shop.tea()],
      customer: true,
      discount: const Discount.amount(1000),
      at: DateTime(2025, 1, 10, 12),
    );
    y.dollars = await shop.sell(
      [shop.sugar(price: 100, currency: 'USD')],
      currency: 'USD',
      discount: const Discount.percent(1000),
      at: DateTime(2025, 3, 5, 9),
    );
    y.taxed = await shop.sell(
      [shop.tea(qty: 3000)],
      tax: const TaxConfig(enabled: true),
      at: DateTime(2025, 6, 1, 18),
    );
    y.voided = await shop.sell([shop.sugar()], at: DateTime(2025, 7, 7, 11));
    await shop.corrections.voidInvoice(
      y.voided.id!,
      reason: 'wrong customer',
      now: DateTime(2025, 7, 7, 13),
    );
    y.debt = await shop.sell(
      [shop.sugar(qty: 3000)],
      customer: true,
      paid: 10000,
      at: DateTime(2025, 8, 1, 12),
    );
    y.debtReturn = await shop.corrections.saveReturn(
      ReturnDraft(
        invoiceId: y.debt.id!,
        lines: [
          ReturnLineRequest(
            invoiceItemId: y.debt.items.first.id!,
            qtyThousandths: 1000,
          ),
        ],
        method: RefundMethod.debt,
      ),
      now: DateTime(2025, 8, 3, 10),
    );
    y.cards = await shop.sell(
      [shop.card(cards: 2)],
      at: DateTime(2025, 9, 9, 12),
    );
    y.renewal = await shop.sell(
      [shop.package()],
      withAccount: true,
      at: DateTime(2025, 10, 10, 12),
    );
    y.bag = await shop.sell(
      [
        shop.tea(),
        const CartLine(
          name: 'Bag',
          unitPriceMinor: 1000,
          priceCurrencyCode: 'SYP',
          qtyThousandths: 1000,
        ),
      ],
      at: DateTime(2025, 11, 2, 12),
    );
    y.late_ = await shop.sell(
      [shop.tea(qty: 2000)],
      at: DateTime(2025, 12, 31, 23, 30),
    );
    y.lateReturn = await shop.corrections.saveReturn(
      returnOfLine(y.late_, 0, 1000),
      now: DateTime(2026, 1, 2, 9),
    );

    y.thisYear = await shop.sell([shop.sugar()], at: DateTime(2026, 2, 1, 12));
    await shop.sell(
      [shop.tea()],
      customer: true,
      paid: 0,
      at: DateTime(2026, 2, 20, 12),
    );
    await ProfitScenario.spend(shop, 2500, DateTime(2025, 5, 5, 9));
    await ProfitScenario.spend(shop, 3000, DateTime(2026, 3, 5, 9));
    return y;
  }
}

/// The periods the figures are compared over: every year, every month of
/// the archived year and of its neighbours, single days around the edges —
/// and everything.
List<(DateTime, DateTime)> archivePeriods() => [
      (DateTime(2000), DateTime(2100)),
      for (var year = 2024; year <= 2026; year++)
        (DateTime(year), DateTime(year + 1)),
      for (var month = 12; month <= 12 + 14; month++)
        (DateTime(2024, month), DateTime(2024, month + 1)),
      for (final day in [
        DateTime(2024, 12, 30),
        DateTime(2025, 1, 3),
        DateTime(2025, 1, 10),
        DateTime(2025, 7, 7),
        DateTime(2025, 8, 1),
        DateTime(2025, 8, 3),
        DateTime(2025, 12, 31),
        DateTime(2026, 1, 1),
        DateTime(2026, 1, 2),
      ])
        (day, DateTime(day.year, day.month, day.day + 1)),
      (DateTime(2025, 6), DateTime(2026, 6)),
    ];

/// EVERY FIGURE the statistics and the profit show of [periods], as text —
/// to the minor unit. Whether a figure is marked "archived" is NOT in it:
/// that is the one thing archiving changes.
Future<String> figuresOf(
  Database db, {
  List<(DateTime, DateTime)>? periods,
  int baseDecimals = 0,
}) async {
  final stats = StatsRepository(db);
  final profit = ProfitRepository(db);
  final out = StringBuffer();
  String day(DateTime d) => '${d.year}-${d.month}-${d.day}';
  for (final (from, to) in periods ?? archivePeriods()) {
    final s = await stats.summary(
      from: from,
      to: to,
      baseDecimals: baseDecimals,
    );
    final f = await profit.summary(from: from, to: to);
    out.writeln(
      '${day(from)}..${day(to)}: '
      'invoices ${s.invoiceCount} total ${s.totalBaseMinor} '
      'discount ${s.discountBaseMinor} tax ${s.taxBaseMinor} '
      'returns ${s.returnCount} returned ${s.returnsBaseMinor} | '
      'net ${f.netSalesBaseMinor} covered ${f.coveredNetBaseMinor} '
      'cogs ${f.cogsBaseMinor}',
    );
  }
  return out.toString();
}

/// What the sync triggers write about a row (app 1.3.0) — which device,
/// which version, when: never the same in two databases, and no part of
/// what a row SAYS. Two runs are compared without them.
const syncColumns = {
  'uuid',
  'device_id',
  'row_version',
  'created_at',
  'updated_at',
  'created_by_user_id',
  'updated_by_user_id',
};

/// Every row of [table], in the order of its ids — without [except].
Future<List<Map<String, Object?>>> rowsOf(
  Database db,
  String table, {
  Set<String> except = const {},
  String orderBy = 'id',
}) async =>
    [
      for (final row in await db.query(table, orderBy: orderBy))
        {
          for (final entry in row.entries)
            if (!except.contains(entry.key)) entry.key: entry.value,
        },
    ];

/// A folder, a service and a key for the archive tests.
class ArchiveBench {
  ArchiveBench._(this.root, this.service, this.key);

  final Directory root;
  final YearArchiveService service;
  final BackupKey key;

  static const password = 'souq-2026';

  /// Fast for the tests; the app uses [backupKdfIterations].
  static const iterations = 1000;

  static Future<ArchiveBench> open() async {
    final root = await Directory.systemTemp.createTemp('souqi-archive-test-');
    final work = Directory(p.join(root.path, 'work'));
    return ArchiveBench._(
      root,
      YearArchiveService(
        factory: databaseFactoryFfi,
        workDir: () async => work,
      ),
      await newBackupKey(password, iterations: iterations),
    );
  }

  Directory get workDir => Directory(p.join(root.path, 'work'));

  String out(String name) => p.join(root.path, name);

  /// Exports [from] – [to] of [db] and reads the file back.
  Future<CreatedArchiveFile> export(
    Database db, {
    DateTime? from,
    DateTime? to,
    String label = '2025',
  }) async {
    final start = from ?? ArchiveYears.from;
    final end = to ?? ArchiveYears.to;
    final created = await service.export(
      db,
      from: start,
      to: end,
      label: label,
      key: key,
      appVersion: '1.2.0',
      outPath: out(archiveFileName(start, end)),
    );
    await service.verify(created, key: key);
    return created;
  }

  /// The whole of "archive a year" without its screens: export, check,
  /// record the run, remove [chunk] invoices at a time, finish.
  Future<ArchiveRun> archive(
    Database db, {
    DateTime? from,
    DateTime? to,
    String label = '2025',
    int chunk = YearArchiveRepository.chunkSize,
    DateTime? now,
  }) async {
    final repo = YearArchiveRepository(db);
    final created = await export(db, from: from, to: to, label: label);
    final run = await repo.begin(
      from: from ?? ArchiveYears.from,
      to: to ?? ArchiveYears.to,
      label: label,
      fileName: created.name,
      exported: created.facts,
      now: now ?? ArchiveYears.now,
    );
    while (await repo.removeChunk(run, baseDecimals: 0, limit: chunk) > 0) {}
    await repo.complete(run, now: now ?? ArchiveYears.now);
    return (await repo.runs()).firstWhere((r) => r.id == run.id);
  }

  Future<void> close() async {
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  }
}
