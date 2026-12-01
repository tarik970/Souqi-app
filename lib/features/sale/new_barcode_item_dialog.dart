import 'package:material_ui/material_ui.dart';

import '../../core/utils/bidi.dart';
import '../../domain/models/product.dart';
import '../../l10n/generated/app_localizations.dart';
import '../products/product_picker_screen.dart';

/// What the seller decided for a barcode no product has.
sealed class BarcodeItemChoice {
  const BarcodeItemChoice();
}

/// A new product called [name]: the type-to-sell sheet starts with the
/// barcode attached, and the product is made when the invoice is saved.
class NewProductChoice extends BarcodeItemChoice {
  const NewProductChoice(this.name);

  final String name;
}

/// The barcode belongs to [product], a product the shop already has: it
/// gets the barcode now.
class LinkProductChoice extends BarcodeItemChoice {
  const LinkProductChoice(this.product);

  final Product product;
}

/// "Unknown barcode": shows the scanned code BIG (so the seller can compare
/// it with the digits under the bars — a misread is spotted here) and
/// offers both ways on: a NEW product, named here, or LINK the code to a
/// product the shop already has (a search picker). Pops a
/// [BarcodeItemChoice], or null.
class NewBarcodeItemDialog extends StatefulWidget {
  const NewBarcodeItemDialog({super.key, required this.barcode});

  final String barcode;

  @override
  State<NewBarcodeItemDialog> createState() => _NewBarcodeItemDialogState();
}

class _NewBarcodeItemDialogState extends State<NewBarcodeItemDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(NewProductChoice(name));
  }

  Future<void> _link() async {
    final l10n = AppLocalizations.of(context);
    final product = await Navigator.of(context).push(
      MaterialPageRoute<Product>(
        builder: (_) => ProductPickerScreen(title: l10n.barcodeLinkPickTitle),
      ),
    );
    if (product == null || !mounted) return;
    Navigator.of(context).pop(LinkProductChoice(product));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey('new-barcode-dialog'),
      title: Text(l10n.barcodeUnknownTitle),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                widget.barcode,
                key: const ValueKey('new-barcode-code'),
                textDirection: TextDirection.ltr,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  letterSpacing: 2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.barcodeUnknownHint,
            style: TextStyle(color: theme.colorScheme.outline),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('new-barcode-name'),
            controller: _name,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(labelText: l10n.barcodeNewProductName),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const ValueKey('new-barcode-link'),
            onPressed: _link,
            icon: const Icon(Icons.link),
            label: Text(l10n.barcodeLinkExisting),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        ListenableBuilder(
          listenable: _name,
          builder: (context, _) => FilledButton(
            key: const ValueKey('new-barcode-next'),
            onPressed: _name.text.trim().isEmpty ? null : _submit,
            child: Text(l10n.barcodeNewProduct),
          ),
        ),
      ],
    );
  }
}

/// "«Sugar» already has the barcode 111. A product has only one barcode —
/// keeping both is not possible. Replace it with 222?" Pops true for
/// Replace, false / null for Cancel.
class ReplaceBarcodeDialog extends StatelessWidget {
  const ReplaceBarcodeDialog({
    super.key,
    required this.productName,
    required this.oldBarcode,
    required this.newBarcode,
  });

  final String productName;
  final String oldBarcode;
  final String newBarcode;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('replace-barcode-dialog'),
      title: Text(l10n.barcodeReplaceTitle),
      scrollable: true,
      content: Text(
        l10n.barcodeReplaceMessage(
          productName,
          ltrIsolate(oldBarcode),
          ltrIsolate(newBarcode),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('replace-barcode-cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('replace-barcode-yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.barcodeReplace),
        ),
      ],
    );
  }
}
