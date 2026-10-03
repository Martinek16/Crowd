import 'package:flutter/material.dart';
import '../../../common/crowd_tokens.dart';
import '../../../common/models.dart' show EffectStyle;
import '../../settings/setup_cards.dart'
    show BasicCutPainter, CrowdScenePainter;

/// The hero's backdrop: the app's own picture — three phones held up in a dark
/// room, lit in the user's colours on the same beat — with the bottom of the
/// slab faded back to the base so the headline stays on a flat field.
///
/// It replaced three blurred blobs in the cards' accents (owner, 2026-10-02):
/// an abstract glow said nothing about phones, light or a crowd, while the
/// headline over it claims exactly that. The painter is Setup's
/// [CrowdScenePainter], so the two pages draw phones the same way.
///
/// [color] is one of the user's palette colours (see [heroLitColor]), so the
/// hero changes when they pick others. All three phones show it — all of them
/// on the same beat is the point, and two colours across three phones read as
/// out of sync.
///
/// A widget of its own rather than a decoration inside [HomeHero], because it
/// is the slot the looping video takes later: everything above it already
/// assumes a dark backdrop, so the swap is one line and no colour work.
///
/// Still, not animated (owner, 2026-09-29): Home carries no decorative motion.
/// A still layer is also painted once and cached by the [RepaintBoundary].
class HeroBackground extends StatelessWidget {
  const HeroBackground({super.key, required this.color});

  final Color color;

  /// Where the scene sits, as fractions of the slab's height: under the
  /// wordmark row and clear of the two-line headline at the bottom.
  static const double top = 0.12;
  static const double height = 0.55;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: t.heroBg),
            Positioned(
              left: 0,
              right: 0,
              top: box.maxHeight * top,
              height: box.maxHeight * height,
              child: CustomPaint(
                painter: CrowdScenePainter(
                  style: EffectStyle.basic,
                  c1: color,
                  c2: color,
                  room: t.heroBg,
                  light: t.onHero,
                  // Early in the first beat: the screens show c1 and the
                  // spill into the room is at full strength.
                  t: 0.1,
                  screen: BasicCutPainter(color, color, 0.1),
                ),
              ),
            ),
            // The headline sits on the bottom third of the slab, so the bottom
            // third has to be the base colour whatever the scene is doing.
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [t.heroBg.withValues(alpha: 0), t.heroBg],
                  stops: const [0.5, 0.8],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// WCAG contrast ratio of [a] against [b], 1…21.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance() + 0.05;
  final lb = b.computeLuminance() + 0.05;
  return la > lb ? la / lb : lb / la;
}

/// The palette colour the hero's phones are lit in: the one that stands
/// furthest off [room]. Mono's first colour is the hero's own near-black, and
/// lit in it the phones went blank.
Color heroLitColor(List<Color> palette, Color room) => palette.reduce(
  (a, b) => contrastRatio(a, room) >= contrastRatio(b, room) ? a : b,
);
