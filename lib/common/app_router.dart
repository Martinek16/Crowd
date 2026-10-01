import 'package:flutter/material.dart';

import 'crowd_tokens.dart';

/// Instant page route with no open/close transition.
PageRoute<T> appRouteNoAnim<T>(Widget page) {
  return PageRouteBuilder<T>(
    pageBuilder: (context, animation, secondaryAnimation) => page,
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    transitionsBuilder: (context, animation, secondaryAnimation, child) =>
        child,
  );
}

/// The one page route in the app: the page grows out of whatever opened it.
///
/// [from] is the tapped card's context. The page starts clipped to that card —
/// same rect, same corner — and opens to the full screen while it fades in over
/// the card; Back folds it into the same card. Without [from] (a button, a
/// page opened by code) it opens from a rect at 90 % of the screen, so every
/// page in the app arrives with the same motion.
///
/// Replaces three transitions Home used to mix: a centre zoom for Start, a fade
/// with a 3 % rise for the join path, and a full-width slide from the left for
/// the option cards. The zoom grew from the middle of the screen while the card
/// that was pressed sits in the lower half, so the page did not come out of
/// the thing that was touched; and Home itself scaled up behind it. Here Home
/// stays still and only the page moves.
///
/// The page is laid out at full size and revealed, not scaled: text never
/// reflows or squashes on the way in.
PageRoute<T> appRoute<T>(Widget page, {BuildContext? from}) {
  final box = from?.findRenderObject();
  final origin = box is RenderBox && box.hasSize && box.attached
      ? box.localToGlobal(Offset.zero) & box.size
      : null;

  return PageRouteBuilder<T>(
    pageBuilder: (context, animation, secondaryAnimation) => page,
    // The zoom's tuning, kept: at 280 ms the page read as a snap rather than as
    // the card opening, and 400 read as a wait.
    transitionDuration: const Duration(milliseconds: 350),
    reverseTransitionDuration: const Duration(milliseconds: 300),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.disableAnimationsOf(context)) return child;
      final screen = Offset.zero & MediaQuery.sizeOf(context);
      final start =
          origin ??
          Rect.fromCenter(
            center: screen.center,
            width: screen.width * 0.9,
            height: screen.height * 0.9,
          );
      final curved = pageCurve(animation);
      return AnimatedBuilder(
        animation: curved,
        child: child,
        builder: (context, child) {
          final v = curved.value;
          return ClipRRect(
            clipper: _RRectClipper(
              RRect.fromRectAndRadius(
                Rect.lerp(start, screen, v)!,
                Radius.circular(CrowdTokens.r12 * (1 - v)),
              ),
            ),
            // Opaque by the time the rect has covered about half the screen,
            // so Home never shows through a page that is already large.
            child: Opacity(opacity: (v * 2).clamp(0.0, 1.0), child: child),
          );
        },
      );
    },
  );
}

class _RRectClipper extends CustomClipper<RRect> {
  const _RRectClipper(this.rrect);

  final RRect rrect;

  @override
  RRect getClip(Size size) => rrect;

  @override
  bool shouldReclip(_RRectClipper oldClipper) => oldClipper.rrect != rrect;
}

/// A page's own animation on the app's page curves: [CrowdTokens.standard]
/// arriving, [CrowdTokens.exit] leaving.
Animation<double> pageCurve(Animation<double> animation) => CurvedAnimation(
  parent: animation,
  curve: CrowdTokens.standard,
  reverseCurve: CrowdTokens.exit,
);
