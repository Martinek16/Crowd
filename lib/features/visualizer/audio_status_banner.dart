import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

/// Root cause of why the visualizer is not receiving live audio.
enum AudioStatusKind {
  ok,
  permissionDenied,
  permissionPermanentlyDenied,
  backendFailed,
  silent,
}

/// Minimal full-screen dimmed overlay shown when the visualizer is not
/// reacting to sound. Always reads "No audio detected" with a short reason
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

  String _reason() {
    switch (status) {
      case AudioStatusKind.ok:
        return '';
      case AudioStatusKind.permissionPermanentlyDenied:
        return 'Microphone is blocked. Enable it in Settings.';
      case AudioStatusKind.permissionDenied:
        return 'Microphone permission is needed.';
      case AudioStatusKind.backendFailed:
        return 'Microphone is being used by another app.';
      case AudioStatusKind.silent:
        return 'Play music nearby or move closer to the speaker.';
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
    return AnimatedOpacity(
      opacity: _visible ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 350),
      child: IgnorePointer(
        ignoring: !_visible,
        child: GestureDetector(
          onTap: _handleTap,
          child: Container(
            color: Colors.black.withValues(alpha: 0.7),
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.volume_off_rounded,
                    size: 48,
                    color: Colors.white38,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'No audio detected',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(
                      _reason(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Tap to hide for this session',
                    style: TextStyle(
                      color: Colors.white24,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
