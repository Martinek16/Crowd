import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/features/home/home_screen.dart';

/// Home's resting state is a promise: the three primary cards, nothing else.
///
/// The promise is kept by arithmetic split between `homeMetrics` and the gaps in
/// `build`, so editing a gap in one place silently breaks it — the secondary
/// cards start peeking over the navigation bar and the screen reads as clipped
/// rather than folded. These tests are the tripwire.
void main() {
  // Smallest supported phone, the design baseline, a large one.
  const sizes = [Size(360, 640), Size(390, 844), Size(430, 932)];

  // Edge-to-edge off, the gesture pill, the three-button bar.
  const insets = [0.0, 24.0, 48.0];

  // No status bar, a notch, a tall cutout.
  const tops = [0.0, 24.0, 59.0];

  for (final size in sizes) {
    for (final inset in insets) {
      for (final top in tops) {
        for (final grow in [1.0, 1.3, CrowdTokens.maxTextScale]) {
          test('${size.width}x${size.height} inset $inset top $top grow $grow', () {
            final m = homeMetrics(
              screen: size,
              topInset: top,
              navBarInset: inset,
              textGrow: grow,
            );

            // Mirrors the sheet in `build`: top inset, start card, gap, primary
            // row.
            final rowBottom =
                m.hero + CrowdTokens.gutter + m.start + homeGap + m.row;

            // The cards clear the bottom navigation bar/icons by one gutter.
            expect(
              size.height - rowBottom,
              greaterThanOrEqualTo(CrowdTokens.gap - 0.01),
              reason: 'the primary row must never touch the bottom edge',
            );
            final desiredReserve = CrowdTokens.gestureBottomReserve(inset);
            final roomBelowMinHero =
                size.height -
                220 -
                (CrowdTokens.gutter + m.start + homeGap + m.row);
            if (roomBelowMinHero >= desiredReserve) {
              expect(
                size.height - rowBottom,
                greaterThanOrEqualTo(desiredReserve - 0.01),
                reason:
                    'the primary row must keep the card gap above the '
                    'navigation gesture',
              );
            }
            // …and no further than that: slack belongs to the hero, never to the
            // fold. A fold wider than the inset is a band of empty canvas under
            // the cards, which reads as a clipped screen rather than a folded one.
            expect(
              size.height - rowBottom,
              lessThanOrEqualTo(desiredReserve + 0.01),
              reason: 'the primary row must sit as low as the inset allows',
            );
            expect(
              rowBottom + m.fold,
              closeTo(size.height, 0.01),
              reason:
                  'the fold must land the next card on the bottom edge, so '
                  'nothing peeks under the primary row at rest',
            );
            expect(
              m.start,
              greaterThanOrEqualTo(120 * math.min(grow, 1.6) - 0.01),
              reason:
                  'the primary card must hold two lines of title and its '
                  'subtitle, whatever the window leaves over',
            );
            // The expanded sheet, measured the way `build` stacks it: top
            // inset, the cards, their gaps and the system inset. It must come
            // to exactly the window under the wordmark row — short leaves a
            // band of empty canvas under the lower row, long pushes it off the
            // bottom edge.
            final e = m.expanded;
            final expandedSheet =
                e.topGap +
                e.start +
                homeGap +
                e.row +
                e.sectionGap +
                (2 * e.row + homeGap) +
                homeGap +
                e.option +
                e.bottomReserve;
            final window =
                size.height -
                top -
                CrowdTokens.wordmarkBandFor(TextScaler.linear(grow));
            if (e.fills) {
              expect(
                expandedSheet,
                closeTo(window, 0.01),
                reason:
                    'the seam takes the slack, so the lower row lands one reserve '
                    'above the navigation bar with no band under it',
              );
            } else {
              expect(
                expandedSheet,
                greaterThanOrEqualTo(window - 0.01),
                reason:
                    'a sheet with nothing left to give still reaches the '
                    'bottom edge — it scrolls past it, never stops short',
              );
            }
            // The whole point of the collapse: no card resizes, they only
            // move. Break this and the sheet reflows under the finger — and a
            // card that inflates while the finger drags the other way is what
            // reads as the cards sliding down.
            expect(
              e.start,
              closeTo(m.start, 0.01),
              reason: 'the primary card keeps its resting height',
            );
            expect(
              e.row,
              closeTo(m.row, 0.01),
              reason: 'the primary row keeps its resting height',
            );
            expect(e.option, closeTo(m.option, 0.01));
          });
        }
      }
    }
  }

  test('the fold never collapses to nothing', () {
    // A window far shorter than the cards it has to hold: `hero` hits its floor
    // and the fold has nothing left to measure.
    final m = homeMetrics(
      screen: const Size(320, 420),
      topInset: 24,
      navBarInset: 48,
      textGrow: CrowdTokens.maxTextScale,
    );
    expect(m.fold, greaterThanOrEqualTo(CrowdTokens.s4));
  });

  test('the resting option unit still matches the square QR card', () {
    final m = homeMetrics(
      screen: const Size(390, 844),
      topInset: 47,
      navBarInset: 24,
      textGrow: 1,
    );
    expect(m.option, closeTo(m.row, 0.01));
  });

  test('the expanded sheet keeps one square grid unit', () {
    final m = homeMetrics(
      screen: const Size(390, 844),
      topInset: 47,
      navBarInset: 24,
      textGrow: 1,
    );
    final e = m.expanded;
    expect(e.sectionGap, greaterThanOrEqualTo(expSectionGap));
    expect(e.start, closeTo(m.start, 0.01));
    expect(e.row, closeTo(m.row, 0.01));
    expect(e.option, closeTo(m.option, 0.01));
    expect(e.beta, closeTo(e.option, 0.01));
  });

  test('the lower row shares the grid unit', () {
    for (final size in sizes) {
      for (final inset in insets) {
        final m = homeMetrics(
          screen: size,
          topInset: 24,
          navBarInset: inset,
          textGrow: 1,
        );
        expect(m.expanded.beta, closeTo(m.expanded.option, 0.01));
      }
    }
  });

  test('a phone with nothing left to give keeps its resting heights', () {
    // 320x420 at the largest text scale: the window has less to hand the
    // primary card than the card already takes, so the sheet stops growing and
    // starts scrolling.
    final m = homeMetrics(
      screen: const Size(320, 420),
      topInset: 24,
      navBarInset: 48,
      textGrow: CrowdTokens.maxTextScale,
    );
    final e = m.expanded;
    expect(e.fills, isFalse);
    // Nothing comes out of the drag shorter than it went in.
    expect(e.start, closeTo(m.start, 0.01));
    expect(e.row, closeTo(m.row, 0.01));
    expect(e.option, closeTo(m.option, 0.01));
    expect(e.beta, closeTo(e.option, 0.01));
  });

  test('the primary card is two secondary rows tall at rest', () {
    for (final size in sizes) {
      for (final grow in [1.0, CrowdTokens.maxTextScale]) {
        final m = homeMetrics(
          screen: size,
          topInset: 24,
          navBarInset: 24,
          textGrow: grow,
        );
        expect(
          m.start,
          closeTo(2 * m.row + homeGap, 0.01),
          reason:
              'the card must read as a multiple of the row under it — '
              '${size.height} at grow $grow',
        );
      }
    }
  });

  test('foldables, tablets, cover screens and landscape stay within bounds', () {
    const marketSizes = [
      (size: Size(344, 882), label: 'Z Flip cover / narrow slab'),
      (size: Size(375, 667), label: 'iPhone SE'),
      (size: Size(412, 1004), label: 'Z Flip unfolded'),
      (size: Size(674, 841), label: 'Galaxy Z Fold unfolded'),
      (size: Size(700, 840), label: 'Pixel Fold unfolded'),
      (size: Size(768, 1024), label: 'iPad portrait'),
      (size: Size(1024, 600), label: 'Tablet landscape'),
    ];
    for (final entry in marketSizes) {
      final size = entry.size;
      for (final inset in [0.0, 24.0, 48.0]) {
        final m = homeMetrics(
          screen: size,
          topInset: 24,
          navBarInset: inset,
          textGrow: CrowdTokens.maxTextScale,
        );
        final reserve = CrowdTokens.gestureBottomReserve(inset);
        final rowBottom =
            m.hero + CrowdTokens.gutter + m.start + homeGap + m.row;

        expect(
          m.contentWidth,
          lessThanOrEqualTo(CrowdTokens.maxContentWidth + 0.01),
          reason: '${entry.label} must cap Home content width',
        );
        expect(
          rowBottom,
          lessThanOrEqualTo(size.height - reserve + 0.01),
          reason: '${entry.label} primary row must stay above nav bar',
        );
        expect(
          rowBottom + m.fold,
          closeTo(size.height, 0.01),
          reason: '${entry.label} fold must align to bottom edge',
        );
        expect(m.option, closeTo(m.row, 0.01));
        expect(m.expanded.row, closeTo(m.row, 0.01));
      }
    }
  });

  test('split-screen (< 520 px) uses compact minHero and 21:9 tall displays cap hero at 42%', () {
    final split = homeMetrics(
      screen: const Size(390, 420),
      topInset: 24,
      navBarInset: 24,
      textGrow: CrowdTokens.maxTextScale,
    );
    expect(split.hero, 96.0);
    expect(split.hero + CrowdTokens.gutter + split.start, lessThan(420.0));

    final tall = homeMetrics(
      screen: const Size(412, 1004),
      topInset: 24,
      navBarInset: 24,
      textGrow: 1.0,
    );
    expect(tall.hero, lessThanOrEqualTo(1004 * 0.42 + 0.01));
  });
}
