import 'dart:math' as math;
import 'dart:ui';

/// Panel-brightness floor with the rest of the dim done in the pixels
/// (issue-105, dark `brt_os_floor`).
///
/// Motivation: OLED panels dim with PWM; the lower the panel brightness, the
/// shorter the ON pulses, and a phone camera filming the crowd catches dark
/// bands across the screens (rolling shutter against PWM). The show used to
/// run the panel at 15–22 % in quiet parts. With a floor the panel never goes
/// below [floor] and the remaining dim is painted over the frame
/// ([modulateGrey], applied by `VisualizerPainter` after the effect), so the
/// light the eye gets is the same while the panel keeps a long duty cycle.
/// OLED power follows pixel level, so the battery cost is close to unchanged.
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
    final v = _encode(gain.clamp(0.0, 1.0));
    return Color.from(alpha: 1.0, red: v, green: v, blue: v);
  }

  static double _decode(double v) => v <= 0.04045
      ? v / 12.92
      : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

  static double _encode(double v) => v <= 0.0031308
      ? v * 12.92
      : 1.055 * math.pow(v, 1 / 2.4).toDouble() - 0.055;
}
