import 'package:flutter/material.dart';

enum EffectStyle { basic, pulse, flow, flash }

enum EventPhase { idle, testing, warmup, live }

enum VisualizerRole { solo, host, client }

enum ColorPalette { monochrome, nature, opulence, prestige, tenderness, energy, custom }

class VisualizerSettings {
  final ColorPalette palette;
  final EffectStyle style;
  final int qualityLevel; // 0=SAFE, 1=BALANCED, 2=HIGH
  final Color? customColor1;
  final Color? customColor2;
  final Color? customColor3;
  // Auto-brightness is always enabled — saves battery by dimming screen during quiet sections.
  bool get autoBrightness => true;

  VisualizerSettings({
    required this.palette,
    required this.style,
    this.qualityLevel = 1,
    this.customColor1,
    this.customColor2,
    this.customColor3,
  });

  VisualizerSettings copyWith({
    ColorPalette? palette,
    EffectStyle? style,
    int? qualityLevel,
    Color? customColor1,
    Color? customColor2,
    Color? customColor3,
  }) {
    return VisualizerSettings(
      palette: palette ?? this.palette,
      style: style ?? this.style,
      qualityLevel: qualityLevel ?? this.qualityLevel,
      customColor1: customColor1 ?? this.customColor1,
      customColor2: customColor2 ?? this.customColor2,
      customColor3: customColor3 ?? this.customColor3,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VisualizerSettings &&
          other.palette == palette &&
          other.style == style &&
          other.qualityLevel == qualityLevel &&
          other.customColor1 == customColor1 &&
          other.customColor2 == customColor2 &&
          other.customColor3 == customColor3;

  @override
  int get hashCode =>
      Object.hash(palette, style, qualityLevel, customColor1, customColor2, customColor3);

  // Serialization — uses palette name (not index) to survive enum reordering
  Map<String, dynamic> toJson() {
    return {
      'palette': palette.name,
      'style': style.index,
      'qualityLevel': qualityLevel,
      if (customColor1 != null) 'customColor1': customColor1!.toARGB32(),
      if (customColor2 != null) 'customColor2': customColor2!.toARGB32(),
      if (customColor3 != null) 'customColor3': customColor3!.toARGB32(),
    };
  }

  factory VisualizerSettings.fromJson(Map<String, dynamic> json) {
    ColorPalette palette;
    final rawPalette = json['palette'];
    if (rawPalette is int) {
      // Legacy: old saves used integer index — migrate gracefully
      const legacyMap = {
        0: ColorPalette.monochrome,
        1: ColorPalette.prestige,   // was rainbow → prestige
        2: ColorPalette.nature,
        3: ColorPalette.opulence,
        4: ColorPalette.prestige,
        5: ColorPalette.tenderness,
        6: ColorPalette.energy,
        7: ColorPalette.custom,
      };
      palette = legacyMap[rawPalette] ?? ColorPalette.prestige;
    } else {
      palette = ColorPalette.values.firstWhere(
        (p) => p.name == rawPalette,
        orElse: () => ColorPalette.prestige,
      );
    }
    return VisualizerSettings(
      palette: palette,
      style: EffectStyle.values[json['style'] as int? ?? 0],
      qualityLevel: json['qualityLevel'] as int? ?? 1,
      customColor1: json['customColor1'] != null
          ? Color(json['customColor1'] as int)
          : null,
      customColor2: json['customColor2'] != null
          ? Color(json['customColor2'] as int)
          : null,
      customColor3: json['customColor3'] != null
          ? Color(json['customColor3'] as int)
          : null,
    );
  }
}

final Map<ColorPalette, List<Color>> paletteColors = {
  // BLACK AND WHITE, by the owner's decision of 2026-09-14, and it is the one
  // palette exempt from §11.3's two limits.
  //
  // The history, because the exemption has to be read with it: this pair was
  // #000000/#FFFFFF until 2026-09-13, when it became cool white against warm
  // white — dL 1.000 against a 0.45 ceiling, V 0.0 against a 0.85 floor. The
  // owner's verdict on the replacement, 2026-09-14: ugly and unsuitable. Black
  // and white is what this palette is FOR.
  //
  // What still protects the viewer, and must not be weakened to make this
  // prettier: invariant 2 keeps swaps at least 334 ms apart, which is WCAG
  // 2.3.1's three-per-second boundary, and §11.4's reduced-flashing mode halves
  // it again for anyone who asks. The 0.45 ceiling was this project's own extra
  // margin on top of that standard, not the standard itself.
  //
  // The black is pure #000000 on purpose: on the OLED panels the show runs on
  // that is pixels OFF, which is as black as a phone can be. `ColorSafety`
  // never lifts the bottom end — it only trims the top, so the white renders at
  // 245 — and §18.6-a keeps the drawn colour the palette colour bit for bit.
  ColorPalette.monochrome: const [Color(0xFF000000), Color(0xFFFFFFFF)],
  // Barça. Hues kept, both lifted out of the dark: was #004D98/#A50044 at HSV
  // value 0.60/0.65 against the 0.85 floor in spec v3.6 §11.3. dL was already
  // the best of any palette (0.008) and stays there (0.027).
  ColorPalette.nature:     const [Color(0xFF2E7FE8), Color(0xFFE84D8A)], // Barça
  ColorPalette.opulence:   const [Color(0xFFFF7A00), Color(0xFF00BFFF)], // Surf
  ColorPalette.prestige:   const [Color(0xFFFF00C0), Color(0xFFFFD000)], // Glam
  // Volt. Hues unchanged — acid lime against violet — but the brightness gap
  // is closed: was #CCFF00/#9B59FF at dL 0.630, now dL 0.274, V 0.87/1.00.
  //
  // The 0.85 floor is HARD and #AEDD00 clears it by 0.02. Nobody may darken
  // this hue "a little" without re-measuring: one step down and the palette
  // stops satisfying the rule, silently, with nothing on screen to show it.
  // test/audio/grid_engine_test.dart test 27 is what catches it.
  ColorPalette.tenderness: const [Color(0xFFAEDD00), Color(0xFFB583FF)], // Volt
  ColorPalette.energy:     const [Color(0xFFFF1060), Color(0xFF00EAB0)], // Rush
  ColorPalette.custom:     const [Color(0xFFFFFFFF), Color(0xFFFFFFFF)],
};

/// Convert a [Color] to a CSS hex string, e.g. '#FF6F61'.
String colorToHex(Color color) {
  final hex = color.toARGB32().toRadixString(16).padLeft(8, '0');
  return '#${hex.substring(2).toUpperCase()}';
}

/// Resolve the actual colors for settings, using custom colors when palette is custom.
/// Returns 2 colors for normal palettes, 3 for custom when a third color is set.
List<Color> resolveColors(VisualizerSettings settings) {
  if (settings.palette == ColorPalette.custom) {
    final c1 = settings.customColor1 ?? const Color(0xFFFFFFFF);
    final c2 = settings.customColor2 ?? const Color(0xFFFFFFFF);
    final c3 = settings.customColor3;
    return c3 != null ? [c1, c2, c3] : [c1, c2];
  }
  return paletteColors[settings.palette] ?? [const Color(0xFF00E5FF), const Color(0xFFFF4081)];
}

/// Type-safe keys for [OrgEventRepository.saveSettings] / [loadSettings].
/// Use these instead of raw string literals to catch category typos at compile time.
abstract final class SettingsCategory {
  static const String access   = 'access';
  static const String flow     = 'flow';
  static const String audience = 'audience';
  static const String controls = 'controls';
  static const String event    = 'event';
}

class Group {
  final String id;
  final String name;
  final int memberCount;
  final bool isActive;
  final bool? _isLocked;
  final String? lockPin;

  Group({
    required this.id,
    required this.name,
    required this.memberCount,
    required this.isActive,
    bool? isLocked,
    this.lockPin,
  }) : _isLocked = isLocked;

  bool get isLocked => _isLocked ?? false;
}
