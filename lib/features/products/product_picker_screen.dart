import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/utils/bidi.dart';
import '../../core/widgets/sideways.dart';
import '../../domain/models/product.dart';
import '../../l10n/generated/app_localizations.dart';

/// Picks one ACTIVE product by searching its name or code — "link this
/// barcode to an existing product". Pops the [Product], or nothing.
///
/// Each row says which barcode the product has already, so the seller sees
/// before tapping that the link will replace one.
class ProductPickerScreen extends ConsumerStatefulWidget {
  const ProductPickerScreen({super.key, required this.title});

  final String title;

  @override
  ConsumerState<ProductPickerScreen> createState() =>
      _ProductPickerScreenState();
}

class _ProductPickerScreenState extends ConsumerState<ProductPickerScreen> {
  // Owned by this page for its whole life.
  final _search = TextEditingController();
  final _searchBox = GlobalKey(debugLabel: 'product picker search box');
  late Future<List<Product>> _results = _load('');

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<List<Product>> _load(String query) =>
      ref.read(productRepositoryProvider).list(query: query);

  void _onChanged(String text) {
    final results = _load(text);
    setState(() {
      _results = results;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // A PHONE HELD SIDEWAYS (app 1.4.5): this page opens with the keyboard
    // up, and under the title bar that leaves 80 dp — the search box took
    // them all, and what it found was out of sight. Sideways the box is IN
    // the title bar and the 80 dp are the results'. (One box, moved by its
    // key when the phone is turned: what was typed and the keyboard stay.)
    final sideways = isSidewaysPhone(context);
    final decoration = InputDecoration(
      prefixIcon: const Icon(Icons.search),
      hintText: l10n.productPickerHint,
      border: const OutlineInputBorder(),
    );
    final search = KeyedSubtree(
      key: _searchBox,
      child: TextField(
        key: const ValueKey('product-picker-search'),
        controller: _search,
        autofocus: true,
        onChanged: _onChanged,
        textInputAction: TextInputAction.search,
        decoration: sideways
            ? sidewaysAppBarSearch(context, decoration)
            : decoration,
      ),
    );
    return Scaffold(
      appBar: AppBar(title: sideways ? search : Text(widget.title)),
      body: Column(
        children: [
          if (!sideways)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: search,
            ),
          Expanded(
            child: FutureBuilder<List<Product>>(
              future: _results,
              builder: (context, snapshot) {
                final products = snapshot.data;
                if (products == null) return const SizedBox.shrink();
                if (products.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        l10n.productPickerEmpty,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: theme.colorScheme.outline),
                      ),
                    ),
                  );
                }
                return ListView.builder(
                  itemCount: products.length,
                  itemBuilder: (context, index) {
                    final product = products[index];
                    final barcode = product.barcode;
                    return ListTile(
                      key: ValueKey('product-picker-${product.id}'),
                      title: Text(product.name),
                      subtitle: Text(
                        barcode == null
                            ? l10n.productPickerNoBarcode
                            : l10n.productPickerBarcode(ltrIsolate(barcode)),
                      ),
                      onTap: () => Navigator.of(context).pop(product),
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
