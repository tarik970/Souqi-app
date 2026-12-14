import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/platform/screen_awake.dart';
import '../../core/providers.dart';
import '../../core/utils/bidi.dart';
import '../../domain/models/product.dart';
import '../../l10n/generated/app_localizations.dart';
import '../users/user_session.dart';
import '../sale/sale_providers.dart';
import '../security/pin_dialogs.dart';
import '../vouchers/code_scan_screen.dart';
import 'price_lookup.dart';

/// PRICE CHECK (app 1.2.0): scan or type a product, see its prices. NOTHING
/// IS SOLD here — no cart, no invoice, no stock, no history; the screen only
/// reads (see price_lookup.dart).
///
/// Two faces of the same panel:
/// - [PriceCheckScreen]: the seller's own, from the home tile or the sale
///   menu ([forSale]: with the customer and the price level of the sale in
///   progress, it adds what THAT customer pays);
/// - [PriceCheckerScreen]: the full-screen "price checker" for a phone left
///   on the counter, which a customer can use and cannot leave.
class PriceCheckScreen extends ConsumerWidget {
  const PriceCheckScreen({super.key, this.forSale = false});

  /// Opened from the sale screen: the note about the sale's customer.
  final bool forSale;

  Future<void> _startCounterMode(BuildContext context) async {
    final navigator = Navigator.of(context);
    final start = await showDialog<bool>(
      context: context,
      builder: (_) => const PriceCheckerStartDialog(),
    );
    if (start != true) return;
    await navigator.push(
      MaterialPageRoute<void>(builder: (_) => const PriceCheckerScreen()),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.priceCheckTitle),
        actions: [
          IconButton(
            key: const ValueKey('price-check-counter'),
            tooltip: l10n.priceCheckCounterMode,
            icon: const Icon(Icons.fullscreen),
            onPressed: () => _startCounterMode(context),
          ),
        ],
      ),
      body: PriceCheckPanel(forSale: forSale),
    );
  }
}

/// Opens the price check. [forSale]: from the sale screen.
Future<void> openPriceCheck(BuildContext context, {bool forSale = false}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PriceCheckScreen(forSale: forSale),
      ),
    );

/// "Price checker mode": what it is and how to leave it, before it starts.
class PriceCheckerStartDialog extends ConsumerWidget {
  const PriceCheckerStartDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final pinSet = ref.watch(pinIsSetProvider).value ?? false;
    return AlertDialog(
      title: Text(l10n.priceCheckCounterMode),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.priceCheckCounterStartMessage),
            if (pinSet) ...[
              const SizedBox(height: 8),
              Text(l10n.priceCheckCounterStartPin),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('price-checker-start'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.priceCheckCounterStart),
        ),
      ],
    );
  }
}

/// THE PRICE CHECKER of a counter device: the price check on the whole
/// screen, in large type, and nothing else of the app within reach.
///
/// - The system bars are hidden and the back button does nothing.
/// - The only way out is "Exit", which asks for the PIN when one is set.
/// - What it shows goes away by itself ([resetAfter]) so the next customer
///   starts from "Scan the barcode".
///
/// It is a page like any other: closing the app ends it.
class PriceCheckerScreen extends ConsumerStatefulWidget {
  const PriceCheckerScreen({super.key});

  /// How long a result stays on the screen.
  static const Duration resetAfter = Duration(seconds: 20);

  @override
  ConsumerState<PriceCheckerScreen> createState() => _PriceCheckerScreenState();
}

class _PriceCheckerScreenState extends ConsumerState<PriceCheckerScreen> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    // A counter device shows prices all day: its screen does not dim.
    keepScreenAwake(true);
    // IN A SHOP WITH USERS (app 1.3.0) the phone on the counter is nobody's
    // session: it locks now, and the sign-in screen waits behind this one.
    final container = ProviderScope.containerOf(context, listen: false);
    _customerScreen = container.read(customerScreenProvider.notifier);
    _session = container.read(userSessionProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _customerScreen?.set(true);
      _session?.lock();
    });
  }

  CustomerScreenNotifier? _customerScreen;
  UserSessionNotifier? _session;

  @override
  void dispose() {
    // After this frame: a provider is not changed while the tree is torn
    // down.
    final customerScreen = _customerScreen;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => customerScreen?.set(false),
    );
    keepScreenAwake(false);
    // The status and navigation bars are back for the rest of the app.
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: SystemUiOverlay.values,
    );
    super.dispose();
  }

  Future<void> _exit() async {
    final l10n = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    // IN A SHOP WITH USERS (app 1.3.0) leaving the customer's screen is
    // signing in again: the app locks to the "who is there?" screen, and
    // whoever comes back enters their own PIN.
    final container = ProviderScope.containerOf(context, listen: false);
    if (container.read(multiUserProvider)) {
      // (Locked since the price checker started; said again for a session
      // that was signed in to meanwhile.)
      await container.read(userSessionProvider.notifier).lock();
      container.read(customerScreenProvider.notifier).set(false);
      if (navigator.mounted) navigator.pop();
      return;
    }
    // A COUNTER OF A SHOP WITHOUT USERS (app 1.4.5) is an open till: the
    // shop's PIN is the owner's, and whoever sells there does not have it.
    // They leave the customer's screen as they started it — unless this
    // device asks for the PIN when the app opens.
    final session = container.read(userSessionProvider);
    if (session.openCounter && !session.pinAtOpen) {
      navigator.pop();
      return;
    }
    final allowed = await requirePinIfSet(
      context,
      reason: l10n.priceCheckExitPinReason,
    );
    if (!allowed || !mounted) return;
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return PopScope(
      // Back does nothing: a customer must not land in the shop's app.
      canPop: false,
      child: Scaffold(
        key: const ValueKey('price-checker'),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.priceCheckTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    TextButton.icon(
                      key: const ValueKey('price-checker-exit'),
                      onPressed: _exit,
                      icon: const Icon(Icons.lock_outline, size: 18),
                      label: Text(l10n.priceCheckCounterExit),
                    ),
                  ],
                ),
              ),
              const Expanded(child: PriceCheckPanel(counter: true)),
            ],
          ),
        ),
      ),
    );
  }
}

enum _Phase { idle, matches, notFound, found }

/// The search box and what it found. Shared by the two screens.
class PriceCheckPanel extends ConsumerStatefulWidget {
  const PriceCheckPanel({super.key, this.forSale = false, this.counter = false});

  final bool forSale;

  /// The counter device: larger type, and the result clears by itself.
  final bool counter;

  @override
  ConsumerState<PriceCheckPanel> createState() => _PriceCheckPanelState();
}

class _PriceCheckPanelState extends ConsumerState<PriceCheckPanel> {
  // Owned by this panel for its whole life.
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  _Phase _phase = _Phase.idle;
  PriceQuote? _quote;
  List<Product> _matches = const [];
  String _missing = '';

  /// Every lookup takes a number; an answer that is not the latest is
  /// dropped (a slow search must not replace the scan that came after it).
  int _request = 0;
  Timer? _reset;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _reset?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  // A USB / Bluetooth scanner is a keyboard: it types the code and Enter.
  // While this page is on top and no text field has the focus, what it
  // types goes into the search box — the same rule as on the sale screen.
  bool _onHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent || _searchFocus.hasFocus || !mounted) {
      return false;
    }
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return false;
    final focused = FocusManager.instance.primaryFocus?.context?.widget;
    if (focused is EditableText) return false;
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (_search.text.trim().isEmpty) return false;
      _submit(_search.text);
      return true;
    }
    final character = event.character;
    if (character == null ||
        character.isEmpty ||
        character.codeUnitAt(0) < 0x20) {
      return false;
    }
    final text = _search.text + character;
    _search.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    return true;
  }

  /// The counter device forgets what it showed, for the next customer.
  void _armReset() {
    _reset?.cancel();
    if (!widget.counter) return;
    _reset = Timer(PriceCheckerScreen.resetAfter, () {
      if (!mounted) return;
      _request++;
      _search.clear();
      setState(() {
        _phase = _Phase.idle;
        _quote = null;
        _matches = const [];
      });
    });
  }

  /// Typing a name lists what contains it, as the sale's search does.
  Future<void> _typed(String raw) async {
    _armReset();
    final repository = ref.read(productRepositoryProvider);
    final request = ++_request;
    if (cleanSaleQuery(raw).isEmpty) {
      if (_phase == _Phase.matches) setState(() => _phase = _Phase.idle);
      return;
    }
    final results = await searchForSale(repository, raw);
    if (!mounted || request != _request) return;
    // Nothing yet is not "not found": the seller is still typing (and a
    // scanner is still sending digits). Enter says so.
    if (results.products.isEmpty) {
      if (_phase == _Phase.matches) setState(() => _phase = _Phase.idle);
      return;
    }
    setState(() {
      _phase = _Phase.matches;
      _matches = results.products;
    });
  }

  /// Enter, a scanner's Enter, or a barcode read by the camera.
  Future<void> _submit(String raw) async {
    if (raw.trim().isEmpty) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final request = ++_request;
    final found = await lookUpPrice(
      products: container.read(productRepositoryProvider),
      pricing: container.read(pricingRepositoryProvider),
      raw: raw,
    );
    if (!mounted || request != _request) return;
    switch (found) {
      case PriceLookupFound(:final product, :final packageId):
        await _show(container, product, packageId: packageId);
      case PriceLookupMatches(:final products):
        setState(() {
          _phase = _Phase.matches;
          _matches = products;
        });
        _armReset();
      case PriceLookupNotFound(:final query):
        _search.clear();
        setState(() {
          _phase = _Phase.notFound;
          _missing = query;
        });
        _armReset();
    }
  }

  Future<void> _show(
    ProviderContainer container,
    Product product, {
    int? packageId,
  }) async {
    final request = ++_request;
    final quote = await buildPriceQuote(
      container,
      product: product,
      packageId: packageId,
      languageCode: container.read(appLocaleProvider).languageCode,
      forSale: widget.forSale,
    );
    if (!mounted || request != _request) return;
    // Ready for the next scan: the box is empty again, the price stays.
    _search.clear();
    _searchFocus.unfocus();
    setState(() {
      _phase = _Phase.found;
      _quote = quote;
    });
    _armReset();
  }

  Future<void> _scan() async {
    final scanned = await scanOneBarcode(context);
    if (scanned == null || !mounted) return;
    await _submit(scanned);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final ctx = ref.watch(currencyContextProvider).value;
    final counter = widget.counter;

    final Widget result = switch (_phase) {
      _Phase.found => PriceQuoteView(
        key: ValueKey('price-check-result-${_quote!.product.id}'),
        quote: _quote!,
        large: counter,
      ),
      _Phase.matches => ListView.builder(
        key: const ValueKey('price-check-matches'),
        itemCount: _matches.length,
        itemBuilder: (context, index) {
          final product = _matches[index];
          final currency = ctx?.lookup(product.currencyCode);
          return ListTile(
            key: ValueKey('price-check-match-${product.id}'),
            title: Text(product.name),
            trailing: Text(
              product.priceMinor <= 0
                  ? l10n.priceCheckNoPrice
                  : formatMinor(
                      product.priceMinor,
                      decimals: currency?.decimalPlaces ?? 0,
                      locale: locale,
                      symbol: currency == null || currency.symbol.isEmpty
                          ? product.currencyCode
                          : currency.symbol,
                    ),
            ),
            onTap: () => _show(
              ProviderScope.containerOf(context, listen: false),
              product,
            ),
          );
        },
      ),
      _Phase.notFound => _Message(
        key: const ValueKey('price-check-not-found'),
        icon: Icons.search_off,
        text: l10n.priceCheckNotFound(
          isolateForRtl(l10n.localeName, _missing),
        ),
        large: counter,
      ),
      _Phase.idle => _Message(
        key: const ValueKey('price-check-idle'),
        icon: Icons.qr_code_scanner,
        text: counter ? l10n.priceCheckCounterPrompt : l10n.priceCheckIdle,
        hint: counter ? null : l10n.priceCheckIdleHint,
        large: counter,
      ),
    };

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('price-check-field'),
                  controller: _search,
                  focusNode: _searchFocus,
                  textInputAction: TextInputAction.search,
                  onChanged: _typed,
                  onSubmitted: _submit,
                  decoration: InputDecoration(
                    hintText: l10n.priceCheckSearchHint,
                    prefixIcon: const Icon(Icons.search),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    isDense: true,
                  ),
                ),
              ),
              if (featureOn(Feature.barcode)) ...[
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  key: const ValueKey('price-check-scan'),
                  tooltip: l10n.priceCheckScanCamera,
                  icon: const Icon(Icons.qr_code_scanner),
                  onPressed: _scan,
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: DefaultTextStyle.merge(
            style: TextStyle(color: theme.colorScheme.onSurface),
            child: result,
          ),
        ),
      ],
    );
  }
}

/// A line or two in the middle of the page: "scan a product", "not found".
class _Message extends StatelessWidget {
  const _Message({
    super.key,
    required this.icon,
    required this.text,
    this.hint,
    this.large = false,
  });

  final IconData icon;
  final String text;
  final String? hint;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: large ? 96 : 64,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              text,
              textAlign: TextAlign.center,
              style: large
                  ? theme.textTheme.headlineSmall
                  : theme.textTheme.titleMedium,
            ),
            if (hint != null) ...[
              const SizedBox(height: 8),
              Text(
                hint!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One product's prices: the name and the price big, then every level and
/// every package, then what the sale's customer pays. One scroll — a long
/// name, five levels and four packages are never cut.
class PriceQuoteView extends ConsumerWidget {
  const PriceQuoteView({super.key, required this.quote, this.large = false});

  final PriceQuote quote;

  /// The counter device: read from a step away.
  final bool large;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final currency = quote.currency;
    final symbol = currency == null || currency.symbol.isEmpty
        ? quote.currencyCode
        : currency.symbol;

    String money(int minor) => minor <= 0
        ? l10n.priceCheckNoPrice
        : formatMinor(
            minor,
            decimals: currency?.decimalPlaces ?? 0,
            locale: locale,
            symbol: symbol,
          );

    final baseName = quote.baseUnit.unitName;

    /// "Carton = 12 piece" for a package, the unit's own name otherwise.
    String unitLabel(PriceQuoteUnit unit) {
      final factor = unit.factorThousandths;
      if (factor == null) return unit.unitName ?? l10n.specialPriceBaseUnit;
      return l10n
          .priceCheckPackageContains(
            unit.unitName ?? '',
            formatQuantity(factor, locale: locale),
            baseName ?? '',
          )
          .trim();
    }

    final headline = quote.headlineUnit;
    final headlineUnitText = headline.factorThousandths != null
        ? unitLabel(headline)
        : headline.unitName;
    final customer = quote.customer;
    final manyLevels = quote.levels.length > 1;

    Widget priceRow(String label, int minor, {Widget? tag, Key? key}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: theme.textTheme.bodyLarge),
                    ?tag,
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    money(minor),
                    key: key,
                    maxLines: 1,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

    Widget section(String title, List<Widget> rows, {Key? key}) => Card(
      key: key,
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
            ...rows,
          ],
        ),
      ),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        if (!quote.product.isActive)
          Align(
            child: Chip(
              key: const ValueKey('price-check-inactive'),
              label: Text(l10n.inactiveBadge),
              visualDensity: VisualDensity.compact,
            ),
          ),
        Text(
          quote.product.name,
          key: const ValueKey('price-check-name'),
          textAlign: TextAlign.center,
          style:
              (large
                      ? theme.textTheme.headlineLarge
                      : theme.textTheme.headlineSmall)
                  ?.copyWith(fontWeight: FontWeight.bold),
        ),
        if (headlineUnitText != null && headlineUnitText.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            headlineUnitText,
            key: const ValueKey('price-check-unit'),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 12),
        // THE price: as large as the line allows, never cut.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            money(quote.headlineMinor),
            key: const ValueKey('price-check-price'),
            maxLines: 1,
            style:
                (large
                        ? theme.textTheme.displayLarge
                        : theme.textTheme.displayMedium)
                    ?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.primary,
                    ),
          ),
        ),
        for (final approx in quote.approx)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '≈ ${formatMinor(approx.amountMinor, decimals: approx.currency.decimalPlaces, locale: locale, symbol: approx.currency.symbol.isEmpty ? approx.currency.code : approx.currency.symbol)}',
              key: ValueKey('price-check-approx-${approx.currency.code}'),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (customer != null)
          section(
            l10n.priceCheckCustomerPrice(customer.name),
            key: const ValueKey('price-check-customer'),
            [
              if (customer.level != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    l10n.priceCheckCustomerLevel(
                      customer.level!.nameFor(locale),
                    ),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              for (final unit in quote.units)
                if (customer.priceOf(unit.packageId) case final price?)
                  priceRow(
                    unitLabel(unit),
                    price.priceMinor,
                    key: ValueKey(
                      'price-check-customer-${unit.packageId ?? 0}',
                    ),
                    tag: price.isSpecial
                        ? Text(
                            l10n.cartSpecialPrice,
                            key: ValueKey(
                              'price-check-special-${unit.packageId ?? 0}',
                            ),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.secondary,
                              fontWeight: FontWeight.bold,
                            ),
                          )
                        : null,
                  ),
            ],
          ),
        if (quote.hasTable && !manyLevels)
          // One level: a row per unit the product is sold by.
          section(
            l10n.priceCheckAllPrices,
            key: const ValueKey('price-check-table'),
            [
              for (final unit in quote.units)
                priceRow(
                  unitLabel(unit),
                  unit.retailMinor,
                  key: ValueKey('price-check-${unit.packageId ?? 0}-1'),
                ),
            ],
          ),
        if (manyLevels)
          // Several levels: a card per unit, a row per level.
          for (final unit in quote.units)
            section(
              quote.units.length > 1
                  ? unitLabel(unit)
                  : l10n.priceCheckAllPrices,
              key: ValueKey('price-check-unit-${unit.packageId ?? 0}'),
              [
                for (final level in quote.levels)
                  priceRow(
                    level.nameFor(locale),
                    unit.priceByLevel[level.id] ?? 0,
                    key: ValueKey(
                      'price-check-${unit.packageId ?? 0}-${level.id}',
                    ),
                  ),
              ],
            ),
      ],
    );
  }
}

/// Settings → Selling → "Price check": off until the shop turns it on.
class PriceCheckSettingTile extends ConsumerWidget {
  const PriceCheckSettingTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return SwitchListTile(
      key: const ValueKey('setting-price-check'),
      secondary: const Icon(Icons.price_check),
      title: Text(l10n.priceCheckTitle),
      subtitle: Text(l10n.priceCheckSettingHint),
      value: ref.watch(priceCheckEnabledProvider).value ?? false,
      onChanged: (on) => ref.read(priceCheckEnabledProvider.notifier).set(on),
    );
  }
}
