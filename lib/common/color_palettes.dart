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
      Color(0xFF111111),
      Color(0xFFFFFFFF),
    ]),
    StyleColorPalette(name: 'Barça', colors: [
      Color(0xFF0066CC),
      Color(0xFFCC0044),
    ]),
    StyleColorPalette(name: 'Surf', colors: [
      Color(0xFFFF7A00),
      Color(0xFF00BFFF),
    ]),
    StyleColorPalette(name: 'Glam', colors: [
      Color(0xFFFF00C0), // magenta
      Color(0xFFFFD000), // vivid gold
    ]),
    StyleColorPalette(name: 'Volt', colors: [
      Color(0xFFCCFF00),
      Color(0xFF9B59FF),
    ]),
    StyleColorPalette(name: 'Rush', colors: [
      Color(0xFFFF1060), // vivid rose
      Color(0xFF00EAB0), // vivid aqua
    ]),
    // Custom palette placeholder — preview uses user's chosen colors
    StyleColorPalette(name: 'Custom', colors: [
      Color(0xFF00E5FF),
      Color(0xFFFF4081),
    ]),
  ];

  static StyleColorPalette getByIndex(int index) => all[index % all.length];
}
