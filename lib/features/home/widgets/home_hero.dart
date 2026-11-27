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
///
/// [headline] is the slogan, two short sentences split by a `\n` in each
/// locale's copy: the break is written, not left to the greedy wrap, which put
/// "the" alone at the end of a line. [accent] colours the second line — the
/// colour the phones above it are lit in — and null leaves it in [onHero].
class HomeHero extends StatelessWidget {
  const HomeHero({
    super.key,
    required this.headline,
    this.background,
    this.accent,
  });

  final String headline;
  final Widget? background;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return ClipRect(
      child: ColoredBox(
        // No backdrop of its own: transparent, so the full-screen layer Home
        // puts behind it shows through under the headline.
        color: background == null ? Colors.transparent : t.heroBg,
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
                    accent: accent,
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
  const _FitHeadline({required this.text, required this.style, this.accent});

  final String text;
  final TextStyle style;

  /// Colour of everything after the first line break.
  final Color? accent;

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
        while (size > minSize && !_fits(size, width, scaler)) {
          size = math.max(minSize, size - _step);
        }
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.bottomLeft,
          child: SizedBox(
            width: width,
            child: Text.rich(
              _span(),
              maxLines: maxLines + 1,
              overflow: TextOverflow.ellipsis,
              style: _at(style, size),
            ),
          ),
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

  /// The copy, its second line in [accent]. Unstyled otherwise: the size and
  /// the base colour come from the enclosing style.
  TextSpan _span() {
    final accent = this.accent;
    final i = text.indexOf('\n');
    if (accent == null || i < 0) return TextSpan(text: text);
    return TextSpan(
      children: [
        TextSpan(text: text.substring(0, i + 1)),
        TextSpan(
          text: text.substring(i + 1),
          style: TextStyle(color: accent),
        ),
      ],
    );
  }

  bool _fits(double size, double width, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(style: _at(style, size), children: [_span()]),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: maxLines,
    )..layout(maxWidth: width);
    final overflows = painter.didExceedMaxLines;
    painter.dispose();
    return !overflows;
  }
}
