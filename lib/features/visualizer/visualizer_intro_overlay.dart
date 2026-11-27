import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../common/crowd_tokens.dart';
import '../../l10n/app_localizations.dart';
import 'visualizer_overlay_theme.dart';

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
    final pad = MediaQuery.paddingOf(context);
    final viewPad = MediaQuery.viewPaddingOf(context);
    return GestureDetector(
      onTap: onDismiss,
      child: Container(
        color: VisualizerOverlayTheme.backdrop,
        padding: EdgeInsets.fromLTRB(
          math.max(pad.left, viewPad.left) + CrowdTokens.s32,
          math.max(pad.top, viewPad.top),
          math.max(pad.right, viewPad.right) + CrowdTokens.s32,
          math.max(pad.bottom, viewPad.bottom),
        ),
        child: Center(
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: CrowdTokens.maxPageWidth,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      isHost ? l10n.introHostTitle : l10n.introGuestTitle,
                      textAlign: TextAlign.center,
                      style: CrowdTokens.tileTitle.copyWith(
                        color: VisualizerOverlayTheme.text,
                      ),
                    ),
                    const SizedBox(height: CrowdTokens.s24),
                    _GestureRow(
                      icon: Icons.touch_app_rounded,
                      text: l10n.introTapExit,
                    ),
                    const SizedBox(height: CrowdTokens.s32),
                    Text(
                      l10n.introTapToStart,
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
          child: Text(text, style: CrowdTokens.body.copyWith(color: t.onHero)),
        ),
      ],
    );
  }
}
