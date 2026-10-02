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
/// [c1]/[c2] are the user's palette, so the hero changes when they pick other
/// colours. All three phones show one colour — all of them on the same beat is
/// the point, and two colours across three phones read as out of sync. It is
/// whichever of the two stands further off the room: Mono's first colour is
/// the hero's own near-black, and lit in it the phones went blank.
///
/// A widget of its own rather than a decoration inside [HomeHero], because it
/// is the slot the looping video takes later: everything above it already
/// assumes a dark backdrop, so the swap is one line and no colour work.
///
/// Still, not animated (owner, 2026-09-29): Home carries no decorative motion.
/// A still layer is also painted once and cached by the [RepaintBoundary].
class HeroBackground extends StatelessWidget {
  const HeroBackground({super.key, required this.c1, required this.c2});

  final Color c1;
  final Color c2;

  /// Where the scene sits, as fractions of the slab's height: under the
  /// wordmark row and clear of the two-line headline at the bottom.
  static const double top = 0.12;
  static const double height = 0.55;

  /// The palette colour with the higher contrast against [room].
  @visibleForTesting
  Color screenColor(Color room) {
    double ratio(Color c) {
      final a = c.computeLuminance() + 0.05;
      final b = room.computeLuminance() + 0.05;
      return a > b ? a / b : b / a;
    }

    return ratio(c1) >= ratio(c2) ? c1 : c2;
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final lit = screenColor(t.heroBg);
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
                  c1: lit,
                  c2: lit,
                  room: t.heroBg,
                  light: t.onHero,
                  // Early in the first beat: the screens show c1 and the
                  // spill into the room is at full strength.
                  t: 0.1,
                  screen: BasicCutPainter(lit, lit, 0.1),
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
