import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../common/crowd_avatar.dart';
import '../../../common/crowd_tokens.dart';
import '../../../common/models.dart';
import '../../group_mode/discovered_room.dart';
import 'home_palette.dart';

/// How one show looks to a guest before joining: the host's colours, so the
/// list card and the page behind it are visibly the same show.
class ShowLook {
  const ShowLook._(this.palette, this.photoPalette);

  final HomePalette palette;

  /// The list card and Connect: the show's primary colour, deepened just
  /// enough for white text to read on it (3:1, the large-text floor).
  Color get fill => _deepen(palette.start, HomePalette.ink, 3);

  /// The tile behind the icon: the second colour, deepened so the dots in the
  /// primary colour stand out on it.
  Color get tile => _deepen(palette.secondary, palette.start, 2.2);

  static double _contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  /// [color] with its lightness lowered until [against] reaches [ratio] on it.
  /// Hue and saturation stay, so it is still the same colour.
  static Color _deepen(Color color, Color against, double ratio) {
    var hsl = HSLColor.fromColor(color);
    while (_contrast(hsl.toColor(), against) < ratio && hsl.lightness > 0.08) {
      hsl = hsl.withLightness(hsl.lightness - 0.02);
    }
    return hsl.toColor();
  }

  /// Picks the photo behind the show page.
  final ColorPalette photoPalette;

  /// From what [room] announces (`pal`, and `cc` for a custom palette). A host
  /// that sends neither (an older build, a BLE-only sighting) is drawn in the
  /// guest's [own] colours.
  factory ShowLook.of(DiscoveredRoom? room, VisualizerSettings own) {
    final index = int.tryParse(room?.txtData['pal'] ?? '');
    if (index != null && index >= 0 && index < ColorPalette.values.length) {
      final palette = ColorPalette.values[index];
      if (palette != ColorPalette.custom) {
        return ShowLook._(
          HomePalette.of(
            paletteUiColors[palette]!,
            accentOverride: curatedPaletteSpecs[palette]?.uiAccentStart,
          ),
          palette,
        );
      }
      final custom = _hexPair(room?.txtData['cc']);
      if (custom != null) return ShowLook._(HomePalette.of(custom), palette);
    }
    return ShowLook._(
      HomePalette.of(
        resolveUiColors(own),
        accentOverride: curatedPaletteSpecs[own.palette]?.uiAccentStart,
      ),
      own.palette,
    );
  }

  static List<Color>? _hexPair(String? hex) {
    if (hex == null || !RegExp(r'^[0-9A-Fa-f]{12}$').hasMatch(hex)) return null;
    Color at(int i) =>
        Color(0xFF000000 | int.parse(hex.substring(i, i + 6), radix: 16));
    return [at(0), at(6)];
  }

  /// What of [room] is on screen. Beacons arrive every second; a screen that
  /// selects on this rebuilds only when something visible changed.
  static String signature(DiscoveredRoom room) =>
      '${room.roomId}|${room.name}|${room.hostAddress}|${room.txtData}';
}

/// The show's generated icon: dots in its primary colour on a tile in its
/// second one.
class ShowIcon extends StatelessWidget {
  const ShowIcon({
    super.key,
    required this.look,
    required this.seed,
    required this.size,
  });

  final ShowLook look;
  final String? seed;
  final double size;

  @override
  Widget build(BuildContext context) => CrowdAvatar(
    seed: seed,
    size: size,
    ground: look.tile,
    ink: look.palette.start,
    emptyColor: Color.alphaBlend(
      look.palette.start.withValues(alpha: 0.16),
      look.tile,
    ),
  );
}

/// A people glyph and the number of devices in the show. [label] carries the
/// word for screen readers.
class DeviceCount extends StatelessWidget {
  const DeviceCount({
    super.key,
    required this.count,
    required this.label,
    required this.color,
  });

  final int count;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    excludeSemantics: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.people_alt_rounded, size: 16, color: color),
        const SizedBox(width: CrowdTokens.s4),
        Text(
          '$count',
          style: CrowdTokens.body.copyWith(
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}
