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
    ColorPalette.monochrome => 'mono',
    ColorPalette.nature => 'fire_ice',
    ColorPalette.opulence => 'barca',
    ColorPalette.prestige => 'electric',
    ColorPalette.tenderness => 'berry',
    ColorPalette.energy => 'watermelon',
    ColorPalette.sunset => 'sunset',
    ColorPalette.aurora => 'aurora',
    ColorPalette.coral => 'coral',
    ColorPalette.lagoon => 'lagoon',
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

/// The seven presets, and what the show actually draws — the palette grid reads
/// this same table, so a swatch is the output colour bit for bit.
///
/// MATTE SET, owner's decision of 2026-09-28. It replaces the fully saturated
/// table and, with it, spec v3.6 §11.3's HSV-value floor of 0.85: every colour
/// here is deliberately below it, because matte is what the brand is. The floor
/// existed to stop palettes from looking washed out on a phone, which is a
/// taste rule, and the owner has made the opposite call.
///
/// What did NOT move, and must not: the 334 ms swap floor (invariant 2, WCAG
/// 2.3.1's three-per-second boundary), §11.4's reduced-flashing mode, and the
/// saturated-red ratio — no colour here reaches R/(R+G+B) 0.8, and the two reds
/// measure 0.57 and 0.67. Those are viewer-safety rules, not taste.
///
/// The luminance-gap ceiling of 0.45 survives with two named exemptions, Mono
/// and Electric; see `test/audio/grid_engine_test.dart` test 27, which is what
/// stops that list from growing.
final Map<ColorPalette, List<Color>> paletteColors = {
  // Mono. Was pure #000000/#FFFFFF (owner, 2026-09-14) and is now the app's own
  // near-black against its cream: the palette that used to be a torch is now
  // the brand's two neutrals. dL 0.907 — the largest gap of any palette, which
  // is why it keeps the exemption it has always had.
  ColorPalette.monochrome: const [Color(0xFF1C1B19), Color(0xFFF6F4E7)],
  // Fire & Ice — teal against orange, and the default a new install opens on.
  // dL 0.044, the tightest pair in the set.
  ColorPalette.nature: const [Color(0xFF0F95B0), Color(0xFFF26838)],
  // Barça — the club's blue and garnet, at last close to the real ones. dL
  // 0.004: the two read as one brightness, which is exactly the point.
  ColorPalette.opulence: const [Color(0xFF3A5BA8), Color(0xFFA8324F)],
  // Electric — violet against soft yellow. dL 0.575, over the 0.45 ceiling:
  // the second exemption, granted with the matte set because the pair is what
  // "electric" means here. Still far inside the mono gap that ships today, and
  // the 334 ms floor is untouched.
  ColorPalette.prestige: const [Color(0xFF6B4FA8), Color(0xFFF4D864)],
  // Berry — magenta against a dusty lime. dL 0.299.
  ColorPalette.tenderness: const [Color(0xFFC04E8A), Color(0xFFA9C44A)],
  // Watermelon — flesh green against rind red. dL 0.266.
  ColorPalette.energy: const [Color(0xFF6FBF98), Color(0xFFD13631)],
  // Sunset — amber against the deep plum the hero already uses. dL 0.412, the
  // widest gap in the set that still clears the ceiling.
  ColorPalette.sunset: const [Color(0xFFE7A72C), Color(0xFF602238)],
  // Aurora — the app's near-black against the mint the avatars use. dL 0.430,
  // inside the 0.45 ceiling without an exemption. Replaced Watermelon and
  // Sunset in the "Your show" grid and the org dashboard on 2026-09-28; both
  // stay in this table only for stored values ([retiredPalettes]).
  ColorPalette.aurora: const [Color(0xFF14201A), Color(0xFF6FBF98)],
  // Coral — deep indigo against warm coral. dL 0.295; the coral's red share
  // is 0.51, far from the 0.8 wall. Took Aurora's place in the grid on
  // 2026-09-30; Aurora stays here for the same reason Sunset did.
  ColorPalette.coral: const [Color(0xFF2E3A8C), Color(0xFFF0806A)],
  // Lagoon — deep emerald against soft pink. dL 0.251; the pink's red share is
  // 0.41. Filled the grid's empty seventh cell on 2026-10-02: the set had no
  // green and no pink.
  ColorPalette.lagoon: const [Color(0xFF1F8A70), Color(0xFFEE9AB6)],
  ColorPalette.custom: const [Color(0xFFFFFFFF), Color(0xFFFFFFFF)],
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
  return paletteColors[settings.palette] ??
      [const Color(0xFF00E5FF), const Color(0xFFFF4081)];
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
