import 'package:flutter/material.dart';
import '../../common/crowd_tokens.dart';
import '../../l10n/app_localizations.dart';

/// First-run onboarding overlay for the visualizer: a dimmed full-screen panel
/// with a title and one row per gesture.
///
/// A host (or solo user) sees how to change effects AND how to exit; a
/// joining guest only sees the exit gesture, since they have no control over
/// the effects. Tapping anywhere dismisses it.
///
/// Always on the hero's near-black with its cream ink, in either theme: it
/// sits over the show, which is dark by definition. Geist, like every other
/// surface since the redesign — it was the platform font in pure white.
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
    final t = CrowdTokens.of(context);
    return GestureDetector(
      onTap: onDismiss,
      child: Container(
        color: t.heroBg.withValues(alpha: 0.9),
        padding: const EdgeInsets.symmetric(horizontal: CrowdTokens.s32),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                isHost ? l10n.introHostTitle : l10n.introGuestTitle,
                textAlign: TextAlign.center,
                style: CrowdTokens.tileTitle.copyWith(color: t.onHero),
              ),
              const SizedBox(height: CrowdTokens.s24),
              if (isHost) ...[
                _GestureRow(
                  icon: Icons.swipe_rounded,
                  text: l10n.introSwipeEffect,
                ),
                const SizedBox(height: CrowdTokens.s16),
              ],
              _GestureRow(
                icon: Icons.touch_app_rounded,
                text: l10n.introTapExit,
              ),
              const SizedBox(height: CrowdTokens.s32),
              Text(
                l10n.introTapToStart,
                textAlign: TextAlign.center,
                style: CrowdTokens.tileMeta.copyWith(
                  color: t.onHero.withValues(alpha: 0.6),
                ),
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
    final t = CrowdTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: t.onHero.withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 22, color: t.onHero),
        ),
        const SizedBox(width: CrowdTokens.s16),
        Flexible(
          child: Text(
            text,
            style: CrowdTokens.body.copyWith(color: t.onHero),
          ),
        ),
      ],
    );
  }
}
