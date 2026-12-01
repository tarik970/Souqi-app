import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/utils/barcode.dart';
import '../../core/utils/normalize.dart';
import '../../core/utils/voucher_format.dart';
import '../../l10n/generated/app_localizations.dart';
import '../invoice/invoice_providers.dart';

/// What became of one scanned value.
enum ScanOutcome { added, duplicate, ignored }

/// The cards scanned so far, each once.
///
/// Pure: no camera here, so the "same card twice" rule is unit-tested. Two
/// scans are the same card when their codes are equal after [normalizeCode],
/// exactly as in a pasted list.
class ScanCollector {
  ScanCollector([Iterable<String> initial = const []]) {
    for (final code in initial) {
      add(code);
    }
  }

  final List<String> _codes = [];
  final Set<String> _seen = {};

  /// In scan order.
  List<String> get codes => List.unmodifiable(_codes);

  int get count => _codes.length;

  /// The last card added, masked — the only form shown on screen.
  String? get lastMasked => _codes.isEmpty ? null : maskCode(_codes.last);

  ScanOutcome add(String? raw) {
    final code = raw?.trim() ?? '';
    final normalized = normalizeCode(code);
    if (normalized.isEmpty) return ScanOutcome.ignored;
    if (!_seen.add(normalized)) return ScanOutcome.duplicate;
    _codes.add(code);
    return ScanOutcome.added;
  }
}

/// Scans cards one by one with the camera — the QR code or barcode printed
/// on each card. Every new card gets a beep, a vibration and a running
/// count; a card scanned twice is counted once.
///
/// Pops the list of scanned codes (also on the back button, so a batch of
/// scans is never thrown away by a slip of the thumb). The codes go straight
/// back to the "load codes" page, which shows only their masked preview.
class CodeScanScreen extends ConsumerStatefulWidget {
  const CodeScanScreen({super.key, this.initial = const []})
      : single = false,
        productBarcode = false;

  /// ONE code, popped as a String. With [productBarcode] (the product form,
  /// the sale screen) the read is a retail barcode and is only accepted
  /// once CONFIRMED (see [BarcodeScanFilter]); it pops in its canonical
  /// form ([normalizeBarcode]). Without it (a license or recovery QR code)
  /// the first value read pops exactly as read, trimmed.
  const CodeScanScreen.single({super.key, this.productBarcode = false})
      : initial = const [],
        single = true;

  /// Cards scanned in an earlier visit to this screen.
  final List<String> initial;

  final bool single;

  final bool productBarcode;

  @override
  ConsumerState<CodeScanScreen> createState() => _CodeScanScreenState();
}

/// Opens the camera for one PRODUCT barcode; null when the seller backs
/// out. The value comes back normalized ([normalizeBarcode]).
Future<String?> scanOneBarcode(BuildContext context) =>
    Navigator.of(context).push(
      MaterialPageRoute<String>(
        builder: (_) => const CodeScanScreen.single(productBarcode: true),
      ),
    );

/// Opens the camera for one code of any kind (a license or recovery QR
/// code), returned as read; null when the user backs out.
Future<String?> scanOneCode(BuildContext context) =>
    Navigator.of(context).push(
      MaterialPageRoute<String>(builder: (_) => const CodeScanScreen.single()),
    );

/// The symbologies a product barcode may be read in: retail codes and QR.
/// Fewer formats, fewer false readings of something that only looks like a
/// barcode (a Codabar or a DataMatrix in the corner of a box).
const productBarcodeFormats = <BarcodeFormat>[
  BarcodeFormat.ean13,
  BarcodeFormat.ean8,
  BarcodeFormat.upcA,
  BarcodeFormat.upcE,
  BarcodeFormat.code128,
  BarcodeFormat.code39,
  BarcodeFormat.itf14,
  BarcodeFormat.qrCode,
];

/// The scanner package's format as the normalizer knows it; null for one
/// that is not read for products.
BarcodeSymbology? symbologyOf(BarcodeFormat format) => switch (format) {
      BarcodeFormat.ean13 => BarcodeSymbology.ean13,
      BarcodeFormat.ean8 => BarcodeSymbology.ean8,
      BarcodeFormat.upcA => BarcodeSymbology.upcA,
      BarcodeFormat.upcE => BarcodeSymbology.upcE,
      BarcodeFormat.code128 => BarcodeSymbology.code128,
      BarcodeFormat.code39 => BarcodeSymbology.code39,
      BarcodeFormat.itf14 ||
      BarcodeFormat.itf2of5 ||
      BarcodeFormat.itf2of5WithChecksum =>
        BarcodeSymbology.itf,
      BarcodeFormat.qrCode => BarcodeSymbology.qr,
      _ => null,
    };

class _CodeScanScreenState extends ConsumerState<CodeScanScreen> {
  late final ScanCollector _collector = ScanCollector(widget.initial);
  late final MobileScannerController _controller = widget.productBarcode
      ? MobileScannerController(
          // EVERY frame is reported (a few times a second): a value is
          // only taken when two reads in a row agree, see [_filter].
          detectionSpeed: DetectionSpeed.normal,
          detectionTimeoutMs: 100,
          formats: productBarcodeFormats,
          // Android's default is 640x480 — too coarse for the thin bars of
          // an EAN-13 held at arm's length, which is how digits get lost.
          cameraResolution: const Size(1280, 720),
        )
      : MobileScannerController(
          // One report per card held in front of the camera, not thirty a
          // second.
          detectionSpeed: DetectionSpeed.noDuplicates,
        );
  final BarcodeScanFilter _filter = BarcodeScanFilter();
  final Stopwatch _clock = Stopwatch()..start();
  bool _lastWasDuplicate = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _done = false;

  void _onDetect(BarcodeCapture capture) {
    if (!mounted) return;
    if (widget.single && widget.productBarcode) {
      if (_done) return;
      final code = _filter.offerFrame(
        [
          for (final barcode in capture.barcodes)
            (barcode.rawValue, symbologyOf(barcode.format)),
        ],
        _clock.elapsed,
      );
      if (code == null) return;
      _done = true;
      ref.read(nativeBridgeProvider).beep();
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(code);
      return;
    }
    if (widget.single) {
      if (_done) return;
      for (final barcode in capture.barcodes) {
        final value = barcode.rawValue?.trim() ?? '';
        if (normalizeCode(value).isEmpty) continue;
        _done = true;
        ref.read(nativeBridgeProvider).beep();
        HapticFeedback.mediumImpact();
        Navigator.of(context).pop(value);
        return;
      }
      return;
    }
    var added = false;
    var duplicate = false;
    for (final barcode in capture.barcodes) {
      switch (_collector.add(barcode.rawValue)) {
        case ScanOutcome.added:
          added = true;
        case ScanOutcome.duplicate:
          duplicate = true;
        case ScanOutcome.ignored:
          break;
      }
    }
    if (!added && !duplicate) return;
    if (added) {
      ref.read(nativeBridgeProvider).beep();
      HapticFeedback.mediumImpact();
    } else {
      // Felt, not heard: the beep means "one more card".
      HapticFeedback.heavyImpact();
    }
    setState(() => _lastWasDuplicate = !added);
  }

  void _finish() => Navigator.of(context).pop(_collector.codes);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    final last = _collector.lastMasked;

    if (widget.single) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.scanBarcodeTitle)),
        body: Column(
          children: [
            Expanded(
              child: widget.productBarcode
                  ? _ProductScanView(
                      controller: _controller,
                      onDetect: _onDetect,
                    )
                  : MobileScanner(
                      controller: _controller,
                      onDetect: _onDetect,
                      errorBuilder: (context, error) => Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(
                            l10n.scanCameraError,
                            key: const ValueKey('scan-error'),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
            ),
            Material(
              elevation: 8,
              color: theme.colorScheme.surface,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        widget.productBarcode
                            ? l10n.scanBarcodeFrameHint
                            : l10n.scanBarcodeHint,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: theme.colorScheme.outline),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        key: const ValueKey('scan-cancel'),
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(l10n.cancel),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return PopScope<List<String>>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.scanTitle)),
        body: Column(
          children: [
            Expanded(
              child: MobileScanner(
                controller: _controller,
                onDetect: _onDetect,
                errorBuilder: (context, error) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      l10n.scanCameraError,
                      key: const ValueKey('scan-error'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ),
            Material(
              elevation: 8,
              color: theme.colorScheme.surface,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        l10n.scanCount(formatMinor(
                          _collector.count,
                          decimals: 0,
                          locale: locale,
                        )),
                        key: const ValueKey('scan-count'),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _lastWasDuplicate
                            ? l10n.scanDuplicate
                            : last ?? l10n.scanHint,
                        textAlign: TextAlign.center,
                        textDirection: _lastWasDuplicate || last == null
                            ? null
                            : TextDirection.ltr,
                        style: TextStyle(
                          color: _lastWasDuplicate
                              ? theme.colorScheme.error
                              : theme.colorScheme.outline,
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        key: const ValueKey('scan-done'),
                        onPressed: _finish,
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text(l10n.done),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The camera for one product barcode: a FRAME in the middle (only codes
/// inside it are read, so the barcode of the next packet on the counter is
/// not), tap to focus, and a light button for a dark shop.
class _ProductScanView extends StatelessWidget {
  const _ProductScanView({required this.controller, required this.onDetect});

  final MobileScannerController controller;
  final void Function(BarcodeCapture capture) onDetect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        // Wide and low, like a retail barcode; never taller than 40 % of
        // the view so a phone held sideways still has a margin.
        final width = size.width * 0.84;
        final height = (width * 0.5).clamp(80.0, size.height * 0.4);
        final window = Rect.fromCenter(
          center: size.center(Offset.zero),
          width: width,
          height: height,
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(
              controller: controller,
              onDetect: onDetect,
              scanWindow: window,
              tapToFocus: true,
              errorBuilder: (context, error) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    l10n.scanCameraError,
                    key: const ValueKey('scan-error'),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
            ScanWindowOverlay(
              controller: controller,
              scanWindow: window,
              borderColor: Colors.white,
              borderWidth: 3,
              borderRadius: BorderRadius.circular(12),
              color: const Color(0x99000000),
            ),
            PositionedDirectional(
              top: 12,
              end: 12,
              child: _TorchButton(controller: controller),
            ),
          ],
        );
      },
    );
  }
}

/// Switches the phone's light on and off; hidden on a phone without one.
class _TorchButton extends StatelessWidget {
  const _TorchButton({required this.controller});

  final MobileScannerController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ValueListenableBuilder<MobileScannerState>(
      valueListenable: controller,
      builder: (context, state, _) {
        if (!state.isInitialized ||
            !state.isRunning ||
            state.torchState == TorchState.unavailable) {
          return const SizedBox.shrink();
        }
        final on = state.torchState == TorchState.on;
        return IconButton.filled(
          key: const ValueKey('scan-torch'),
          iconSize: 28,
          padding: const EdgeInsets.all(14),
          tooltip: on ? l10n.scanTorchOff : l10n.scanTorchOn,
          style: IconButton.styleFrom(
            backgroundColor: on ? Colors.amber : const Color(0xCC000000),
            foregroundColor: on ? Colors.black : Colors.white,
          ),
          onPressed: controller.toggleTorch,
          icon: Icon(on ? Icons.flashlight_on : Icons.flashlight_off),
        );
      },
    );
  }
}
