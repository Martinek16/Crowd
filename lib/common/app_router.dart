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

/// The standard page route in the app: minimalist, smooth rise & fade.
///
/// The subpage glides up smoothly (~28 dp / 3.5 % screen height) while softly
/// fading in with an imperceptible micro-scale (0.98 -> 1.0).
/// [from] is accepted for call-site compatibility.
PageRoute<T> appRoute<T>(Widget page, {BuildContext? from}) {
  return PageRouteBuilder<T>(
    pageBuilder: (context, animation, secondaryAnimation) => page,
    transitionDuration: const Duration(milliseconds: 260),
    reverseTransitionDuration: const Duration(milliseconds: 200),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.disableAnimationsOf(context)) return child;
      final curved = pageCurve(animation);
      final offsetAnimation = Tween<Offset>(
        begin: const Offset(0.0, 0.035),
        end: Offset.zero,
      ).animate(curved);
      final scaleAnimation = Tween<double>(
        begin: 0.98,
        end: 1.0,
      ).animate(curved);

      return SlideTransition(
        position: offsetAnimation,
        child: ScaleTransition(
          scale: scaleAnimation,
          child: FadeTransition(
            opacity: curved,
            child: child,
          ),
        ),
      );
    },
  );
}

/// A page's own animation on the app's page curves: a smooth deceleration curve
/// arriving, [CrowdTokens.exit] leaving.
Animation<double> pageCurve(Animation<double> animation) => CurvedAnimation(
  parent: animation,
  curve: const Cubic(0.16, 1.0, 0.3, 1.0),
  reverseCurve: CrowdTokens.exit,
);
