import 'dart:ui';

class StyleColorPalette {
  final String name;
  final List<Color> colors;

  const StyleColorPalette({required this.name, required this.colors});
}

class ColorPalettes {
  ColorPalettes._();

  static const List<StyleColorPalette> all = [
    StyleColorPalette(name: 'Mono', colors: [
      Color(0xFFFFFFFF),
      Color(0xFF000000),
    ]),
    StyleColorPalette(name: 'Nature', colors: [
      Color(0xFF9CAF88),
      Color(0xFFF7E7CE),
    ]),
    StyleColorPalette(name: 'Opulence', colors: [
      Color(0xFF1B3A5C),
      Color(0xFF9B1B30),
    ]),
    StyleColorPalette(name: 'Prestige', colors: [
      Color(0xFF5B2C6F),
      Color(0xFFFFEB3B),
    ]),
    StyleColorPalette(name: 'Tenderness', colors: [
      Color(0xFFE8B4B8),
      Color(0xFF4A4A4A),
    ]),
    StyleColorPalette(name: 'Energy', colors: [
      Color(0xFFFF6F61),
      Color(0xFF008080),
    ]),
    // Custom palette placeholder — preview uses user's chosen colors
    StyleColorPalette(name: 'Custom', colors: [
      Color(0xFF00E5FF),
      Color(0xFFFF4081),
    ]),
  ];

  static StyleColorPalette getByIndex(int index) => all[index % all.length];
}
