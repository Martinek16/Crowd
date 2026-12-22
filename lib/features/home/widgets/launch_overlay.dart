import 'package:flutter/material.dart';

import '../../../common/crowd_tokens.dart';
import 'home_palette.dart';

/// The launch screen: Home's own "Crowd." wordmark, centred and larger, on the
/// palette's ground, with the dot in the palette's accent.
///
/// The OS splash is static (iOS storyboard, Android 12 splash theme), so it
/// cannot show a palette picked at runtime; it stays plain dark and this takes
/// over on the first Flutter frame, already in the launch palette. It does not
/// hold anything back: it only fades away, revealing Home underneath.
class LaunchOverlay extends StatefulWidget {
  const LaunchOverlay({super.key, required this.palette});

  final HomePalette palette;

  /// One per process: Home rebuilt later (e.g. after a route pop) must not
  /// show it again.
  static bool shown = false;

  @override
  State<LaunchOverlay> createState() => _LaunchOverlayState();
}

class _LaunchOverlayState extends State<LaunchOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade;
  var _gone = false;

  @override
  void initState() {
    super.initState();
    LaunchOverlay.shown = true;
    _fade =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 550),
        )..addStatusListener((s) {
          if (s == AnimationStatus.completed && mounted) {
            setState(() => _gone = true);
          }
        });
    // Starts on the next frame, so the first one is the full launch screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        setState(() => _gone = true);
      } else {
        _fade.forward();
      }
    });
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_gone) return const SizedBox.shrink();
    final style = CrowdTokens.wordmark.copyWith(
      fontWeight: FontWeight.w800,
      letterSpacing: -2.5,
      fontSize: (CrowdTokens.wordmark.fontSize ?? 40) * 1.5,
    );
    return IgnorePointer(
      child: ExcludeSemantics(
        child: FadeTransition(
          opacity: Tween<double>(
            begin: 1,
            end: 0,
          ).animate(CurvedAnimation(parent: _fade, curve: Curves.easeIn)),
          child: ColoredBox(
            color: widget.palette.bg,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text.rich(
                    TextSpan(
                      style: style.copyWith(color: HomePalette.ink),
                      children: [
                        const TextSpan(text: 'Crowd'),
                        TextSpan(
                          text: '.',
                          style: style.copyWith(color: widget.palette.start),
                        ),
                      ],
                    ),
                    maxLines: 1,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
