import 'dart:ui';

import '../../common/crowd_color_math.dart';

/// Panel-brightness floor with the rest of the dim done in the pixels
/// (issue-105, upgraded in issue-142 for full 0.85–1.0 PWM lock).
///
/// Motivation: OLED panels dim with PWM; the lower the panel brightness, the
/// shorter the ON pulses, and a phone camera filming the crowd catches dark
/// bands across the screens (rolling shutter against PWM). With a high floor
/// the panel stays at or above [floor] and the remaining dim is painted over
/// the frame ([modulateGrey], applied by `VisualizerPainter` after the effect).
///
/// Pure Dart, deterministic.
class ContentDim {
  const ContentDim._();

  /// Splits a wanted panel brightness into (panel, gain): the panel never goes
  /// under [floor]; `panel * gain == value`. [floor] <= 0 = off (gain 1).
  static (double panel, double gain) split(double value, double floor) {
    final v = value.clamp(0.0, 1.0);
    if (floor <= 0 || v >= floor) return (v, 1.0);
    final f = floor.clamp(0.0, 1.0);
    return (f, f <= 0 ? 1.0 : v / f);
  }

  /// Grey for a `BlendMode.modulate` pass that multiplies the painted frame's
  /// linear light by about [gain]: modulate multiplies the stored (sRGB
  /// encoded) values, so the grey is the encoded form of [gain].
  static Color modulateGrey(double gain) {
    final v = CrowdColorMath.linearToSrgb(gain.clamp(0.0, 1.0));
    return Color.from(alpha: 1.0, red: v, green: v, blue: v);
  }
}
