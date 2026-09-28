import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../common/crowd_tokens.dart';

/// The one press-and-haptics shell every Home tile is built from.
///
/// Sizes, colours and content come from the caller — this widget owns only the
/// interaction: one selection click and the disabled treatment. Keeping that in
/// one place is what stops the three tiles from drifting apart.
///
/// There is deliberately no press animation: the tiles are large and the haptic
/// already confirms the touch, so a scale would only make the layout twitch.
class CrowdTile extends StatelessWidget {
  const CrowdTile({
    super.key,
    required this.color,
    required this.height,
    required this.semanticLabel,
    required this.child,
    this.onTap,
    this.radius = CrowdTokens.r20,
    this.padding = CrowdTokens.s16,
  });

  final Color color;
  final double height;
  final double padding;
  final String semanticLabel;
  final Widget child;

  /// Null disables the tile: dimmed, no haptic, no callback.
  final VoidCallback? onTap;

  final double radius;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;

    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      child: GestureDetector(
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                onTap!();
              }
            : null,
        child: Opacity(
          opacity: enabled ? 1.0 : 0.5,
          // The height is set by the SizedBox, never by the AnimatedContainer:
          // Home drives it off the scroll offset, and an implicit animation fed
          // a new target every frame restarts its 300 ms tween every frame. The
          // card then lagged the finger, and on the way back down it was still
          // at its expanded height while the scroll had already come to rest —
          // which is what pushed the primary row over the navigation bar.
          //
          // `double.infinity` inside the tight box is the same height with no
          // target to animate; the fill still crosses over, which is the one
          // thing this tile actually wants animated — the nearby card when a
          // show appears.
          child: SizedBox(
            height: height,
            child: AnimatedContainer(
              duration: CrowdTokens.medium,
              curve: CrowdTokens.standard,
              height: double.infinity,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(radius),
              ),
              padding: EdgeInsets.all(padding),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The primary tile. Title bottom-left, play glyph bottom-right.
class StartTile extends StatelessWidget {
  const StartTile({
    super.key,
    required this.title,
    required this.meta,
    required this.height,
    required this.onTap,
  });

  final String title;
  final String meta;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return CrowdTile(
      color: t.accentStart,
      height: height,
      semanticLabel: title,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: CrowdTokens.tileTitle.copyWith(color: t.onAccentStart),
                ),
                // No gap: the two line heights already separate them, and the
                // subtitle has to read as part of the title, not as its own row.
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: CrowdTokens.tileMeta.copyWith(
                    color: t.onAccentStart.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.play_arrow_rounded, size: 42, color: t.onAccentStart),
        ],
      ),
    );
  }
}

/// Half-width tile whose copy depends on what discovery currently knows.
///
/// The label/meta pair cross-fades instead of cutting, so a room appearing does
/// not flick new text under a finger already on the way down. Both lines are
/// capped at one line: this tile is 80 dp tall and a second line would clip at
/// the 1.6 text scale Home allows.
class NearbyTile extends StatelessWidget {
  const NearbyTile({
    super.key,
    required this.label,
    required this.meta,
    required this.height,
    required this.found,
    required this.onTap,
  });

  final String label;
  final String meta;
  final double height;

  /// Whether discovery currently has a joinable show. False is the muted
  /// [CrowdTokens.nearbyIdle] — an empty nearby card is not an offer, so it
  /// must not shout like one. The copy is cream in both states: every coloured
  /// card on Home carries the canvas colour, and the card must not flip its
  /// text while its fill is still crossing over.
  final bool found;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final fg = t.onAccentJoin;
    return CrowdTile(
      color: found ? t.accentJoin : t.nearbyIdle,
      height: height,
      padding: CrowdTokens.s12,
      semanticLabel: '$label. $meta',
      onTap: onTap,
      child: AnimatedSwitcher(
        duration: CrowdTokens.medium,
        switchInCurve: CrowdTokens.standard,
        switchOutCurve: CrowdTokens.standard,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.bottomLeft,
          children: [...previous, ?current],
        ),
        child: Column(
          // The key is the copy itself: same copy, no cross-fade, so a beacon
          // refresh cannot restart the animation. The fill crosses over in
          // [CrowdTile]'s own AnimatedContainer, over the same 300 ms.
          key: ValueKey('$label|$meta'),
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: CrowdTokens.tileLabel.copyWith(color: fg),
            ),
            Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: CrowdTokens.tileMeta.copyWith(
                color: fg.withValues(alpha: 0.85),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A secondary Home card: an icon over a one-word label.
///
/// Everything that used to live behind the options button is one of these, so
/// the settings menu itself is gone — a card opens its content directly.
///
/// Three of them share one row, which is why there is no affordance glyph: at a
/// third of the screen the arrow was crowding the label into a second line, and
/// a card on Home is obviously tappable without one.
class OptionTile extends StatelessWidget {
  const OptionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.height,
    required this.color,
    required this.foreground,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final double height;
  final Color color;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return CrowdTile(
      color: color,
      height: height,
      // Tighter than the primary cards: at a third of the screen wide, a 16 dp
      // inset leaves the icon and the label floating in the middle of the card.
      padding: CrowdTokens.s12,
      semanticLabel: label,
      onTap: onTap,
      child: Column(
        // Bottom-aligned with a hairline gap, like every other tile: the icon and
        // the label are one unit, so the card's slack belongs above them rather
        // than between them.
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // One size for all three, in a fixed box: the three glyphs have
          // different ink heights (a flag is tall, a shield wide), and without
          // the box their labels sat on three different baselines.
          SizedBox(
            height: 22,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Icon(icon, size: 20, color: foreground),
            ),
          ),
          const SizedBox(height: CrowdTokens.s4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            // A step below [CrowdTokens.tileLabel]: at a third of the screen
            // the longest of the three labels ("Feedback", and longer in de/fr)
            // ellipsed at 17.
            style: CrowdTokens.optionLabel.copyWith(color: foreground),
          ),
        ],
      ),
    );
  }
}

/// The beta opt-in: the toggle on the same line as what it toggles, and one line
/// under it naming everything the app would then send.
///
/// The whole card is the target, not just the pill — at this size aiming for a
/// 46 dp switch is the only fiddly touch on Home, and the copy beside it already
/// says what the tap does.
///
/// The only Home card without a fixed height. The disclosure is the point of the
/// card — clipping a line of it at a large text scale would be worse than the
/// card growing — so it sizes to its own copy, and [minHeight] is a floor it is
/// stretched to rather than a height it is cut to.
class BetaTile extends StatelessWidget {
  const BetaTile({
    super.key,
    required this.title,
    required this.info,
    required this.color,
    required this.foreground,
    required this.value,
    required this.onChanged,
    this.minHeight = 0,
  });

  final String title;

  /// One icon and one short line per kind of data that leaves the phone, in
  /// display order. The icon carries the meaning; the line only names it.
  final List<(IconData, String)> info;

  final Color color;
  final Color foreground;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// The expanded sheet's share for this card. The copy is centred in whatever
  /// is left over; 0 leaves the card sized to its copy, as it is at rest.
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: value,
      button: true,
      label: [title, for (final (_, line) in info) line].join('. '),
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onChanged(!value);
        },
        child: Container(
          width: double.infinity,
          constraints: BoxConstraints(minHeight: minHeight),
          padding: const EdgeInsets.all(CrowdTokens.s12),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(CrowdTokens.r20),
          ),
          // Centred rather than top-aligned: on the expanded sheet the card is
          // two units tall whatever its copy is, and a toggle row pinned to the
          // top of that with the bullets trailing off reads as a card that
          // failed to fill itself.
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: CrowdTokens.tileLabel.copyWith(
                          color: foreground,
                        ),
                      ),
                    ),
                    const SizedBox(width: CrowdTokens.gap),
                    CrowdToggle(
                      value: value,
                      foreground: foreground,
                      knob: color,
                    ),
                  ],
                ),
                // One line per kind of data: the card's job is disclosure, and a
                // list is read at a glance where a sentence has to be parsed.
                for (final (icon, line) in info)
                  Padding(
                    padding: const EdgeInsets.only(top: CrowdTokens.s4),
                    child: Row(
                      // Centred, not top-aligned: every line is one line of
                      // copy, and a 14 dp glyph hung off the text's ascent
                      // reads as sitting above its own line.
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Icon(
                          icon,
                          size: 14,
                          color: foreground.withValues(alpha: 0.8),
                        ),
                        const SizedBox(width: CrowdTokens.s8),
                        Expanded(
                          child: Text(
                            line,
                            style: CrowdTokens.tileMeta.copyWith(
                              color: foreground.withValues(alpha: 0.85),
                            ),
                          ),
                        ),
                      ],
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

/// A toggle's state, drawn from the two colours of whatever holds it.
///
/// Indicator only — the card or row around it takes the tap, so this widget has
/// no gesture of its own and needs no touch-target padding.
///
/// `Switch.adaptive` brings its own palette and its own ~40 dp of slop, both of
/// which fight a card this size — and on iOS it would be a third visual language
/// on the same screen. This is the same pill in the card's cream, with the knob
/// punched out of the card itself.
class CrowdToggle extends StatelessWidget {
  const CrowdToggle({
    super.key,
    required this.value,
    required this.foreground,
    required this.knob,
  });

  final bool value;
  final Color foreground;

  /// The card's fill: the knob is a hole in the track, not an object on it.
  final Color knob;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: CrowdTokens.fast,
      curve: CrowdTokens.standard,
      width: 46,
      height: 28,
      padding: const EdgeInsets.all(3),
      alignment: value ? Alignment.centerRight : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: foreground.withValues(alpha: value ? 0.9 : 0.22),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(color: knob, shape: BoxShape.circle),
      ),
    );
  }
}

/// The tile that opens the camera scanner: a third of the primary row.
///
/// Carries no copy: the glyph is unambiguous, and dropping the label is what
/// lets the tile take a third of the row and hand the other two to
/// [NearbyTile], whose two lines of text actually need them. The label survives
/// as the accessibility name.
class QrTile extends StatelessWidget {
  const QrTile({
    super.key,
    required this.label,
    required this.height,
    required this.onTap,
  });

  final String label;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return CrowdTile(
      color: t.accentQr,
      height: height,
      // Tighter than the other cards: the glyph is the whole card, and a 12 dp
      // inset left it floating in a card two thirds of which is already empty.
      padding: CrowdTokens.s12,
      semanticLabel: label,
      onTap: onTap,
      // `SizedBox.expand`, not a bare `Center`: under loose constraints a
      // FittedBox only ever shrinks its child, so the glyph stayed at its
      // declared 40 dp in the middle of a card twice that tall. Expanded, the
      // box is the padded card and the glyph is scaled up to fill it — square,
      // and centred on both axes because the card's padding is even.
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.contain,
          child: Icon(
            Icons.qr_code_scanner_rounded,
            size: 40,
            color: t.onAccentQr,
          ),
        ),
      ),
    );
  }
}
