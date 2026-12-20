import 'package:flutter/material.dart';

import 'hero_background.dart';
import 'home_loop.dart';
import 'home_palette.dart';

/// The Start card's picture: an audience with its hands up, printed in one
/// light ink on the card's own colour. Every few seconds a beam of light passes
/// over it.
///
/// Only the lit parts of the photo are drawn, so it takes the colour of any
/// palette, and it thins out to nothing where the title starts.
class HomeWave extends StatefulWidget {
  const HomeWave({super.key, this.opacity = 1});

  final double opacity;

  @override
  State<HomeWave> createState() => _HomeWaveState();
}

class _HomeWaveState extends State<HomeWave>
    with SingleTickerProviderStateMixin, HomeLoop {
  /// Seconds between beams (a whole number per loop) and for one to cross.
  static const double _every = 6, _cross = 2.6;

  /// Half the beam's width, as a share of the card.
  static const double _beam = 0.34;

  /// How much of the print shows outside the beam.
  static const double _rest = 0.5;

  /// Brightness becomes opacity; the colour is always the ink. Red counts most
  /// because the photo is lit red.
  static final ColorFilter _print = ColorFilter.matrix([
    0, 0, 0, 0, HomePalette.ink.r * 255, //
    0, 0, 0, 0, HomePalette.ink.g * 255, //
    0, 0, 0, 0, HomePalette.ink.b * 255, //
    0.6, 0.6, 0, 0, -24, //
  ]);

  Shader _light(Rect rect) {
    // From fully outside on the left to fully outside on the right.
    final p = (((loop.isAnimating ? seconds : 0) % _every) / _cross).clamp(
      0.0,
      1.0,
    );
    final x = -_beam + p * (1 + 2 * _beam);
    Color a(double v) => Colors.white.withValues(alpha: v);
    return LinearGradient(
      // Leaning, like a moving head over a floor.
      begin: Alignment(2 * (x - _beam) - 1, -0.35),
      end: Alignment(2 * (x + _beam) - 1, 0.35),
      colors: [a(_rest), a(1), a(_rest)],
    ).createShader(rect);
  }

  @override
  Widget build(BuildContext context) {
    syncLoop();
    return RepaintBoundary(
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.4, 0.72],
          colors: [
            Colors.white.withValues(alpha: widget.opacity),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(rect),
        child: AnimatedBuilder(
          animation: loop,
          builder: (context, child) => ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: _light,
            child: child,
          ),
          // Its own layer: the print stands still under the beam.
          child: RepaintBoundary(
            child: ColorFiltered(
              colorFilter: _print,
              child: Image(
                image: HeroBackground.photos[2],
                fit: BoxFit.cover,
                alignment: const Alignment(0, 0.2),
                gaplessPlayback: true,
                excludeFromSemantics: true,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
