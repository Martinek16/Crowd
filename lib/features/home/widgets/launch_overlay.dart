import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../common/crowd_tokens.dart';
import 'home_palette.dart';

/// The launch: one movement from the OS launch screen into Home.
///
/// The OS launch screen is a fixed picture (iOS storyboard, Android splash
/// drawables) and cannot know the palette picked for this launch, so it carries
/// none: dark ground and "Crowd" in ink, no dot. This widget starts as that very
/// picture, then the word travels to its place in Home's header while the ground
/// fades away, and the dot arrives in the palette's colour. Nothing already on
/// screen changes colour.
class LaunchOverlay extends StatefulWidget {
  const LaunchOverlay({
    super.key,
    required this.dot,
    required this.restTopLeft,
    required this.restMaxWidth,
    required this.onDone,
  });

  /// The dot of Home's wordmark.
  final Color dot;

  /// Where Home's header draws the wordmark, and the width it may take.
  final Offset restTopLeft;
  final double restMaxWidth;

  /// Home shows its own wordmark from here on.
  final VoidCallback onDone;

  /// One per process: Home rebuilt later (e.g. after a route pop) must not
  /// show it again.
  static bool shown = false;

  /// The OS launch screen's ground: `CrowdTokens.dark.bg`, also in the iOS
  /// storyboard and the Android splash colour.
  static const Color nativeGround = Color(0xFF161513);

  /// Wordmark size on the launch screen against Home's. Android 12+ shows only
  /// a 192 dp circle of its splash icon, so the word is smaller there.
  static const double iosScale = 1.5, androidScale = 1.05;

  static const double _fontSize = 50, _spacing = -2.5;

  /// The "Crowd." wordmark: Home's header at the default [scale], the launch
  /// pictures at [iosScale] or [androidScale]
  /// (`test/ui_shots/launch_splash_gen_test.dart` renders this widget into
  /// them). [textScaler] null follows the text-size setting.
  static Widget wordmark({
    required Color dot,
    double scale = 1,
    TextScaler? textScaler,
  }) => _word(dot, _fontSize * scale, _spacing * scale, textScaler);

  static TextSpan _span(Color dot, double fontSize, double spacing) {
    final style = CrowdTokens.wordmark.copyWith(
      fontSize: fontSize,
      fontWeight: FontWeight.w800,
      letterSpacing: spacing,
    );
    return TextSpan(
      style: style.copyWith(color: HomePalette.ink),
      children: [
        const TextSpan(text: 'Crowd'),
        TextSpan(
          text: '.',
          style: style.copyWith(color: dot),
        ),
      ],
    );
  }

  static Widget _word(
    Color dot,
    double fontSize,
    double spacing,
    TextScaler? textScaler,
  ) => Text.rich(
    _span(dot, fontSize, spacing),
    maxLines: 1,
    softWrap: false,
    textScaler: textScaler,
  );

  @override
  State<LaunchOverlay> createState() => _LaunchOverlayState();
}

class _LaunchOverlayState extends State<LaunchOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _run;

  @override
  void initState() {
    super.initState();
    LaunchOverlay.shown = true;
    _run =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 350),
        )..addStatusListener((s) {
          if (s == AnimationStatus.completed && mounted) widget.onDone();
        });
    // Starts on the next frame, so the first one is the OS launch screen's
    // exact picture.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        widget.onDone();
      } else {
        _run.forward();
      }
    });
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = defaultTargetPlatform == TargetPlatform.android
        ? LaunchOverlay.androidScale
        : LaunchOverlay.iosScale;

    Size measure(double fontSize, double spacing) {
      final painter = TextPainter(
        text: LaunchOverlay._span(widget.dot, fontSize, spacing),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final size = painter.size;
      painter.dispose();
      return size;
    }

    // Home's size under the text-size setting, shrunk to its column as Home's
    // header does.
    var restSize = MediaQuery.textScalerOf(
      context,
    ).scale(LaunchOverlay._fontSize);
    var restSpacing = LaunchOverlay._spacing;
    final fit = math.min(
      1.0,
      widget.restMaxWidth / measure(restSize, restSpacing).width,
    );
    restSize *= fit;
    restSpacing *= fit;
    final startSize = LaunchOverlay._fontSize * k;
    final startSpacing = LaunchOverlay._spacing * k;

    return IgnorePointer(
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, box) {
            final centred = box.biggest.center(
              -measure(startSize, startSpacing).center(Offset.zero),
            );
            return AnimatedBuilder(
              animation: _run,
              builder: (context, _) {
                final move = Curves.easeInOutCubic.transform(_run.value);
                final fade = const Interval(
                  0.15,
                  1,
                  curve: Curves.easeInOut,
                ).transform(_run.value);
                final at = Offset.lerp(centred, widget.restTopLeft, move)!;
                return Stack(
                  children: [
                    Positioned.fill(
                      child: ColoredBox(
                        color: LaunchOverlay.nativeGround.withValues(
                          alpha: 1 - fade,
                        ),
                      ),
                    ),
                    Positioned(
                      left: at.dx,
                      top: at.dy,
                      child: LaunchOverlay._word(
                        widget.dot.withValues(alpha: move),
                        lerpDouble(startSize, restSize, move)!,
                        lerpDouble(startSpacing, restSpacing, move)!,
                        TextScaler.noScaling,
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}
