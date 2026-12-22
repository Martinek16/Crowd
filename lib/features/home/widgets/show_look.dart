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

/// The show's generated icon on a tile in its second colour.
class ShowIcon extends StatelessWidget {
  const ShowIcon({
    super.key,
    required this.palette,
    required this.seed,
    required this.size,
  });

  final HomePalette palette;
  final String? seed;
  final double size;

  @override
  Widget build(BuildContext context) => CrowdAvatar(
    seed: seed,
    size: size,
    ground: palette.secondary,
    ink: palette.onSecondary,
    emptyColor: Color.alphaBlend(
      palette.onSecondary.withValues(alpha: 0.14),
      palette.secondary,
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
