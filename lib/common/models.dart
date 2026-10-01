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
  /// Auto-brightness: screen brightness follows audio energy, capped by battery.
  /// Stored nullable to survive hot reload of pre-existing instances.
  final bool? _autoBrightness;
  bool get autoBrightness => _autoBrightness ?? false;

  /// Automatically pick the visualizer effect based on the live audio.
  /// Defaults to true on new installs so users get a zero-config experience.
  /// Nullable to survive hot reload of pre-existing serialized instances.
  final bool? _autoEffect;
  bool get autoEffect => _autoEffect ?? true;

  VisualizerSettings({
    required this.palette,
    required this.style,
    this.qualityLevel = 1,
    this.customColor1,
    this.customColor2,
    this.customColor3,
    bool autoBrightness = false,
    bool autoEffect = true,
  })  : _autoBrightness = autoBrightness,
        _autoEffect = autoEffect;

  VisualizerSettings copyWith({
    ColorPalette? palette,
    EffectStyle? style,
    int? qualityLevel,
    Color? customColor1,
    Color? customColor2,
    Color? customColor3,
    bool? autoBrightness,
    bool? autoEffect,
  }) {
    return VisualizerSettings(
      palette: palette ?? this.palette,
      style: style ?? this.style,
      qualityLevel: qualityLevel ?? this.qualityLevel,
      customColor1: customColor1 ?? this.customColor1,
      customColor2: customColor2 ?? this.customColor2,
      customColor3: customColor3 ?? this.customColor3,
      autoBrightness: autoBrightness ?? this.autoBrightness,
      autoEffect: autoEffect ?? this.autoEffect,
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
          other.customColor3 == customColor3 &&
          other._autoBrightness == _autoBrightness &&
          other._autoEffect == _autoEffect;

  @override
  int get hashCode => Object.hash(palette, style, qualityLevel, customColor1,
      customColor2, customColor3, _autoBrightness, _autoEffect);

  // Serialization — uses palette name (not index) to survive enum reordering
  Map<String, dynamic> toJson() {
    return {
      'palette': palette.name,
      'style': style.index,
      'qualityLevel': qualityLevel,
      'autoBrightness': autoBrightness,
      'autoEffect': autoEffect,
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
      autoBrightness: json['autoBrightness'] as bool? ?? false,
      autoEffect: json['autoEffect'] as bool? ?? true,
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
  ColorPalette.monochrome: const [Color(0xFFFFFFFF), Color(0xFF000000)],
  ColorPalette.nature:     const [Color(0xFF9CAF88), Color(0xFFF7E7CE)],
  ColorPalette.opulence:   const [Color(0xFF1B3A5C), Color(0xFF9B1B30)],
  ColorPalette.prestige:   const [Color(0xFF5B2C6F), Color(0xFFFFEB3B)],
  ColorPalette.tenderness: const [Color(0xFFE8B4B8), Color(0xFF4A4A4A)],
  ColorPalette.energy:     const [Color(0xFFFF6F61), Color(0xFF008080)],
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
