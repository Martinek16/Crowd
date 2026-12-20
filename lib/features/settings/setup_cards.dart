import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../common/color_safety.dart';
import '../../common/crowd_tokens.dart';
import '../../common/models.dart';
import '../home/widgets/home_pages.dart' show SubpageButton, fitWidest;
import '../visualizer/flash_limiter.dart';

/// The pickers on the Setup page, in Home's design language.
///
/// Both cards are previews of the same thing — what the show will look like.
/// They used to draw on the visualizer's black canvas; they draw on the same
/// warm card fill as Home's Audio and Privacy cards now, because one black
/// block in the middle of a cream page is a foreign object whatever it is
/// showing. The selection state is carried by the card's frame, not its fill.
///
/// The effect previews are painted in the palette the user has actually picked,
/// not in a fixed brand colour: the two pickers sit one above the other, and a
/// preview in a colour the show will never use is a lie the page can afford to
/// avoid cheaply.

/// One palette swatch: equal solid stripes on the page's own card fill,
/// darkest first.
class PaletteCard extends StatefulWidget {
  const PaletteCard({
    super.key,
    required this.colors,
    required this.isSelected,
    required this.onTap,
    this.isCustom = false,
    this.customSet = false,
  });

  final List<Color> colors;
  final bool isSelected;
  final VoidCallback onTap;

  /// Draws the edit glyph — the custom card opens the picker instead of
  /// selecting a fixed palette.
  final bool isCustom;

  /// The custom palette has colours of its own. The pencil then steps aside
  /// into the corner so the tile shows the palette rather than the tool that
  /// made it.
  final bool customSet;

  @override
  State<PaletteCard> createState() => _PaletteCardState();
}

Gradient buildPaletteGradient(List<Color> colors) {
  if (colors.length >= 3) {
    return LinearGradient(
      colors: [
        colors[0],
        colors[0],
        colors[1],
        colors[1],
        colors[2],
        colors[2],
      ],
      stops: const [0.0, 0.31, 0.35, 0.65, 0.69, 1.0],
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
    );
  }
  if (colors.length == 2) {
    return LinearGradient(
      colors: [
        colors[0],
        colors[0],
        colors[1],
        colors[1],
      ],
      stops: const [0.0, 0.46, 0.54, 1.0],
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
    );
  }
  final c = colors.isNotEmpty ? colors.first : Colors.transparent;
  return LinearGradient(colors: [c, c]);
}

class _PaletteCardState extends State<PaletteCard> {
  double _scale = 1.0;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final width = widget.isSelected ? 2.5 : 1.0;

    return Semantics(
      button: true,
      selected: widget.isSelected,
      label: widget.isCustom ? l10n.paletteCustom : null,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _scale = 0.94),
        onTapUp: (_) {
          setState(() => _scale = 1.0);
          widget.onTap();
        },
        onTapCancel: () => setState(() => _scale = 1.0),
        child: AnimatedScale(
          scale: _scale,
          duration: CrowdTokens.fast,
          curve: CrowdTokens.standard,
          child: AnimatedContainer(
            duration: CrowdTokens.medium,
            curve: CrowdTokens.standard,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(CrowdTokens.r8),
              border: Border.all(
                // Unselected keeps a faint ink hairline, as the effect cards do: the
                // optionCard fill vanished on the dark page and took the black
                // half of the black/white palette with it.
                color: widget.isSelected
                    ? t.text
                    : t.text.withValues(alpha: 0.12),
                width: width,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(CrowdTokens.r8 - width),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: t.optionCard),
                  if (!widget.isCustom || widget.customSet)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: buildPaletteGradient(widget.colors),
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.white.withValues(alpha: 0.08),
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.12),
                            ],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                        ),
                      ),
                    )
                  else
                    ColoredBox(
                      color: t.isDark
                          ? t.optionCard
                          : t.text.withValues(alpha: 0.04),
                    ),
                  if (widget.isCustom)
                    widget.customSet
                        ? const Positioned(
                            top: CrowdTokens.s4,
                            left: CrowdTokens.s4,
                            child: _Badge(icon: Icons.edit_rounded),
                          )
                        : Semantics(
                            label: l10n.paletteCustom,
                            child: Center(
                              child: Icon(
                                Icons.add_rounded,
                                size: 24,
                                color: t.text,
                              ),
                            ),
                          ),
                  if (widget.isSelected)
                    Positioned(
                      bottom: CrowdTokens.s4,
                      right: CrowdTokens.s4,
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: t.text,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.check_rounded, size: 12, color: t.bg),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The custom picker's hue range at one matte tone (HSV saturation 0.65, value
/// 0.85), red only at the left end — what the hue bar draws.
const List<Color> matteHues = [
  Color(0xFFD94C4C),
  Color(0xFFD9D94C),
  Color(0xFF4CD94C),
  Color(0xFF4CD9D9),
  Color(0xFF4C4CD9),
  Color(0xFFD94CD9),
];

/// A small glyph on a cream disc: readable on any colour a host can pick.
class _Badge extends StatelessWidget {
  const _Badge({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(color: t.surface, shape: BoxShape.circle),
      child: Icon(icon, size: 12, color: t.text),
    );
  }
}

String effectStyleLabel(BuildContext context, EffectStyle style) {
  final l10n = AppLocalizations.of(context);
  switch (style) {
    case EffectStyle.basic:
      return l10n.effectBasic;
    case EffectStyle.pulse:
      return l10n.effectPulse;
    case EffectStyle.flow:
      return l10n.effectFlow;
    case EffectStyle.flash:
      return l10n.effectFlash;
  }
}

/// Iconic still frame positions for unselected/reduced-motion effect cards.
const Map<EffectStyle, double> effectPreviewStillT = {
  EffectStyle.basic: 0.0,
  EffectStyle.pulse: 0.38,
  EffectStyle.flow: 0.25,
  EffectStyle.flash: 0.04,
};

/// Shared preview painter used by both [EffectCard] and Home's 4-effect
/// showcase carousel so every surface renders the exact same effect look.
CustomPainter buildEffectPreviewPainter({
  required EffectStyle style,
  required Color c1,
  required Color c2,
  required double t,
  required CrowdTokens tokens,
}) {
  return switch (style) {
    EffectStyle.basic => BasicCutPainter(c1, c2, t),
    EffectStyle.pulse => _PulseRingsPainter(c1, c2, t),
    EffectStyle.flow => _FlowWavesPainter(c1, c2, t),
    EffectStyle.flash => _FlashCornerPainter(tokens.heroBg, tokens.onHero, t),
  };
}

/// One effect choice: its name over a live/still preview of what it does.
class EffectCard extends StatefulWidget {
  const EffectCard({
    super.key,
    required this.effectStyle,
    required this.isSelected,
    required this.colors,
    required this.onTap,
    this.warningBadge = false,
  });

  final EffectStyle effectStyle;
  final bool isSelected;

  /// The palette the show will actually run — at least one colour.
  final List<Color> colors;

  final VoidCallback onTap;

  /// Optional corner badge when Flash cannot fire (torch disabled or absent).
  final bool warningBadge;

  @override
  State<EffectCard> createState() => _EffectCardState();
}

class _EffectCardState extends State<EffectCard>
    with SingleTickerProviderStateMixin {
  double _scale = 1.0;
  bool _playedInitial = false;
  late final AnimationController _loopController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  Color get _c1 => widget.colors.first;
  Color get _c2 =>
      widget.colors.length > 1 ? widget.colors[1] : widget.colors.first;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncLoop();
  }

  @override
  void didUpdateWidget(EffectCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final becameSelected = !oldWidget.isSelected && widget.isSelected;
    final styleChangedWhileSelected =
        widget.isSelected && oldWidget.effectStyle != widget.effectStyle;
    if (becameSelected || styleChangedWhileSelected) {
      _syncLoop(restart: true);
    } else if (oldWidget.isSelected != widget.isSelected) {
      _syncLoop();
    }
  }

  void _syncLoop({bool restart = false}) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (!widget.isSelected || reduce) {
      _loopController.stop();
      return;
    }
    if (restart || !_playedInitial) {
      _playedInitial = true;
      _loopController.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _loopController.dispose();
    super.dispose();
  }

  /// Effect preview: plays one 1.8 s beat cycle on selection/open (unless
  /// Reduce Motion), then rests cleanly on the iconic still position.
  Widget _preview(BuildContext context) {
    final tokens = CrowdTokens.of(context);
    final still = effectPreviewStillT[widget.effectStyle]!;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final preview = widget.isSelected && !reduce
        ? AnimatedBuilder(
            animation: _loopController,
            builder: (context, _) {
              final t = _loopController.isAnimating
                  ? (still + _loopController.value) % 1.0
                  : still;
              return CustomPaint(
                painter: buildEffectPreviewPainter(
                  style: widget.effectStyle,
                  c1: _c1,
                  c2: _c2,
                  t: t,
                  tokens: tokens,
                ),
                child: const SizedBox.expand(),
              );
            },
          )
        : CustomPaint(
            painter: buildEffectPreviewPainter(
              style: widget.effectStyle,
              c1: _c1,
              c2: _c2,
              t: still,
              tokens: tokens,
            ),
            child: const SizedBox.expand(),
          );
    if (!widget.warningBadge) return preview;
    return Stack(
      fit: StackFit.expand,
      children: [
        preview,
        Positioned(
          top: CrowdTokens.s4,
          right: CrowdTokens.s4,
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: tokens.surface,
              shape: BoxShape.circle,
              border: Border.all(
                color: tokens.statusWarn.withValues(alpha: 0.65),
              ),
            ),
            child: Icon(
              Icons.flashlight_off_rounded,
              size: 13,
              color: tokens.statusWarn,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final selected = widget.isSelected;
    final borderWidth = selected ? 2.5 : 1.0;
    return Semantics(
      button: true,
      selected: selected,
      label: effectStyleLabel(context, widget.effectStyle),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _scale = 0.94),
        onTapUp: (_) {
          setState(() => _scale = 1.0);
          widget.onTap();
        },
        onTapCancel: () => setState(() => _scale = 1.0),
        child: AnimatedScale(
          scale: _scale,
          duration: CrowdTokens.fast,
          curve: CrowdTokens.standard,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: AnimatedContainer(
                  duration: CrowdTokens.medium,
                  curve: CrowdTokens.standard,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(CrowdTokens.r12),
                    border: Border.all(
                      color: selected ? t.text : t.text.withValues(alpha: 0.12),
                      width: borderWidth,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      (CrowdTokens.r12 - borderWidth).clamp(0.0, 12.0),
                    ),
                    child: _preview(context),
                  ),
                ),
              ),
              const SizedBox(height: CrowdTokens.s4),
              ExcludeSemantics(
                // Shrinks rather than ellipsizes ("Pulsati…", "Osnov…" on a
                // 320 dp phone hid the name the card is there to show), and by
                // the factor the longest of the four names needs, so the row
                // keeps one size instead of one name standing out smaller.
                child: LayoutBuilder(
                  builder: (context, c) {
                    final base = CrowdTokens.tileMeta.copyWith(
                      // Unselected is the page ink at 60 %, not the muted grey: the
                      // four labels then read as one set with one of them lit,
                      // rather than as one label and three disabled ones.
                      color: selected ? t.text : t.text.withValues(alpha: 0.6),
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    );
                    final f = fitWidest(
                      [
                        for (final s in EffectStyle.values)
                          effectStyleLabel(context, s),
                      ],
                      // Measured bold (the selected name is the widest one)
                      // and merged onto the inherited style, as Text draws it.
                      DefaultTextStyle.of(
                        context,
                      ).style.merge(base.copyWith(fontWeight: FontWeight.w700)),
                      MediaQuery.textScalerOf(context),
                      c.maxWidth,
                    );
                    return Text(
                      effectStyleLabel(context, widget.effectStyle),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.clip,
                      textAlign: TextAlign.center,
                      style: base.copyWith(fontSize: (base.fontSize ?? 12) * f),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Basic: crisp hard-cut swap between palette colour A and B — rendered as a
/// diagonal split so both colours are unmistakable on every preview frame and
/// swap halves sharply on the beat.
class BasicCutPainter extends CustomPainter {
  const BasicCutPainter(this.c1, this.c2, this.t);

  final Color c1;
  final Color c2;

  /// Loop position, 0…1. Two beats per loop; swaps halves at t >= 0.5.
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final firstHalf = t < 0.5;
    final topColor = firstHalf ? c1 : c2;
    final bottomColor = firstHalf ? c2 : c1;
    final w = size.width;
    final h = size.height;

    final topPath = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(0, h)
      ..close();
    final bottomPath = Path()
      ..moveTo(w, 0)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    canvas.drawPath(topPath, Paint()..color = topColor);
    canvas.drawPath(bottomPath, Paint()..color = bottomColor);
  }

  @override
  bool shouldRepaint(BasicCutPainter old) =>
      old.c1 != c1 || old.c2 != c2 || (old.t < 0.5) != (t < 0.5);
}

/// Pulse: what `PulseEffectV2` actually draws — the screen is colour A, and
/// each beat sends a soft band of colour B out from the centre, with a bloom
/// at the source.
///
/// The three static discs this replaces were a target, not a pulse: nothing in
/// the real effect sits still.
/// Luminous shade of [color] for pulse highlights and rings.
/// Locks hue and boosts value/saturation so highlights stay rich and punchy
/// in the true palette color rather than washing out into white or pastel.
Color _luminousShade(Color color, double factor) {
  final hsv = HSVColor.fromColor(color);
  final clampedFactor = factor.clamp(0.0, 1.0);
  final newV = (hsv.value + (1.0 - hsv.value) * clampedFactor).clamp(0.0, 1.0);
  final newS = (hsv.saturation * (1.0 + clampedFactor * 0.15)).clamp(0.0, 1.0);
  return hsv.withValue(newV).withSaturation(newS).toColor();
}

class _PulseRingsPainter extends CustomPainter {
  const _PulseRingsPainter(this.c1, this.c2, this.t);

  final Color c1;
  final Color c2;

  /// Loop position, 0…1. Three rings a loop, a third apart, each crossing the
  /// whole frame over the whole loop — three on screen at once.
  final double t;

  static const int _rings = 3;

  @override
  void paint(Canvas canvas, Size size) {
    // The bloom at the source: brightest as each ring is born, radiating outward into the ring.
    final sinceSpawn = (t % (1 / _rings)) * _rings;
    final bloom = (1 - sinceSpawn / 0.35).clamp(0.0, 1.0);

    // The background is the palette's first colour, gently breathing on beat like PulseEffectV2.
    final breathe = 0.06 * bloom;
    final bgColor = breathe > 0.005 ? _luminousShade(c1, breathe * 2.5) : c1;
    canvas.drawRect(Offset.zero & size, Paint()..color = bgColor);

    final centre = Offset(size.width / 2, size.height / 2);
    final exit =
        sqrt(size.width * size.width + size.height * size.height) / 2 * 1.12;
    // Substantially widened so rings have real physical presence and glowing body
    // matching the updated PulseEffectV2.
    final band = size.shortestSide * 0.11;

    for (var i = 0; i < _rings; i++) {
      final age = (t - i / _rings) % 1.0;
      final progress = age;
      // Ease-out, like a wavefront losing energy rather than a linear sweep.
      final eased = 1 - pow(1 - progress, 2).toDouble();
      final r = exit * (0.06 + eased * 0.94);
      final fadeIn = (age / 0.06).clamp(0.0, 1.0);
      final fadeOut = ((1.0 - progress) / 0.35).clamp(0.0, 1.0);
      final alpha = (fadeIn * fadeOut * 0.95).clamp(0.0, 1.0);
      if (alpha < 0.01) continue;

      final half = band * (0.85 + progress * 0.50);
      final coreHalf = half * 0.38;
      final outer = r + half;

      final innerStop = ((r - half) / outer).clamp(0.0, 1.0);
      final coreInnerStop = ((r - coreHalf) / outer).clamp(0.0, 1.0);
      final peakStop = (r / outer).clamp(0.0, 1.0);
      final coreOuterStop = ((r + coreHalf) / outer).clamp(0.0, 1.0);

      final peakColor = _luminousShade(c2, 0.70);
      final shoulderAlpha = (alpha * 0.90).clamp(0.0, 1.0);

      canvas.drawCircle(
        centre,
        outer,
        Paint()
          ..shader = ui.Gradient.radial(
            centre,
            outer,
            [
              c2.withValues(alpha: 0.0),
              c2.withValues(alpha: shoulderAlpha),
              peakColor.withValues(alpha: alpha),
              c2.withValues(alpha: shoulderAlpha),
              c2.withValues(alpha: 0.0),
            ],
            [
              innerStop,
              coreInnerStop,
              peakStop,
              coreOuterStop,
              1.0,
            ],
          ),
      );
    }

    if (bloom > 0.01) {
      final br = size.shortestSide * (0.08 + 0.14 * bloom);
      final flashColor = _luminousShade(c2, bloom * 0.70);
      canvas.drawCircle(
        centre,
        br,
        Paint()
          ..shader = ui.Gradient.radial(centre, br, [
            flashColor.withValues(alpha: 0.95 * bloom),
            c2.withValues(alpha: 0.0),
          ]),
      );
    }
  }

  @override
  bool shouldRepaint(_PulseRingsPainter old) =>
      old.c1 != c1 || old.c2 != c2 || old.t != t;
}

/// Flow: living liquid flow matching Stage 3 1:1 balanced colour waves.
/// Tinted deep base, ambient underglow, and four alternating ribbons (A/B/A/B)
/// gliding smoothly across the cycle.
class _FlowWavesPainter extends CustomPainter {
  const _FlowWavesPainter(this.c1, this.c2, this.t);

  final Color c1;
  final Color c2;

  /// Loop position, 0…1. The ribbons drift seamlessly across one bar cycle.
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    // Tinted deep c1/c2 base rather than harsh black.
    final mid = Color.lerp(c1, c2, 0.5)!;
    final deepBase = Color.lerp(CrowdTokens.dark.bg, mid, 0.28)!;
    canvas.drawRect(Offset.zero & size, Paint()..color = deepBase);

    // Ambient background wash softly breathing between colour A and B.
    final tideBlend = (0.5 - 0.5 * cos(2.0 * pi * t)).clamp(0.0, 1.0);
    final baseColor = Color.lerp(c1, c2, tideBlend)!;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = baseColor.withValues(alpha: 0.30),
    );

    // Balanced 1:1 wave ribbons (A, B, A, B) gliding evenly down the preview.
    final bandSpan = size.height * 0.44;
    final totalTravel = size.height + bandSpan;

    for (var i = 0; i < 4; i++) {
      final bandProgress = (t + i / 4.0) % 1.0;
      final centerY = bandProgress * totalTravel - (bandSpan * 0.5);
      final topY = centerY - bandSpan * 0.5;
      final bottomY = centerY + bandSpan * 0.5;

      if (bottomY <= 0 || topY >= size.height) continue;

      final bandBaseColor = i.isOdd ? c2 : c1;
      final beatInBand = (1.0 - (bandProgress % 0.25) / 0.25).clamp(0.0, 1.0);
      final highlightMix = 0.22 * beatInBand;
      final bandHighlight = highlightMix > 0.01
          ? Color.lerp(bandBaseColor, Colors.white, highlightMix)!
          : bandBaseColor;

      final bandPaint = Paint()
        ..shader = ui.Gradient.linear(
          Offset(size.width * 0.5, topY),
          Offset(size.width * 0.5, bottomY),
          [
            bandBaseColor.withValues(alpha: 0.0),
            bandHighlight.withValues(alpha: 0.68),
            bandBaseColor.withValues(alpha: 0.0),
          ],
          const [0.0, 0.5, 1.0],
        );

      canvas.drawRect(
        Rect.fromLTRB(0, max(0.0, topY), size.width, min(size.height, bottomY)),
        bandPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_FlowWavesPainter old) =>
      old.c1 != c1 || old.c2 != c2 || old.t != t;
}

/// Flash: the corner of a phone, lying face down in the dark, with its lamp
/// going on and off.
///
/// Only the top-left quarter of the device, blown up to fill the frame — the
/// whole phone drawn small made the lamp a dot nobody could read. At this size
/// the camera bump — a Pro-style triangle of three lenses, the lamp top right
/// — is the picture, and the lamp is the only thing that moves.
class _FlashCornerPainter extends CustomPainter {
  const _FlashCornerPainter(this.background, this.light, this.t);

  /// The hero's near-black: a flash only reads as a flash against something
  /// dark, so this is the one preview not on the card fill.
  final Color background;

  /// The cream every foreground on a dark surface uses.
  final Color light;

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    final w = size.width;
    final h = size.height;
    final s = size.shortestSide;

    // On, then off, twice a loop — a torch strobe, not a fade. The rise is
    // instant and the fall is short: that is what the lamp does.
    final beat = (t * 2) % 1.0;
    final on = beat < 0.22;
    final env = on ? 1.0 - (beat / 0.22) * 0.35 : 0.0;

    // The device: one rounded corner at the top left, running off the bottom
    // and the right of the frame. Only its corner radius says "phone", so the
    // radius is generous.
    final body = RRect.fromRectAndCorners(
      Rect.fromLTWH(w * 0.10, h * 0.12, w * 1.2, h * 1.2),
      topLeft: Radius.circular(s * 0.30),
    );
    canvas.drawRRect(
      body,
      Paint()..color = light.withValues(alpha: 0.10 + 0.12 * env),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.018
        ..color = light.withValues(alpha: 0.45),
    );

    // The camera bump, laid out as a current Pro phone's: three big lenses in
    // a triangle, the lamp top right, LiDAR and a mic hole bottom right. That
    // layout is what people recognise as "the back of a phone" at a glance.
    // Everything is placed off this square so the group stays put when the
    // frame changes shape.
    final b = s * 0.62;
    final bump = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.18, h * 0.20, b, b),
      Radius.circular(b * 0.27),
    );
    canvas.drawRRect(bump, Paint()..color = light.withValues(alpha: 0.08));
    Offset at(double x, double y) =>
        Offset(bump.left + b * x, bump.top + b * y);
    final glass = Color.lerp(background, Colors.black, 0.6)!;
    // Each lens: a metal ring, dark glass, one glint.
    final lens = b * 0.20;
    for (final c in [at(0.27, 0.27), at(0.27, 0.73), at(0.70, 0.50)]) {
      canvas.drawCircle(
        c,
        lens,
        Paint()..color = light.withValues(alpha: 0.40),
      );
      canvas.drawCircle(c, lens * 0.76, Paint()..color = glass);
      canvas.drawCircle(
        c - Offset(lens * 0.28, lens * 0.28),
        lens * 0.13,
        Paint()..color = light.withValues(alpha: 0.55),
      );
    }
    final lidar = at(0.76, 0.83);
    canvas.drawCircle(
      lidar,
      b * 0.07,
      Paint()..color = light.withValues(alpha: 0.22),
    );
    canvas.drawCircle(lidar, b * 0.05, Paint()..color = glass);
    canvas.drawCircle(at(0.55, 0.88), b * 0.025, Paint()..color = glass);

    // The lamp. Dark when it is off — an unlit torch is not a dim torch.
    final lamp = at(0.76, 0.17);
    if (env > 0.01) {
      final glow = s * (0.20 + 0.55 * env);
      canvas.drawCircle(
        lamp,
        glow,
        Paint()
          ..shader = ui.Gradient.radial(lamp, glow, [
            light.withValues(alpha: 0.85 * env),
            light.withValues(alpha: 0.0),
          ]),
      );
    }
    canvas.drawCircle(
      lamp,
      b * 0.08,
      Paint()..color = env > 0.01 ? light : light.withValues(alpha: 0.22),
    );
  }

  @override
  bool shouldRepaint(_FlashCornerPainter old) =>
      old.background != background || old.light != light || old.t != t;
}

/// The custom palette's two colours: a slot pair, a curated swatch grid and a
/// hue bar for anything the grid does not hold.
///
/// The guards are the point of this sheet, not the picker: two colours too close
/// together make a gradient with nothing to animate, and a saturated red cannot
/// be flashed safely at any rate (WCAG 2.3.1). Both are refused at pick time
/// with a haptic wall rather than corrected afterwards.
class CustomColorPickerSheet extends StatefulWidget {
  const CustomColorPickerSheet({
    super.key,
    required this.initialColor1,
    required this.initialColor2,
    required this.onConfirm,
  });

  /// Null for a slot the host has not picked yet: it shows the theme's card
  /// fill, not a white that reads as a chosen colour (owner, 2026-10-02).
  final Color? initialColor1;
  final Color? initialColor2;
  final void Function(Color, Color) onConfirm;

  static Future<void> show(
    BuildContext context, {
    required Color? color1,
    required Color? color2,
    required void Function(Color, Color) onConfirm,
  }) {
    final t = CrowdTokens.of(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: CrowdTokens.maxSheetWidth),
      backgroundColor: t.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(CrowdTokens.r16),
        ),
      ),
      builder: (_) => CustomColorPickerSheet(
        initialColor1: color1,
        initialColor2: color2,
        onConfirm: onConfirm,
      ),
    );
  }

  @override
  State<CustomColorPickerSheet> createState() => _CustomColorPickerSheetState();
}

class _CustomColorPickerSheetState extends State<CustomColorPickerSheet> {
  Color? _color1;
  Color? _color2;
  int _editingIndex = 0;

  // Curated, slightly softened swatches matching the app's palette scheme.
  // One tidy 6-across grid (2 rows) instead of a dense 8-across block.
  // Evenly spread around the hue wheel with only two reds, and every swatch at
  // the SAME tone (HSV saturation 0.65, value 0.85) so none looks brighter or
  // washed-out than the rest — only the hue changes.
  static const List<Color> _presets = [
    Color(0xFFD94C4C),
    Color(0xFFD9974C),
    Color(0xFFD9B64C),
    Color(0xFFBAD94C),
    Color(0xFF53D94C),
    Color(0xFF4CD9B6),
    Color(0xFF4CBAD9),
    Color(0xFF4C90D9),
    Color(0xFF4C55D9),
    Color(0xFF7B4CD9),
    Color(0xFFBF4CD9),
    Color(0xFFD94C7B),
  ];

  // Two colours that are too close make a flat, muddy gradient with nothing to
  // animate, so we lock those out — not just exact matches. Distance is plain
  // RGB Euclidean (0–441); below this threshold counts as "too similar".
  static const double _minColorDistance = 110.0;

  static double _colorDistance(Color a, Color b) {
    final dr = (a.r - b.r);
    final dg = (a.g - b.g);
    final db = (a.b - b.b);
    return sqrt(dr * dr + dg * dg + db * db) * 255;
  }

  static bool _tooSimilar(Color a, Color b) =>
      _colorDistance(a, b) < _minColorDistance;

  @override
  void initState() {
    super.initState();
    _color1 = widget.initialColor1;
    _color2 = widget.initialColor2;
  }

  // True while a hue-bar drag is sitting in the blocked zone, so the reject
  // haptic fires once when you hit the wall — not on every pan frame.
  bool _wasBlocked = false;

  void _setActiveColor(Color color) {
    // Reject picks too close to the other slot's colour — this guard covers the
    // hue bar too (the swatches already disable such picks via `taken`), so a
    // drag along the bar stops at the boundary instead of muddying the gradient.
    final other = _editingIndex == 0 ? _color2 : _color1;
    // WCAG 2.3.1 forbids flashing saturated red (R/(R+G+B) >= 0.8) outright —
    // no rate limit makes it safe, so it has to be rejected at pick time. The
    // shipped palettes all sit under the threshold (Rush #FF1060 is the highest
    // at 0.695); only Custom could reach #FF0000 = 1.000. Same silent-haptic
    // wall as the too-similar guard, so the hue-bar drag just stops there.
    if ((other != null && _tooSimilar(other, color)) ||
        FlashLimiter.isSaturatedRed(color) ||
        ColorSafety.isTooDark(color)) {
      if (!_wasBlocked) {
        _wasBlocked = true;
        HapticFeedback.lightImpact();
      }
      return;
    }
    _wasBlocked = false;
    setState(() {
      if (_editingIndex == 0) {
        _color1 = color;
        // First pick on an empty pair: the second slot is the next question.
        if (_color2 == null) _editingIndex = 1;
      } else {
        _color2 = color;
      }
    });
  }

  Color? get _activeColor => _editingIndex == 0 ? _color1 : _color2;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);

    // The app's sheet frame: cohesive, tactile hardware look matching the
    // rest of SetupScreen and AudioPage.
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          CrowdTokens.gutter,
          CrowdTokens.s16,
          CrowdTokens.gutter,
          CrowdTokens.s24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.settingsCustomColors,
                    style: CrowdTokens.pageTitle.copyWith(
                      color: t.text,
                      fontSize: 22,
                    ),
                  ),
                ),
                Semantics(
                  button: true,
                  label: MaterialLocalizations.of(context).closeButtonTooltip,
                  child: InkResponse(
                    onTap: () => Navigator.pop(context),
                    radius: CrowdTokens.minTarget / 2,
                    child: SizedBox(
                      width: CrowdTokens.minTarget,
                      height: CrowdTokens.minTarget,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Icon(
                          Icons.close_rounded,
                          size: 24,
                          color: t.text,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: CrowdTokens.s12),
            _pairPreview(),
            const SizedBox(height: CrowdTokens.s16),
            // Preset swatches — 4-across on compact phones (keeps >= 48 dp cells),
            // 6-across on standard/tablet widths.
            GridView.builder(
              shrinkWrap: true,
              // Without this, a vertical GridView auto-injects the MediaQuery
              // top/bottom padding (status + nav bar insets) — in a bottom
              // sheet that adds a ~40px phantom gap below the swatches.
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount:
                    CrowdTokens.sizeClassOf(context) == CrowdSizeClass.compact
                        ? 4
                        : 6,
                crossAxisSpacing: CrowdTokens.s8,
                mainAxisSpacing: CrowdTokens.s8,
              ),
              itemCount: _presets.length,
              itemBuilder: (context, index) {
                final rawColor = _presets[index];
                final color = ColorSafety.toSafeGamut(rawColor);
                final isActive = _activeColor != null &&
                    ColorSafety.toSafeGamut(_activeColor!) == color;
                // Lock any swatch too close to the other slot's colour —
                // picking it would leave the pair with no visible contrast.
                final other = _editingIndex == 0 ? _color2 : _color1;
                final taken = other != null && _tooSimilar(other, rawColor);
                return Semantics(
                  button: true,
                  selected: isActive,
                  enabled: !taken,
                  label: '${l10n.settingsCustomColors} ${index + 1}',
                  child: GestureDetector(
                    onTap: taken
                        ? null
                        : () {
                            HapticFeedback.selectionClick();
                            _setActiveColor(rawColor);
                          },
                    child: Opacity(
                      opacity: taken ? 0.25 : 1.0,
                      child: AnimatedContainer(
                        duration: CrowdTokens.fast,
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(CrowdTokens.r8),
                          border: Border.all(
                            color: isActive
                                ? t.text
                                : t.text.withValues(alpha: 0.12),
                            width: isActive ? 2.5 : 1.0,
                          ),
                        ),
                        child: isActive
                            ? Icon(
                                Icons.check_rounded,
                                size: 16,
                                color: _inkOn(color),
                              )
                            : null,
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: CrowdTokens.s16),
            _HueBar(
              // An empty slot has no hue yet; the handle rests at the start.
              selectedColor: _activeColor ?? _presets.first,
              onColorSelected: _setActiveColor,
            ),
            const SizedBox(height: CrowdTokens.s24),
            SubpageButton(
              label: l10n.actionApply,
              fillColor: t.accentStart,
              onFillColor: t.onAccentStart,
              // Both colours first: half a pair is not a palette.
              onTap: _color1 == null || _color2 == null
                  ? null
                  : () {
                      widget.onConfirm(_color1!, _color2!);
                      Navigator.pop(context);
                    },
            ),
          ],
        ),
      ),
    );
  }

  /// Dark or light ink, whichever reads on [color].
  static Color _inkOn(Color color) =>
      color.computeLuminance() > 0.35
          ? CrowdTokens.light.text
          : CrowdTokens.dark.onHero;

  void _swap() {
    HapticFeedback.selectionClick();
    setState(() {
      final c = _color1;
      _color1 = _color2;
      _color2 = c;
    });
  }

  /// The two colours as two equal tiles (owner, 2026-10-02: simpler, and
  /// both alike), with the swap disc on the gap between them.
  /// An integrated bar underneath shows the actual live gradient in the app.
  Widget _pairPreview() {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final colors = ColorSafety.toSafeGamutList([
      ?_color1,
      ?_color2,
    ]);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: IntrinsicHeight(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _slot(0, _color1, l10n.settingsColor1),
                    const SizedBox(width: CrowdTokens.s8),
                    _slot(1, _color2, l10n.settingsColor2),
                  ],
                ),
                Semantics(
                  button: true,
                  label: l10n.settingsSwapColors,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _swap,
                    // A 48 dp target around the 36 dp disc.
                    child: SizedBox.square(
                      dimension: CrowdTokens.minTarget,
                      child: Center(
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: t.surface,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: t.text.withValues(alpha: 0.12),
                            ),
                          ),
                          child: Icon(
                            Icons.swap_horiz_rounded,
                            size: 20,
                            color: t.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (colors.length == 2) ...[
          const SizedBox(height: CrowdTokens.s8),
          Container(
            height: 12,
            decoration: BoxDecoration(
              gradient: buildPaletteGradient(colors),
              borderRadius: BorderRadius.circular(CrowdTokens.r8),
              border: Border.all(color: t.text.withValues(alpha: 0.08)),
            ),
          ),
        ],
      ],
    );
  }

  Widget _slot(int index, Color? color, String label) {
    final t = CrowdTokens.of(context);
    final isActive = _editingIndex == index;
    final fill = color == null
        ? (t.isDark ? t.optionCard : t.text.withValues(alpha: 0.04))
        : ColorSafety.toSafeGamut(color);
    final ink = color == null ? t.text : _inkOn(fill);
    final radius = BorderRadius.circular(CrowdTokens.r8);
    return Expanded(
      child: Semantics(
        button: true,
        selected: isActive,
        label: label,
        child: GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _editingIndex = index);
          },
          child: Container(
            padding: EdgeInsets.fromLTRB(
              index == 1 ? CrowdTokens.s24 : CrowdTokens.s8,
              CrowdTokens.s8,
              index == 0 ? CrowdTokens.s24 : CrowdTokens.s8,
              CrowdTokens.s8,
            ),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: radius,
              border: Border.all(
                color: isActive ? t.text : t.text.withValues(alpha: 0.08),
                width: isActive ? 2.0 : 1.0,
              ),
            ),
            child: Stack(
              children: [
                if (color == null)
                  Center(child: Icon(Icons.add_rounded, size: 20, color: ink)),
                Align(
                  alignment: Alignment.bottomLeft,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: CrowdTokens.tileMeta.copyWith(
                      fontWeight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HueBar extends StatefulWidget {
  final Color selectedColor;
  final ValueChanged<Color> onColorSelected;

  const _HueBar({required this.selectedColor, required this.onColorSelected});

  @override
  State<_HueBar> createState() => _HueBarState();
}

class _HueBarState extends State<_HueBar> {
  // Reference point captured when a drag begins, so vertical movement adjusts
  // brightness relative to the colour the user started from (rather than
  // jumping). ~140 px of travel spans the full brightness range.
  static const double _valueRangePx = 140.0;
  double _dragStartDy = 0;
  double _dragStartValue = 0.95;
  // The handle grows while the bar is being touched.
  bool _active = false;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final currentHsv = HSVColor.fromColor(widget.selectedColor);
    final currentValue = currentHsv.value.clamp(0.2, 1.0);
    final handleColor = ColorSafety.toSafeGamut(widget.selectedColor);
    final highValueColor = ColorSafety.toSafeGamut(
      HSVColor.fromAHSV(1.0, currentHsv.hue, 0.65, 1.0).toColor(),
    );
    final lowValueColor = ColorSafety.toSafeGamut(
      HSVColor.fromAHSV(1.0, currentHsv.hue, 0.65, 0.2).toColor(),
    );

    return SizedBox(
      height: CrowdTokens.minTarget,
      child: Row(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return GestureDetector(
                  onTapDown: (d) {
                    HapticFeedback.selectionClick();
                    setState(() => _active = true);
                    _emit(
                      d.localPosition.dx,
                      constraints.maxWidth,
                      currentValue,
                    );
                  },
                  onTapUp: (_) => setState(() => _active = false),
                  onTapCancel: () => setState(() => _active = false),
                  onPanStart: (d) {
                    HapticFeedback.selectionClick();
                    _dragStartDy = d.localPosition.dy;
                    _dragStartValue = currentValue;
                    setState(() => _active = true);
                    _emit(
                      d.localPosition.dx,
                      constraints.maxWidth,
                      _dragStartValue,
                    );
                  },
                  onPanUpdate: (d) {
                    // Horizontal picks the hue; dragging vertically also adjusts brightness.
                    final dv =
                        (_dragStartDy - d.localPosition.dy) / _valueRangePx;
                    final value = (_dragStartValue + dv).clamp(0.2, 1.0);
                    _emit(d.localPosition.dx, constraints.maxWidth, value);
                  },
                  onPanEnd: (_) => setState(() => _active = false),
                  onPanCancel: () => setState(() => _active = false),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(CrowdTokens.r8),
                          border: Border.all(
                            color: t.text.withValues(alpha: 0.14),
                          ),
                          gradient: const LinearGradient(colors: matteHues),
                        ),
                      ),
                      Positioned(
                        top: 0,
                        bottom: 0,
                        width: 30,
                        left: (_huePosition(constraints.maxWidth) - 15).clamp(
                          0.0,
                          constraints.maxWidth - 30,
                        ),
                        child: Center(
                          child: AnimatedContainer(
                            duration: CrowdTokens.fast,
                            width: _active ? 30 : 24,
                            height: _active ? 30 : 24,
                            decoration: BoxDecoration(
                              color: handleColor,
                              borderRadius: BorderRadius.circular(
                                CrowdTokens.r8,
                              ),
                              border: Border.all(
                                color: CrowdTokens.dark.onHero,
                                width: 2.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: CrowdTokens.light.text
                                      .withValues(alpha: 0.25),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: CrowdTokens.s12),
          // Dedicated vertical brightness track + sun glyph (`48x48` target)
          // so vertical brightness adjustment is easy to hit and discover.
          Semantics(
            label: AppLocalizations.of(context).settingsBrightnessLabel,
            child: GestureDetector(
              onTapDown: (d) {
                HapticFeedback.selectionClick();
                _emitValue(
                  currentHsv.hue,
                  d.localPosition.dy,
                  CrowdTokens.minTarget,
                );
              },
              onVerticalDragUpdate: (d) => _emitValue(
                currentHsv.hue,
                d.localPosition.dy,
                CrowdTokens.minTarget,
              ),
              child: Container(
                width: CrowdTokens.minTarget,
                height: CrowdTokens.minTarget,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(CrowdTokens.r8),
                  border: Border.all(color: t.text.withValues(alpha: 0.14)),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [highValueColor, lowValueColor],
                  ),
                ),
                child: Stack(
                  children: [
                    Center(
                      child: Icon(
                        Icons.wb_sunny_rounded,
                        size: 16,
                        color: CrowdTokens.dark.onHero.withValues(alpha: 0.90),
                      ),
                    ),
                    Positioned(
                      left: 4,
                      right: 4,
                      top: (1.0 - (currentValue - 0.2) / 0.8) * 38.0 + 3.0,
                      child: Container(
                        height: 4,
                        decoration: BoxDecoration(
                          color: CrowdTokens.dark.onHero,
                          borderRadius: BorderRadius.circular(2),
                          border: Border.all(
                            color: CrowdTokens.light.text
                                .withValues(alpha: 0.35),
                            width: 0.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _emitValue(double hue, double dy, double trackHeight) {
    final norm = (1.0 - (dy / trackHeight)).clamp(0.0, 1.0);
    final value = (0.2 + norm * 0.8).clamp(0.2, 1.0);
    final hsv = HSVColor.fromAHSV(1.0, hue, 0.65, value);
    widget.onColorSelected(hsv.toColor());
  }

  // Horizontal centre (in px) for the current colour's hue on the bar.
  double _huePosition(double maxWidth) =>
      (HSVColor.fromColor(widget.selectedColor).hue.clamp(0.0, 300.0) / 300.0) *
      maxWidth;

  void _emit(double dx, double maxWidth, double value) {
    // Bar spans red→magenta (0–300°) so red appears once, on the left. Same
    // tone as the swatches (saturation 0.65); value stays draggable.
    final hue = (dx / maxWidth).clamp(0.0, 1.0) * 300.0;
    final hsv = HSVColor.fromAHSV(1.0, hue, 0.65, value.clamp(0.2, 1.0));
    widget.onColorSelected(hsv.toColor());
  }
}

/// A one-shot gold confetti burst that rains from the top and removes itself
/// via [onComplete]. Self-contained: owns its own ticker and particles.
class ConfettiOverlay extends StatefulWidget {
  final VoidCallback onComplete;
  const ConfettiOverlay({super.key, required this.onComplete});

  @override
  State<ConfettiOverlay> createState() => ConfettiOverlayState();
}

class ConfettiOverlayState extends State<ConfettiOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<_ConfettiParticle> _particles;

  static const List<Color> _goldShades = [
    Color(0xFFD4A017), // gold
    Color(0xFFF5C84B), // light gold
    Color(0xFFB8860B), // dark gold
    Color(0xFFFFF1C2), // pale champagne
    Color(0xFFFFFFFF), // white sparkle
  ];

  @override
  void initState() {
    super.initState();
    final rnd = Random();
    _particles = List.generate(112, (_) {
      return _ConfettiParticle(
        startX: rnd.nextDouble(),
        color: _goldShades[rnd.nextInt(_goldShades.length)],
        size: 6 + rnd.nextDouble() * 8,
        delay: rnd.nextDouble() * 0.4,
        fallFactor: 0.6 + rnd.nextDouble() * 0.5,
        swayAmp: 12 + rnd.nextDouble() * 26,
        swayCycles: 1.0 + rnd.nextDouble() * 2.0,
        swayPhase: rnd.nextDouble() * pi * 2,
        rotSpeed: (rnd.nextDouble() - 0.5) * 12,
        wide: rnd.nextBool(),
      );
    });
    _controller =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 3800),
        )..addStatusListener((s) {
          if (s == AnimationStatus.completed) widget.onComplete();
        });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _ConfettiPainter(_particles, _controller),
      ),
    );
  }
}

class _ConfettiParticle {
  final double startX; // 0..1 fraction of width
  final Color color;
  final double size;
  final double delay; // 0..1 fraction of timeline before it starts falling
  final double fallFactor;
  final double swayAmp;
  final double swayCycles;
  final double swayPhase;
  final double rotSpeed;
  final bool wide;

  const _ConfettiParticle({
    required this.startX,
    required this.color,
    required this.size,
    required this.delay,
    required this.fallFactor,
    required this.swayAmp,
    required this.swayCycles,
    required this.swayPhase,
    required this.rotSpeed,
    required this.wide,
  });
}

class _ConfettiPainter extends CustomPainter {
  final List<_ConfettiParticle> particles;
  final Animation<double> progress;
  _ConfettiPainter(this.particles, this.progress) : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final paint = Paint();
    for (final p in particles) {
      // Per-particle normalized progress after its delay.
      final local = ((t - p.delay) / (1 - p.delay)).clamp(0.0, 1.0);
      if (local <= 0) continue;
      final travel = size.height + p.size * 2;
      final y = -p.size + local * travel * p.fallFactor;
      final x =
          p.startX * size.width +
          sin(local * p.swayCycles * pi * 2 + p.swayPhase) * p.swayAmp;
      // Fade out over the last 25% of the fall.
      final opacity = local < 0.75 ? 1.0 : (1.0 - (local - 0.75) / 0.25);
      paint.color = p.color.withValues(alpha: opacity.clamp(0.0, 1.0));

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(local * p.rotSpeed);
      final w = p.wide ? p.size : p.size * 0.5;
      final h = p.wide ? p.size * 0.5 : p.size;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: w, height: h),
          const Radius.circular(1.5),
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) => false;
}
