import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../app/di.dart';
import '../../common/app_router.dart';
import '../../common/crowd_button.dart';
import '../../common/crowd_tokens.dart';
import '../../common/platform_system_ui.dart';
import '../../core/app_health_diagnostics.dart';
import 'enter_code_sheet.dart';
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

  // Existence check state. While verifying, the camera stays open and a
  // "checking" hint shows at the bottom; if the room never appears on the
  // network within the grace window we surface "not found" inline and let the
  // user scan again instead of opening a dead event screen.
  bool _checking = false;
  bool _notFound = false;
  Timer? _checkTimer;
  // Last scanned payload, kept so the "try anyway" fallback can hand it to
  // the join handshake even when discovery never surfaced the room.
  CrowdJoinPayload? _pendingPayload;

  // How long to wait for the scanned room to surface in discovery before
  // declaring it not found. Covers beacon timing / mDNS TXT gaps.
  static const Duration _verifyWindow = Duration(seconds: 3);
  static const Duration _pollInterval = Duration(milliseconds: 150);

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
    _checkTimer?.cancel();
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

    // Only accept Crowd URL format: https://crowdapp.live/join/{code}
    // (with optional #s=<ssid>&p=<pass> offline hotspot fragment when enabled).
    final uri = Uri.tryParse(raw.trim());
    if (uri != null) {
      final payload = parseCrowdJoinPayload(
        uri,
        allowHotspotFragment: AppHealthDiagnostics.instance.qrHotspotEnabled,
      );
      if (payload != null) {
        _verifyAndReturn(payload);
        return;
      }
    }

    // Not a Crowd QR code — show invalid screen (replaces scanner in nav stack)
    Navigator.pushReplacement(context, appRoute(const InvalidQrScreen()));
  }

  /// Confirm the scanned room is actually live on the network before returning
  /// its code. Discovery keeps running while this screen is open (Group Mode
  /// stays in the stack holding the multicast lock), so the room surfaces in
  /// the discovered list if it exists. Private join-by-code rooms are included.
  void _verifyAndReturn(CrowdJoinPayload payload) {
    final searchCode = payload.code.trim().toUpperCase();
    _pendingPayload = payload;
    setState(() {
      _checking = true;
      _notFound = false;
    });

    if (_roomExists(searchCode) || payload.hasHotspot) {
      Navigator.pop<QrScanResult>(context, (
        code: payload.code,
        isQrScan: true,
        hotspotSsid: payload.hotspotSsid,
        hotspotPassphrase: payload.hotspotPassphrase,
      ));
      return;
    }

    final deadline = DateTime.now().add(_verifyWindow);
    _checkTimer?.cancel();
    _checkTimer = Timer.periodic(_pollInterval, (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_roomExists(searchCode)) {
        timer.cancel();
        Navigator.pop<QrScanResult>(context, (
          code: payload.code,
          isQrScan: true,
          hotspotSsid: payload.hotspotSsid,
          hotspotPassphrase: payload.hotspotPassphrase,
        ));
        return;
      }
      if (DateTime.now().isAfter(deadline)) {
        timer.cancel();
        setState(() {
          _checking = false;
          _notFound = true;
        });
        // Allow another scan attempt.
        _hasScanned = false;
      }
    });
  }

  bool _roomExists(String searchCode) {
    final rooms = ref.read(groupControllerProvider).discoveredRooms;
    for (final r in rooms) {
      final id = r.roomId.toUpperCase();
      if (id == searchCode || id == 'ROOM_$searchCode') return true;
    }
    return false;
  }

  Future<void> _enterCode() async {
    _checkTimer?.cancel();
    setState(() {
      _hasScanned = true;
      _checking = false;
      _notFound = false;
    });
    var joined = false;
    await EnterCodeSheet.show(
      context,
      onJoin: (code, _) async {
        joined = true;
        if (!mounted) return;
        Navigator.pop<QrScanResult>(context, (
          code: code,
          isQrScan: false,
          hotspotSsid: null,
          hotspotPassphrase: null,
        ));
      },
    );
    if (!joined && mounted) {
      setState(() => _hasScanned = false);
    }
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
                  child: _buildBottomStatus(l10n),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomStatus(AppLocalizations l10n) {
    if (_checking) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: CrowdTokens.dark.onHero,
              ),
            ),
            const SizedBox(width: CrowdTokens.s12),
            Flexible(
              child: Text(
                l10n.qrScanChecking,
                textAlign: TextAlign.center,
                style: CrowdTokens.body.copyWith(color: _onCamera),
              ),
            ),
          ],
        );
      }

      if (_notFound) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: CrowdTokens.dark.statusError.withValues(alpha: 0.20),
                borderRadius: BorderRadius.circular(CrowdTokens.r12),
                border: Border.all(
                  color: CrowdTokens.dark.statusError.withValues(alpha: 0.55),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 18,
                    color: CrowdTokens.dark.onHero,
                  ),
                  const SizedBox(width: CrowdTokens.s8),
                  Flexible(
                    child: Text(
                      l10n.qrScanNotFound,
                      textAlign: TextAlign.center,
                      style: CrowdTokens.body.copyWith(
                        color: CrowdTokens.dark.onHero,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: CrowdTokens.s12),
            // Discovery can lag behind a room that is actually reachable; let the
            // user fall through to the real join handshake instead of hard-failing.
            CrowdButton(
              label: l10n.qrScanTryAnyway,
              variant: CrowdButtonVariant.quiet,
              fillColor: CrowdTokens.dark.surface,
              onFillColor: CrowdTokens.dark.onHero,
              onTap: _pendingPayload == null
                  ? null
                  : () => Navigator.pop<QrScanResult>(
                        context,
                        (
                          code: _pendingPayload!.code,
                          isQrScan: true,
                          hotspotSsid: _pendingPayload!.hotspotSsid,
                          hotspotPassphrase:
                              _pendingPayload!.hotspotPassphrase,
                        ),
                      ),
            ),
            const SizedBox(height: CrowdTokens.s8),
            CrowdButton(
              label: l10n.enterCodeTitle,
              icon: Icons.dialpad_rounded,
              variant: CrowdButtonVariant.quiet,
              fillColor: CrowdTokens.dark.optionCard,
              onFillColor: CrowdTokens.dark.onHero,
              onTap: _enterCode,
            ),
          ],
        );
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.qrScanHint,
            textAlign: TextAlign.center,
            style: CrowdTokens.body.copyWith(color: CrowdTokens.dark.onHero),
          ),
          const SizedBox(height: CrowdTokens.s16),
          CrowdButton(
            label: l10n.enterCodeTitle,
            icon: Icons.dialpad_rounded,
            variant: CrowdButtonVariant.quiet,
            fillColor: CrowdTokens.dark.surface,
            onFillColor: CrowdTokens.dark.onHero,
            onTap: _enterCode,
          ),
        ],
      );
    }

  /// Readable Warm Sand ink over the live camera feed (`>= 72%` opacity).
  static final Color _onCamera = CrowdTokens.dark.onHero.withValues(
    alpha: 0.78,
  );
}
