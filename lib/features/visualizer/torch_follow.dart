import 'dart:math' as math;

import '../../audio/show_state.dart';
import 'flash_fade.dart';

/// `fe_torch_follow` (off): how strong the torch is while Flash has it on, taken
/// from the shared state's brightness step. It only chooses the
/// strength: when the light is on or off stays the effect's decision, so no
/// flash is added.
class TorchFollow {
  /// Each step twice the one under it (owner 2026-12-24): quiet, usual, loud,
  /// and the short peak at full. Closer ones (50/75/100 %) could hardly be told
  /// apart on a blinking lamp.
  static const Map<ShowLight, double> levels = {
    ShowLight.rest: 0.125,
    ShowLight.breath: 0.125,
    ShowLight.open: 0.125,
    ShowLight.calm: 0.125,
    ShowLight.usual: 0.25,
    ShowLight.full: 0.50,
    ShowLight.peak: 1.00,
  };

  double _level = 0; // 0 = the light is off

  /// The level for this frame, 0 = off. Latched when the light turns on; while
  /// lit it only ever rises, once, to full on a [punch] (a sudden hit). It
  /// never falls before the light goes off, so a punch adds no flash.
  /// [heatOk] false wins over all.
  double step({
    required bool on,
    required ShowLight light,
    required int steps,
    bool heatOk = true,
    bool punch = false,
  }) {
    if (!on || !heatOk) return _level = 0;
    if (punch) return _level = 1;
    if (_level <= 0) {
      // A lamp with few steps takes its lowest, never none: "on" stays on.
      _level = math.max(
        quantiseTorchLevel(levels[light]!, steps),
        1 / math.min(math.max(steps, 1), 8),
      );
    }
    return _level;
  }
}
