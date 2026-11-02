import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../app/di.dart';
import '../../common/crowd_tokens.dart';
import '../../common/app_router.dart';
import 'invalid_qr_screen.dart';

class QRScannerScreen extends ConsumerStatefulWidget {
  const QRScannerScreen({super.key});

  @override
  ConsumerState<QRScannerScreen> createState() => _QRScannerScreenState();
}

class _QRScannerScreenState extends ConsumerState<QRScannerScreen> {
  final MobileScannerController _controller = MobileScannerController();
  bool _hasScanned = false;

  // Existence check state. While verifying, the camera stays open and a
  // "checking" hint shows at the bottom; if the room never appears on the
  // network within the grace window we surface "not found" inline and let the
  // user scan again instead of opening a dead event screen.
  bool _checking = false;
  bool _notFound = false;
  Timer? _checkTimer;
  // Last scanned code, kept so the "try anyway" fallback can hand it to the
  // join handshake even when discovery never surfaced the room.
  String? _pendingCode;

  // How long to wait for the scanned room to surface in discovery before
  // declaring it not found. Covers beacon timing / mDNS TXT gaps.
  static const Duration _verifyWindow = Duration(seconds: 3);
  static const Duration _pollInterval = Duration(milliseconds: 150);

  @override
  void dispose() {
    _checkTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_hasScanned) return;
    final barcodes = capture.barcodes;
    if (barcodes.isEmpty) return;

    final raw = barcodes.first.rawValue;
    if (raw == null || raw.isEmpty) return;

    _hasScanned = true;

    // Only accept Crowd URL format: https://.../join/{code}
    // Raw alphanumeric strings (product codes, other QRs) are rejected.
    final uri = Uri.tryParse(raw.trim());
    if (uri != null &&
        uri.pathSegments.length >= 2 &&
        uri.pathSegments[0] == 'join') {
      final code = uri.pathSegments[1].toUpperCase();
      if (RegExp(r'^[A-Z0-9]{4,12}$').hasMatch(code)) {
        _verifyAndReturn(code);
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
  void _verifyAndReturn(String code) {
    final searchCode = code.trim().toUpperCase();
    _pendingCode = code;
    setState(() {
      _checking = true;
      _notFound = false;
    });

    if (_roomExists(searchCode)) {
      Navigator.pop(context, code);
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
        Navigator.pop(context, code);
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Black system navigation bar + light icons to match the camera view.
    // Only applies while this screen is on top; the app's top-level
    // AnnotatedRegion restores the light surface bar when it pops.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.black,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            MobileScanner(controller: _controller, onDetect: _onDetect),
            // Top bar
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(
                          Icons.arrow_back_ios_new_rounded,
                          color: CrowdTokens.light.onHero,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          l10n.qrScanTitle,
                          textAlign: TextAlign.center,
                          style: CrowdTokens.tileLabel.copyWith(
                            color: CrowdTokens.light.onHero,
                          ),
                        ),
                      ),
                      const SizedBox(width: 48),
                    ],
                  ),
                ),
              ),
            ),
            // Bottom hint / status
            Positioned(
              left: 24,
              right: 24,
              bottom: MediaQuery.of(context).padding.bottom + 40,
              child: _buildBottomStatus(l10n),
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
              color: CrowdTokens.light.onHero,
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
              color: CrowdTokens.light.error.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(CrowdTokens.r8),
              border: Border.all(
                color: CrowdTokens.light.error.withValues(alpha: 0.5),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 18,
                  color: CrowdTokens.light.onHero,
                ),
                const SizedBox(width: CrowdTokens.s8),
                Flexible(
                  child: Text(
                    l10n.qrScanNotFound,
                    textAlign: TextAlign.center,
                    style: CrowdTokens.body.copyWith(
                      color: CrowdTokens.light.onHero,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Discovery can lag behind a room that is actually reachable; let the
          // user fall through to the real join handshake instead of hard-failing.
          TextButton(
            onPressed: _pendingCode == null
                ? null
                : () => Navigator.pop(context, _pendingCode),
            style: TextButton.styleFrom(
              backgroundColor: CrowdTokens.light.onHero.withValues(alpha: 0.12),
              foregroundColor: CrowdTokens.light.onHero,
              padding: const EdgeInsets.symmetric(
                horizontal: CrowdTokens.s24,
                vertical: CrowdTokens.s12,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(CrowdTokens.r8),
              ),
            ),
            child: Text(
              l10n.qrScanTryAnyway,
              style: CrowdTokens.tileLabel.copyWith(
                color: CrowdTokens.light.onHero,
              ),
            ),
          ),
        ],
      );
    }

    return Text(
      l10n.qrScanHint,
      textAlign: TextAlign.center,
      style: CrowdTokens.body.copyWith(color: _onCamera),
    );
  }

  /// The quieter of the two inks allowed over the camera feed. The tokens carry
  /// no muted colour for a dark backdrop — `textMuted` is tuned for the sand
  /// canvas and disappears here — so the hero ink is dimmed instead.
  static final Color _onCamera = CrowdTokens.light.onHero.withValues(
    alpha: 0.7,
  );
}
