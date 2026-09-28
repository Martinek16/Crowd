import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../../audio/latency_calibration.dart';
import '../../../common/crowd_confirm.dart';
import '../../../common/crowd_tokens.dart';
import '../../../core/analytics.dart';
import '../../../core/app_info.dart';
import '../../../core/device_param_store.dart';
import '../../../core/dsp_params.dart';
import '../../../core/logger.dart';
import '../../../core/permissions_service.dart';
import 'feedback_sheet.dart';
import 'privacy_sheet.dart';

/// The three destinations behind Home's secondary cards.
///
/// There is no index page: Home carries a card per entry, so a page always opens
/// straight on the thing that was tapped. What used to be two separate audio
/// pages — the learner and the speaker-timing measurement — is one page now: the
/// user has no way to know which of the two a symptom belongs to.
enum HomePage { feedback, audio, privacy }

/// Opens [page] as a full screen that comes in from the left.
///
/// From the left rather than the right on purpose: these pages are Home's
/// contents pulled out sideways, not the next step of a flow, and the direction
/// is what says so before any copy is read.
Future<void> openHomePage(BuildContext context, HomePage page) {
  return Navigator.push<void>(
    context,
    PageRouteBuilder<void>(
      transitionDuration: CrowdTokens.medium,
      reverseTransitionDuration: CrowdTokens.medium,
      pageBuilder: (context, animation, secondaryAnimation) => switch (page) {
        HomePage.feedback => const FeedbackPage(),
        HomePage.audio => const AudioPage(),
        HomePage.privacy => const PrivacyPage(),
      },
      transitionsBuilder: (context, animation, secondary, child) =>
          SlideTransition(
            position: Tween(
              begin: const Offset(-1, 0),
              end: Offset.zero,
            ).chain(CurveTween(curve: CrowdTokens.enter)).animate(animation),
            child: child,
          ),
    ),
  );
}

/// The shell all three Home sub-pages are built from: canvas, one header block,
/// then the content flat on that canvas. An optional pair of actions can stay
/// pinned at the foot of a page while its content scrolls above them.
///
/// No cards. Home's colour belongs to its tiles, and a page reached from a tile
/// is text on the bare canvas, so the only inks here are `text`, `textMuted`
/// and, for a destructive action alone, `error`. What separates two blocks is a
/// hairline, never a fill.
///
/// The header scrolls with the content rather than pinning as an app bar: the
/// back arrow sits directly over the title on the same left edge as everything
/// below it, so the top of the page reads as one column. Pinning it would turn
/// that column back into chrome with a heading dropped underneath.
///
/// [bottomAction] is the one thing that does pin — a single primary button held
/// at the bottom edge, above the keyboard, so a page you type on never hides
/// the button that submits it.
class CrowdSubpage extends StatelessWidget {
  const CrowdSubpage({
    super.key,
    required this.title,
    required this.children,
    this.intro,
    this.bottomAction,
    this.bottomActions,
    this.contentGap = CrowdTokens.s16,
    this.bottomActionGap = CrowdTokens.s16,
    this.alignFooterToGestureBar = false,
  });

  final String title;

  /// Air under the pinned action, between it and the safe area. A page whose
  /// button is the last thing before the gesture bar can sit lower than one
  /// with content under it.
  final double bottomActionGap;

  /// Let a document footer use the same optical gap to Android's gesture pill
  /// as Home's cards. Other pages retain the roomier safe-area padding.
  final bool alignFooterToGestureBar;

  /// Air between the header block and the first child. Setup opens on a
  /// section rule rather than on prose, and a rule needs less air over it than
  /// a paragraph does.
  final double contentGap;

  /// One line under the title, in the muted ink.
  final String? intro;

  final List<Widget> children;

  /// A [SubpageButton] pinned to the bottom edge, or null for a page with no
  /// single primary action.
  final Widget? bottomAction;

  /// A row of actions pinned to the bottom, for pages with two equally
  /// important choices.
  final Widget? bottomActions;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final media = MediaQuery.of(context);

    return MediaQuery(
      data: media.copyWith(
        textScaler: media.textScaler.clamp(
          maxScaleFactor: CrowdTokens.maxTextScale,
        ),
      ),
      child: Scaffold(
        backgroundColor: t.bg,
        // Keep the page itself fixed when the keyboard changes layout (for
        // example between the multiline and email keyboards on Report). Only
        // the pinned action follows the inset; the form no longer jumps.
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          bottom: !alignFooterToGestureBar,
          child: Stack(
            children: [
              Positioned.fill(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    CrowdTokens.gutter,
                    CrowdTokens.s8,
                    CrowdTokens.gutter,
                    // The page itself does not resize for the keyboard, so the
                    // inset is scroll room instead: a field near the foot of a
                    // page can be brought above the keyboard rather than being
                    // typed into blind.
                    (bottomAction == null && bottomActions == null
                            ? (alignFooterToGestureBar
                                  ? CrowdTokens.gestureBottomReserve(
                                      media.viewPadding.bottom,
                                    )
                                  : CrowdTokens.s24)
                            : 52 + CrowdTokens.s16 + bottomActionGap) +
                        media.viewInsets.bottom,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Arrow and title on one line: stacked, the two ate
                      // ~90 px of the fold and left a hole where the page's
                      // first real content should be.
                      CrowdPageHeader(title: title),
                      if (intro != null) ...[
                        const SizedBox(height: CrowdTokens.s8),
                        Text(
                          intro!,
                          style: CrowdTokens.body.copyWith(color: t.textMuted),
                        ),
                      ],
                      SizedBox(height: contentGap),
                      ...children,
                    ],
                  ),
                ),
              ),
              if (bottomAction != null)
                Positioned(
                  left: CrowdTokens.s16,
                  right: CrowdTokens.s16,
                  bottom: media.viewInsets.bottom + bottomActionGap,
                  child: bottomAction!,
                ),
              if (bottomActions != null)
                Positioned(
                  left: CrowdTokens.s16,
                  right: CrowdTokens.s16,
                  bottom: media.viewInsets.bottom + CrowdTokens.s16,
                  child: bottomActions!,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The top line of a page: back arrow, title, and an optional trailing action.
///
/// Public so screens that cannot use [CrowdSubpage] — a page whose body is its
/// own scroll view, like the room browser — still share one header instead of
/// reinventing it.
class CrowdPageHeader extends StatelessWidget {
  const CrowdPageHeader({super.key, required this.title, this.trailing});

  final String title;

  /// A single icon action on the right, sized by the caller.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Row(
      children: [
        const _BackButton(),
        Expanded(
          child: Text(
            title,
            style: CrowdTokens.pageTitle.copyWith(color: t.text),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// The back arrow: a 48×48 target with the glyph pushed to the gutter, so the
/// icon — not its padding — lines up with the title and the content below.
class _BackButton extends StatelessWidget {
  const _BackButton();

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Semantics(
      button: true,
      child: InkResponse(
        onTap: () => Navigator.pop(context),
        radius: CrowdTokens.minTarget / 2,
        child: SizedBox(
          width: CrowdTokens.minTarget,
          height: CrowdTokens.minTarget,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Icon(Icons.arrow_back_rounded, size: 24, color: t.text),
          ),
        ),
      ),
    );
  }
}

/// A group heading over the rows or items it covers.
///
/// Uppercase and tracked out, in the body ink rather than the muted one, over a
/// hairline that spans the gutter: without the rule the pages read as one
/// undifferentiated column of text, and a heading a shade lighter than the copy
/// under it cannot hold a group together on its own.
///
/// It is also the largest type in the body of a page — a step above the item
/// titles under it. A section heading smaller than the things it covers reads
/// as a label on the first one rather than as the start of a group.
class SubpageSection extends StatelessWidget {
  const SubpageSection(
    this.title, {
    super.key,
    this.rule = true,
    this.dense = false,
  });

  final String title;

  /// The hairline under the heading. Off on a page whose sections are already
  /// separated by air — a rule there draws a second line over rows that carry
  /// their own.
  final bool rule;

  /// Half the air, over and under. For a page that has to hold everything on
  /// one screen: the heading is one small line and it does not need a band of
  /// its own on both sides of it.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Padding(
      // The item above already carries its own bottom air, so the heading adds
      // only the difference — the whole point of the rule is that a section
      // starts here, not that there is a hole above it.
      padding: EdgeInsets.only(top: dense ? 0 : CrowdTokens.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.toUpperCase(),
            style: CrowdTokens.sectionHeader.copyWith(color: t.text),
          ),
          // Tight to its own rule: the line belongs to the heading, and any
          // more air here reads as a gap rather than as an underline.
          const SizedBox(height: CrowdTokens.s4),
          if (rule) Container(height: 1, color: t.text.withValues(alpha: 0.18)),
          SizedBox(height: dense ? CrowdTokens.s4 : CrowdTokens.s8),
        ],
      ),
    );
  }
}

/// The rows of one section, held together by a warm raised fill.
///
/// The rows are controls, not prose — they are the one thing on these pages
/// that earns a surface. Text never gets one: a paragraph in a box is the card
/// layout these pages exist to replace.
class SubpageGroup extends StatelessWidget {
  const SubpageGroup({super.key, required this.children});

  /// [SubpageRow]s and [SubpageExpandable]s; the hairlines between them are
  /// drawn here, so callers pass the rows alone.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(left: CrowdTokens.s16),
            child: Container(height: 1, color: t.text.withValues(alpha: 0.08)),
          ),
        );
      }
      rows.add(children[i]);
    }
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        // Close to the canvas rather than white: these groups organise the
        // Audio page without becoming cards that compete with its actions.
        color: Color.lerp(t.bg, t.surface, 0.5),
        border: Border.all(color: t.optionCard),
        borderRadius: BorderRadius.circular(CrowdTokens.r12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: rows,
      ),
    );
  }
}

/// The hairline between two items — the only rule on these pages, with no
/// borders or card edges for it to compete with.
class SubpageDivider extends StatelessWidget {
  const SubpageDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Container(height: 1, color: t.text.withValues(alpha: 0.10));
  }
}

/// A settings row: a label on the left, its current value on the right, and the
/// whole row as the tap target when [onTap] is given.
class SubpageRow extends StatelessWidget {
  const SubpageRow({
    super.key,
    required this.label,
    this.value,
    this.onTap,
    this.chevron = false,
  });

  final String label;
  final String? value;
  final VoidCallback? onTap;

  /// Shown when the row leads somewhere rather than just reporting a value.
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final row = Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(horizontal: CrowdTokens.s16),
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: CrowdTokens.body.copyWith(color: t.text)),
          ),
          if (value != null)
            Padding(
              padding: const EdgeInsets.only(left: CrowdTokens.s12),
              child: Text(
                value!,
                textAlign: TextAlign.right,
                // The answer the row exists to give, so it carries the body ink
                // at w600 — muted, it disappeared next to its own label.
                style: CrowdTokens.body.copyWith(
                  color: t.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          if (chevron)
            Padding(
              padding: const EdgeInsets.only(left: CrowdTokens.s8),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: t.textMuted,
              ),
            ),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }
}

/// A row that unfolds into paragraphs — the long explanations, kept out of the
/// way of the three lines a user actually came for.
class SubpageExpandable extends StatefulWidget {
  const SubpageExpandable({
    super.key,
    required this.label,
    this.body = const [],
    this.child,
  });

  final String label;

  /// One paragraph per entry.
  final List<String> body;

  /// Optional advanced controls shown with the explanatory paragraphs.
  final Widget? child;

  @override
  State<SubpageExpandable> createState() => _SubpageExpandableState();
}

class _SubpageExpandableState extends State<SubpageExpandable> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _open = !_open),
            child: SizedBox(
              height: 44,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.label,
                      style: CrowdTokens.tileMeta.copyWith(
                        color: t.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: _open ? 0.25 : 0,
                    duration: CrowdTokens.fast,
                    curve: CrowdTokens.standard,
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: t.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.only(bottom: CrowdTokens.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final paragraph in widget.body)
                  Padding(
                    padding: const EdgeInsets.only(bottom: CrowdTokens.s12),
                    child: Text(
                      paragraph,
                      style: CrowdTokens.tileMeta.copyWith(color: t.textMuted),
                    ),
                  ),
                if (widget.child != null) widget.child!,
              ],
            ),
          ),
      ],
    );
  }
}

/// One subject of a document page: its title, its paragraphs, and the hairline
/// that ends it.
class SubpageItem extends StatelessWidget {
  const SubpageItem({
    super.key,
    this.title,
    this.body = const [],
    this.child,
    this.divider = false,
  });

  final String? title;

  /// One paragraph per entry.
  final List<String> body;

  final Widget? child;

  /// A rule under the item. Off by default: on a page of prose the only line
  /// is the section heading's own, and a rule under every subject turns a
  /// policy into a list of receipts. The air below each item is what separates
  /// them.
  final bool divider;

  /// The item's own heading — one step under [CrowdTokens.tileLabel], which is
  /// a tile's voice and too loud for a paragraph's title.
  static TextStyle titleStyle(Color color) =>
      CrowdTokens.body.copyWith(color: color, fontWeight: FontWeight.w600);

  /// Body copy on a document page: a size below the app's [CrowdTokens.body],
  /// with the extra leading a long paragraph needs.
  static TextStyle bodyStyle(Color color) =>
      CrowdTokens.tileMeta.copyWith(color: color, height: 20 / 13);

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: CrowdTokens.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) Text(title!, style: titleStyle(t.text)),
          for (final paragraph in body)
            Padding(
              padding: const EdgeInsets.only(top: CrowdTokens.s4),
              child: Text(paragraph, style: bodyStyle(t.textMuted)),
            ),
          if (child != null)
            Padding(
              padding: const EdgeInsets.only(top: CrowdTokens.s4),
              child: child,
            ),
          if (divider) ...[
            const SizedBox(height: CrowdTokens.s16),
            const SubpageDivider(),
          ],
        ],
      ),
    );
  }
}

/// A full-width action in the page's own two inks.
///
/// Filled is the page's one primary action and is 52 tall; outlined is a
/// secondary action inside the content and is 48 — the four-pixel difference is
/// the only weight the two carry apart from the fill.
class SubpageButton extends StatelessWidget {
  const SubpageButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.tone,
    this.fillColor,
    this.onFillColor,
    this.filled = true,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;

  /// Overrides the page's ink — used by a destructive action only.
  final Color? tone;

  /// Optional quiet fill for a primary action that should not compete with the
  /// page's dark default action.
  final Color? fillColor;

  /// The ink on [fillColor]. Defaults to the page ink, which is right for a
  /// quiet fill and wrong for a saturated one — a brand fill carries the
  /// canvas colour, like every coloured card on Home.
  final Color? onFillColor;

  final bool filled;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final ink = tone ?? t.text;
    final fill = fillColor ?? ink;
    final foreground = onFillColor ?? (fillColor == null ? t.bg : t.text);
    final disabled = busy || onTap == null;
    final child = busy
        ? SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: filled ? foreground : ink,
            ),
          )
        : Text(
            label,
            // Half-width buttons carry labels like "Reset audio learning", so
            // the label wraps instead of being clipped.
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: CrowdTokens.tileLabel.copyWith(
              color: filled ? foreground : ink,
            ),
          );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(CrowdTokens.r12),
    );
    return SizedBox(
      width: double.infinity,
      height: filled ? 52 : CrowdTokens.minTarget,
      child: filled
          ? FilledButton(
              onPressed: disabled ? null : onTap,
              style: FilledButton.styleFrom(
                backgroundColor: fill,
                // Disabled is the same button at 40 % — a greyed-out fill would
                // introduce a third ink the page does not otherwise have.
                disabledBackgroundColor: fill.withValues(alpha: 0.4),
                disabledForegroundColor: foreground.withValues(alpha: 0.4),
                shape: shape,
              ),
              child: child,
            )
          : OutlinedButton.icon(
              onPressed: disabled ? null : onTap,
              icon: icon == null ? null : Icon(icon, size: 18, color: ink),
              label: child,
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: fill.withValues(alpha: 0.9)),
                shape: shape,
              ),
            ),
    );
  }
}

/// The Report page. [FeedbackForm] is the whole screen, because its Send button
/// is pinned below the scroll view.
class FeedbackPage extends StatelessWidget {
  const FeedbackPage({super.key});

  @override
  Widget build(BuildContext context) {
    return FeedbackForm(
      appVersion: AppInfo.version,
      sessionId: Analytics.currentSessionId.isNotEmpty
          ? Analytics.currentSessionId
          : null,
      onSent: () => Navigator.pop(context),
    );
  }
}

/// The legal text: the one page that is a document rather than a screen.
class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return CrowdSubpage(
      title: l10n.homeTilePrivacy,
      alignFooterToGestureBar: true,
      children: const [PrivacyContent()],
    );
  }
}

/// Everything audio, on one screen: a compact status summary, the one
/// measurement a user can run, and the reset at the end.
class AudioPage extends StatefulWidget {
  const AudioPage({super.key, this.showDevTools = kDebugMode});

  /// The §17.1 sweep button. Defaults to [kDebugMode] so it never renders in a
  /// release or profile build; injectable only so a test can assert that.
  final bool showDevTools;

  @override
  State<AudioPage> createState() => _AudioPageState();
}

/// Everything measured about this phone's audio, as one label/value table.
///
/// It replaced two side-by-side tiles plus a repeated "measured delay" line:
/// the same millisecond figure was on the page twice and the numbers that make
/// it trustworthy (how tight the clicks agreed, how long ago it was taken) were
/// debug-only. One table, one place per fact.
class _AudioFacts extends StatelessWidget {
  const _AudioFacts(this.rows, {super.key});

  /// Label / value pairs, in reading order.
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        color: Color.lerp(t.bg, t.surface, 0.5),
        border: Border.all(color: t.optionCard),
        borderRadius: BorderRadius.circular(CrowdTokens.r12),
      ),
      child: Column(
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: t.optionCard),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: CrowdTokens.s12,
                vertical: CrowdTokens.s12,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.$1,
                      style: CrowdTokens.body.copyWith(color: t.textMuted),
                    ),
                  ),
                  const SizedBox(width: CrowdTokens.s12),
                  Text(
                    row.$2,
                    textAlign: TextAlign.right,
                    style: CrowdTokens.body.copyWith(
                      color: t.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AudioPageState extends State<AudioPage> {
  // Audio-learning status, read once when the page opens. Both fall back to
  // their empty state after a reset.
  int _learnedSessions = 0;
  bool _hasLearned = false;

  bool _resetting = false;

  /// Last session's consistency score (0-100 from DspLearner), -1 when no
  /// session has been scored yet. It is the only stored number that says
  /// whether the tuning is actually working, which is what the page is for.
  double _lockScore = -1;

  /// Which audio settings the learning has moved on this phone, key -> value.
  /// The map, not a count: "Advanced" names what changed, the count is its
  /// length.
  Map<String, double> _learnedTweaks = const {};

  /// The stored measurement (correction, agreement, when), null when there is
  /// none. One object, so "never measured" is one state and not three.
  LatencyCalSummary? _calSaved;
  LatencyCalibrationStats? _calStats;
  bool _calRunning = false;

  /// Native refusal code of the last run ('room_loud', 'route_...'), null when
  /// the last run did not refuse. It is a CODE, never a sentence: the sentence
  /// is chosen by [_failureText] so every cause gets its own fix.
  String? _calError;

  /// Raw detail behind the refusal, shown in debug builds only.
  String? _calErrorDetail;

  /// The last §17.1 sweep report, shown under "Advanced". It used to be stuffed
  /// into [_calError], where the new per-cause mapping turned a whole report
  /// into the generic "measurement failed" sentence.
  String? _sweepReport;

  /// Progress line of the §17.1 sweep (debug builds only), null when idle.
  String? _sweepStatus;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final stats = await DeviceParamStore.loadStats();
    final saved = await LatencyCalibrationStore.loadSummary();
    if (!mounted) return;
    setState(() {
      _calSaved = saved;
      final learned = DspParams.learnedOverrides();
      _hasLearned = learned.isNotEmpty;
      _learnedTweaks = learned;
      _learnedSessions = (stats['session_count'] as int?) ?? 0;
      final score = stats['learn_score'];
      _lockScore = score is num && score.isFinite ? score.toDouble() : -1;
    });
  }

  /// Step two of the reset: the warning in a sheet, so the destructive action
  /// never sits under the first tap.
  Future<void> _confirmReset() async {
    final l10n = AppLocalizations.of(context);
    final ok = await CrowdConfirm.show(
      context,
      title: l10n.privacyResetTitle,
      body: l10n.audioLearningResetWarn,
      confirmLabel: l10n.audioLearningResetConfirm,
      cancelLabel: l10n.audioLearningCancel,
      destructive: true,
    );
    if (ok) await _doReset();
  }

  Future<void> _doReset() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _resetting = true);
    await DeviceParamStore.reset();
    if (!mounted) return;
    setState(() {
      _resetting = false;
      _hasLearned = false;
      _learnedTweaks = const {};
      _learnedSessions = 0;
      _lockScore = -1;
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.privacyResetDone)));
  }

  /// Loopback self-calibration: plays test tones and measures how late this
  /// phone hears its own speaker. The measured offset is the only correction the
  /// goff closed loop cannot find on its own (grid and onsets shift together),
  /// so it is worth exposing to everyone, not just testers.
  Future<void> _runCalibration() async {
    final micOk = await PermissionsService.ensureMic(
      context: mounted ? context : null,
    );
    if (!micOk || !mounted) return;
    setState(() {
      _calRunning = true;
      _calStats = null;
      _calError = null;
      _calErrorDetail = null;
    });
    try {
      final s = await LatencyCalibrator.run();
      if (!mounted) return;
      if (s.ok || s.spreadOnlyFailure) {
        await LatencyCalibrationStore.save(s);
        final saved = await LatencyCalibrationStore.loadSummary();
        if (!mounted) return;
        setState(() {
          _calStats = s;
          _calSaved = saved;
          _calError = null;
        });
      } else {
        setState(() => _calStats = s);
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _calError = e.message ?? e.code;
        _calErrorDetail = e.details as String?;
      });
    } catch (e) {
      // `calibrateLatency` exists only in the Android plugin, so on iOS the
      // channel answers FlutterMethodNotImplemented and Dart throws
      // MissingPluginException — which is NOT a PlatformException. Leaving the
      // catch typed-only made the spinner stop with nothing shown at all.
      if (!mounted) return;
      setState(() {
        _calError = 'unsupported';
        _calErrorDetail = e.toString();
      });
    } finally {
      if (mounted) setState(() => _calRunning = false);
    }
  }

  /// A multi-minute internal audio diagnostic for developers. It is not part
  /// of the user flow and only appears in debug builds.
  Future<void> _runSweep() async {
    final micOk = await PermissionsService.ensureMic(
      context: mounted ? context : null,
    );
    if (!micOk || !mounted) return;
    setState(() {
      _calRunning = true;
      _calStats = null;
      _calError = null;
      _calErrorDetail = null;
      _sweepReport = null;
      _sweepStatus = 'starting';
    });
    try {
      final report = await LatencySweep.run(
        onProgress: (s) {
          if (mounted) setState(() => _sweepStatus = s);
        },
      );
      AppLogger.i('LatencySweep', '\n$report');
      if (!mounted) return;
      setState(() => _sweepReport = report);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sweepReport = 'sweep failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _calRunning = false;
          _sweepStatus = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);
    return CrowdSubpage(
      title: l10n.homeTileAudio,
      intro: l10n.audioIntro,
      // One action at the bottom. Measuring is the only thing anyone comes here
      // to do; resetting the learning is rare, destructive and now lives under
      // "Advanced" beside the sentence that explains it.
      // Both actions sit at the bottom, where a button is looked for: the rare
      // destructive one on the left, the one this page exists for on the right.
      // Neither spans the page, so neither reads as "continue".
      bottomActions: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ?_statusLine(l10n),
          Row(
            children: [
              Expanded(
                child: SubpageButton(
                  // No icon: a destructive action needs no decoration, and the
                  // label alone fits the half-width button in every locale.
                  label: l10n.audioLearningResetCta,
                  filled: false,
                  tone: t.error,
                  busy: _resetting,
                  onTap: _resetting ? null : _confirmReset,
                ),
              ),
              const SizedBox(width: CrowdTokens.s8),
              Expanded(
                child: SubpageButton(
                  label: l10n.latencyCalCta,
                  icon: Icons.graphic_eq_rounded,
                  busy: _calRunning,
                  onTap: _runCalibration,
                  fillColor: t.optionCard,
                ),
              ),
            ],
          ),
        ],
      ),
      children: [
        _AudioFacts(_facts(l10n), key: const Key('audio-summary')),
        const SizedBox(height: CrowdTokens.s12),
        SubpageExpandable(
          label: l10n.audioAdvanced,
          // One paragraph only: the tuned-settings list now lives in this
          // section and the page must not start scrolling.
          body: [l10n.audioWhatMeasure],
          child: Column(children: _advancedBody(l10n)),
        ),
      ],
    );
  }

  /// The table's rows: one per subject, not one per number. The correction and
  /// its accuracy belong to the same measurement, and the learning's shows and
  /// tweaks to the same profile, so each pair shares a line — five rows of one
  /// figure each said no more and read like a spec sheet.
  List<(String, String)> _facts(AppLocalizations l10n) {
    final saved = _calSaved;
    return [
      (
        l10n.latencyCalTitle,
        saved == null
            ? l10n.audioTimingNone
            : saved.spreadMs < 0
            ? l10n.audioTimingMs(saved.offsetMs.round())
            : '${l10n.audioTimingMs(saved.offsetMs.round())}'
                  '  ${l10n.audioFactAccuracyMs(saved.spreadMs.round())}',
      ),
      (
        l10n.audioLearningTitle,
        _hasLearned
            ? l10n.audioStatusLearned(_learnedSessions)
            : l10n.audioStatusNone,
      ),
      // Only once a session has been scored: an invented "0" would read as a
      // verdict on this phone rather than as "nothing measured yet".
      if (_lockScore >= 0)
        (
          l10n.audioFactLock,
          '${_lockScore >= 75
                  ? l10n.audioLockGood
                  : _lockScore >= 50
                  ? l10n.audioLockFair
                  : l10n.audioLockWeak}'
              '  ${_lockScore.round()}/100',
        ),
    ];
  }

  /// One sentence per refusal cause, each naming the single thing to change.
  /// The generic "measurement failed" line is the last resort, not the default:
  /// the native side refuses for a named reason before it plays anything.
  String _failureText(AppLocalizations l10n, String code) {
    switch (latencyCalFailureOf(code)) {
      case LatencyCalFailure.headset:
        return l10n.latencyCalFailHeadset;
      case LatencyCalFailure.musicPlaying:
        return l10n.latencyCalFailMusic;
      case LatencyCalFailure.volumeLocked:
        return l10n.latencyCalFailVolume;
      case LatencyCalFailure.roomLoud:
        return l10n.latencyCalFailNoise;
      case LatencyCalFailure.noSignal:
        return l10n.latencyCalFailNoSignal;
      case LatencyCalFailure.micBusy:
        return l10n.latencyCalFailMic;
      case LatencyCalFailure.showRunning:
        return l10n.latencyCalFailShow;
      case LatencyCalFailure.unknown:
        return l10n.latencyCalFailed;
    }
  }

  /// The outcome of the last run, as ONE line: a spinner while it runs, then
  /// either the failure's own sentence or "measurement successful".
  ///
  /// It lives above the buttons, not in the scrolling content: appearing there
  /// pushed the table and "Advanced" down the moment a run finished, so the
  /// thing the user was looking at moved just as the result arrived. Null when
  /// nothing has been measured in this session.
  Widget? _statusLine(AppLocalizations l10n) {
    final t = CrowdTokens.of(context);
    final s = _calStats;
    final IconData? icon;
    final String text;
    final Color colour;
    if (_calRunning) {
      icon = null;
      text = widget.showDevTools && _sweepStatus != null
          ? 'Audio check: $_sweepStatus'
          : l10n.latencyCalRunning;
      colour = t.textMuted;
    } else if (_calError != null) {
      icon = Icons.error_outline_rounded;
      // In a debug build the raw code and the measured room level ride along:
      // the sentence says what to change, the suffix says why it was chosen.
      text = widget.showDevTools
          ? [
              _failureText(l10n, _calError!),
              _calError,
              _calErrorDetail,
            ].whereType<String>().join(' · ')
          : _failureText(l10n, _calError!);
      colour = t.error;
    } else if (s != null && !s.ok && !s.spreadOnlyFailure) {
      // A run that played its clicks but produced nothing usable: the clicks
      // were not heard, so it gets the same sentence as a silent speaker.
      icon = Icons.error_outline_rounded;
      text = l10n.latencyCalFailNoSignal;
      colour = t.error;
    } else if (s != null) {
      icon = s.spreadOnlyFailure
          ? Icons.info_outline_rounded
          : Icons.check_circle_outline_rounded;
      text = s.spreadOnlyFailure ? l10n.latencyCalNoisy : l10n.latencyCalOk;
      colour = s.spreadOnlyFailure ? t.textMuted : t.accentJoin;
    } else {
      return null;
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: CrowdTokens.s8),
      child: Row(
        children: [
          if (icon == null)
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: colour),
            )
          else
            Icon(icon, size: 18, color: colour),
          const SizedBox(width: CrowdTokens.s8),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              style: CrowdTokens.footnote.copyWith(color: colour),
            ),
          ),
        ],
      ),
    );
  }

  /// What the last run says that the table above does not, as aligned
  /// label / value pairs: how many tones came back, how loud the room was, and
  /// the phone's own claim next to the measured value. The correction itself is
  /// row one of the table, so it is not repeated.
  ///
  /// Reads the live run when there is one, the stored run otherwise, so the
  /// block survives a restart instead of emptying itself.
  List<Widget> _detailBody(AppLocalizations l10n) {
    final t = CrowdTokens.of(context);
    final s = _calStats;
    final saved = _calSaved;
    final kept = s?.kept ?? saved?.kept ?? 0;
    final played = s?.played ?? saved?.played ?? 0;
    final noise = s?.noiseDbfs ?? saved?.noiseDbfs ?? 0;
    final hal = s?.halLatencyMs ?? saved?.halMs ?? -1;
    final median = s?.medianMs ?? saved?.medianMs ?? -1;
    final rows = <(String, String)>[
      if (played > 0) (l10n.audioDetailTones, '$kept / $played'),
      if (noise != 0)
        (
          l10n.audioDetailRoom,
          '${noise.toStringAsFixed(0)} dB · '
              '${noise > -24 ? l10n.audioDetailLoud : l10n.audioDetailQuiet}',
        ),
      if (hal >= 0) (l10n.audioDetailReported, l10n.audioTimingMs(hal.round())),
      if (median >= 0)
        (l10n.audioDetailMeasured, l10n.audioTimingMs(median.round())),
    ];
    if (rows.isEmpty) return const [];
    final label = CrowdTokens.footnote.copyWith(color: t.textMuted);
    final value = CrowdTokens.footnote.copyWith(
      color: t.text,
      fontWeight: FontWeight.w600,
    );
    return [
      Text(
        // All caps with tracking: a heading inside an already expanded section
        // must not read as another sentence.
        l10n.audioFactsDetail.toUpperCase(),
        style: label.copyWith(letterSpacing: 0.8, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: CrowdTokens.s4),
      for (final (k, v) in rows)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(
            children: [
              Expanded(child: Text(k, style: label)),
              const SizedBox(width: CrowdTokens.s8),
              Text(v, style: value),
            ],
          ),
        ),
      if (widget.showDevTools && s != null)
        Padding(
          padding: const EdgeInsets.only(top: CrowdTokens.s4),
          child: Text(s.debug, style: label),
        ),
      const SizedBox(height: CrowdTokens.s12),
    ];
  }

  /// What "Advanced" holds: the numbers behind the last measurement, then the
  /// one-off diagnostic and whatever it last reported. No actions of its own —
  /// both buttons live at the bottom of the page, where a button is looked for.
  List<Widget> _advancedBody(AppLocalizations l10n) {
    return [..._detailBody(l10n), ..._tweakBody(l10n), ..._sweepBody(l10n)];
  }

  /// Which settings the learning moved, with the value it settled on. The count
  /// used to ride along on the summary row, where it said a number and nothing
  /// about what changed; here it is the heading over the list itself. Param
  /// keys stay unlocalised — they are the names in the config, not prose.
  List<Widget> _tweakBody(AppLocalizations l10n) {
    if (_learnedTweaks.isEmpty) return const [];
    final t = CrowdTokens.of(context);
    final label = CrowdTokens.footnote.copyWith(color: t.textMuted);
    final value = CrowdTokens.footnote.copyWith(
      color: t.text,
      fontWeight: FontWeight.w600,
    );
    final keys = _learnedTweaks.keys.toList()..sort();
    return [
      Text(
        l10n.audioFactTweaksN(_learnedTweaks.length).toUpperCase(),
        style: label.copyWith(letterSpacing: 0.8, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: CrowdTokens.s4),
      for (final k in keys)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(
            children: [
              Expanded(child: Text(k, style: label)),
              const SizedBox(width: CrowdTokens.s8),
              Text(_fmt(_learnedTweaks[k]!), style: value),
            ],
          ),
        ),
      const SizedBox(height: CrowdTokens.s12),
    ];
  }

  /// Short enough to fit the row: no trailing zeros, at most three decimals.
  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(3);

  /// The §17.1 sweep. Debug builds only, hence the unlocalised label, and it
  /// stays behind "Advanced": it takes minutes and answers a question no user
  /// has.
  List<Widget> _sweepBody(AppLocalizations l10n) {
    final t = CrowdTokens.of(context);
    return [
      if (widget.showDevTools)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SubpageButton(
              // Unlocalised: this whole block only exists in debug builds. The
              // label says what it does, not which section of the spec it came
              // from — "§17.1 sweep" meant nothing to anyone holding the phone.
              label: 'Run full audio check',
              icon: Icons.science_outlined,
              filled: false,
              onTap: _calRunning ? null : _runSweep,
            ),
            const SizedBox(height: CrowdTokens.s4),
            Text(
              'Tests the whole audio path · about 6 minutes',
              textAlign: TextAlign.center,
              style: CrowdTokens.footnote.copyWith(color: t.textMuted),
            ),
            if (_sweepReport != null)
              Padding(
                padding: const EdgeInsets.only(top: CrowdTokens.s8),
                child: SelectableText(
                  _sweepReport!,
                  style: CrowdTokens.footnote.copyWith(color: t.text),
                ),
              ),
          ],
        ),
    ];
  }
}
