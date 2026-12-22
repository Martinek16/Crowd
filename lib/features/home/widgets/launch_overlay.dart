import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../common/crowd_tokens.dart';
import 'home_palette.dart';

/// The launch screen: Home's own "Crowd." wordmark, centred and larger.
///
/// The OS launch screen is static (iOS storyboard, Android splash drawables) and
/// cannot know the palette picked for this launch, so it shows the wordmark in
/// neutral colours (dark ground, grey dot). This widget starts as the very same
/// picture, so nothing jumps, then the ground and the dot take the palette and
/// the overlay fades into Home.
class LaunchOverlay extends StatefulWidget {
  const LaunchOverlay({super.key, required this.palette});

  final HomePalette palette;

  /// One per process: Home rebuilt later (e.g. after a route pop) must not
  /// show it again.
  static bool shown = false;

  /// The OS launch screen's ground: `CrowdTokens.dark.bg`, also in the iOS
  /// storyboard and the Android splash colour.
  static const Color nativeGround = Color(0xFF161513);

  /// The dot while the palette is not known yet, as the OS launch image draws
  /// it.
  static const Color neutralDot = Color(0xFF8C867C);

  /// Wordmark size against the app's own. Android 12+ shows only a 192 dp
  /// circle of its splash icon, so the word is smaller there.
  static const double iosScale = 1.5, androidScale = 1.05;

  /// The wordmark exactly as the launch images show it: this widget is what
  /// `test/ui_shots/launch_splash_gen_test.dart` renders into them, so the
  /// hand-over from the OS screen to this one does not move.
  static Widget wordmark({required Color dot, double? scale}) {
    final k =
        scale ??
        (defaultTargetPlatform == TargetPlatform.android
            ? androidScale
            : iosScale);
    final style = CrowdTokens.wordmark.copyWith(
      fontWeight: FontWeight.w800,
      letterSpacing: -2.5 * k / iosScale,
      fontSize: (CrowdTokens.wordmark.fontSize ?? 40) * k,
    );
    return Text.rich(
      TextSpan(
        style: style.copyWith(color: HomePalette.ink),
        children: [
          const TextSpan(text: 'Crowd'),
          TextSpan(
            text: '.',
            style: style.copyWith(color: dot),
          ),
        ],
      ),
      maxLines: 1,
      // The OS launch image cannot follow the text-size setting, so neither does this.
      textScaler: TextScaler.noScaling,
    );
  }

  @override
  State<LaunchOverlay> createState() => _LaunchOverlayState();
}

class _LaunchOverlayState extends State<LaunchOverlay>
    with SingleTickerProviderStateMixin {
  /// 0..1 over 600 ms: the ground and the dot take the palette (to 0.3), the
  /// wordmark fades out alone (0.3 to 0.55), then the ground fades to Home
  /// (0.5 to 1). Never two wordmarks at once, never one over Home's text.
  late final AnimationController _run;
  static const _colourEnd = 0.3;
  static const _wordEnd = 0.55;
  static const _groundStart = 0.5;
  var _gone = false;

  @override
  void initState() {
    super.initState();
    LaunchOverlay.shown = true;
    _run =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 600),
        )..addStatusListener((s) {
          if (s == AnimationStatus.completed && mounted) {
            setState(() => _gone = true);
          }
        });
    // Starts on the next frame, so the first one is the OS launch screen's
    // exact picture.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        setState(() => _gone = true);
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
    if (_gone) return const SizedBox.shrink();
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _run,
          builder: (context, _) {
            final colour = Curves.easeOut.transform(
              (_run.value / _colourEnd).clamp(0.0, 1.0),
            );
            final word = Curves.easeIn.transform(
              ((_run.value - _colourEnd) / (_wordEnd - _colourEnd)).clamp(
                0.0,
                1.0,
              ),
            );
            final fade = Curves.easeIn.transform(
              ((_run.value - _groundStart) / (1 - _groundStart)).clamp(
                0.0,
                1.0,
              ),
            );
            return Opacity(
              opacity: 1 - fade,
              child: ColoredBox(
                color: Color.lerp(
                  LaunchOverlay.nativeGround,
                  widget.palette.bg,
                  colour,
                )!,
                child: Center(
                  child: Opacity(
                    opacity: 1 - word,
                    child: LaunchOverlay.wordmark(
                      dot: Color.lerp(
                        LaunchOverlay.neutralDot,
                        widget.palette.start,
                        colour,
                      )!,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
