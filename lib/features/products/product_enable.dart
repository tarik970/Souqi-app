import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/widgets/save_guard.dart';
import '../../domain/models/permission.dart';
import '../../l10n/generated/app_localizations.dart';
import '../sale/sale_providers.dart';
import '../users/authorize.dart';
import 'products_providers.dart';

/// PUTS A SWITCHED-OFF PRODUCT BACK ON SALE (app 1.4.6) — one tap: the
/// "Re-enable" button of the products list and of the product's page, and
/// "Restore it" where a barcode turns out to be its. It is the product
/// edited: the same permission, on a counter too. Returns whether it is on
/// sale again; said in a snack bar.
Future<bool> enableProduct(
  BuildContext context, {
  required int id,
  required String name,
}) async {
  // Taken before the first await: the row it was tapped on may be gone.
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final l10n = AppLocalizations.of(context);
  if (!await authorize(context, Permission.manageProducts)) return false;
  if (!context.mounted) return false;
  final done = await runSave<bool>(context, what: 'product enable', () async {
    await container.read(productRepositoryProvider).setActive(id, true);
    return true;
  });
  if (done != true) return false;
  container
    ..invalidate(productsListProvider)
    ..invalidate(favoriteProductsProvider);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(l10n.fixProductEnabled(name))));
  return true;
}
