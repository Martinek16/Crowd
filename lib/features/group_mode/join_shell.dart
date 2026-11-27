import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../common/crowd_tokens.dart';

/// The shell every screen in the join flow is built from: a short dark slab
/// over a pale sheet.
///
/// It is Home's own division, inverted. Home gives the dark half most of the
/// first screen because the hero is all it has to show; these pages exist to
/// show rooms and event details, so the slab keeps only what a second-level
/// page owes the user — where they are, one line of state, and the way back —
/// and the sheet takes the rest.
///
/// Nothing here scrolls the slab away. Home's collapse is what makes its tiles
/// reachable; a page with a list already scrolls inside the sheet, and a second
/// scroll gesture on top of that is the thing this redesign removed.
class JoinScaffold extends StatelessWidget {
  const JoinScaffold({
    super.key,
    required this.title,
    required this.child,
    this.meta,
    this.action,
    this.trailing,
    this.scrollable = false,
  });

  /// The slab's own title — what the user is looking at, in two or three words.
  final String title;

  /// One line under it, or null. One line is the budget: a second line of state
  /// on a page whose job is a list means the list starts lower down.
  final String? meta;

  /// The sheet's contents.
  final Widget child;

  /// A single primary action pinned to the bottom of the sheet.
  final Widget? action;

  /// An icon action on the slab's top row, opposite the back arrow.
  final Widget? trailing;

  /// Wraps [child] in a scroll view with the page's own padding. Pages that
  /// bring their own scrollable (a room list) leave this off.
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final media = MediaQuery.of(context);
    final bottomInset = media.viewPadding.bottom;

    return MediaQuery(
      data: media.copyWith(
        textScaler: media.textScaler.clamp(
          maxScaleFactor: CrowdTokens.maxTextScale,
        ),
      ),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
        ),
        child: Scaffold(
          backgroundColor: t.heroBg,
          // Only the pinned action follows the keyboard; the slab above must
          // not re-lay-out when a field takes focus.
          resizeToAvoidBottomInset: false,
          body: Column(
            children: [
              _Slab(title: title, meta: meta, trailing: trailing),
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: t.bg,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(CrowdTokens.r16),
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(CrowdTokens.r16),
                    ),
                    child: SafeArea(
                      top: false,
                      bottom: false,
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: CrowdTokens.maxPageWidth,
                          ),
                          child: Column(
                            children: [
                              Expanded(
                                child: scrollable
                                    ? SingleChildScrollView(
                                        padding: const EdgeInsets.fromLTRB(
                                          CrowdTokens.gutter,
                                          CrowdTokens.s24,
                                          CrowdTokens.gutter,
                                          CrowdTokens.s24,
                                        ),
                                        child: child,
                                      )
                                    : child,
                              ),
                              if (action != null)
                                Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    CrowdTokens.gutter,
                                    0,
                                    CrowdTokens.gutter,
                                    media.viewInsets.bottom +
                                        bottomInset +
                                        CrowdTokens.gutter,
                                  ),
                                  child: action!,
                                ),
                            ],
                          ),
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
    );
  }
}

class _Slab extends StatelessWidget {
  const _Slab({required this.title, this.meta, this.trailing});

  final String title;
  final String? meta;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: CrowdTokens.maxPageWidth),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              CrowdTokens.gutter,
              0,
              CrowdTokens.gutter,
              CrowdTokens.s24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    HeroIconButton(
                      icon: Icons.arrow_back_rounded,
                      semanticLabel: MaterialLocalizations.of(
                        context,
                      ).backButtonTooltip,
                      onTap: () => Navigator.pop(context),
                      alignLeft: true,
                    ),
                    const Spacer(),
                    ?trailing,
                  ],
                ),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: CrowdTokens.tileTitle.copyWith(color: t.onHero),
                ),
                if (meta != null)
                  Text(
                    meta!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: CrowdTokens.tileMeta.copyWith(
                      color: t.onHero.withValues(alpha: 0.7),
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

/// A 48×48 glyph on the slab, in the only ink allowed over it.
class HeroIconButton extends StatelessWidget {
  const HeroIconButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
    this.alignLeft = false,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback onTap;

  /// Pushes the glyph to the gutter so it lines up with the title under it.
  final bool alignLeft;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Semantics(
      button: true,
      label: semanticLabel,
      child: InkResponse(
        onTap: onTap,
        radius: CrowdTokens.minTarget / 2,
        child: SizedBox(
          width: CrowdTokens.minTarget,
          height: CrowdTokens.minTarget,
          child: Align(
            alignment: alignLeft ? Alignment.centerLeft : Alignment.center,
            child: Icon(icon, size: 24, color: t.onHero),
          ),
        ),
      ),
    );
  }
}

/// The flow's one button: Home's join accent, never the black ink the Home
/// sub-pages use. A guest sees this button on the screen where they commit, so
/// it carries the same colour as the tile they tapped to get here.
class JoinButton extends StatelessWidget {
  const JoinButton({
    super.key,
    required this.label,
    required this.onTap,
    this.busy = false,
    this.quiet = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool busy;

  /// A second, subordinate action (cancel): the canvas card fill and the page
  /// ink instead of the accent.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final fill = quiet ? t.optionCard : t.accentJoin;
    final ink = quiet ? t.text : t.onAccentJoin;
    final disabled = busy || onTap == null;
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton(
        onPressed: disabled ? null : onTap,
        style: FilledButton.styleFrom(
          backgroundColor: fill,
          // Disabled is the same button at 40 %: a grey fill would introduce an
          // ink the flow does not otherwise have.
          disabledBackgroundColor: fill.withValues(alpha: 0.4),
          disabledForegroundColor: ink.withValues(alpha: 0.4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(CrowdTokens.r12),
          ),
        ),
        child: busy
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: ink),
              )
            : Text(label, style: CrowdTokens.tileLabel.copyWith(color: ink)),
      ),
    );
  }
}
