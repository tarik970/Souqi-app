import '../../core/format/document_number.dart';
import '../../core/money/money_format.dart';
import '../../core/utils/bidi.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../users/permission_labels.dart';

/// THE FACTS OF THE USER, ROLE, OVERRIDE, SHIFT AND CASH LINES of the audit
/// log (app 1.3.0), in the app's language — each its own piece, joined by
/// the screen like every other fact:
///
/// - a user line: whom it is about, their role, what the name or role was;
/// - a role line: the role, what it may now do and no longer do, its
///   highest discount;
/// - "allowed by a manager": what was allowed, for whom, by whom;
/// - a shift line: its number, whose it is, who closed it, the opening
///   cash, how the count came out — per currency, in that currency;
/// - cash in / out and a correction: the amount in its own currency, who
///   allowed it.
///
/// The typed reason is the screen's own last fact and is not repeated here.
/// A line of any other action has none of these keys and gets nothing.
List<String> auditUserFacts(
  AppLocalizations l10n,
  AuditEntry entry, {
  required String locale,
  required List<Currency> currencies,
}) {
  final details = entry.details;
  final action = AuditAction.fromDb(entry.action);
  final separator = locale == 'ar' ? '، ' : ', ';

  String number(int value) => formatMinor(value, decimals: 0, locale: locale);

  /// An amount in the currency it was counted in — never the base currency
  /// unless it is the same one.
  String money(String code, int minor) {
    Currency? currency;
    for (final c in currencies) {
      if (c.code == code) currency = c;
    }
    final symbol = currency == null || currency.symbol.isEmpty
        ? code
        : currency.symbol;
    return formatMinor(
      minor.abs(),
      decimals: currency?.decimalPlaces ?? 0,
      locale: locale,
      symbol: symbol,
    );
  }

  /// "+500 SYP" / "−500 SYP": pinned left to right, or the sign lands on the
  /// wrong side of the figure in an Arabic line.
  String signed(String code, int minor) =>
      ltrIsolate('${minor < 0 ? '−' : '+'}${money(code, minor)}');

  /// A map of currency → minor units, as the amounts it holds.
  List<String> amounts(Object? map, String Function(String, int) format) => [
        if (map is Map)
          for (final entry in map.entries)
            if (entry.value is int)
              format('${entry.key}', entry.value as int),
      ];

  /// A role as it was written down: the shop's own name for it, or the key
  /// of a preset the shop never renamed.
  String role(String stored) => switch (stored) {
        RolePreset.owner => l10n.roleOwner,
        RolePreset.manager => l10n.roleManager,
        RolePreset.cashier => l10n.roleCashier,
        _ => stored,
      };

  /// Basis points as a percentage: "10", "12.5".
  String percent(int bp) => bp % 100 == 0
      ? number(bp ~/ 100)
      : formatMinor(bp, decimals: 2, locale: locale);

  String permissions(Object? wires) => [
        if (wires is List)
          for (final wire in wires)
            if (wire is String)
              switch (Permission.fromWire(wire)) {
                final permission? => permissionLabel(l10n, permission),
                // Written by a newer version: what was stored.
                null => wire,
              },
      ].join(separator);

  final opening = amounts(details['opening'], money);
  final difference = amounts(details['difference'], signed);
  final allowed = permissions(details['on']);
  final removed = permissions(details['off']);
  final user = details['user'];
  final closedBy = details['closed_by'];

  /// A device's name or number prefix as it was written down; '' = none.
  String orNone(Object? stored, String none) =>
      stored is String && stored.isNotEmpty ? stored : none;

  return [
    // "This device" (Settings): the name or the number prefix as it is
    // now, then what it was.
    if (details['device_name'] is String) ...[
      '${l10n.deviceName}: '
          '${orNone(details['device_name'], l10n.deviceNameNone)}',
      l10n.auditDetailWas(
        orNone(details['device_name_before'], l10n.deviceNameNone),
      ),
    ],
    if (details['number_prefix'] is String) ...[
      '${l10n.devicePrefix}: '
          '${orNone(details['number_prefix'], l10n.devicePrefixNone)}',
      l10n.auditDetailWas(
        orNone(details['number_prefix_before'], l10n.devicePrefixNone),
      ),
    ],
    if (details['shift_no'] is int)
      // The log keeps the number the shift is stored under; a person reads
      // the one of its device's own series, with that device's prefix.
      l10n.auditUserShiftNo(
        documentNumber(
          number(seriesNumberOf(details['shift_no'] as int)),
          entry.documentPrefix('shift_no'),
        ),
      ),
    // What a manager allowed: the permission by its name.
    if (details['permission'] is String)
      switch (details['permission'] as String) {
        'owner' => l10n.auditUserOwnerOnly,
        final wire => switch (Permission.fromWire(wire)) {
            final permission? => permissionLabel(l10n, permission),
            null => wire,
          },
      },
    if (user is String && user.isNotEmpty) l10n.auditUserFor(user),
    if (details['name_before'] is String)
      l10n.auditDetailWas(details['name_before'] as String),
    if (details['change'] == 'ADD') l10n.auditUserRoleAdded,
    if (details['change'] == 'DELETE') l10n.auditUserRoleDeleted,
    if (details['role'] is String)
      l10n.auditUserRole(role(details['role'] as String)),
    if (details['role_before'] is String)
      l10n.auditDetailWas(role(details['role_before'] as String)),
    if (allowed.isNotEmpty) l10n.auditUserPermsOn(allowed),
    if (removed.isNotEmpty) l10n.auditUserPermsOff(removed),
    if (details['discount_max_bp'] is int)
      l10n.auditUserDiscountMax(percent(details['discount_max_bp'] as int)),
    if (details['discount_max_bp_before'] is int)
      l10n.auditDetailWas(
        '${percent(details['discount_max_bp_before'] as int)}%',
      ),
    // Cash in, cash out, a correction: in the currency of the drawer.
    if (details['cash_amount'] is int && details['currency'] is String)
      money(details['currency'] as String, details['cash_amount'] as int),
    if (opening.isNotEmpty) l10n.auditUserOpening(opening.join(separator)),
    if (difference.isNotEmpty)
      l10n.auditUserDifference(difference.join(separator))
    else if (action == AuditAction.shiftClose)
      l10n.userReportBalanced,
    if (details['blind'] == true) l10n.auditUserBlind,
    // Somebody else closed the shift.
    if (closedBy is String && closedBy.isNotEmpty && closedBy != user)
      l10n.auditUserClosedBy(closedBy),
    if (details['approved_by'] is String)
      l10n.auditUserApprovedBy(details['approved_by'] as String),
  ];
}
