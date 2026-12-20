import 'package:intl/intl.dart' show DateFormat;

import '../../config/features.dart';
import '../../core/licensing/license_service.dart';
import '../../core/licensing/license_status.dart';
import '../../l10n/generated/app_localizations.dart';

/// What each licensable feature is called on the activation screen.
String featureLabel(AppLocalizations l10n, Feature feature) =>
    switch (feature) {
      Feature.debt => l10n.licenseFeatureDebt,
      Feature.customers => l10n.licenseFeatureCustomers,
      Feature.accounts => l10n.licenseFeatureAccounts,
      Feature.vouchers => l10n.licenseFeatureVouchers,
      Feature.barcode => l10n.licenseFeatureBarcode,
      Feature.discount => l10n.licenseFeatureDiscount,
      Feature.multiCurrency => l10n.licenseFeatureMultiCurrency,
      Feature.dailyReport => l10n.licenseFeatureDailyReport,
      Feature.backup => l10n.licenseFeatureBackup,
      Feature.priceLevels => l10n.licenseFeaturePriceLevels,
      Feature.packages => l10n.licenseFeaturePackages,
      Feature.a4 => l10n.licenseFeatureA4,
      Feature.profit => l10n.licenseFeatureProfit,
      Feature.dailySummary => l10n.licenseFeatureDailySummary,
      Feature.users => l10n.licenseFeatureUsers,
      Feature.shifts => l10n.licenseFeatureShifts,
      Feature.inventory => l10n.licenseFeatureInventory,
      Feature.purchases => l10n.licenseFeaturePurchases,
      Feature.multiLocation => l10n.licenseFeatureMultiLocation,
    };

String licenseDate(DateTime moment, String locale) =>
    DateFormat.yMMMd(locale).format(moment.toLocal());

/// The one sentence that says why the app is not licensed.
String unlicensedReasonText(
  AppLocalizations l10n,
  LicenseStatus status,
  String locale,
) {
  final expires = status.license?.expiresAt;
  return switch (status.reason) {
    UnlicensedReason.trialDaysOver => l10n.licenseReasonTrialDays,
    UnlicensedReason.trialInvoicesOver => l10n.licenseReasonTrialInvoices,
    UnlicensedReason.expired => expires == null
        ? l10n.licenseErrorExpired
        : l10n.licenseReasonExpired(licenseDate(expires, locale)),
    UnlicensedReason.wrongDevice => l10n.licenseReasonWrongDevice,
    UnlicensedReason.modifiedApp => l10n.licenseReasonModified,
    UnlicensedReason.unsealedBuild => l10n.licenseReasonUnsealed,
    null => '',
  };
}

/// The license of this phone in one line, for Settings → About:
/// "Activated · Lifetime license", "Trial version — 5 days / 21 invoices
/// left", "Not activated · The 7-day trial has ended."
String licenseStateLine(
  AppLocalizations l10n,
  LicenseStatus status,
  String locale,
  DateTime now,
) {
  switch (status.mode) {
    case LicenseMode.licensed:
      final expires = status.license?.expiresAt;
      final until = expires == null
          ? l10n.licenseLifetime
          : l10n.licenseExpiresLine(licenseDate(expires, locale));
      return '${l10n.licenseStatusLicensed} · $until';
    case LicenseMode.trial:
      return l10n.licenseBannerTrial(
        status.trialDaysLeft(now),
        status.trialInvoicesLeft ?? 0,
        '${status.trialDaysLeft(now)}',
        '${status.trialInvoicesLeft ?? 0}',
      );
    case LicenseMode.unlicensed:
      final reason = unlicensedReasonText(l10n, status, locale);
      return reason.isEmpty
          ? l10n.licenseStatusUnlicensed
          : '${l10n.licenseStatusUnlicensed} · $reason';
  }
}

/// Why an activation code was not accepted.
String activationErrorText(AppLocalizations l10n, ActivationError error) =>
    switch (error) {
      ActivationError.notConfigured => l10n.licenseErrorNotConfigured,
      ActivationError.malformed => l10n.licenseErrorMalformed,
      ActivationError.pinResetCode => l10n.licenseErrorPinReset,
      ActivationError.newerFormat => l10n.licenseErrorNewer,
      ActivationError.badSignature => l10n.licenseErrorSignature,
      ActivationError.wrongDevice => l10n.licenseErrorWrongDevice,
      ActivationError.expired => l10n.licenseErrorExpired,
      ActivationError.olderThanCurrent => l10n.licenseErrorOlder,
      ActivationError.modifiedApp => l10n.licenseReasonModified,
      ActivationError.unsealedBuild => l10n.licenseReasonUnsealed,
      ActivationError.deviceUnknown => l10n.licenseRequestUnavailable,
    };

/// What a refused action says.
String licenseNeededText(AppLocalizations l10n, LicensedAction action) =>
    switch (action) {
      LicensedAction.sell => l10n.licenseNeededSell,
      LicensedAction.print => l10n.licenseNeededPrint,
      LicensedAction.recordDebt => l10n.licenseNeededDebt,
    };
