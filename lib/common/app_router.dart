import 'dart:io' show Platform;
import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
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

/// The standard page route in the app:
/// - **iOS:** native [CupertinoPageRoute] with interactive left-edge swipe back.
/// - **Android:** smooth Shared-Axis rise & fade (~28 dp / 3.5 % screen height)
///   with subtle micro-scale (0.98 -> 1.0).
/// [from] is accepted for call-site compatibility.
PageRoute<T> appRoute<T>(Widget page, {BuildContext? from}) {
  if (Platform.isIOS) {
    return CupertinoPageRoute<T>(builder: (_) => page);
  }
  return PageRouteBuilder<T>(
    pageBuilder: (context, animation, secondaryAnimation) => page,
    transitionDuration: CrowdTokens.medium,
    reverseTransitionDuration: CrowdTokens.pageOut,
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

/// Dramaturgic 400 ms "Go Live" stage transition (issue-142):
///   * 0–140 ms  (0.00–0.35): UI recedes into dark venue veil
///   * 140–240 ms (0.35–0.60): 100 ms dark breath (`#121110`)
///   * 240–400 ms (0.60–1.00): Stage Mode rises cleanly into full concert colour
/// Mounts [page] immediately under the veil so audio capture & brightness
/// setup begin at t=0 without losing 240 ms of startup latency.
/// Instant when Reduce Motion (`disableAnimationsOf`) is enabled.
PageRoute<T> goLiveRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    pageBuilder: (context, animation, secondaryAnimation) => page,
    transitionDuration: const Duration(milliseconds: 400),
    reverseTransitionDuration: CrowdTokens.pageOut,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.disableAnimationsOf(context)) return child;
      return AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, stage) {
          final t = animation.value;
          if (t < 0.35) {
            final veilAlpha = Curves.easeIn.transform(t / 0.35);
            return Stack(
              fit: StackFit.expand,
              children: [
                Opacity(opacity: 0.0, child: stage),
                ColoredBox(color: Color.fromRGBO(18, 17, 16, veilAlpha)),
              ],
            );
          }
          if (t < 0.60) {
            return Stack(
              fit: StackFit.expand,
              children: [
                Opacity(opacity: 0.0, child: stage),
                const ColoredBox(color: Color(0xFF121110)),
              ],
            );
          }
          final rise = Curves.easeOutCubic.transform((t - 0.60) / 0.40);
          return Stack(
            fit: StackFit.expand,
            children: [
              ?stage,
              IgnorePointer(
                child: ColoredBox(
                  color: Color.fromRGBO(
                    18,
                    17,
                    16,
                    (1.0 - rise).clamp(0.0, 1.0),
                  ),
                ),
              ),
            ],
          );
        },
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
