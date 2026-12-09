import '../../core/format/document_number.dart';
import '../../core/format/region_format.dart';
import '../../core/money/money_format.dart';
import '../../core/utils/bidi.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';

/// THE WORDS FOR CUSTOMERS AND ACCOUNTS ACROSS DEVICES (app 1.4.3): what a
/// line of the owner's review list and of the audit log says about two
/// devices that made the same customer, about a merge and its undo, and
/// about an account two devices renewed while apart. Text only — no
/// widget, no provider — so the audit log and the review list both use it.

/// The day an account is paid until, as the app writes a date.
String custDate(Object? ms, String locale) => ms is int
    ? shortDateFormat(locale).format(
        DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal(),
      )
    : '';

/// What the audit log adds under a line about a merge, a twin or a double
/// renewal (the customer, the device, the amount, the invoice and the
/// account are said by the log's common facts).
List<String> custAuditFacts(
  AppLocalizations l10n,
  AuditEntry entry, {
  required String locale,
}) {
  final details = entry.details;
  final other = details['other_name'];
  final action = AuditAction.fromDb(entry.action);
  return [
    if (other is String && other.isNotEmpty)
      switch (action) {
        AuditAction.customerMerge => l10n.custAuditMergedOne(other),
        AuditAction.customerMergeUndo => l10n.custAuditOutOf(other),
        AuditAction.syncCustomerTwin => l10n.custAuditSameAs(other),
        _ => other,
      },
    if (action == AuditAction.customerMerge && details['late'] == 1)
      l10n.custAuditLate,
    if (action == AuditAction.syncDoubleRenewal && details['due'] is int)
      l10n.custAuditPaidUntil(custDate(details['due'], locale)),
  ];
}

/// The review list's line about two customers that may be one: the title,
/// what happened, and the two answers ("They are one — merge" / "They are
/// two people").
({String title, String body, String merge, String keep}) custTwinText(
  AppLocalizations l10n,
  AuditEntry line,
) {
  final details = line.details;
  String name(Object? value) {
    final text = value is String ? value.trim() : '';
    return text.isEmpty ? l10n.reviewNameless : text;
  }

  final phone = details['phone'];
  return (
    title: l10n.custTwinTitle,
    body: phone is String && phone.trim().isNotEmpty
        ? l10n.custTwinByPhone(
            name(details['customer']),
            ltrIsolate(phone.trim()),
            name(details['other_name']),
          )
        : l10n.custTwinByName(name(details['customer'])),
    merge: l10n.custTwinMerge,
    keep: l10n.custTwinKeep,
  );
}

/// The review list's line about an account two devices renewed while
/// apart: both sales stand — it is there to be read.
({String title, String body}) custRenewedTwiceText(
  AppLocalizations l10n,
  AuditEntry line, {
  required String locale,
}) {
  final details = line.details;
  String name(Object? value) {
    final text = value is String ? value.trim() : '';
    return text.isEmpty ? l10n.reviewNameless : text;
  }

  String paper(String key, String? prefix) {
    final stored = details[key];
    return stored is int
        ? ltrIsolate(
            documentNumber(
              formatMinor(seriesNumberOf(stored), decimals: 0, locale: locale),
              prefix,
            ),
          )
        : '';
  }

  final account = details['account'];
  final first = paper('invoice_no', line.documentPrefix('invoice_no'));
  final second = paper(
    'other_invoice_no',
    details['other_invoice_prefix'] as String?,
  );
  final customer = name(details['customer']);
  return (
    title: l10n.custRenewedTwiceTitle(
      account is String && account.isNotEmpty ? ltrIsolate(account) : customer,
    ),
    body: details['due'] is int
        ? l10n.custRenewedTwiceText(
            customer,
            first,
            second,
            custDate(details['due'], locale),
          )
        : l10n.custRenewedTwiceTextNoDate(customer, first, second),
  );
}
