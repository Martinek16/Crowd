import 'package:flutter/material.dart';

import 'crowd_tokens.dart';

/// A phone's avatar: a five-by-five identicon drawn from a seed.
///
/// Mirrored left to right, so the shape reads as a face or a crest rather than
/// as noise, and drawn as dots rather than squares — a grid of hard squares is
/// a QR code, and this screen already has one of those.
///
/// Deterministic: the same seed gives the same picture on every phone in the
/// room, which is the whole point. Nothing but the seed is needed to draw it,
/// and the seed is the only thing that travels ([DeviceAvatar]).
///
/// In-house rather than a package: the whole of it is one painter, and an
/// identicon package would bring its own palette and its own square cells.
class CrowdAvatar extends StatelessWidget {
  const CrowdAvatar({
    super.key,
    required this.seed,
    this.size = 40,
    this.emptyColor,
    this.ink,
    this.ground,
  });

  /// Six hex characters from `DeviceAvatar.seed()`. An empty or malformed seed
  /// draws the fallback glyph rather than an empty box.
  final String? seed;

  final double size;

  /// The unlit cells. They are drawn, not left out: a grid of 25 dots with
  /// some of them lit reads as a made object, where a handful of dots floating
  /// on an empty square read as a few dots.
  ///
  /// Defaults to the card fill, so the dark half of the grid is the colour of
  /// whatever the avatar is sitting on — visible as texture, never as content.
  final Color? emptyColor;

  /// Draws the lit dots in this colour instead of the seed's own hue. Only the
  /// host's own card passes it (the show's theme colour); a guest list cannot
  /// know a stranger's palette, so it keeps the seed's colour.
  final Color? ink;

  /// The tile behind the dots; the page ground when null.
  final Color? ground;

  /// The grid. Odd, so there is a centre column to mirror around.
  static const int cells = 5;

  /// The dot colours, in palette order. The brand's own hues — an avatar is
  /// part of the same picture as the show it belongs to.
  static const List<Color> inks = [
    Color(0xFF0F95B0), // Fire & Ice teal
    Color(0xFFF26838), // Fire & Ice orange
    Color(0xFF3A5BA8), // Barça blue
    Color(0xFFA8324F), // Barça garnet
    Color(0xFF6B4FA8), // Electric violet
    Color(0xFFC04E8A), // Berry magenta
    Color(0xFF6FBF98), // Watermelon green
    Color(0xFFE7A72C), // Sunset amber
  ];

  /// The colour a seed draws in.
  static Color inkFor(String seed) => inks[_hash(seed) % inks.length];

  static int _hash(String seed) {
    var h = 0x811c9dc5;
    for (final unit in seed.codeUnits) {
      h ^= unit;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h;
  }

  /// Which cells are filled, as a [cells] × [cells] grid of booleans.
  ///
  /// Only the left three columns are decided by the seed; the other two are
  /// their mirror. Public because the test paints it without a widget tree.
  static List<List<bool>> patternFor(String seed) {
    final h = _hash(seed);
    // A second pass over the seed, salted, so a five-bit pattern does not run
    // out of entropy on the last column.
    final h2 = _hash('$seed:2');
    final half = (cells + 1) ~/ 2;
    return List.generate(cells, (row) {
      final bits = List<bool>.filled(cells, false);
      for (var col = 0; col < half; col++) {
        final index = row * half + col;
        final source = index < 16 ? h : h2;
        final shift = index % 16;
        bits[col] = ((source >> shift) & 1) == 1;
        bits[cells - 1 - col] = bits[col];
      }
      return bits;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final s = seed;
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: ground ?? t.bg,
          borderRadius: BorderRadius.circular(size * 0.28),
        ),
        child: s == null || s.isEmpty
            // A phone on a build old enough not to send a seed. The glyph says
            // "a phone", which is exactly what is known about it.
            ? Icon(
                Icons.smartphone_rounded,
                size: size * 0.5,
                color: t.textMuted,
              )
            : CustomPaint(
                painter: _IdenticonPainter(
                  pattern: patternFor(s),
                  ink: ink ?? inkFor(s),
                  empty: emptyColor ?? t.optionCard,
                ),
              ),
      ),
    );
  }
}

/// The dots themselves, inset from the container so the shape has a margin.
class _IdenticonPainter extends CustomPainter {
  const _IdenticonPainter({
    required this.pattern,
    required this.ink,
    required this.empty,
  });

  final List<List<bool>> pattern;
  final Color ink;
  final Color empty;

  @override
  void paint(Canvas canvas, Size size) {
    // The grid is square and centred in whatever box it is given, so the
    // avatar sits in the middle of its container on both axes.
    final side = size.shortestSide * 0.72;
    final step = side / CrowdAvatar.cells;
    final left = (size.width - side) / 2;
    final top = (size.height - side) / 2;
    // A dot short of its cell, so neighbours read as two dots and not as a bar.
    final radius = step * 0.38;
    final lit = Paint()..color = ink;
    final unlit = Paint()..color = empty;

    for (var row = 0; row < CrowdAvatar.cells; row++) {
      for (var col = 0; col < CrowdAvatar.cells; col++) {
        canvas.drawCircle(
          Offset(left + step * (col + 0.5), top + step * (row + 0.5)),
          radius,
          pattern[row][col] ? lit : unlit,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_IdenticonPainter old) =>
      old.ink != ink || old.empty != empty || old.pattern != pattern;
}
