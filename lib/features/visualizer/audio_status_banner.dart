import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../common/crowd_tokens.dart';

/// Root cause of why the visualizer is not receiving live audio.
enum AudioStatusKind {
  ok,
  permissionDenied,
  permissionPermanentlyDenied,
  backendFailed,
  silent,
}

/// Minimal full-screen dimmed overlay shown when the visualizer is not
/// reacting to sound. Always reads [AppLocalizations.visNoAudio] with a short reason
/// underneath explaining the diagnosed root cause.
///
/// Matches the legacy silence-overlay UX (slight dim, centred white text)
/// but adds a single subtitle line so the user understands WHY.
class AudioStatusBanner extends StatelessWidget {
  final AudioStatusKind status;
  final VoidCallback? onRetry;
  final VoidCallback? onDismiss;

  const AudioStatusBanner({
    super.key,
    required this.status,
    this.onRetry,
    this.onDismiss,
  });

  bool get _visible => status != AudioStatusKind.ok;

  String _reason(AppLocalizations l10n) {
    switch (status) {
      case AudioStatusKind.ok:
        return '';
      case AudioStatusKind.permissionPermanentlyDenied:
        return l10n.visNoAudioBlocked;
      case AudioStatusKind.permissionDenied:
        return l10n.visNoAudioPermission;
      case AudioStatusKind.backendFailed:
        return l10n.visNoAudioMicBusy;
      case AudioStatusKind.silent:
        return l10n.visNoAudioPlayMusic;
    }
  }

  /// What a tap does, in the words of [_handleTap].
  String _tapHint(AppLocalizations l10n) {
    switch (status) {
      case AudioStatusKind.permissionPermanentlyDenied:
        return l10n.visNoAudioTapSettings;
      case AudioStatusKind.permissionDenied:
        return l10n.visNoAudioTapAllow;
      case AudioStatusKind.backendFailed:
        return l10n.visNoAudioTapRetry;
      case AudioStatusKind.silent:
      case AudioStatusKind.ok:
        return l10n.visNoAudioTapHide;
    }
  }

  Future<void> _handleTap() async {
    switch (status) {
      case AudioStatusKind.permissionPermanentlyDenied:
        await openAppSettings();
        break;
      case AudioStatusKind.permissionDenied:
        final result = await Permission.microphone.request();
        if (result.isGranted) onRetry?.call();
        break;
      case AudioStatusKind.backendFailed:
        onRetry?.call();
        break;
      case AudioStatusKind.silent:
        onDismiss?.call();
        break;
      case AudioStatusKind.ok:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final pad = MediaQuery.paddingOf(context);
    final viewPad = MediaQuery.viewPaddingOf(context);
    return AnimatedOpacity(
      opacity: _visible ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 350),
      child: IgnorePointer(
        ignoring: !_visible,
        child: GestureDetector(
          onTap: _handleTap,
          child: Container(
            color: Colors.black.withValues(alpha: 0.7),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                math.max(pad.left, viewPad.left),
                math.max(pad.top, viewPad.top),
                math.max(pad.right, viewPad.right),
                math.max(pad.bottom, viewPad.bottom),
              ),
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: CrowdTokens.s24,
                    vertical: CrowdTokens.s16,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: CrowdTokens.maxPageWidth,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.volume_off_rounded,
                          size: 48,
                          color: Colors.white38,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          l10n.visNoAudio,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _reason(l10n),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          _tapHint(l10n),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
