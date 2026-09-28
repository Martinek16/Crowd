import 'package:flutter/material.dart';

/// Instant page route with no open/close transition.
PageRoute<T> appRouteNoAnim<T>(Widget page) {
  return PageRouteBuilder<T>(
    pageBuilder: (context, animation, secondaryAnimation) => page,
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    transitionsBuilder: (context, animation, secondaryAnimation, child) => child,
  );
}

/// Custom page route with fade + subtle upward slide for a premium feel.
PageRoute<T> appRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    pageBuilder: (context, animation, secondaryAnimation) => page,
    transitionDuration: const Duration(milliseconds: 280),
    reverseTransitionDuration: const Duration(milliseconds: 250),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.03),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
          child: child,
        ),
      );
    },
  );
}

/// The Start card's route: the page zooms up out of the middle of the screen
/// while Home falls away behind it, and nothing moves sideways.
///
/// A side-entering page reads as "one more screen in a stack" — fine for the
/// three sub-pages, wrong for the one tap the whole app is for. A zoom has no
/// direction to read as a stack, and it is the only transition on Home that
/// moves the screen you came from, which is what makes it feel like the app
/// opening rather than a page arriving.
///
/// [ZoomPageTransitionsBuilder] is the platform's own opening animation — the
/// fade-through and the paired scale curves are already tuned there, and it
/// also handles the reverse, so there is nothing here to get wrong by hand.
PageRoute<T> appRouteZoom<T>(Widget page) {
  // The builder wants the route it is animating, to read its snapshotting
  // setting off it. Declared first and assigned below because the transition
  // closure only ever runs after the route exists.
  late final PageRouteBuilder<T> route;
  return route = PageRouteBuilder<T>(
    pageBuilder: (context, animation, secondaryAnimation) => page,
    // Longer than [appRoute]: the zoom travels further than a 3 % slide, and at
    // 280 ms it reads as a snap rather than as the screen opening.
    transitionDuration: const Duration(milliseconds: 400),
    reverseTransitionDuration: const Duration(milliseconds: 320),
    transitionsBuilder: (context, animation, secondaryAnimation, child) =>
        const ZoomPageTransitionsBuilder().buildTransitions<T>(
          route,
          context,
          animation,
          secondaryAnimation,
          child,
        ),
  );
}
