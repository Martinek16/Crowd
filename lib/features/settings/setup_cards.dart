import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../common/color_safety.dart';
import '../../common/crowd_tokens.dart';
import '../../common/models.dart';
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

class _PaletteCardState extends State<PaletteCard> {
  double _scale = 1.0;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final width = widget.isSelected ? 2.5 : 1.0;

    return GestureDetector(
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
            borderRadius: BorderRadius.circular(CrowdTokens.r12),
            border: Border.all(
              color: widget.isSelected ? t.text : t.optionCard,
              width: width,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(CrowdTokens.r12 - width),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: t.optionCard),
                // In the order the caller gives them, which the tables are
                // written in: darker half left, lighter half right. It used to
                // sort by luminance here, and Barça's two colours are 0.004
                // apart — a gap smaller than the difference the sort was
                // supposed to express, so the club's blue landed on whichever
                // side the rounding chose.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final c in widget.colors)
                      Expanded(child: ColoredBox(color: c)),
                  ],
                ),
                if (widget.isCustom)
                  widget.customSet
                      ? Positioned(
                          top: CrowdTokens.s4,
                          left: CrowdTokens.s4,
                          child: Icon(
                            Icons.edit_rounded,
                            size: 14,
                            color: t.bg,
                          ),
                        )
                      : Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.edit_rounded,
                                size: 16,
                                color: t.text,
                              ),
                              const SizedBox(width: CrowdTokens.s4),
                              Text(
                                AppLocalizations.of(context).paletteCustom,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: CrowdTokens.tileMeta.copyWith(
                                  color: t.text,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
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

/// One effect choice: its name over a still of what it does.
class EffectCard extends StatefulWidget {
  const EffectCard({
    super.key,
    required this.effectStyle,
    required this.isSelected,
    required this.colors,
    required this.onTap,
  });

  final EffectStyle effectStyle;
  final bool isSelected;

  /// The palette the show will actually run — at least one colour.
  final List<Color> colors;

  final VoidCallback onTap;

  @override
  State<EffectCard> createState() => _EffectCardState();
}

class _EffectCardState extends State<EffectCard>
    with SingleTickerProviderStateMixin {
  double _scale = 1.0;

  /// One loop for whichever preview is selected. Slow on purpose: the row is
  /// four illustrations on a settings page, and a preview that performs at
  /// show speed fights the page it is on. Only the selected card runs one —
  /// four animations at once is a screensaver.
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );

  /// Whether the system asks for no motion. Read in
  /// [didChangeDependencies] — the one place a dependency on an inherited
  /// widget may be registered outside `build`. Reading it from `build` or
  /// `didUpdateWidget` registered the dependency while the element could be
  /// mid-move, which is what tripped `InheritedElement.notifyClients`'s
  /// "is it really our descendant" assertion on hot reload.
  bool _motionOff = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motionOff = MediaQuery.of(context).disableAnimations;
    _syncLoop();
  }

  @override
  void didUpdateWidget(EffectCard old) {
    super.didUpdateWidget(old);
    _syncLoop();
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  void _syncLoop() {
    final wanted = widget.isSelected && !_motionOff;
    if (wanted && !_loop.isAnimating) {
      _loop.repeat();
    } else if (!wanted && _loop.isAnimating) {
      _loop
        ..stop()
        // Back to the still every unselected card shows, so the four
        // illustrations stay comparable.
        ..value = 0;
    }
  }

  /// The preview's own backdrop: the card fill Home's Audio and Privacy cards
  /// use, one step deeper than the card it sits in so the illustration has an
  /// edge without a border.
  Color _canvas(BuildContext context) => CrowdTokens.of(context).optionCard;

  Color get _c1 => widget.colors.first;
  Color get _c2 =>
      widget.colors.length > 1 ? widget.colors[1] : widget.colors.first;

  /// The still, and — while this card is the selected one — the loop.
  ///
  /// [t] is 0…1 over [_loop] and every painter reads the same one, so the four
  /// previews cannot drift apart in speed the way four controllers would.
  Widget _preview() {
    final radius = BorderRadius.circular(CrowdTokens.s8);
    final tokens = CrowdTokens.of(context);
    return ClipRRect(
      borderRadius: radius,
      child: AnimatedBuilder(
        animation: _loop,
        builder: (context, _) {
          final t = _loop.value;
          final painter = switch (widget.effectStyle) {
            // The whole screen is one colour and it cuts to the next one on
            // the beat — that is all Basic is, so the preview is the screen,
            // not a stage with a bloom over it. The bloom read as a different
            // effect entirely.
            EffectStyle.basic => _BasicCutPainter(_c1, _c2, t),
            EffectStyle.pulse => _PulseRingsPainter(_c1, _c2, t),
            EffectStyle.flow => _FlowWavesPainter(_c1, _c2, _canvas(context), t),
            // The torch is white light whatever the palette is, so this
            // preview is the one the colours above it never reach: a phone
            // seen from the front with its lamp firing in the dark.
            EffectStyle.flash => _FlashCornerPainter(tokens.heroBg, tokens.onHero, t),
          };
          return CustomPaint(painter: painter, child: const SizedBox.expand());
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final selected = widget.isSelected;
    return GestureDetector(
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
        // No card around the card: the preview is the control, and the frame
        // it used to sit in was a second rounded rectangle repeating the one
        // inside it. Selection is the ring on the preview plus the weight of
        // the name under it.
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
                    color: selected ? t.text : Colors.transparent,
                    width: 2,
                  ),
                ),
                padding: const EdgeInsets.all(2),
                child: _preview(),
              ),
            ),
            const SizedBox(height: CrowdTokens.s4),
            Text(
              effectStyleLabel(context, widget.effectStyle),
              maxLines: 1,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: CrowdTokens.tileMeta.copyWith(
                // Unselected is the page ink at 60 %, not the muted grey: the
                // four labels then read as one set with one of them lit,
                // rather than as one label and three disabled ones.
                color: selected ? t.text : t.text.withValues(alpha: 0.6),
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Basic: the whole screen is one colour, and on the beat it cuts to the next.
///
/// `SwapEffect` never blends — the owner's rule after 63f72239 is that every
/// frame is exactly A or B — so the preview must not either. It was a hard
/// edge sweeping across, which is a wipe, which is an animation this effect
/// does not have. Flat fill, instant cut, long hold.
class _BasicCutPainter extends CustomPainter {
  const _BasicCutPainter(this.c1, this.c2, this.t);

  final Color c1;
  final Color c2;

  /// Loop position, 0…1. Two colours per loop, and nothing between them.
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = t < 0.5 ? c1 : c2,
    );
  }

  @override
  bool shouldRepaint(_BasicCutPainter old) =>
      old.c1 != c1 || old.c2 != c2 || (old.t < 0.5) != (t < 0.5);
}

/// Pulse: what `PulseEffectV2` actually draws — the screen is colour A, and
/// each beat sends a soft band of colour B out from the centre, with a bloom
/// at the source.
///
/// The three static discs this replaces were a target, not a pulse: nothing in
/// the real effect sits still.
class _PulseRingsPainter extends CustomPainter {
  const _PulseRingsPainter(this.c1, this.c2, this.t);

  final Color c1;
  final Color c2;

  /// Loop position, 0…1. Two beats per loop, half a loop apart, so one ring is
  /// always on its way out while the next is born.
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    // The background is the palette's first colour, exactly as the effect has
    // it — the card fill is nowhere in this preview.
    canvas.drawRect(Offset.zero & size, Paint()..color = c1);

    final centre = Offset(size.width / 2, size.height / 2);
    final exit = sqrt(
      size.width * size.width + size.height * size.height,
    ) / 2 * 1.12;
    final band = size.shortestSide * 0.09;

    for (final phase in [0.0, 0.5]) {
      final age = (t - phase) % 1.0;
      // Each ring lives half the loop; the other half is the gap between the
      // beats that spawn them.
      if (age > 0.5) continue;
      final progress = age / 0.5;
      // Ease-out, like a wavefront losing energy rather than a linear sweep.
      final eased = 1 - pow(1 - progress, 2).toDouble();
      final r = exit * (0.06 + eased * 0.94);
      final alpha =
          ((age / 0.06).clamp(0.0, 1.0) * (1 - progress).clamp(0.0, 1.0) * 0.9)
              .clamp(0.0, 1.0);
      if (alpha < 0.01) continue;

      final outer = r + band;
      canvas.drawCircle(
        centre,
        outer,
        Paint()
          ..shader = ui.Gradient.radial(
            centre,
            outer,
            [
              c2.withValues(alpha: 0),
              c2.withValues(alpha: alpha),
              c2.withValues(alpha: 0),
            ],
            [
              ((r - band) / outer).clamp(0.0, 1.0),
              (r / outer).clamp(0.0, 1.0),
              1.0,
            ],
          ),
      );
    }

    // The bloom at the source: brightest on the beat, gone well before the
    // next one.
    final beat = (t * 2) % 1.0;
    final bloom = (1 - beat / 0.35).clamp(0.0, 1.0);
    if (bloom > 0.01) {
      final br = size.shortestSide * (0.06 + 0.08 * bloom);
      canvas.drawCircle(
        centre,
        br,
        Paint()
          ..shader = ui.Gradient.radial(centre, br, [
            c2.withValues(alpha: 0.85 * bloom),
            c2.withValues(alpha: 0),
          ]),
      );
    }
  }

  @override
  bool shouldRepaint(_PulseRingsPainter old) =>
      old.c1 != c1 || old.c2 != c2 || old.t != t;
}

/// Flow: bands that travel. Three sine ribbons crossing the frame, each a step
/// further through the palette, over the page's own card fill.
class _FlowWavesPainter extends CustomPainter {
  const _FlowWavesPainter(this.c1, this.c2, this.canvasColor, this.t);

  final Color c1;
  final Color c2;
  final Color canvasColor;

  /// Loop position, 0…1. The ribbons drift one full wavelength over it, so the
  /// loop closes seamlessly.
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = canvasColor);

    final mid = Color.lerp(c1, c2, 0.5)!;
    // Back to front: the lowest ribbon is the nearest and the most saturated.
    const bands = [(0.30, 0.0), (0.52, 0.9), (0.74, 1.8)];
    final colors = [c2, mid, c1];
    final drift = t * 2 * pi;

    for (var i = 0; i < bands.length; i++) {
      final (centre, phase) = bands[i];
      final amp = h * 0.10;
      final thickness = h * 0.20;
      final path = Path();
      for (var x = 0.0; x <= w; x += 2) {
        final y = h * centre + sin(x / w * 3.6 + phase + drift) * amp;
        if (x == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = thickness
          ..strokeCap = StrokeCap.round
          ..color = colors[i].withValues(alpha: 0.9)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, thickness * 0.22),
      );
    }
  }

  @override
  bool shouldRepaint(_FlowWavesPainter old) =>
      old.c1 != c1 || old.c2 != c2 || old.canvasColor != canvasColor ||
      old.t != t;
}

/// Flash: the corner of a phone, lying face down in the dark, with its lamp
/// going on and off.
///
/// Only the top-left quarter of the device, blown up to fill the frame — the
/// whole phone drawn small made the lamp a dot nobody could read. At this size
/// the camera bump and the lamp are the picture, and the lamp is the only
/// thing that moves.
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

    // The camera bump: a rounded square with two lenses, and the lamp under
    // them. Everything is placed off this rectangle so the group stays put
    // when the frame changes shape.
    final bump = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.22, h * 0.24, s * 0.52, s * 0.52),
      Radius.circular(s * 0.16),
    );
    canvas.drawRRect(
      bump,
      Paint()..color = light.withValues(alpha: 0.08),
    );
    final lens = s * 0.11;
    final lensPaint = Paint()..color = light.withValues(alpha: 0.30);
    canvas.drawCircle(
      Offset(bump.left + s * 0.15, bump.top + s * 0.15),
      lens,
      lensPaint,
    );
    canvas.drawCircle(
      Offset(bump.left + s * 0.37, bump.top + s * 0.15),
      lens,
      lensPaint,
    );

    // The lamp. Dark when it is off — an unlit torch is not a dim torch.
    final lamp = Offset(bump.left + s * 0.15, bump.top + s * 0.38);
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
      s * 0.075,
      Paint()
        ..color = env > 0.01
            ? light
            : light.withValues(alpha: 0.22),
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
    required this.initialColor3,
    required this.onConfirm,
  });

  final Color initialColor1;
  final Color initialColor2;
  final Color initialColor3;
  final void Function(Color, Color, Color) onConfirm;

  static Future<void> show(
    BuildContext context, {
    required Color color1,
    required Color color2,
    required Color color3,
    required void Function(Color, Color, Color) onConfirm,
  }) {
    final t = CrowdTokens.of(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: t.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(CrowdTokens.r24),
        ),
      ),
      builder: (_) => CustomColorPickerSheet(
        initialColor1: color1,
        initialColor2: color2,
        initialColor3: color3,
        onConfirm: onConfirm,
      ),
    );
  }

  @override
  State<CustomColorPickerSheet> createState() => _CustomColorPickerSheetState();
}

class _CustomColorPickerSheetState extends State<CustomColorPickerSheet> {
  late Color _color1;
  late Color _color2;
  late Color _color3;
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
    _color3 = widget.initialColor3;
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
    if (_tooSimilar(other, color) || FlashLimiter.isSaturatedRed(color)) {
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
      } else if (_editingIndex == 1) {
        _color2 = color;
      } else {
        _color3 = color;
      }
    });
  }

  Color get _activeColor {
    if (_editingIndex == 0) return _color1;
    if (_editingIndex == 1) return _color2;
    return _color3;
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        CrowdTokens.s24,
        CrowdTokens.s16,
        CrowdTokens.s24,
        CrowdTokens.s16,
      ).copyWith(bottom: CrowdTokens.s16 + bottomPadding),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.settingsCustomColors,
            style: CrowdTokens.tileTitle.copyWith(color: t.text),
          ),
          const SizedBox(height: CrowdTokens.s16),

          // Two colour slot cards — the one being edited is highlighted.
          Row(
            children: [
              _slot(0, _color1, l10n.settingsColor1),
              const SizedBox(width: CrowdTokens.s8),
              _slot(1, _color2, l10n.settingsColor2),
            ],
          ),
          const SizedBox(height: CrowdTokens.s16),

          // Preset swatches — single tidy 6-across grid of curated colours.
          GridView.builder(
            shrinkWrap: true,
            // Without this, a vertical GridView auto-injects the MediaQuery
            // top/bottom padding (status + nav bar insets) — in a bottom sheet
            // that adds a ~40px phantom gap below the swatches. Zero it out.
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 6,
              crossAxisSpacing: CrowdTokens.s8,
              mainAxisSpacing: CrowdTokens.s8,
            ),
            itemCount: _presets.length,
            itemBuilder: (context, index) {
              final color = _presets[index];
              final isActive = _activeColor == color;
              // Lock any swatch too close to the other slot's colour — picking
              // it would leave the gradient with no visible contrast.
              final taken = _tooSimilar(
                _editingIndex == 0 ? _color2 : _color1,
                color,
              );
              return GestureDetector(
                onTap: taken
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        _setActiveColor(color);
                      },
                child: Opacity(
                  opacity: taken ? 0.3 : 1.0,
                  child: AnimatedContainer(
                    duration: CrowdTokens.fast,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isActive ? t.text : Colors.transparent,
                        width: isActive ? 2.5 : 1,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          // Hue bar for fine-tuning the active slot — the swatches sit right
          // against it (this gap is the ONLY one above the bar), larger gap
          // below so it reads as tied to the swatches.
          const SizedBox(height: CrowdTokens.s8),
          _HueBar(
            selectedColor: _activeColor,
            onColorSelected: _setActiveColor,
          ),
          const SizedBox(height: CrowdTokens.s32),

          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              onPressed: () {
                widget.onConfirm(_color1, _color2, _color3);
                Navigator.pop(context);
              },
              style: FilledButton.styleFrom(
                backgroundColor: t.text,
                foregroundColor: t.bg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(CrowdTokens.r12),
                ),
              ),
              child: Text(
                l10n.actionApply,
                style: CrowdTokens.tileLabel.copyWith(color: t.bg),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _slot(int index, Color color, String label) {
    final t = CrowdTokens.of(context);
    final isActive = _editingIndex == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _editingIndex = index),
        child: AnimatedContainer(
          duration: CrowdTokens.fast,
          curve: CrowdTokens.standard,
          height: 62,
          decoration: BoxDecoration(
            color: ColorSafety.toSafeGamut(color),
            borderRadius: BorderRadius.circular(CrowdTokens.r12),
            border: Border.all(
              color: isActive ? t.text : t.optionCard,
              width: isActive ? 2.5 : 1.0,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: CrowdTokens.tileMeta.copyWith(
                fontWeight: FontWeight.w600,
                color: color.computeLuminance() > 0.35
                    ? Colors.black
                    : Colors.white,
              ),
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
  // The handle only shows while the user is actively touching the bar.
  bool _active = false;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 54,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return GestureDetector(
            onTapDown: (d) {
              HapticFeedback.selectionClick();
              setState(() => _active = true);
              _emit(
                d.localPosition.dx,
                constraints.maxWidth,
                HSVColor.fromColor(widget.selectedColor).value,
              );
            },
            onTapUp: (_) => setState(() => _active = false),
            onTapCancel: () => setState(() => _active = false),
            onPanStart: (d) {
              HapticFeedback.selectionClick();
              _dragStartDy = d.localPosition.dy;
              _dragStartValue = HSVColor.fromColor(widget.selectedColor).value;
              setState(() => _active = true);
              _emit(d.localPosition.dx, constraints.maxWidth, _dragStartValue);
            },
            onPanUpdate: (d) {
              // Horizontal picks the hue (unchanged); dragging up brightens and
              // down darkens, measured from the drag's start point.
              final dv = (_dragStartDy - d.localPosition.dy) / _valueRangePx;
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
                    borderRadius: BorderRadius.circular(18),
                    // Even hue spread with red only on the left (no wrap-around
                    // red on the right edge). Same muted tone (S 0.65, V 0.85)
                    // as the swatches, not the neon full-saturation rainbow.
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFFD94C4C),
                        Color(0xFFD9D94C),
                        Color(0xFF4CD94C),
                        Color(0xFF4CD9D9),
                        Color(0xFF4C4CD9),
                        Color(0xFFD94CD9),
                      ],
                    ),
                  ),
                ),
                // Handle marking the current hue position — shown only while the
                // user is touching the bar. Just the picked colour, no ring.
                if (_active)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: (_huePosition(constraints.maxWidth) - 8).clamp(
                      0.0,
                      constraints.maxWidth - 16,
                    ),
                    child: Center(
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: widget.selectedColor,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.3),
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
    );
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
