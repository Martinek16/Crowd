import '../../audio/show_state.dart';
import 'flash_fade.dart';
import 'unified_brightness_envelope.dart';

/// `fe_torch_follow` (off): how strong the torch is while Flash has it on, taken
/// from the brightness step Basic's screen would have. It only chooses the
/// strength: when the light is on or off stays the effect's decision, so no
/// flash is added.
class TorchFollow {
  double _level = 0; // 0 = the light is off

  /// The level for this frame, 0 = off. Latched when the light turns on: the
  /// strength never moves while it is lit. [heatOk] false wins over all.
  double step({
    required bool on,
    required ShowLight light,
    required int steps,
    bool heatOk = true,
  }) {
    if (!on || !heatOk) return _level = 0;
    if (_level <= 0) {
      _level = quantiseTorchLevel(
        UnifiedBrightnessEnvelope.levels[light]!,
        steps,
      );
    }
    return _level;
  }
}
