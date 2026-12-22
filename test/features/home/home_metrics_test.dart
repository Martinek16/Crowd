import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/features/home/home_screen.dart';

/// Home's layout contract across the device classes: at rest the primary cards
/// are the last thing on screen; expanded, the whole grid fits between the
/// wordmark and `smartBottomPadding(navBarInset)` with nothing clipped.
void main() {
  const deviceClasses = [
    (
      label: 'Android 360x640 (3-button nav)',
      size: Size(360, 640),
      top: 24.0,
      nav: 48.0,
      expectedBottom: 60.0,
      compact: true,
    ),
    (
      label: 'Android 360x800 (3-button nav)',
      size: Size(360, 800),
      top: 32.0,
      nav: 48.0,
      expectedBottom: 60.0,
      compact: false,
    ),
    (
      label: 'iPhone SE 3 (< 740 pt)',
      size: Size(375, 667),
      top: 20.0,
      nav: 0.0,
      expectedBottom: 16.0,
      compact: true,
    ),
    (
      label: 'iPhone 390x844 (Face ID)',
      size: Size(390, 844),
      top: 47.0,
      nav: 34.0,
      expectedBottom: 24.0,
      compact: false,
    ),
    (
      label: 'iPhone 16 Pro Max (Face ID)',
      size: Size(430, 932),
      top: 59.0,
      nav: 34.0,
      expectedBottom: 24.0,
      compact: false,
    ),
    (
      label: 'Unfolded Foldable (> 430 px)',
      size: Size(674, 841),
      top: 32.0,
      nav: 24.0,
      expectedBottom: 24.0,
      compact: false,
    ),
  ];

  for (final d in deviceClasses) {
    test(
      '${d.label}: zero dead void and zero bottom clipping in expanded state',
      () {
        final m = homeMetrics(
          screen: d.size,
          topInset: d.top,
          navBarInset: d.nav,
          textGrow: 1.0,
        );

        expect(m.bottomReserve, equals(d.expectedBottom));
        expect(
          m.contentWidth,
          lessThanOrEqualTo(CrowdTokens.maxContentWidth + 0.01),
        );

        // Resting state: primary row sits above smartBottomPadding, fold hides 3x3.
        final rowBottom = m.hero + m.start + homeGap + m.row;
        expect(d.size.height - rowBottom, closeTo(d.expectedBottom, 0.01));
        expect(rowBottom + m.fold, closeTo(d.size.height, 0.01));

        // Expanded state: one card gap under the wordmark, fills 100%.
        final e = m.expanded;
        expect(e.compactStart, equals(d.compact));
        expect(e.topGap, equals(homeGap));
        expect(
          e.fills,
          isTrue,
          reason: '${d.label} must fit expanded grid cleanly',
        );
        expect(e.bottomReserve, equals(d.expectedBottom));

        final window = d.size.height - d.top - homeWordmarkBand(1);
        final totalExpanded =
            e.topGap +
            e.start +
            homeGap +
            e.row +
            e.sectionGap +
            (2 * e.row + homeGap) +
            homeGap +
            e.option +
            e.bottomReserve;
        expect(totalExpanded, closeTo(window, 1.0));
      },
    );
  }

  test('the fold never collapses to nothing on tiny split-screen windows', () {
    final m = homeMetrics(
      screen: const Size(320, 420),
      topInset: 24,
      navBarInset: 48,
      textGrow: CrowdTokens.maxTextScale,
    );
    expect(m.fold, greaterThanOrEqualTo(homeGap));
    expect(m.expanded.compactStart, isTrue);
    expect(m.expanded.start, equals(56.0));
  });

  test('21:9 tall displays cap hero and keep primary cards in thumb reach', () {
    final tall = homeMetrics(
      screen: const Size(412, 1004),
      topInset: 24,
      navBarInset: 24,
      textGrow: 1.0,
    );
    expect(tall.hero, lessThanOrEqualTo(1004 * 0.54 + 0.01));
    expect(tall.expanded.fills, isTrue);
  });
}
