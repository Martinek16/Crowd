import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../common/crowd_tokens.dart';
import '../../../core/app_health_diagnostics.dart';

/// The hero's backdrop: a modern, vibrant animated gradient.
class HeroBackground extends StatefulWidget {
  const HeroBackground({super.key, required this.color});

  final Color color;

  @override
  State<HeroBackground> createState() => _HeroBackgroundState();
}

class _HeroBackgroundState extends State<HeroBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  int _lastJankCheckMs = 0;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    if (!AppHealthDiagnostics.instance.shouldPauseHomeAnimation) {
      _ctrl.repeat();
    } else {
      AppHealthDiagnostics.instance.animPausedForJank = true;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final jankPause = AppHealthDiagnostics.instance.shouldPauseHomeAnimation;
    final disableAnimations =
        MediaQuery.disableAnimationsOf(context) || jankPause;
    if (jankPause) {
      AppHealthDiagnostics.instance.animPausedForJank = true;
    }
    if (disableAnimations && _ctrl.isAnimating) {
      _ctrl.stop();
    } else if (!disableAnimations && !_ctrl.isAnimating) {
      _ctrl.repeat();
    }
    
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        if (_ctrl.isAnimating) {
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (nowMs - _lastJankCheckMs >= 1000) {
            _lastJankCheckMs = nowMs;
            if (AppHealthDiagnostics.instance.shouldPauseHomeAnimation) {
              AppHealthDiagnostics.instance.animPausedForJank = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _ctrl.isAnimating) _ctrl.stop();
              });
            }
          }
        }
        final angle = _ctrl.value * 2 * math.pi;
        return Stack(
          fit: StackFit.expand,
          children: [
            // Full bleed: the backdrop covers everything it is given — status
            // bar, wordmark, headline and the space behind the sheet — so the
            // looping video that replaces it later is one full-screen layer.
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment(math.cos(angle), math.sin(angle)),
                  end: Alignment(-math.cos(angle), -math.sin(angle)),
                  colors: [
                    widget.color.withValues(alpha: 0.9),
                    t.heroBg,
                    widget.color.withValues(alpha: 0.45),
                    t.heroBg,
                  ],
                  stops: const [0.0, 0.4, 0.7, 1.0],
                ),
              ),
            ),
            // Legibility scrim only, not a fade-out: light under the status
            // bar icons, deeper where the headline sits.
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    t.heroBg.withValues(alpha: 0.35),
                    t.heroBg.withValues(alpha: 0),
                    t.heroBg.withValues(alpha: 0.55),
                  ],
                  stops: const [0.0, 0.25, 1.0],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// WCAG contrast ratio of [a] against [b], 1…21.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance() + 0.05;
  final lb = b.computeLuminance() + 0.05;
  return la > lb ? la / lb : lb / la;
}

/// The palette colour the hero's backdrop uses: the one that stands
/// furthest off [room].
Color heroLitColor(List<Color> palette, Color room) => palette.reduce(
  (a, b) => contrastRatio(a, room) >= contrastRatio(b, room) ? a : b,
);
