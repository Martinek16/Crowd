import 'dart:io';

import 'package:crowd/features/visualizer/visual_state_machine.dart';
import 'package:flutter_test/flutter_test.dart';

/// Small executable model of the render-ticker branch. The source-contract
/// assertions below pin the model to the production ordering: grid ticks run,
/// then swapChanged is sampled, then idle is chosen, then the interval guard
/// runs.
class _TickerProbe {
  _TickerProbe({required this.intervalUs});

  final int intervalUs;
  int lastRepaintUs = 0;
  bool showingA = true;
  bool lastPaintedShowingA = true;
  final List<int> paints = <int>[];

  void tick(
    int nowUs, {
    required bool silent,
    required bool basic,
    bool beatFlash = false,
    bool brandActive = false,
    bool gridFlipInsideTick = false,
  }) {
    // The grid flip lands first and the snapshot sees it, as in production
    // (issue-12: read after the grid ticks, so a flip on this vsync is not
    // held back by the idle throttle).
    if (gridFlipInsideTick) showingA = !showingA;
    final swapChanged = showingA != lastPaintedShowingA;

    var idle = !(swapChanged || beatFlash) && (silent || basic);
    if (brandActive) idle = false;
    if (idle && nowUs - lastRepaintUs < intervalUs) return;

    lastPaintedShowingA = showingA;
    lastRepaintUs = nowUs;
    paints.add(nowUs);
  }
}

void main() {
  // Whitespace-collapsed, so the source contract survives `dart format`.
  final source = File(
    'lib/features/visualizer/visualizer_screen.dart',
  ).readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');
  final intervalMatch = RegExp(
    r'_idleRepaintIntervalUs\s*=\s*(\d+)',
  ).firstMatch(source);
  final intervalUs = int.parse(intervalMatch!.group(1)!);

  test('probe is pinned to the production throttle and branch ordering', () {
    expect(intervalUs, 250000);
    expect(
      source,
      contains(
        'final swapChanged = eff is SwapEffect && '
        'eff.isShowingA != _lastPaintedShowingA;',
      ),
    );
    expect(
      source.indexOf('_handleHostGridTick(eff);'),
      lessThan(source.indexOf('final swapChanged =')),
    );
    expect(
      source.indexOf('_handleClientGridTick(eff);'),
      lessThan(source.indexOf('final swapChanged =')),
    );
    expect(
      source,
      contains('} else if (_isSilent || _currentStyle == EffectStyle.basic) {'),
    );
    expect(
      source,
      contains(
        'if (idle && nowUs - _lastRepaintUs < '
        '_idleRepaintIntervalUs) return;',
      ),
    );
  });

  test('active basic music settles at about 4 repaint frames per second', () {
    final probe = _TickerProbe(intervalUs: intervalUs);
    // 60 Hz vsync, active audio, basic style, no swaps or beat-flash overlay.
    for (var frame = 0; frame <= 120; frame++) {
      probe.tick(frame * 16667, silent: false, basic: true);
    }

    expect(probe.paints.take(7).toList(), <int>[
      250005,
      500010,
      750015,
      1000020,
      1250025,
      1500030,
      1750035,
    ]);
    expect(probe.paints.length, 8); // Four ticker repaints per steady-state second.
  });

  test('reactive or packet-driven swap repaints on the next vsync', () {
    final probe = _TickerProbe(intervalUs: intervalUs)
      ..tick(250005, silent: false, basic: true);
    probe.showingA = false; // Swap happened before the render ticker callback.
    probe.tick(266672, silent: false, basic: true);

    expect(probe.paints, <int>[250005, 266672]);
  });

  test('grid swap inside ticker paints on the same vsync', () {
    // It used to wait one extra vsync: swapChanged was sampled before the
    // grid flip, so the flip fell into the idle throttle for a frame.
    final probe = _TickerProbe(intervalUs: intervalUs)
      ..tick(250005, silent: false, basic: true);
    probe.tick(
      266672,
      silent: false,
      basic: true,
      gridFlipInsideTick: true,
    );
    expect(probe.paints, <int>[250005, 266672]);
  });

  test('beat flash and hidden brand bypass the idle interval', () {
    final flash = _TickerProbe(intervalUs: intervalUs)
      ..tick(16667, silent: false, basic: true, beatFlash: true);
    final brand = _TickerProbe(intervalUs: intervalUs)
      ..tick(16667, silent: false, basic: true, brandActive: true);

    expect(flash.paints, <int>[16667]);
    expect(brand.paints, <int>[16667]);
  });

  _vsmDiagnostics();
}

/// ── 0.1b — the animation time base ────────────────────────────────────────
///
/// The colour swap is NOT quantised by the idle gate (measured above: one
/// vsync, grid-driven or not). The animation clock was.
///
/// Until 2026-09-13 [VisualizerPainter] was handed `_frameTimeMs`, the TICKER
/// delta (~16.67 ms), stamped above the throttle `return` and therefore the same
/// whether a frame was painted or skipped. Every `paint`-driven animation
/// advanced 16.67 ms per PAINT instead of per vsync, so at the basic-style 4 fps
/// idle floor it ran 15x slow. Nothing was visible in the field because
/// `se_pulse_gain` is 0 on 1.4.9-1.5.2, so the only consumer in SwapEffect
/// (`if (pulse > 0.01 && gain > 0)`) never ran. Correctness bug, not the cause
/// of any reported unevenness.
///
/// The screen now measures the gap between painted frames. These tests pin the
/// fix and record what the old behaviour cost, so a regression is loud.
void _vsmDiagnostics() {
  const double tickerDeltaMs = 16.666666666666668; // 60 Hz vsync
  const double idleFrameMs = 250.0; // _idleRepaintIntervalUs

  /// Paints needed for a peak-1.0 trigger to fall back to idle, using the
  /// production SwapEffect VSM settings.
  int paintsToIdle(double perPaintMs) {
    final vsm = VisualStateMachine(minHoldMs: 150, decayK: 5.5);
    vsm.trigger(1.0);
    var paints = 0;
    while (vsm.advance(perPaintMs) > 0 && paints < 10000) {
      paints++;
    }
    return paints;
  }

  test('painter is fed the paint delta, not the ticker delta', () {
    final source = File(
      'lib/features/visualizer/visualizer_screen.dart',
    ).readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');
    expect(
      source,
      contains('deltaTimeMs: _paintDeltaMs > 0 ? _paintDeltaMs : 16.67'),
    );
    // Measured from _lastRepaintUs, i.e. the previous PAINTED frame …
    expect(
      source,
      contains('? ((nowUs - _lastRepaintUs) / 1000.0).clamp(0.0, '
          '_maxPaintDeltaMs)'),
    );
    // … and assigned before _lastRepaintUs moves, or the delta is always zero.
    expect(
      source.indexOf('_paintDeltaMs = _lastRepaintUs > 0'),
      lessThan(source.indexOf('if (_brandActive) _brandParity = !_brandParity;')),
    );
    // The ticker delta is still stamped above the throttle return — that is
    // correct for frame-time telemetry, and exactly why it must not be reused
    // as the animation clock.
    expect(
      source.indexOf('_frameTimeMs = (nowUs - _lastTickerTimestampUs)'),
      lessThan(source.indexOf('if (idle && nowUs - _lastRepaintUs <')),
    );
    // MS-07 removed the dead beat-flash overlay entirely, so nothing from it
    // can break `idle` during music; only swaps or pulses wake Basic.
    expect(source, isNot(contains('_BeatFlashPainter')));
    expect(source, isNot(contains('_beatFlashIntensity')));
  });

  test('with the real delta a pulse lasts the same wall time at any paint rate',
      () {
    final atVsync = paintsToIdle(tickerDeltaMs) * tickerDeltaMs;
    final atIdleFloor = paintsToIdle(idleFrameMs) * idleFrameMs;

    // ~0.86 s: 150 ms hold + exponential decay to 0.02. The VSM clamps its
    // decay step at dt = 0.1 s, so a 250 ms frame decays less per frame and the
    // idle-floor figure lands a little long — but within the same second,
    // instead of 15x out.
    expect(atVsync, closeTo(866.0, 20.0));
    expect(atIdleFloor / atVsync, lessThan(2.5));
  });

  test('regression record: the ticker delta stretched a pulse to 10.6 s', () {
    // 1.5.1 field aggregate: 7474 swaps / 8983 s = 0.83 swaps/s, and every swap
    // buys exactly one extra paint on top of the 4 Hz idle floor.
    const swapsPerSecond = 0.83;
    const paintsPerSecond = 1000.0 / idleFrameMs + swapsPerSecond;
    final wallMsPerPaint = 1000.0 / paintsPerSecond;
    // The old code advanced the VSM by one ticker delta per paint.
    final oldPulseWallMs = paintsToIdle(tickerDeltaMs) * wallMsPerPaint;

    expect(wallMsPerPaint, closeTo(207.0, 2.0));
    expect(oldPulseWallMs, closeTo(10559.0, 50.0));
    // Against a 1205 ms mean swap interval the VSM was re-triggered 8.8x before
    // it could decay, so `pulse` sat pinned near 1.0.
    expect(oldPulseWallMs * swapsPerSecond / 1000.0, greaterThan(8.0));
  });
}
