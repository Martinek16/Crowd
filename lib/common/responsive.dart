import 'package:flutter/material.dart';

/// Design baseline width (iPhone 14 Pro, standard mid-range phone).
const double _kBaseWidth = 390.0;

/// Responsive sizing helpers via [BuildContext] extension.
///
/// Usage:
///   context.dp(16)  — scales dimensions (padding, icon size, radius, spacing)
///   context.sp(14)  — scales font sizes (tighter clamp for readability)
///
/// Both helpers are clamped so the UI never becomes unusably small on compact
/// phones or grotesquely large on tablets.
extension Responsive on BuildContext {
  /// Current logical screen width.
  double get screenWidth => MediaQuery.sizeOf(this).width;

  /// Scale a pixel dimension proportionally to the screen width.
  /// Clamped to [80 %–130 %] of the design value.
  double dp(double size) {
    final scale = (screenWidth / _kBaseWidth).clamp(0.80, 1.30);
    return size * scale;
  }

  /// Scale a font size proportionally.
  /// Clamped to [85 %–115 %] of the design value for readability.
  double sp(double size) {
    final scale = (screenWidth / _kBaseWidth).clamp(0.85, 1.15);
    return size * scale;
  }

  /// True when device width indicates a tablet (≥ 600 dp).
  bool get isTablet => screenWidth >= 600;

  /// True when device width is below typical modern phones (< 360 dp).
  bool get isSmallPhone => screenWidth < 360;
}
