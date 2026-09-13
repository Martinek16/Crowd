import 'dart:ui';

class StyleColorPalette {
  final String name;
  final List<Color> colors;

  const StyleColorPalette({required this.name, required this.colors});
}

class ColorPalettes {
  ColorPalettes._();

  // PREVIEW ONLY — these are NOT the colours the light show renders. The show
  // reads `paletteColors` in lib/common/models.dart, which is deliberately far
  // more saturated (every entry sits at 100 % of the chroma sRGB allows at its
  // lightness). This table is the calmer swatch set: colours sit a touch
  // brighter than fully muted so each swatch reads clearly in the palette grid
  // against the app's #F7F4EE surface, while the two hues in every pair stay
  // well separated (e.g. a distinct orange vs. a distinct yellow) — still calm
  // enough not to look like raw neon. Keep the HUES in step with
  // `paletteColors` so a swatch still identifies its palette; the saturation
  // difference is intentional and must not be "fixed" by copying either table
  // onto the other.
  static const List<StyleColorPalette> all = [
    StyleColorPalette(name: 'Mono', colors: [
      Color(0xFFF4F4F4), // cool white
      Color(0xFFF2D7A8), // warm white — hue in step with paletteColors
    ]),
    StyleColorPalette(name: 'Barça', colors: [
      Color(0xFF3D86DA), // brighter blue
      Color(0xFFCB4258), // deeper red — matched to the blue's brightness
    ]),
    StyleColorPalette(name: 'Surf', colors: [
      Color(0xFFF59331), // clear orange
      Color(0xFF45BEE0), // sky blue
    ]),
    StyleColorPalette(name: 'Glam', colors: [
      Color(0xFFE070B8), // bright pink
      Color(0xFFF2CB4E), // clear yellow-gold (distinct from Surf's orange)
    ]),
    StyleColorPalette(name: 'Volt', colors: [
      Color(0xFFC1DC55), // lime
      Color(0xFFA487EC), // violet
    ]),
    StyleColorPalette(name: 'Rush', colors: [
      Color(0xFFF06088), // rose
      Color(0xFF4FD8B2), // aqua
    ]),
    // Custom palette placeholder — preview uses user's chosen colors
    StyleColorPalette(name: 'Custom', colors: [
      Color(0xFF5AD2E4),
      Color(0xFFEC7E9C),
    ]),
  ];

  static StyleColorPalette getByIndex(int index) => all[index % all.length];
}
