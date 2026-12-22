import 'package:flutter/material.dart';

enum EffectStyle { basic, pulse, flow, flash }

enum EventPhase { idle, testing, warmup, live }

enum VisualizerRole { solo, host, client }

// `sunset` is appended rather than slotted into reading order on purpose:
// settings serialize the palette by NAME, but anything that ever stored an
// index would shift under an insert. Reading order lives in the Setup screen's
// own list.
enum ColorPalette {
  monochrome,
  nature,
  opulence,
  prestige,
  tenderness,
  energy,
  custom,
  sunset,
  // Appended for the same reason `sunset` was, and for one more: the group
  // wire sends the palette as an INDEX (`visualizer_screen` reads
  // `ColorPalette.values[paletteIdx]`), so an insert would repaint every
  // guest on an older build.
  aurora,
  // Appended, like the two above. An older guest clamps an index it does not
  // know to its own last value, so it draws Aurora for this one until it
  // updates — wrong colours, not a crash.
  coral,
  // Appended, like the three above; an older guest draws Coral for it.
  lagoon,
}

/// Palettes no picker offers any more (2026-09-28). They stay in
/// [paletteColors] so a stored, preset or synced value still draws; every place
/// that reads one moves it to Fire & Ice through [migrateRetiredPalette].
const Set<ColorPalette> retiredPalettes = {
  ColorPalette.energy,
  ColorPalette.sunset,
  ColorPalette.aurora,
};

ColorPalette migrateRetiredPalette(ColorPalette p) =>
    retiredPalettes.contains(p) ? ColorPalette.nature : p;

extension ColorPaletteTelemetry on ColorPalette {
  /// The name the user sees, for telemetry and analytics only. The enum NAME
  /// stays the persistence and wire key (saved settings, org presets, org
  /// dashboard controls), so it cannot follow a rename in the UI.
  String get telemetryId => switch (this) {
    ColorPalette.monochrome => 'acid_rave',
    ColorPalette.nature => 'ember_champagne',
    ColorPalette.opulence => 'sunset_arena',
    ColorPalette.prestige => 'festival_pulse',
    ColorPalette.tenderness => 'neon_club',
    ColorPalette.energy => 'watermelon',
    ColorPalette.sunset => 'sunset',
    ColorPalette.aurora => 'aurora',
    ColorPalette.coral => 'crimson_voltage',
    ColorPalette.lagoon => 'aurora_bloom',
    ColorPalette.custom => 'custom',
  };
}

class VisualizerSettings {
  final ColorPalette palette;
  final EffectStyle style;
  final int qualityLevel; // 0=SAFE, 1=BALANCED, 2=HIGH
  final Color? customColor1;
  final Color? customColor2;
  final Color? customColor3;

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
    bool clearCustomColor3 = false,
  }) {
    return VisualizerSettings(
      palette: palette ?? this.palette,
      style: style ?? this.style,
      qualityLevel: qualityLevel ?? this.qualityLevel,
      customColor1: customColor1 ?? this.customColor1,
      customColor2: customColor2 ?? this.customColor2,
      customColor3: clearCustomColor3
          ? null
          : (customColor3 ?? this.customColor3),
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
  int get hashCode => Object.hash(
    palette,
    style,
    qualityLevel,
    customColor1,
    customColor2,
    customColor3,
  );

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
        1: ColorPalette.prestige, // was rainbow → prestige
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
        // A name this build does not know: the default palette.
        orElse: () => ColorPalette.nature,
      );
    }
    final parsedC3 = json['customColor3'] != null
        ? Color(json['customColor3'] as int)
        : null;
    final customColor3 =
        parsedC3 != null && parsedC3.toARGB32() == 0xFFFFFFFF ? null : parsedC3;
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
      customColor3: customColor3,
    );
  }
}

/// Paired stage + matte-UI colour specification for a curated concert palette
/// (issue-142). Stage colours drive the full-screen show in sRGB; matte UI
/// twins (-14 to -18 % OKLCH chroma) keep menus calm in dark venues.
class PaletteSpec {
  const PaletteSpec({
    required this.concert,
    required this.uiTwin,
    required this.uiAccentStart,
  });

  final List<Color> concert;
  final List<Color> uiTwin;
  final Color uiAccentStart;
}

/// Seven locked concert palettes (14 unique colours, OKLab ΔE >= 0.106 across
/// all 91 pairs, H-K balanced in the dark, Machado CVD ΔE >= 0.170, OLED load
/// index 0.22–0.52) mapped onto the existing wire-compatible [ColorPalette]
/// enum slots so group-sync indices never shift (issue-142).
const Map<ColorPalette, PaletteSpec> curatedPaletteSpecs = {
  // 1. Ember & Champagne — Crowd Signature, default on new installs.
  ColorPalette.nature: PaletteSpec(
    concert: [Color(0xFFF5641E), Color(0xFFFFECC4)],
    uiTwin: [Color(0xFFD7612E), Color(0xFFDFCFAF)],
    uiAccentStart: Color(0xFFCA5825),
  ),
  // 2. Sunset Arena — Mainstage warm/cool contrast (Golden Amber + Royal Blue).
  ColorPalette.opulence: PaletteSpec(
    concert: [Color(0xFFFFAE19), Color(0xFF1E56FF)],
    uiTwin: [Color(0xFFE3A036), Color(0xFF2151D9)],
    uiAccentStart: Color(0xFFE4A33E),
  ),
  // 3. Neon Club — EDM / Techno (Laser Cyan + Hot Magenta).
  ColorPalette.tenderness: PaletteSpec(
    concert: [Color(0xFF10DCEB), Color(0xFFF0209A)],
    uiTwin: [Color(0xFF3BC6D2), Color(0xFFD02F88)],
    uiAccentStart: Color(0xFF44C8D4),
  ),
  // 4. Festival Pulse — Stadium / Funk (Solar Yellow + Ultraviolet).
  ColorPalette.prestige: PaletteSpec(
    concert: [Color(0xFFF8E41E), Color(0xFF7832FF)],
    uiTwin: [Color(0xFFDFCF41), Color(0xFF6937D9)],
    uiAccentStart: Color(0xFFD5C63B),
  ),
  // 5. Acid Rave — DnB / Underground (Acid Lime + Electric Lavender).
  ColorPalette.monochrome: PaletteSpec(
    concert: [Color(0xFF8AE81C), Color(0xFFD466FF)],
    uiTwin: [Color(0xFF83D13B), Color(0xFFBA61DD)],
    uiAccentStart: Color(0xFF8DD156),
  ),
  // 6. Crimson Voltage — Rock / Hip-Hop (Crimson Red + Arctic Ice).
  // Linear red ratio ~0.96, Δu'v' ~0.267 → strictly capped <= 3/s by FlashLimiter.
  ColorPalette.coral: PaletteSpec(
    concert: [Color(0xFFDC142C), Color(0xFFA8D4FF)],
    uiTwin: [Color(0xFFC02830), Color(0xFF99BDE1)],
    uiAccentStart: Color(0xFFC33D3E),
  ),
  // 7. Aurora Bloom — House / Indie (Emerald Mint + Deep Berry, lowest OLED load).
  ColorPalette.lagoon: PaletteSpec(
    concert: [Color(0xFF14D880), Color(0xFFA61C62)],
    uiTwin: [Color(0xFF38C179), Color(0xFF902357)],
    uiAccentStart: Color(0xFF4BCC84),
  ),
};

/// Stage-mode output colours for every [ColorPalette] (including retired slots
/// kept for backward wire/storage compatibility).
final Map<ColorPalette, List<Color>> paletteColors = {
  ColorPalette.monochrome: curatedPaletteSpecs[ColorPalette.monochrome]!.concert,
  ColorPalette.nature: curatedPaletteSpecs[ColorPalette.nature]!.concert,
  ColorPalette.opulence: curatedPaletteSpecs[ColorPalette.opulence]!.concert,
  ColorPalette.prestige: curatedPaletteSpecs[ColorPalette.prestige]!.concert,
  ColorPalette.tenderness: curatedPaletteSpecs[ColorPalette.tenderness]!.concert,
  // Retired palettes kept for stored/synced backward compatibility.
  ColorPalette.energy: const [Color(0xFF6FBF98), Color(0xFFD13631)],
  ColorPalette.sunset: const [Color(0xFFE7A72C), Color(0xFF602238)],
  ColorPalette.aurora: const [Color(0xFF14201A), Color(0xFF6FBF98)],
  ColorPalette.coral: curatedPaletteSpecs[ColorPalette.coral]!.concert,
  ColorPalette.lagoon: curatedPaletteSpecs[ColorPalette.lagoon]!.concert,
  ColorPalette.custom: const [Color(0xFFFFFFFF), Color(0xFFFFFFFF)],
};

/// Matte UI preview twins for the palette grid and Dark Matte Home theme
/// (issue-142). Calmed ~14–18 % in OKLCH chroma so menus never glare in dark
/// clubs; transitions to full [paletteColors] on Go Live.
final Map<ColorPalette, List<Color>> paletteUiColors = {
  for (final e in curatedPaletteSpecs.entries) e.key: e.value.uiTwin,
  ColorPalette.energy: paletteColors[ColorPalette.energy]!,
  ColorPalette.sunset: paletteColors[ColorPalette.sunset]!,
  ColorPalette.aurora: paletteColors[ColorPalette.aurora]!,
  ColorPalette.custom: paletteColors[ColorPalette.custom]!,
};

/// Convert a [Color] to a CSS hex string, e.g. '#FF6F61'.
String colorToHex(Color color) {
  final hex = color.toARGB32().toRadixString(16).padLeft(8, '0');
  return '#${hex.substring(2).toUpperCase()}';
}

/// The first two colours of a custom palette as `RRGGBBRRGGBB`, for a host's
/// announcement; null for a curated palette, which its index describes.
String? customColorsHex(VisualizerSettings settings) {
  if (settings.palette != ColorPalette.custom) return null;
  return resolveColors(
    settings,
  ).take(2).map((c) => colorToHex(c).substring(1)).join();
}

/// Resolve the stage-mode output colors for settings, using custom colors when
/// palette is custom. Returns 2 colors for normal palettes, 3 for custom when
/// a third color is set.
List<Color> resolveColors(VisualizerSettings settings) {
  if (settings.palette == ColorPalette.custom) {
    final c1 = settings.customColor1 ?? const Color(0xFFFFFFFF);
    final c2 = settings.customColor2 ?? const Color(0xFFFFFFFF);
    final c3 = settings.customColor3;
    return c3 != null ? [c1, c2, c3] : [c1, c2];
  }
  return paletteColors[settings.palette] ??
      curatedPaletteSpecs[ColorPalette.nature]!.concert;
}

/// Resolve the matte UI preview colors for Setup swatches and Home Living Brand.
List<Color> resolveUiColors(VisualizerSettings settings) {
  if (settings.palette == ColorPalette.custom) {
    return resolveColors(settings);
  }
  return paletteUiColors[settings.palette] ??
      curatedPaletteSpecs[ColorPalette.nature]!.uiTwin;
}

/// Type-safe keys for [OrgEventRepository.saveSettings] / [loadSettings].
/// Use these instead of raw string literals to catch category typos at compile time.
abstract final class SettingsCategory {
  static const String access = 'access';
  static const String flow = 'flow';
  static const String audience = 'audience';
  static const String controls = 'controls';
  static const String event = 'event';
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
