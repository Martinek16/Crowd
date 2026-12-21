import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../common/app_router.dart';
import '../../common/crowd_tokens.dart';
import '../../common/platform_system_ui.dart';
import '../../core/app_health_diagnostics.dart';
import 'invalid_qr_screen.dart';
import 'join_code.dart';

typedef QrScanResult = ({
  String code,
  bool isQrScan,
  String? hotspotSsid,
  String? hotspotPassphrase,
});

class QRScannerScreen extends ConsumerStatefulWidget {
  const QRScannerScreen({super.key, this.scannerBuilder});

  /// Optional builder replacing the live [MobileScanner] in headless tests.
  final WidgetBuilder? scannerBuilder;

  @override
  ConsumerState<QRScannerScreen> createState() => _QRScannerScreenState();
}

class _QRScannerScreenState extends ConsumerState<QRScannerScreen> {
  late final MobileScannerController? _controller =
      widget.scannerBuilder == null ? MobileScannerController() : null;
  bool _cameraReady = false;
  bool _hasScanned = false;

  @override
  void initState() {
    super.initState();
    _controller?.addListener(_onControllerChanged);
  }

  void _onControllerChanged() {
    if (_cameraReady) return;
    if (_controller?.value.isRunning == true && mounted) {
      setState(() => _cameraReady = true);
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onControllerChanged);
    _controller?.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_hasScanned) return;
    final barcodes = capture.barcodes;
    if (barcodes.isEmpty) return;

    final raw = barcodes.first.rawValue;
    if (raw == null || raw.isEmpty) return;

    _hasScanned = true;

    // Accept Crowd URL formats: https://crowdapp.live/join/{code} or
    // crowd://join/{code} (with optional offline hotspot fragment).
    final uri = Uri.tryParse(raw.trim());
    if (uri != null) {
      final payload = parseCrowdJoinPayload(
        uri,
        allowHotspotFragment: AppHealthDiagnostics.instance.qrHotspotEnabled,
      );
      if (payload != null) {
        HapticFeedback.mediumImpact();
        unawaited(_controller?.stop());
        Navigator.pop<QrScanResult>(context, (
          code: payload.code,
          isQrScan: true,
          hotspotSsid: payload.hotspotSsid,
          hotspotPassphrase: payload.hotspotPassphrase,
        ));
        return;
      }
    }

    // Not a Crowd QR code — show invalid screen (replaces scanner in nav stack)
    unawaited(_controller?.stop());
    Navigator.pushReplacement(context, appRoute(const InvalidQrScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Warm Charcoal system navigation bar + light icons to match the camera view.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: platformOverlayStyle(
        iconBrightness: Brightness.light,
        androidNavBarColor: CrowdTokens.dark.bg,
      ),
      child: Scaffold(
        backgroundColor: CrowdTokens.dark.bg,
        body: Stack(
          children: [
            widget.scannerBuilder?.call(context) ??
                AnimatedOpacity(
                  opacity: _cameraReady ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  child: MobileScanner(
                    controller: _controller,
                    onDetect: _onDetect,
                  ),
                ),
            // Top & bottom matte scrims keep header and controls readable over
            // bright lights or screens in the live camera feed.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 140,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        CrowdTokens.dark.bg.withValues(alpha: 0.78),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 220,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        CrowdTokens.dark.bg.withValues(alpha: 0.86),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Top bar (capped at CrowdTokens.maxPageWidth on tablets/foldables)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: CrowdTokens.maxPageWidth,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: MaterialLocalizations.of(context)
                                .backButtonTooltip,
                            onPressed: () => Navigator.pop(context),
                            icon: Icon(
                              Icons.arrow_back_rounded,
                              color: CrowdTokens.dark.onHero,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              l10n.qrScanTitle,
                              textAlign: TextAlign.center,
                              style: CrowdTokens.tileLabel.copyWith(
                                color: CrowdTokens.dark.onHero,
                              ),
                            ),
                          ),
                          if (_controller != null)
                            ValueListenableBuilder<MobileScannerState>(
                              valueListenable: _controller,
                              builder: (context, state, _) {
                                final on = state.torchState == TorchState.on;
                                return IconButton(
                                  tooltip: l10n.settingsTorch,
                                  onPressed: () =>
                                      unawaited(_controller.toggleTorch()),
                                  icon: Icon(
                                    on
                                        ? Icons.flashlight_on_rounded
                                        : Icons.flashlight_off_rounded,
                                    color: on
                                        ? CrowdTokens.dark.accentStart
                                        : CrowdTokens.dark.onHero,
                                  ),
                                );
                              },
                            )
                          else
                            const SizedBox(width: 48),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Bottom hint / status (capped at CrowdTokens.maxPageWidth)
            Positioned(
              left: 24,
              right: 24,
              bottom: MediaQuery.of(context).padding.bottom + 40,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: CrowdTokens.maxPageWidth,
                  ),
                  child: Text(
                    l10n.qrScanHint,
                    textAlign: TextAlign.center,
                    style: CrowdTokens.body.copyWith(
                      color: CrowdTokens.dark.onHero,
                    ),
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
