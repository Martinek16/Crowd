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
                m.hero + CrowdTokens.gutter + m.start + CrowdTokens.gap + m.row;

            // The gesture pill sits one 4 pt step inside the system inset. The
            // remaining reserve leaves the same 8 pt gap used between cards.
            expect(
              size.height - rowBottom,
              greaterThanOrEqualTo(CrowdTokens.gap - 0.01),
              reason: 'the primary row must never touch the bottom edge',
            );
            final desiredReserve = inset - CrowdTokens.s4 > CrowdTokens.gap
                ? inset - CrowdTokens.s4
                : CrowdTokens.gap;
            final roomBelowMinHero =
                size.height -
                220 -
                (CrowdTokens.gutter + m.start + CrowdTokens.gap + m.row);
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
              greaterThanOrEqualTo(120 * grow - 0.01),
              reason:
                  'the primary card must hold two lines of title and its '
                  'subtitle, whatever the window leaves over',
            );
            // The expanded sheet, measured the way `build` stacks it: top
            // inset, the four cards, the four gaps, the stamp and the system
            // inset. It must come to exactly the window under the wordmark row
            // — short leaves a band of empty canvas under the stamp, long
            // pushes the stamp off the bottom edge.
            final e = m.expanded;
            final expandedSheet =
                CrowdTokens.gutter +
                e.start +
                CrowdTokens.gap +
                e.row +
                e.sectionGap +
                e.option +
                CrowdTokens.gap +
                e.beta +
                e.versionGap +
                14 * grow +
                CrowdTokens.gestureBottomReserve(inset);
            final window = size.height - top - CrowdTokens.wordmarkBand;
            if (e.fills) {
              expect(
                expandedSheet,
                closeTo(window, 0.01),
                reason: 'the expanded sheet must fill the window exactly',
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
            expect(
              e.option,
              closeTo(m.option, 0.01),
              reason: 'the secondary row keeps its resting height',
            );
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

  test('an option card is exactly as tall as the square QR card', () {
    final m = homeMetrics(
      screen: const Size(390, 844),
      topInset: 47,
      navBarInset: 24,
      textGrow: 1,
    );
    expect(m.option, closeTo(m.row, 0.01));
  });

  test('all the slack on the expanded sheet goes to the seam', () {
    final m = homeMetrics(
      screen: const Size(390, 844),
      topInset: 47,
      navBarInset: 24,
      textGrow: 1,
    );
    final e = m.expanded;
    expect(e.fills, isTrue, reason: 'the baseline phone has room');
    expect(e.sectionGap, greaterThan(expSectionGap));
    expect(e.start, closeTo(m.start, 0.01));
    expect(e.row, closeTo(m.row, 0.01));
    expect(e.option, closeTo(m.option, 0.01));
    // The beta card is its own copy's height and nothing else.
    expect(e.beta, closeTo(betaCardHeight(1), 0.01));
  });

  test('the beta card is the same height whatever the window is', () {
    final heights = <double>{};
    for (final size in sizes) {
      for (final inset in insets) {
        heights.add(
          homeMetrics(
            screen: size,
            topInset: 24,
            navBarInset: inset,
            textGrow: 1,
          ).expanded.beta,
        );
      }
    }
    expect(
      heights,
      hasLength(1),
      reason: 'the card is measured from its copy, never from the screen',
    );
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
    expect(e.beta, closeTo(betaCardHeight(CrowdTokens.maxTextScale), 0.01));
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
          closeTo(2 * m.row + CrowdTokens.gap, 0.01),
          reason:
              'the card must read as a multiple of the row under it — '
              '${size.height} at grow $grow',
        );
      }
    }
  });
}
