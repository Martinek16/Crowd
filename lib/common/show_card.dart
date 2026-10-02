import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'crowd_avatar.dart';
import 'crowd_tokens.dart';

/// One show, drawn the same way everywhere it appears.
///
/// Three places show a show — the nearby list, the host's own Setup page and
/// the guest's detail screen before Connect — and until this widget existed
/// each drew its own row. A guest who saw a show in the list and then on its
/// own screen was looking at two different objects.
///
/// [ShowCardStyle.compact] is the list row: avatar, name, phone count, chevron.
/// [ShowCardStyle.expanded] is the header: a larger avatar, the name as a
/// control when [onRename] is given, the count, and whatever the caller puts
/// in [footer] — the host's status line and visibility control, or nothing.
enum ShowCardStyle { compact, expanded }

class ShowCard extends StatelessWidget {
  const ShowCard({
    super.key,
    required this.name,
    required this.avatarSeed,
    this.style = ShowCardStyle.compact,
    this.phones,
    this.phonesLabel,
    this.phonesLocked = false,
    this.onTap,
    this.onRename,
    this.onAvatarTap,
    this.onAvatarDoubleTap,
    this.avatarSize,
    this.footer,
    this.trailing,
    this.chevron = true,
    this.filled = false,
  });

  final String name;

  /// The host's seed, from the beacon. Null draws the fallback glyph — a phone
  /// on a build older than the seed still belongs in the list.
  final String? avatarSeed;

  final ShowCardStyle style;

  /// How many phones are in the show, host included. Null hides the line.
  final int? phones;

  /// The already-pluralised count, e.g. "3 phones". The caller localises it;
  /// this widget only places it.
  final String? phonesLabel;

  /// Draws a padlock beside [phonesLabel]: the show is running, but not just
  /// anybody can walk in. The count says how many are in, the lock says how
  /// they got in — so the two belong on the same line.
  final bool phonesLocked;

  final VoidCallback? onTap;

  /// Renames the show. Only the host's own card passes this — it puts a pencil
  /// beside the name and makes the name its own tap target.
  final VoidCallback? onRename;

  /// The avatar as its own target. The host's Celebration egg lives here: the
  /// avatar is the one thing on the card that is a picture and nothing else,
  /// so sixteen deliberate taps on it cannot collide with a real control.
  final VoidCallback? onAvatarTap;
  final VoidCallback? onAvatarDoubleTap;

  /// Overrides the avatar the style would pick.
  final double? avatarSize;

  /// Below the name block, inside the card.
  final Widget? footer;

  /// Pinned to the card's top-right corner — the host's "Live" badge. Top
  /// rather than centred: it is a state, not a value belonging to the name.
  final Widget? trailing;

  final bool chevron;

  /// Draws the card on its own fill, the way the join screen's rows do. The
  /// host's own card is the same object as the one a guest taps in the list,
  /// so it is the same picture on the same paper.
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final expanded = style == ShowCardStyle.expanded;
    final avatar = avatarSize ?? (expanded ? 56.0 : 40.0);

    final nameLine = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            // One size in both styles (2026-09-28): the name is the card's
            // subject, and at 15 it read as a list label with a 48 avatar
            // beside it.
            style: CrowdTokens.tileLabel.copyWith(
              color: t.text,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (onRename != null) ...[
          const SizedBox(width: CrowdTokens.s4),
          Icon(Icons.edit_rounded, size: 14, color: t.textMuted),
        ],
      ],
    );

    final body = Row(
      children: [
        if (onAvatarTap == null && onAvatarDoubleTap == null)
          CrowdAvatar(seed: avatarSeed, size: avatar)
        else
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onAvatarTap,
            onDoubleTap: onAvatarDoubleTap,
            child: CrowdAvatar(seed: avatarSeed, size: avatar),
          ),
        const SizedBox(width: CrowdTokens.s12),
        Expanded(
          // Name and count together are exactly as tall as the avatar, so the
          // card's first line is one block and not a name floating beside a
          // taller picture. minHeight, not a fixed box: a large system text
          // scale grows the block instead of clipping it.
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: avatar),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onRename != null)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onRename!();
                    },
                    child: nameLine,
                  )
                else
                  nameLine,
                if (phonesLabel != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          phonesLabel!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: CrowdTokens.tileMeta.copyWith(
                            color: t.textMuted,
                          ),
                        ),
                      ),
                      if (phonesLocked) ...[
                        const SizedBox(width: CrowdTokens.s4),
                        Icon(Icons.lock_rounded, size: 13, color: t.textMuted),
                      ],
                    ],
                  ),
              ],
            ),
          ),
        ),
        // Centred on the avatar's line, at the far right (owner, 2026-10-02):
        // on the top line the signal badge read as a footnote to the name.
        if (trailing != null) ...[
          const SizedBox(width: CrowdTokens.s8),
          trailing!,
        ],
        if (chevron && onTap != null)
          Icon(Icons.chevron_right_rounded, size: 20, color: t.textMuted),
      ],
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        body,
        if (footer != null) ...[
          const SizedBox(height: CrowdTokens.s12),
          footer!,
        ],
      ],
    );

    final padded = Container(
      constraints: BoxConstraints(minHeight: filled ? 0 : (expanded ? 0 : 64)),
      padding: filled
          ? const EdgeInsets.all(CrowdTokens.s12)
          : const EdgeInsets.symmetric(vertical: CrowdTokens.s8),
      decoration: filled
          ? BoxDecoration(
              // Light: the sheets' raised cream under a hairline, not the
              // option-card sand — on the sand canvas that read as a khaki
              // block (owner, 2026-10-02). Dark keeps the navy step it had.
              color: t.isDark ? t.optionCard : t.surface,
              borderRadius: BorderRadius.circular(CrowdTokens.r12),
              border: t.isDark
                  ? null
                  : Border.all(color: t.text.withValues(alpha: 0.08)),
            )
          : null,
      child: content,
    );

    if (onTap == null) return padded;
    return Semantics(
      button: true,
      label: [name, ?phonesLabel].join('. '),
      child: InkWell(onTap: onTap, child: padded),
    );
  }
}

/// Two mutually exclusive choices on one line, the second of which is a
/// restriction: "Visible nearby" or "QR only".
///
/// A segmented control rather than a switch, because neither option is the
/// absence of the other — off is not "not visible", it is "visible only to
/// someone holding the code".
class CrowdSegmented extends StatelessWidget {
  const CrowdSegmented({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Container(
      height: CrowdTokens.minTarget,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: t.optionCard,
        borderRadius: BorderRadius.circular(CrowdTokens.r8),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                selected: i == index,
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (i == index) return;
                    HapticFeedback.selectionClick();
                    onChanged(i);
                  },
                  child: AnimatedContainer(
                    duration: CrowdTokens.fast,
                    curve: CrowdTokens.standard,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      // The selected segment is the page's surface lifted out
                      // of the track, not a coloured fill: this control sets a
                      // default, it is not an action.
                      color: i == index ? t.bg : Colors.transparent,
                      borderRadius: BorderRadius.circular(CrowdTokens.s8 + 1),
                    ),
                    child: Text(
                      labels[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: CrowdTokens.tileMeta.copyWith(
                        color: i == index ? t.text : t.textMuted,
                        fontWeight: i == index
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
