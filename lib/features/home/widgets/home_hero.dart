import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../../common/crowd_tokens.dart';

/// The expanded part of the dark slab at the top of Home: the headline.
///
/// The wordmark is not here — it lives in the pinned app bar so it survives the
/// collapse, and this widget is only what scrolls away.
///
/// [background] is a slot, not a decoration: the looping video that ships later
/// goes in there and everything above it already assumes a dark backdrop, so no
/// colour work is needed at that point.
class HomeHero extends StatelessWidget {
  const HomeHero({super.key, required this.headline, this.background});

  final String headline;
  final Widget? background;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return ClipRect(
      child: ColoredBox(
        color: t.heroBg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ?background,
            SafeArea(
              bottom: false,
              child: Padding(
                // Same inset as the wordmark row above and the cards below, so
                // all three share one left edge.
                padding: const EdgeInsets.fromLTRB(
                  CrowdTokens.gutter,
                  CrowdTokens.s8,
                  CrowdTokens.gutter,
                  CrowdTokens.gutter,
                ),
                // The headline takes the whole slab and sits at its bottom
                // rather than being pushed there by a Spacer: at the 1.6 text
                // scale on a 360 dp phone the two lines of copy re-wrap to
                // three, and a fixed-size Text under a Spacer would overflow.
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: _FitHeadline(
                    text: headline,
                    style: CrowdTokens.display.copyWith(color: t.onHero),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The headline, shrunk until it fits [maxLines] on the width it is given.
///
/// Not a [FittedBox]: that scales the laid-out block, so a headline that wraps
/// to three lines on a 360 dp phone stays three lines, only smaller. This
/// re-lays the text at each size, so the wrap itself changes and the copy keeps
/// the two lines it was written for.
///
/// The search is a plain descent in [_step] pt, not a bisection: there are at
/// most a dozen steps between [CrowdTokens.display] and [minSize], and it runs
/// once per layout.
class _FitHeadline extends StatelessWidget {
  const _FitHeadline({required this.text, required this.style});

  final String text;
  final TextStyle style;

  /// What the copy was written for. A headline that still does not fit at
  /// [minSize] is allowed one more line rather than a smaller size.
  static const int maxLines = 2;

  /// The floor. Below this the headline stops being the loudest thing on the
  /// hero, so a headline that still does not fit wraps to a third line rather
  /// than shrinking further.
  static const double minSize = 34;

  static const double _step = 2;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.of(context).textScaler;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        var size = style.fontSize ?? CrowdTokens.display.fontSize!;
        while (size > minSize && !_fits(text, style, size, width, scaler)) {
          size = math.max(minSize, size - _step);
        }
        return Text(
          text,
          maxLines: maxLines + 1,
          overflow: TextOverflow.ellipsis,
          style: _at(style, size),
        );
      },
    );
  }

  /// [style] at [size], its tracking scaled with it: the token's tracking is
  /// an absolute value written for the full size, and kept as is at the
  /// [minSize] floor it closed the letters up until they touched.
  static TextStyle _at(TextStyle style, double size) {
    final full = style.fontSize ?? size;
    final tracking = style.letterSpacing;
    return style.copyWith(
      fontSize: size,
      letterSpacing: tracking == null ? null : tracking * size / full,
    );
  }

  bool _fits(
    String text,
    TextStyle style,
    double size,
    double width,
    TextScaler scaler,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: _at(style, size)),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: maxLines,
    )..layout(maxWidth: width);
    final overflows = painter.didExceedMaxLines;
    painter.dispose();
    return !overflows;
  }
}
