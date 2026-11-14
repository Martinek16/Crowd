import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../common/color_safety.dart';
import '../../common/crowd_tokens.dart';
import '../../common/models.dart';
import '../home/widgets/home_pages.dart' show SubpageButton;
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
            borderRadius: BorderRadius.circular(CrowdTokens.r8),
            border: Border.all(
              color: widget.isSelected ? t.text : t.optionCard,
              width: width,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(CrowdTokens.r8 - width),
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
                //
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
                // An unset Custom tile has no colours of its own yet: it carries
                // the same subtle card background as the rest of the setup surface.
                else
                  ColoredBox(
                    color: t.isDark
                        ? t.optionCard
                        : t.text.withValues(alpha: 0.04),
                  ),
                if (widget.isCustom)
                  widget.customSet
                      // A badge, not a bare glyph: a pencil in one ink vanished
                      // on half of the colours a host can pick.
                      ? const Positioned(
                          top: CrowdTokens.s4,
                          left: CrowdTokens.s4,
                          child: _Badge(icon: Icons.edit_rounded),
                        )
                      // Just the plus (owner, 2026-10-02): the empty tile is
                      // the way in, and the sheet it opens says what it is.
                      : Semantics(
                          label: AppLocalizations.of(context).paletteCustom,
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

  /// The selected card's scene: four beats at 75 BPM. It is the one moving
  /// thing on the page — the other three cards hold a still. It ran at show
  /// speed (120 BPM) until 2026-10-02; at a quarter of the page that read as
  /// restless, so it moves slower than a show would (owner).
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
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

  /// Where each still is frozen for unselected cards: an iconic, clear snapshot.
  /// Pulse frozen at 0.38 reveals beautiful full concentric waves and glowing core.
  static const _stillT = {
    EffectStyle.basic: 0.0,
    EffectStyle.pulse: 0.38,
    EffectStyle.flow: 0.25,
    EffectStyle.flash: 0.04,
  };

  /// The effect's own screen at loop position [t].
  CustomPainter _screen(double t, Color canvas) {
    final tokens = CrowdTokens.of(context);
    return switch (widget.effectStyle) {
      EffectStyle.basic => BasicCutPainter(_c1, _c2, t),
      EffectStyle.pulse => _PulseRingsPainter(_c1, _c2, t),
      EffectStyle.flow => _FlowWavesPainter(_c1, _c2, canvas, t),
      EffectStyle.flash => _FlashCornerPainter(tokens.heroBg, tokens.onHero, t),
    };
  }

  /// Clean, focused phone preview for both unselected (clean iconic still)
  /// and selected (smooth, alive loop of the true visualizer on the phone screen).
  Widget _preview() {
    final still = _stillT[widget.effectStyle]!;
    if (!widget.isSelected) {
      return CustomPaint(
        painter: _screen(still, _canvas(context)),
        child: const SizedBox.expand(),
      );
    }

    // Selected: Alive, pure full-screen loop without crowd silhouette smoke clutter.
    // The user sees exactly how the chosen effect animates on their phone.
    return AnimatedBuilder(
      animation: _loop,
      builder: (context, _) {
        final t = _motionOff ? still : _loop.value;
        final beatT = (t * 2) % 1.0;
        final effectT = (widget.effectStyle == EffectStyle.flow ||
                widget.effectStyle == EffectStyle.pulse)
            ? t
            : beatT;
        return CustomPaint(
          painter: _screen(effectT, _canvas(context)),
          child: const SizedBox.expand(),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final selected = widget.isSelected;
    final borderWidth = selected ? 2.5 : 1.0;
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
                  child: _preview(),
                ),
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

/// The selected effect as the stage sees it: three phones held up in a dark
/// room, all running the effect on the same beat, their light spilling into
/// the dark around them.
///
/// A scene rather than the screen alone: a host choosing an effect is choosing
/// what a room full of phones will look like, and a swatch that changes colour
/// does not say that. Three phones also say the app's other half — they are in
/// sync.
///
/// Each phone's screen is the still's own painter clipped into the screen
/// rectangle, so the scene cannot drift from what the card shows unselected.
/// Flash is drawn from the back instead: the torch is the effect.
class CrowdScenePainter extends CustomPainter {
  const CrowdScenePainter({
    required this.style,
    required this.c1,
    required this.c2,
    required this.room,
    required this.light,
    required this.t,
    required this.screen,
  });

  final EffectStyle style;
  final Color c1;
  final Color c2;

  /// The hero's near-black: the room the phones are in.
  final Color room;

  /// The cream every foreground on a dark surface uses; the torch's light.
  final Color light;

  /// Painter loop position, 0…1 — two beats, the clock the screens use.
  final double t;

  /// What the screens show. Null for Flash, whose phones face away.
  final CustomPainter? screen;

  /// Where in the current beat the loop is, 0…1.
  double get _beat => (t * 2) % 1.0;

  /// The torch envelope, the still's own: instant on, short fall, then dark.
  double get _torch {
    final b = _beat;
    return b < 0.22 ? 1.0 - (b / 0.22) * 0.35 : 0.0;
  }

  /// The colour the screens throw into the room right now, and how strongly.
  (Color, double) get _spill {
    final bloom = (1 - _beat / 0.35).clamp(0.0, 1.0);
    return switch (style) {
      EffectStyle.basic => (t < 0.5 ? c1 : c2, 0.34),
      EffectStyle.pulse => (_luminousShade(c2, 0.60), 0.24 + 0.18 * bloom),
      EffectStyle.flow => (Color.lerp(c1, c2, 0.5)!, 0.28),
      EffectStyle.flash => (light, 0.55 * _torch),
    };
  }

  /// Two behind, one in front: (centre x, top, width, opacity, tilt), as
  /// fractions of the frame. The front phone runs off the bottom edge, held
  /// up from below it.
  static const _phones = [
    (0.20, 0.36, 0.25, 0.55, -0.14),
    (0.80, 0.33, 0.25, 0.55, 0.12),
    (0.50, 0.22, 0.38, 1.0, 0.0),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final s = size.shortestSide;
    canvas.drawRect(Offset.zero & size, Paint()..color = room);

    // The light first, under every phone: it is on the room, not on them.
    final (spill, spillAlpha) = _spill;
    for (final (cx, top, pw, dim, _) in _phones) {
      final a = (spillAlpha * dim).clamp(0.0, 1.0);
      if (a < 0.01) continue;
      final centre = Offset(w * cx, h * top + s * pw);
      final r = s * pw * 2.2;
      canvas.drawCircle(
        centre,
        r,
        Paint()
          ..shader = ui.Gradient.radial(centre, r, [
            spill.withValues(alpha: a),
            spill.withValues(alpha: 0),
          ]),
      );
    }

    for (final (cx, top, pw, dim, tilt) in _phones) {
      final width = s * pw;
      final rect = Rect.fromLTWH(
        w * cx - width / 2,
        h * top,
        width,
        width * 1.9,
      );
      canvas.save();
      canvas.translate(rect.center.dx, rect.center.dy);
      canvas.rotate(tilt);
      canvas.translate(-rect.center.dx, -rect.center.dy);
      // The two behind are dimmer: further from the stage, same beat.
      if (dim < 1) {
        canvas.saveLayer(
          rect.inflate(width * 2),
          Paint()..color = Color.fromRGBO(0, 0, 0, dim),
        );
      }
      _phone(canvas, rect);
      if (dim < 1) canvas.restore();
      canvas.restore();
    }
  }

  void _phone(Canvas canvas, Rect rect) {
    final pw = rect.width;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(pw * 0.2)),
      Paint()..color = Color.lerp(room, light, 0.16)!,
    );

    final content = screen;
    if (content != null) {
      final screenRect = rect.deflate(pw * 0.07);
      canvas.save();
      canvas.clipRRect(
        RRect.fromRectAndRadius(screenRect, Radius.circular(pw * 0.14)),
      );
      canvas.translate(screenRect.left, screenRect.top);
      content.paint(canvas, screenRect.size);
      canvas.restore();
      return;
    }

    // Flash: the back of the phone — a camera bump, and the lamp beside it.
    final bump = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        rect.left + pw * 0.12,
        rect.top + pw * 0.12,
        pw * 0.42,
        pw * 0.42,
      ),
      Radius.circular(pw * 0.12),
    );
    canvas.drawRRect(bump, Paint()..color = light.withValues(alpha: 0.10));
    final lamp = Offset(bump.right + pw * 0.14, bump.top + pw * 0.10);
    final env = _torch;
    if (env > 0.01) {
      final glow = pw * (0.6 + 1.1 * env);
      canvas.drawCircle(
        lamp,
        glow,
        Paint()
          ..shader = ui.Gradient.radial(lamp, glow, [
            light.withValues(alpha: 0.9 * env),
            light.withValues(alpha: 0),
          ]),
      );
    }
    // Dark when it is off — an unlit torch is not a dim torch.
    canvas.drawCircle(
      lamp,
      pw * 0.08,
      Paint()..color = env > 0.01 ? light : light.withValues(alpha: 0.25),
    );
  }

  @override
  bool shouldRepaint(CrowdScenePainter old) =>
      old.t != t ||
      old.style != style ||
      old.c1 != c1 ||
      old.c2 != c2 ||
      old.room != room ||
      old.light != light;
}

/// The selected effect as the audience sees it: the back of a crowd in a dark
/// room, phones held up over the heads, every screen running the effect on the
/// same beat and throwing its colour onto the people around it.
///
/// Not three phones up close (owner, 2026-10-02): a host choosing an effect is
/// choosing what the room will look like, and a phone close-up says device,
/// not show. It has to read at ~85 dp, so it is few, bold shapes — three rows
/// of silhouettes, nine phones, no lines thinner than an arm.
///
/// A [CrowdScenePainter] in a different room: the beat clock, the torch
/// envelope, the spill and the phone itself (the still's painter clipped into
/// its screen; Flash from the back) are inherited, so the scene cannot drift
/// from the still or from Home's hero.
class AudienceScenePainter extends CrowdScenePainter {
  const AudienceScenePainter({
    required super.style,
    required super.c1,
    required super.c2,
    required super.room,
    required super.light,
    required super.t,
    required super.screen,
  });

  /// Back to front: (head centre y, head radius, silhouette tone, phone dim,
  /// head centres x). y and x are fractions of the frame, the radius of its
  /// shortest side. Further back is smaller, higher and closer to the room;
  /// the tone is how far towards [light] a silhouette goes — enough to read on
  /// near-black, never enough to stop being dark.
  static const _rows = [
    (0.50, 0.055, 0.06, 0.55, [0.06, 0.28, 0.50, 0.72, 0.94]),
    (0.70, 0.08, 0.09, 0.75, [0.04, 0.32, 0.60, 0.88]),
    (0.96, 0.12, 0.12, 1.0, [0.06, 0.50, 0.94]),
  ];

  /// The phones held up in each row: (centre x, width, tilt). A fixed layout,
  /// not a random one — every frame and every test sees the same crowd.
  static const _raised = [
    [
      (0.10, 0.09, -0.12),
      (0.36, 0.09, 0.08),
      (0.62, 0.09, -0.05),
      (0.88, 0.09, 0.14),
    ],
    [(0.22, 0.12, 0.10), (0.50, 0.12, -0.08), (0.78, 0.12, 0.04)],
    [(0.08, 0.17, -0.10), (0.64, 0.17, 0.09)],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final s = size.shortestSide;
    canvas.drawRect(Offset.zero & size, Paint()..color = room);

    // The stage: a faint wash at the top edge, so the crowd faces somewhere.
    final stage = Offset(w / 2, 0);
    final stageR = s * 0.75;
    canvas.drawCircle(
      stage,
      stageR,
      Paint()
        ..shader = ui.Gradient.radial(stage, stageR, [
          light.withValues(alpha: 0.10),
          light.withValues(alpha: 0),
        ]),
    );

    final (spill, spillAlpha) = _spill;
    for (var i = 0; i < _rows.length; i++) {
      final (headY, headR, tone, dim, heads) = _rows[i];
      final y = h * headY;
      final r = s * headR;
      final body = Paint()..color = Color.lerp(room, light, tone)!;
      final phones = [
        for (final (cx, pw, tilt) in _raised[i])
          (
            Rect.fromLTWH(
              w * cx - s * pw / 2,
              y - r * 1.6 - s * pw * 1.8,
              s * pw,
              s * pw * 1.8,
            ),
            tilt,
          ),
      ];

      // Arms, then heads and shoulders in the same tone: one silhouette. The
      // arm meets the phone's tilted bottom edge, not its upright one.
      for (final (rect, tilt) in phones) {
        final half = rect.height / 2;
        final hand = rect.center + Offset(-half * sin(tilt), half * cos(tilt));
        canvas.drawLine(
          hand,
          Offset(hand.dx, y + r * 1.5),
          Paint()
            ..color = body.color
            ..strokeWidth = rect.width * 0.4
            ..strokeCap = StrokeCap.round,
        );
      }
      for (final cx in heads) {
        final head = Offset(w * cx, y);
        canvas.drawCircle(head, r, body);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(head.dx, y + r * 2.1),
              width: r * 3.6,
              height: r * 2.4,
            ),
            Radius.circular(r * 1.1),
          ),
          body,
        );
      }

      // The screens' light on this row's heads and the room behind them —
      // over the silhouettes, under the phones that throw it.
      final a = (spillAlpha * dim).clamp(0.0, 1.0);
      if (a >= 0.01) {
        for (final (rect, _) in phones) {
          final glow = rect.width * 2.6;
          canvas.drawCircle(
            rect.center,
            glow,
            Paint()
              ..shader = ui.Gradient.radial(rect.center, glow, [
                spill.withValues(alpha: a),
                spill.withValues(alpha: 0),
              ]),
          );
        }
      }

      for (final (rect, tilt) in phones) {
        canvas.save();
        canvas.translate(rect.center.dx, rect.center.dy);
        canvas.rotate(tilt);
        canvas.translate(-rect.center.dx, -rect.center.dy);
        if (dim < 1) {
          canvas.saveLayer(
            rect.inflate(rect.width * 2),
            Paint()..color = Color.fromRGBO(0, 0, 0, dim),
          );
        }
        _phone(canvas, rect);
        if (dim < 1) canvas.restore();
        canvas.restore();
      }
    }
  }
}

/// Basic: the whole screen is one colour, and on the beat it cuts to the next.
///
/// `SwapEffect` never blends — the owner's rule after 63f72239 is that every
/// frame is exactly A or B — so the preview must not either. It was a hard
/// edge sweeping across, which is a wipe, which is an animation this effect
/// does not have. Flat fill, instant cut, long hold.
class BasicCutPainter extends CustomPainter {
  const BasicCutPainter(this.c1, this.c2, this.t);

  final Color c1;
  final Color c2;

  /// Loop position, 0…1. Two colours per loop, and nothing between them.
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = t < 0.5 ? c1 : c2);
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

/// Flow: living liquid flow matching the updated BarsEffect.
/// Solid dark base, ambient underglow, and three luminous undulating wave ribbons
/// gliding harmoniously down the screen in phase with the bar.
class _FlowWavesPainter extends CustomPainter {
  const _FlowWavesPainter(this.c1, this.c2, this.canvasColor, this.t);

  final Color c1;
  final Color c2;
  final Color canvasColor;

  /// Loop position, 0…1. The ribbons drift seamlessly across one bar cycle.
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    // Solid dark base for contrast and depth
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF000000));

    // Ambient background wash that softly breathes with the tide
    final tideBlend = (0.5 - 0.5 * cos(2.0 * pi * t)).clamp(0.0, 1.0);
    final baseColor = Color.lerp(c1, c2, tideBlend)!;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = baseColor.withValues(alpha: 0.32),
    );

    // Dynamic flowing wave bands: three undulating luminous ribbons glide down
    // the screen in harmonic sync with the bar cycle.
    final bandSpan = size.height * 0.36;
    final totalTravel = size.height + bandSpan;

    for (var i = 0; i < 3; i++) {
      final bandProgress = (t + i / 3.0) % 1.0;
      final centerY = bandProgress * totalTravel - (bandSpan * 0.5);
      final topY = centerY - bandSpan * 0.5;
      final bottomY = centerY + bandSpan * 0.5;

      if (bottomY <= 0 || topY >= size.height) continue;

      // Bands alternate between Color B and Color A with luminous highlights
      final isBandB = (i % 2 == 1);
      final bandBaseColor = isBandB ? c2 : c1;

      // Subtle beat surge during the loop cycle
      final beatInBand = (1.0 - (bandProgress % 0.33) / 0.33).clamp(0.0, 1.0);
      final whiteSurge = 0.28 * beatInBand;
      final bandHighlight = whiteSurge > 0.01
          ? Color.lerp(bandBaseColor, Colors.white, whiteSurge)!
          : bandBaseColor;

      final bandPaint = Paint()
        ..shader = ui.Gradient.linear(
          Offset(size.width * 0.5, topY),
          Offset(size.width * 0.5, bottomY),
          [
            bandBaseColor.withValues(alpha: 0.0),
            bandHighlight.withValues(alpha: 0.65),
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
      old.c1 != c1 ||
      old.c2 != c2 ||
      old.canvasColor != canvasColor ||
      old.t != t;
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
    required this.initialColor3,
    required this.onConfirm,
  });

  /// Null for a slot the host has not picked yet: it shows the theme's card
  /// fill, not a white that reads as a chosen colour (owner, 2026-10-02).
  final Color? initialColor1;
  final Color? initialColor2;
  final Color initialColor3;
  final void Function(Color, Color, Color) onConfirm;

  static Future<void> show(
    BuildContext context, {
    required Color? color1,
    required Color? color2,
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
          top: Radius.circular(CrowdTokens.r16),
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
  Color? _color1;
  Color? _color2;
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
    if ((other != null && _tooSimilar(other, color)) ||
        FlashLimiter.isSaturatedRed(color)) {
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
      } else if (_editingIndex == 1) {
        _color2 = color;
      } else {
        _color3 = color;
      }
    });
  }

  Color? get _activeColor {
    if (_editingIndex == 0) return _color1;
    if (_editingIndex == 1) return _color2;
    return _color3;
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);

    // The app's sheet frame: cohesive, tactile hardware look matching the
    // rest of SetupScreen and AudioPage.
    return SafeArea(
      top: false,
      child: Padding(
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
            // Preset swatches — single tidy 6-across grid of curated colours.
            GridView.builder(
              shrinkWrap: true,
              // Without this, a vertical GridView auto-injects the MediaQuery
              // top/bottom padding (status + nav bar insets) — in a bottom
              // sheet that adds a ~40px phantom gap below the swatches.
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
                // Lock any swatch too close to the other slot's colour —
                // picking it would leave the pair with no visible contrast.
                final other = _editingIndex == 0 ? _color2 : _color1;
                final taken = other != null && _tooSimilar(other, color);
                return GestureDetector(
                  onTap: taken
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          _setActiveColor(color);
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
                      widget.onConfirm(_color1!, _color2!, _color3);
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
          ? const Color(0xFF1C1B19)
          : const Color(0xFFEFE9D3);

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
    final colors = <Color>[
      ?_color1,
      ?_color2,
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 64,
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
    final ink = color == null ? t.text : _inkOn(color);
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
            padding: const EdgeInsets.all(CrowdTokens.s8),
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
    return SizedBox(
      height: 40,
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
                    borderRadius: BorderRadius.circular(CrowdTokens.r8),
                    border: Border.all(color: const Color(0xFF1C1B19).withValues(alpha: 0.12)),
                    gradient: const LinearGradient(colors: matteHues),
                  ),
                ),
                // The handle is always there (2026-10-02): a bar with no
                // marker gave no hint that it was a control, or where the
                // current colour sat on it. It grows while it is held.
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
                        color: widget.selectedColor,
                        borderRadius: BorderRadius.circular(CrowdTokens.r8),
                        border: Border.all(
                          color: const Color(0xFFEFE9D3),
                          width: 2.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF1C1B19).withValues(alpha: 0.25),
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
