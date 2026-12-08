import '../../core/format/series_number.dart';

/// WHICH DEVICE'S RECORDS A REPORT COVERS (app 1.4.1, several devices in one
/// shop). Every report query takes a `deviceNo`: null = the whole shop — the
/// query runs exactly as it did before, character for character — or the
/// number of one device (0 = the main device), and then these pieces of SQL
/// narrow it to what THAT device recorded.
///
/// WHERE A RECORD COMES FROM (nothing new is stored for it):
///
/// - an INVOICE and a RETURN: their number. A document is stored under
///   `device number × 10⁹ + its number in the device's own series`
///   (`deviceNumberSpan`), so the device is a RANGE of numbers — never a
///   second column to keep in step. A VOID counts with the invoice it
///   voids, whoever pressed the button.
/// - a LEDGER ENTRY: the number of the document it carries — its own
///   receipt (a payment), the return's, the invoice's (a sale on credit) —
///   and, for an entry without one (a manual debt, an adjustment, an opening
///   balance, a reversal), its `device_id` stamp. For an entry nobody
///   touched the two say the same, and nobody edits a ledger entry; the
///   number is asked first because it cannot change at all, while the stamp
///   names whoever wrote the row LAST.
/// - a SOLD CARD CODE: the number of the invoice that sold it
///   (`sold_invoice_no`) for the same reason — a code IS written again
///   after its sale (a correction on the main device), and stays its
///   seller's.
/// - a SHIFT: `opened_device_id`. A cash movement goes with its shift.
/// - an EXPENSE: its `device_id` stamp, there is nothing else — which is
///   why an edit puts the stamp back to the device that recorded the
///   expense (`ExpenseRepository.update`, app 1.4.2): corrected on the main
///   device, it still counts with the device that made it, and the audit
///   log says who corrected it.
///
/// What the database keeps of ARCHIVED days (`archived_days`) is a sum per
/// day without a device: a report narrowed to one device leaves those days
/// out and says so (`PeriodStats.archivedLeftOut`).
///
/// The device number is a number of ours, never a person's text: it is
/// written INTO the statement, so the list of `?` arguments of a query is
/// the same with and without a device.
abstract final class DeviceScope {
  /// ` AND <column> in the device's range of numbers`, or nothing.
  ///
  /// The unary plus is on purpose: it keeps sqlite from choosing the index
  /// of the NUMBER for the query. Every report here reads a period, by the
  /// index of the date — narrowed to a device it reads exactly the rows it
  /// read for the whole shop and drops the others, so one device's report
  /// never costs more than the shop's. (Left to itself the planner sees two
  /// ranges it knows nothing about and may walk every invoice the device
  /// ever made to show today's.)
  static String number(String column, int? deviceNo) => deviceNo == null
      ? ''
      : ' AND +$column >= ${deviceNo * deviceNumberSpan}'
          ' AND +$column < ${(deviceNo + 1) * deviceNumberSpan}';

  /// ` AND <column> = '<device>'` for a `device_id` / `opened_device_id`
  /// stamp (a device's number, as text), or nothing.
  static String stamp(String column, int? deviceNo) =>
      deviceNo == null ? '' : " AND $column = '$deviceNo'";

  /// [stamp] as a `where` piece of its own (no leading AND), or null.
  static String? stampWhere(String column, int? deviceNo) =>
      deviceNo == null ? null : "$column = '$deviceNo'";

  /// THE DEVICE OF A ROW, as an SQL expression: the device of the first of
  /// [numbers] (document numbers) the row has, else its [stampColumn].
  static String originSql(List<String> numbers, String stampColumn) => [
        'CASE',
        for (final number in numbers)
          'WHEN $number IS NOT NULL THEN $number / $deviceNumberSpan',
        'ELSE CAST($stampColumn AS INTEGER) END',
      ].join(' ');

  /// The device a LEDGER ENTRY (aliased [t]) comes from — see the class.
  static String ledgerOriginSql(String t) => originSql(
        ['$t.receipt_no', '$t.return_no', '$t.invoice_no'],
        '$t.device_id',
      );

  /// ` AND the ledger entry [t] comes from the device`, or nothing.
  static String ledger(String t, int? deviceNo) =>
      deviceNo == null ? '' : ' AND (${ledgerOriginSql(t)}) = $deviceNo';

  /// ` AND the sold card code [c] was sold on the device`, or nothing.
  static String soldCode(String c, int? deviceNo) => deviceNo == null
      ? ''
      : ' AND (${originSql(['$c.sold_invoice_no'], '$c.device_id')})'
          ' = $deviceNo';
}
