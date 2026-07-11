import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';

/// First-run onboarding overlay for the visualizer. Styled to match
/// [AudioStatusBanner] — a dimmed full-screen panel with a centred icon,
/// title and one row per gesture.
///
/// A host (or solo user) sees how to change effects AND how to exit; a
/// joining guest only sees the exit gesture, since they have no control over
/// the effects. Tapping anywhere dismisses it.
class VisualizerIntroOverlay extends StatelessWidget {
  final bool isHost;
  final VoidCallback onDismiss;

  const VisualizerIntroOverlay({
    super.key,
    required this.isHost,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return GestureDetector(
      onTap: onDismiss,
      child: Container(
        color: Colors.black.withValues(alpha: 0.82),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                isHost ? l10n.introHostTitle : l10n.introGuestTitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 28),
              if (isHost) ...[
                _GestureRow(
                  icon: Icons.swipe_rounded,
                  text: l10n.introSwipeEffect,
                ),
                const SizedBox(height: 16),
              ],
              _GestureRow(
                icon: Icons.touch_app_rounded,
                text: l10n.introTapExit,
              ),
              const SizedBox(height: 32),
              Text(
                l10n.introTapToStart,
                style: const TextStyle(color: Colors.white38, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A single gesture explanation: a circular icon chip with a short label.
class _GestureRow extends StatelessWidget {
  final IconData icon;
  final String text;

  const _GestureRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 22, color: Colors.white70),
          ),
          const SizedBox(width: 16),
          Flexible(
            child: Text(
              text,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
