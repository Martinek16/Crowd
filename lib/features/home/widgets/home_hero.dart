import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../../common/crowd_tokens.dart';
import 'home_palette.dart';

/// The headline over Home's backdrop, two short sentences split by a `\n` in
/// each locale's copy. Sits at the bottom of the box it is given.
class HomeHero extends StatelessWidget {
  const HomeHero({super.key, required this.headline});

  final String headline;

  static final TextStyle _style = CrowdTokens.display.copyWith(
    fontWeight: FontWeight.w400,
    letterSpacing: -1.9,
    color: HomePalette.ink,
  );

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomLeft,
    child: _FitHeadline(text: headline, style: _style),
  );
}

/// The headline, shrunk until it fits [maxLines] on the width it is given.
///
/// Not a [FittedBox]: that scales the laid-out block, so a headline that wraps
/// to three lines on a 360 dp phone stays three lines, only smaller. This
/// re-lays the text at each size, so the wrap itself changes and the copy keeps
/// the two lines it was written for.
class _FitHeadline extends StatelessWidget {
  const _FitHeadline({required this.text, required this.style});

  final String text;
  final TextStyle style;

  /// What the copy was written for. A headline that still does not fit at
  /// [minSize] is allowed one more line rather than a smaller size.
  static const int maxLines = 2;
  static const double minSize = 34;
  static const double _step = 2;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        var size = style.fontSize!;
        while (size > minSize && !_fits(size, width, scaler)) {
          size = math.max(minSize, size - _step);
        }
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.bottomLeft,
          child: SizedBox(
            width: width,
            child: Text(
              text,
              maxLines: maxLines + 1,
              overflow: TextOverflow.ellipsis,
              style: _at(size),
            ),
          ),
        );
      },
    );
  }

  /// [style] at [size], its tracking scaled with it.
  TextStyle _at(double size) => style.copyWith(
    fontSize: size,
    letterSpacing: style.letterSpacing! * size / style.fontSize!,
  );

  bool _fits(double size, double width, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: _at(size)),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: maxLines,
    )..layout(maxWidth: width);
    final overflows = painter.didExceedMaxLines;
    painter.dispose();
    return !overflows;
  }
}
