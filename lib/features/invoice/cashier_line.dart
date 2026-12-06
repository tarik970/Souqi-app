import '../../config/features.dart';
import '../../domain/models/invoice_settings.dart';

/// THE CASHIER'S NAME AS A PAPER PRINTS IT (app 1.3.0); '' = nothing.
///
/// [name] is what the database stored on the invoice, return or receipt when
/// it was saved (`cashier_name`, a snapshot: renaming the user later does
/// not rewrite old papers). It is printed only when the shop switched
/// "Cashier name" on (Settings → Invoice; off by default) and the license
/// has users. A paper written before the shop had users has no name, and
/// prints none.
String printedCashierName(InvoiceSettings s, String? name) =>
    s.showCashierName && featureOn(Feature.users) ? name?.trim() ?? '' : '';
