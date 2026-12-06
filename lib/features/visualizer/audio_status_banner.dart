import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../common/crowd_tokens.dart';
import 'visualizer_overlay_theme.dart';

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
      duration: CrowdTokens.medium,
      child: IgnorePointer(
        ignoring: !_visible,
        child: Semantics(
          button: _visible,
          label: _tapHint(l10n),
          child: GestureDetector(
            onTap: _handleTap,
            child: Container(
            color: VisualizerOverlayTheme.backdrop,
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
                    child: Container(
                      padding: const EdgeInsets.all(CrowdTokens.s24),
                      decoration: BoxDecoration(
                        color: VisualizerOverlayTheme.cardFill,
                        borderRadius: BorderRadius.circular(
                          VisualizerOverlayTheme.cardRadius,
                        ),
                        border: Border.all(
                          color: VisualizerOverlayTheme.hairline,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.volume_off_rounded,
                            size: 48,
                            color: status == AudioStatusKind.silent
                                ? VisualizerOverlayTheme.statusWarn
                                : VisualizerOverlayTheme.statusError,
                          ),
                          const SizedBox(height: CrowdTokens.s16),
                          Text(
                            l10n.visNoAudio,
                            textAlign: TextAlign.center,
                            style: CrowdTokens.tileLabel.copyWith(
                              color: VisualizerOverlayTheme.text,
                            ),
                          ),
                          const SizedBox(height: CrowdTokens.s8),
                          Text(
                            _reason(l10n),
                            textAlign: TextAlign.center,
                            style: CrowdTokens.body.copyWith(
                              color: VisualizerOverlayTheme.textMuted,
                            ),
                          ),
                          const SizedBox(height: CrowdTokens.s24),
                          Text(
                            _tapHint(l10n),
                            textAlign: TextAlign.center,
                            style: CrowdTokens.tileMeta.copyWith(
                              color: VisualizerOverlayTheme.textMuted,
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
      ),
    ),
    );
  }
}
