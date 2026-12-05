import '../../core/money/money_format.dart';
import '../../domain/models/currency.dart';
import '../../l10n/generated/app_localizations.dart';

/// THE NAME OF AN EXPENSE CATEGORY, as every screen and the audit log show
/// it: the shop's own name when it gave one, else the built-in name of the
/// preset in the language of the screen.
///
/// The one place this is decided — a preset renamed back to nothing gets its
/// translated name again, and a shop that switches the app to Turkish reads
/// "Kira" where it read "Rent".
String expenseCategoryLabel(
  AppLocalizations l10n, {
  String? presetKey,
  String? name,
}) {
  final own = name?.trim() ?? '';
  if (own.isNotEmpty) return own;
  return expensePresetLabel(l10n, presetKey) ?? '';
}

/// The built-in name of preset [presetKey]; null for a key this build does
/// not know (and for no key at all).
String? expensePresetLabel(AppLocalizations l10n, String? presetKey) =>
    switch (presetKey) {
      'RENT' => l10n.expenseCategoryRent,
      'ELECTRICITY' => l10n.expenseCategoryElectricity,
      'SALARIES' => l10n.expenseCategorySalaries,
      'TRANSPORT' => l10n.expenseCategoryTransport,
      'OTHER' => l10n.expenseCategoryOther,
      _ => null,
    };

/// An amount in the currency it was paid in: "500,000 ل.س", "12.50 $". A
/// currency deleted since is written with its code and no decimals — what
/// an unknown currency is stored as.
String expenseAmountText(
  int amountMinor,
  String currencyCode,
  Map<String, Currency> currencies,
  String locale,
) {
  final currency = currencies[currencyCode];
  final symbol = currency == null || currency.symbol.isEmpty
      ? currencyCode
      : currency.symbol;
  return formatMinor(
    amountMinor,
    decimals: currency?.decimalPlaces ?? 0,
    locale: locale,
    symbol: symbol,
  );
}
