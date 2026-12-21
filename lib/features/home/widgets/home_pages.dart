import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show LicenseRegistry, kDebugMode;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../../app/di.dart';
import '../../../audio/latency_calibration.dart';
import '../../../common/app_router.dart';
import '../../../common/crowd_button.dart';
import '../../../common/crowd_confirm.dart';
import '../../../common/crowd_tokens.dart';
import '../../../common/platform_system_ui.dart';
import '../../../core/analytics.dart';
import '../../../core/app_info.dart';
import '../../../core/beta_telemetry_service.dart';
import '../../../core/crash_reporter.dart';
import '../../../core/device_param_store.dart';
import '../../../core/dsp_params.dart';
import '../../../core/local_notifications_service.dart';
import '../../../core/logger.dart';
import '../../../core/permissions_service.dart';
import '../../../core/supabase_service.dart';
import '../../startup/startup_screen.dart' show CrowdMarkPainter;
import 'feedback_sheet.dart';
import 'home_tiles.dart';

/// The destinations behind Home's secondary cards and the Settings rows.
///
/// There is no index page: Home carries a card per entry, so a page always opens
/// straight on the thing that was tapped. What used to be two separate audio
/// pages — the learner and the speaker-timing measurement — is one page now: the
/// user has no way to know which of the two a symptom belongs to.
enum HomePage { feedback, audio, settings, about, licences }

/// Opens [page] on the app's one route, growing out of the card in [from].
Future<void> openHomePage(
  BuildContext context,
  HomePage page, {
  BuildContext? from,
}) {
  return Navigator.push<void>(
    context,
    appRoute(switch (page) {
      HomePage.feedback => const FeedbackPage(),
      HomePage.audio => const AudioPage(),
      HomePage.settings => const SettingsPage(),
      HomePage.about => const AboutPage(),
      HomePage.licences => const LicencesPage(),
    }, from: from),
  );
}

/// Opens one of our own web pages in an in-app browser tab (Custom Tabs on
/// Android, Safari view on iOS): it slides up over the app and Back lands
/// straight here, where a switch to the browser app left the user in another
/// app. Falls back to that browser app when no in-app browser exists.
Future<void> openWebPage(Uri uri) async {
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
  } catch (_) {}
  if (!opened) await launchUrl(uri, mode: LaunchMode.externalApplication);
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
    this.maxWidth,
    this.contentGap = CrowdTokens.s16,
    this.bottomActionGap = CrowdTokens.s16,
    this.alignFooterToGestureBar = false,
  });

  final String title;

  /// Optional column width override (defaults to [CrowdTokens.maxPageWidth]).
  final double? maxWidth;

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
    final footer = bottomAction ?? bottomActions;

    return Scaffold(
      backgroundColor: t.bg,
      // Keep the scroll pane stable when keyboards open; only the pinned
      // bottom bar tracks `viewInsets.bottom`.
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        bottom: !alignFooterToGestureBar,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: maxWidth ?? CrowdTokens.maxPageWidth,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      CrowdTokens.gutter,
                      CrowdTokens.s8,
                      CrowdTokens.gutter,
                      footer == null
                          ? (alignFooterToGestureBar
                                ? CrowdTokens.gestureBottomReserve(
                                    media.viewPadding.bottom,
                                  )
                                : CrowdTokens.s24) +
                              media.viewInsets.bottom
                          : CrowdTokens.s16,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CrowdPageHeader(title: title),
                        if (intro != null) ...[
                          const SizedBox(height: CrowdTokens.s4),
                          Text(
                            intro!,
                            style: CrowdTokens.body.copyWith(
                              color: t.textMuted,
                              fontSize: 13.5,
                              height: 19 / 13.5,
                            ),
                          ),
                        ],
                        SizedBox(height: contentGap),
                        ...children,
                      ],
                    ),
                  ),
                ),
                if (footer != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      CrowdTokens.s16,
                      CrowdTokens.s8,
                      CrowdTokens.s16,
                      media.viewInsets.bottom + bottomActionGap,
                    ),
                    child: footer,
                  ),
              ],
            ),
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
          child: WordSafeText(
            title,
            style: CrowdTokens.pageTitle.copyWith(color: t.text),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Text that wraps between words but never inside one: when its longest word
/// is wider than the line it shrinks the font just enough for that word.
class WordSafeText extends StatelessWidget {
  const WordSafeText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        // Measured as Text will draw it: merged onto the inherited style,
        // which can carry letter spacing the given style leaves unset.
        final f = fitLongestWord(
          text,
          DefaultTextStyle.of(context).style.merge(style),
          MediaQuery.textScalerOf(context),
          c.maxWidth,
        );
        return Text(
          text,
          style: f == 1.0
              ? style
              : style.copyWith(fontSize: (style.fontSize ?? 14) * f),
        );
      },
    );
  }
}

/// The width of the widest of [texts], each laid out on one line in [style].
double widestLine(Iterable<String> texts, TextStyle style, TextScaler scaler) {
  var widest = 0.0;
  for (final text in texts) {
    if (text.isEmpty) continue;
    final p = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    if (p.width > widest) widest = p.width;
    p.dispose();
  }
  return widest;
}

/// The width of the widest single word of [text] laid out in [style].
double longestWordWidth(String text, TextStyle style, TextScaler scaler) =>
    widestLine(text.split(RegExp(r'\s+')), style, scaler);

/// The factor (<= 1) a font size has to shrink by so every one of [texts]
/// fits on one line of [maxWidth].
///
/// Searched by measuring rather than solved once: Android 14+ scales small
/// text up more than large text, so a font made 20 % smaller comes out less
/// than 20 % narrower. Only runs when the text does not fit as it is.
double fitWidest(
  Iterable<String> texts,
  TextStyle style,
  TextScaler scaler,
  double maxWidth,
) {
  if (!maxWidth.isFinite || maxWidth <= 0) return 1.0;
  final size = style.fontSize ?? 14;
  bool fits(double f) =>
      widestLine(texts, style.copyWith(fontSize: size * f), scaler) <=
      maxWidth - 1; // 1 px slack: a line exactly as wide as the box can wrap
  if (fits(1.0)) return 1.0;
  // Bisection: the largest factor that fits, to within 1 %.
  var lo = 0.25, hi = 1.0;
  for (var i = 0; i < 7; i++) {
    final mid = (lo + hi) / 2;
    if (fits(mid)) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return lo;
}

/// The factor (<= 1) a font size has to shrink by so the longest single word
/// of [text] fits in [maxWidth]. A title may wrap between words, but a word
/// that is wider than the line on its own ("Pertunjukanmu" at large text on a
/// 320 dp phone) would otherwise be broken mid-word.
double fitLongestWord(
  String text,
  TextStyle style,
  TextScaler scaler,
  double maxWidth,
) => fitWidest(text.split(RegExp(r'\s+')), style, scaler, maxWidth);

/// The back arrow: a 48×48 target with the glyph pushed to the gutter, so the
/// icon — not its padding — lines up with the title and the content below.
class _BackButton extends StatelessWidget {
  const _BackButton();

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final backLabel = MaterialLocalizations.of(context).backButtonTooltip;
    return Semantics(
      button: true,
      label: backLabel,
      child: Tooltip(
        message: backLabel,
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
            style: CrowdTokens.sectionHeader.copyWith(
              color: t.textMuted,
              letterSpacing: 1.0,
            ),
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

  /// Group rows; hairlines between items are drawn here so callers pass the
  /// rows alone.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: CrowdTokens.s16),
            child: Container(height: 1, color: t.text.withValues(alpha: 0.07)),
          ),
        );
      }
      rows.add(children[i]);
    }
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: t.cardFill,
        borderRadius: BorderRadius.circular(CrowdTokens.r12),
        border: Border.all(color: t.hairline),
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
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: CrowdTokens.minTarget),
              child: Align(
                alignment: Alignment.centerLeft,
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
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.only(bottom: CrowdTokens.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final paragraph in widget.body)
                  Padding(
                    padding: const EdgeInsets.only(bottom: CrowdTokens.s4),
                    child: Text(
                      paragraph,
                      style: CrowdTokens.tileMeta.copyWith(
                        color: t.textMuted,
                        fontSize: 12.5,
                        height: 17 / 12.5,
                      ),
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

/// Shared button wrapper delegating to [CrowdButton] (preserving caller API).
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
  final Color? tone;
  final Color? fillColor;
  final Color? onFillColor;
  final bool filled;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final variant = (!filled && tone != null)
        ? CrowdButtonVariant.destructive
        : CrowdButtonVariant.quiet;
    return CrowdButton(
      label: label,
      onTap: onTap,
      variant: variant,
      icon: icon,
      tone: tone,
      fillColor: fillColor,
      onFillColor: onFillColor,
      filled: filled,
      busy: busy,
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

/// Settings: groups of rows — the show, the app's own switches, then About —
/// and straight under them one card for the beta, in plain words: what it is,
/// what we get, what we never get, the opt-in and the way to ask for the data
/// to be deleted.
///
/// The app is dark-only (Warm Espresso / Charcoal Dark Matte-Glass).
/// notifications row: the app sends none, and a switch that does nothing is
/// worse than no switch.
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  /// Each language's own name for itself, so the row reads right whichever
  /// language the app is in. Not translated on purpose.
  static const _languageNames = {
    'de': 'Deutsch',
    'en': 'English',
    'es': 'Español',
    'fr': 'Français',
    'hr': 'Hrvatski',
    'id': 'Bahasa Indonesia',
    'it': 'Italiano',
    'pt': 'Português',
    'sl': 'Slovenščina',
  };

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage>
    with WidgetsBindingObserver {
  bool _pendingDndPermissionCheck = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _pendingDndPermissionCheck) {
      _pendingDndPermissionCheck = false;
      unawaited(_syncAndroidDndAfterSettings());
    }
  }

  Future<void> _syncAndroidDndAfterSettings() async {
    final granted = await ref.read(deviceStateChannelProvider).hasDndPermission();
    if (!mounted) return;
    _setPref(androidHideNotificationsKey, granted);
    ref.read(androidHideNotificationsProvider.notifier).state = granted;
  }

  Future<void> _toggleAndroidHideNotifications(bool enable) async {
    if (!enable) {
      _setPref(androidHideNotificationsKey, false);
      ref.read(androidHideNotificationsProvider.notifier).state = false;
      return;
    }
    final channel = ref.read(deviceStateChannelProvider);
    final granted = await channel.hasDndPermission();
    if (!mounted) return;
    if (granted) {
      _setPref(androidHideNotificationsKey, true);
      ref.read(androidHideNotificationsProvider.notifier).state = true;
      return;
    }
    _pendingDndPermissionCheck = true;
    await channel.requestDndAccess();
  }

  void _setPref(String key, bool value) {
    unawaited(ref.read(sharedPreferencesProvider).setBool(key, value));
    setState(() {});
  }

  Future<void> _setOptIn(bool enabled) async {
    final l10n = AppLocalizations.of(context);
    if (!enabled) {
      final confirmed = await CrowdConfirm.show(
        context,
        title: l10n.betaConfirmDisableTitle,
        body: l10n.betaConfirmDisableBody,
        confirmLabel: l10n.betaConfirmDisableCta,
        cancelLabel: l10n.actionCancel,
        destructive: true,
      );
      if (!confirmed || !mounted) return;
    }

    await ref
        .read(sharedPreferencesProvider)
        .setBool('analytics_opt_in', enabled);
    if (!mounted) return;
    ref.read(analyticsOptInProvider.notifier).state = enabled;
    Analytics.setOptIn(enabled);
    BetaTelemetryService.setOptIn(enabled);
    SupabaseService.setTelemetryOptIn(enabled);
    unawaited(CrashReporter.setOptIn(enabled));
    if (enabled) {
      unawaited(SupabaseService.upsertBetaTester(appVersion: AppInfo.version));
    }
  }

  late final _deleteTap = TapGestureRecognizer()..onTap = _requestDeletion;
  bool _deletingData = false;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _deleteTap.dispose();
    super.dispose();
  }

  /// A sheet with every language the app ships, each in its own name. Until
  /// one is picked the app follows the phone, and the phone's language is the
  /// one ticked (owner, 2026-09-30: no separate "phone language" entry). The
  /// pick applies at once, app-wide, and is kept across launches.
  Future<void> _pickLanguage() async {
    final t = CrowdTokens.of(context);
    final current = Localizations.localeOf(context).languageCode;
    // Null is a dismissed sheet.
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: t.surface,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: CrowdTokens.maxSheetWidth),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(CrowdTokens.r16),
        ),
      ),
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: CrowdTokens.s12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final MapEntry(key: code, value: name)
                  in SettingsPage._languageNames.entries)
                InkWell(
                  onTap: () => Navigator.pop(context, code),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.symmetric(
                      horizontal: CrowdTokens.gutter,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            style: CrowdTokens.body.copyWith(color: t.text),
                          ),
                        ),
                        if (current == code)
                          Icon(Icons.check_rounded, size: 24, color: t.text),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    await ref.read(sharedPreferencesProvider).setString(appLocaleKey, picked);
    if (!mounted) return;
    ref.read(appLocaleProvider.notifier).state = Locale(picked);
  }

  /// Permanently erase server-side anonymous device records and local
  /// telemetry identifiers (GDPR Art. 17). Never fakes success when offline or
  /// if the server RPC fails.
  Future<void> _requestDeletion() async {
    if (_deletingData) return;
    final l10n = AppLocalizations.of(context);
    final go = await CrowdConfirm.show(
      context,
      title: l10n.settingsDeleteData,
      body: l10n.settingsDeleteBody,
      confirmLabel: l10n.settingsDeleteConfirmCta,
      cancelLabel: l10n.actionCancel,
      destructive: true,
    );
    if (!go || !mounted) return;

    _deletingData = true;
    final bool deleted;
    try {
      deleted = await SupabaseService.deleteAllDeviceData();
    } finally {
      _deletingData = false;
    }
    if (!mounted) return;
    if (deleted) {
      ref.read(analyticsOptInProvider.notifier).state = false;
      BetaTelemetryService.setOptIn(false);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          deleted ? l10n.settingsDeleteSuccess : l10n.settingsDeleteFailed,
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);
    final optIn = ref.watch(analyticsOptInProvider);
    final expanded =
        CrowdTokens.sizeClassOf(context) == CrowdSizeClass.expanded;

    final showAndGeneral = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SubpageGroup(
          children: [
            _SettingRow(
              icon: Icons.brightness_6_rounded,
              label: l10n.settingsMusicBrightness,
              value: ref.watch(musicBrightnessProvider),
              onChanged: (v) {
                _setPref(musicBrightnessKey, v);
                ref.read(musicBrightnessProvider.notifier).state = v;
              },
            ),
            _SettingRow(
              icon: Icons.flashlight_on_rounded,
              label: l10n.settingsTorch,
              value: ref.watch(torchAllowedProvider),
              onChanged: (v) {
                _setPref(torchAllowedKey, v);
                ref.read(torchAllowedProvider.notifier).state = v;
              },
            ),
            if (Platform.isAndroid)
              _SettingRow(
                icon: Icons.do_not_disturb_on_rounded,
                label: l10n.settingsHideNotifications,
                value: ref.watch(androidHideNotificationsProvider),
                onChanged: (v) => unawaited(_toggleAndroidHideNotifications(v)),
              ),
            if (Platform.isIOS)
              _SettingRow(
                icon: Icons.do_not_disturb_on_rounded,
                label: l10n.settingsIosStageSilence,
                value: ref.watch(iosStageSilenceProvider),
                onChanged: (v) {
                  _setPref(iosStageSilenceKey, v);
                  ref.read(iosStageSilenceProvider.notifier).state = v;
                },
              ),
          ],
        ),
        if (Platform.isIOS)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              CrowdTokens.s16,
              CrowdTokens.s8,
              CrowdTokens.s16,
              0,
            ),
            child: Text(
              l10n.settingsIosStageSilenceHint,
              style: CrowdTokens.footnote.copyWith(color: t.textMuted),
            ),
          ),
        const SizedBox(height: CrowdTokens.s12),
        SubpageGroup(
          children: [
            _SettingRow(
              icon: Icons.language_rounded,
              label: l10n.settingsLanguage,
              detail: SettingsPage
                  ._languageNames[Localizations.localeOf(context).languageCode],
              onChanged: (_) => _pickLanguage(),
            ),
            _SettingRow(
              icon: Icons.info_rounded,
              label: l10n.settingsAbout,
              detail: AppInfo.versionLabel,
              onChanged: (_) => openHomePage(context, HomePage.about),
            ),
          ],
        ),
      ],
    );

    final betaCard = BetaTile(
      title: l10n.settingsBetaTitle,
      body: l10n.settingsBetaBody,
      info: [
        (Icons.graphic_eq_rounded, l10n.settingsBetaGetBeat),
        (Icons.bug_report_rounded, l10n.settingsBetaGetCrash),
        (Icons.smartphone_rounded, l10n.settingsBetaGetPhone),
        (Icons.mic_off_rounded, l10n.settingsBetaNever),
      ],
      color: t.cardFill,
      foreground: t.text,
      value: optIn,
      onChanged: _setOptIn,
      footer: Text.rich(
        TextSpan(
          text: l10n.settingsBetaDeleteAsk,
          children: [
            TextSpan(
              text: l10n.settingsDeleteData,
              recognizer: _deleteTap,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.underline,
              ),
            ),
          ],
        ),
        style: CrowdTokens.tileMeta.copyWith(
          color: t.text.withValues(alpha: 0.85),
        ),
      ),
    );

    final debugTestRow = kDebugMode
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: CrowdTokens.s12),
              SubpageGroup(
                children: [
                  _SettingRow(
                    icon: Icons.notifications_active_rounded,
                    label: l10n.settingsTestNotification,
                    onChanged: (_) => unawaited(_scheduleTestNotification()),
                  ),
                ],
              ),
            ],
          )
        : null;

    return CrowdSubpage(
      title: l10n.homeTileSettings,
      maxWidth:
          expanded ? CrowdTokens.maxExpandedWidth : CrowdTokens.maxPageWidth,
      alignFooterToGestureBar: true,
      children: [
        if (expanded)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: showAndGeneral),
              const SizedBox(width: CrowdTokens.s24),
              Expanded(child: betaCard),
            ],
          )
        else ...[
          showAndGeneral,
          const SizedBox(height: CrowdTokens.s12),
          betaCard,
        ],
        ?debugTestRow,
      ],
    );
  }

  Future<void> _scheduleTestNotification() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final scheduled = await LocalNotificationsService.instance
        .scheduleTestNotificationIn10Seconds(
          ReminderCopy(
            title: l10n.notifReminderTitle,
            bodies: [
              l10n.notifReminderBody1,
              l10n.notifReminderBody2,
              l10n.notifReminderBody3,
            ],
            channelName: l10n.notifChannelName,
            channelDescription: l10n.notifChannelDesc,
          ),
        );
    if (!mounted) return;
    if (scheduled) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.settingsTestNotificationScheduled)),
      );
    }
  }
}

/// One row of a [SubpageGroup]: icon, label, then a toggle — or, with no
/// [value], an optional [detail] and a chevron to the page it opens. The whole
/// row is the target.
///
/// [onChanged] may be null: the row is laid out for a setting whose behaviour
/// ships later, and a tap on it does nothing yet.
class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.icon,
    required this.label,
    this.value,
    this.detail,
    this.onChanged,
  });

  final IconData icon;
  final String label;
  final bool? value;
  final String? detail;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Semantics(
      toggled: value,
      label: label,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onChanged == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onChanged!(!(value ?? false));
                },
          borderRadius: BorderRadius.circular(CrowdTokens.r12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1.0);
              final stackDetail = textScale >= 1.5 && detail != null;
              // The detail ("Bahasa Indonesia") ellipsizes before the label
              // has to break a word ("Bahas / a"): it gets what is left once
              // the label's longest word, the icon, the chevron and the gaps
              // have their room.
              final labelWord = longestWordWidth(
                label,
                DefaultTextStyle.of(context).style.merge(
                  CrowdTokens.body.copyWith(fontSize: 14, height: 19 / 14),
                ),
                MediaQuery.textScalerOf(context),
              );
              final roomForDetail =
                  constraints.maxWidth -
                  2 * CrowdTokens.s16 -
                  2 * 22 -
                  2 * CrowdTokens.s12 -
                  labelWord -
                  2;
              final maxDetailWidth = math.min(
                (constraints.maxWidth * 0.44).clamp(96.0, 220.0),
                math.max(48.0, roomForDetail),
              );
              return Container(
                constraints: const BoxConstraints(minHeight: 52),
                padding: const EdgeInsets.symmetric(
                  horizontal: CrowdTokens.s16,
                  vertical: CrowdTokens.s8,
                ),
                child: Row(
                  children: [
                    Icon(icon, size: 22, color: t.text),
                    const SizedBox(width: CrowdTokens.s12),
                    Expanded(
                      child: stackDetail
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                WordSafeText(
                                  label,
                                  style: CrowdTokens.body.copyWith(
                                    color: t.text,
                                    fontSize: 14,
                                    height: 19 / 14,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  detail!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: CrowdTokens.tileMeta.copyWith(
                                    color: t.textMuted,
                                  ),
                                ),
                              ],
                            )
                          : WordSafeText(
                              label,
                              style: CrowdTokens.body.copyWith(
                                color: t.text,
                                fontSize: 14,
                                height: 19 / 14,
                              ),
                            ),
                    ),
                    if (value case final on?) ...[
                      const SizedBox(width: CrowdTokens.s16),
                      CrowdToggle(
                        value: on,
                        foreground: t.text,
                        knob: t.cardFill,
                      ),
                    ] else ...[
                      const SizedBox(width: CrowdTokens.s12),
                      if (!stackDetail)
                        if (detail case final d?)
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: maxDetailWidth,
                            ),
                            child: Text(
                              d,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.end,
                              style: CrowdTokens.body.copyWith(
                                color: t.textMuted,
                                fontSize: 14,
                                height: 19 / 14,
                              ),
                            ),
                          ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 22,
                        color: t.textMuted,
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// About: the app's name, version and one line on what it does, then its
/// legal pages, the open-source licences and how to reach us.
///
/// Privacy and terms live on the website, not in the app: the stores want a
/// public URL anyway, and the text can change without a release.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  static const contactEmail = 'info@crowdapp.live';

  /// Opens the mail app; a phone without one gets the address on the
  /// clipboard instead, so the tap never does nothing.
  static Future<void> _mail(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final copied = AppLocalizations.of(context).aboutEmailCopied;
    var opened = false;
    try {
      opened = await launchUrl(Uri(scheme: 'mailto', path: contactEmail));
    } catch (_) {}
    if (opened) return;
    await Clipboard.setData(const ClipboardData(text: contactEmail));
    messenger.showSnackBar(SnackBar(content: Text(copied)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);
    void web(String path) =>
        unawaited(openWebPage(Uri.parse('https://crowdapp.live/$path')));

    return CrowdSubpage(
      title: l10n.settingsAbout,
      children: [
        Center(
          child: Column(
            children: [
              const CustomPaint(
                size: Size(96, 96 * CrowdMarkPainter.aspect),
                painter: CrowdMarkPainter(),
              ),
              const SizedBox(height: CrowdTokens.s12),
              Text.rich(
                TextSpan(
                  style: CrowdTokens.wordmark.copyWith(color: t.text),
                  children: [
                    const TextSpan(text: 'Crowd'),
                    TextSpan(
                      text: '.',
                      style: TextStyle(color: t.accentStart),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: CrowdTokens.s4),
              Text(
                '${AppInfo.versionLabel} (${AppInfo.buildNumber})',
                style: CrowdTokens.tileMeta.copyWith(color: t.textMuted),
              ),
              const SizedBox(height: CrowdTokens.s16),
              Text(
                l10n.aboutTagline,
                textAlign: TextAlign.center,
                style: CrowdTokens.body.copyWith(color: t.text),
              ),
            ],
          ),
        ),
        const SizedBox(height: CrowdTokens.s24),
        SubpageGroup(
          children: [
            _SettingRow(
              icon: Icons.shield_rounded,
              label: l10n.aboutPrivacy,
              onChanged: (_) => web('privacy'),
            ),
            _SettingRow(
              icon: Icons.description_rounded,
              label: l10n.settingsTerms,
              onChanged: (_) => web('terms'),
            ),
            _SettingRow(
              icon: Icons.code_rounded,
              label: l10n.aboutLicences,
              onChanged: (_) => openHomePage(context, HomePage.licences),
            ),
            _SettingRow(
              icon: Icons.mail_rounded,
              label: l10n.aboutContact,
              detail: l10n.aboutEmail,
              onChanged: (_) => unawaited(_mail(context)),
            ),
          ],
        ),
      ],
    );
  }
}

/// The open-source notices in the app's own page rather than Material's grey
/// licence screen: one compact row per package, sorted by name, that unfolds
/// into its licence text in small type. The texts come from [LicenseRegistry],
/// which Flutter fills from every dependency at build time (the bundled fonts
/// are added by hand in `main.dart`), so the list keeps itself current.
class LicencesPage extends StatefulWidget {
  const LicencesPage({super.key});

  @override
  State<LicencesPage> createState() => _LicencesPageState();
}

class _LicencesPageState extends State<LicencesPage> {
  late final Future<List<(String, String)>> _licences = _load();
  final _open = <String>{};

  static Future<List<(String, String)>> _load() async {
    final byPackage = <String, List<String>>{};
    await for (final entry in LicenseRegistry.licenses) {
      final text = entry.paragraphs.map((p) => p.text).join('\n');
      for (final package in entry.packages) {
        if (!isLicencePackageAllowedForPlatform(package)) continue;
        (byPackage[package] ??= []).add(text);
      }
    }
    final names = byPackage.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return [for (final name in names) (name, byPackage[name]!.join('\n\n'))];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);
    return CrowdSubpage(
      title: l10n.settingsLicenses,
      alignFooterToGestureBar: true,
      contentGap: CrowdTokens.s8,
      children: [
        FutureBuilder<List<(String, String)>>(
          future: _licences,
          builder: (context, snapshot) {
            final packages = snapshot.data;
            if (packages == null) {
              return Padding(
                padding: const EdgeInsets.only(top: CrowdTokens.s24),
                child: Center(
                  child: SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: t.textMuted,
                    ),
                  ),
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, (name, text)) in packages.indexed) ...[
                  if (i > 0) const SubpageDivider(),
                  _LicenceRow(
                    name: name,
                    text: text,
                    open: _open.contains(name),
                    onTap: () => setState(
                      () => _open.contains(name)
                          ? _open.remove(name)
                          : _open.add(name),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: CrowdTokens.s16),
        SizedBox(
          width: double.infinity,
          child: Text(
            'Crowd ${AppInfo.versionLabel} (${AppInfo.buildNumber})',
            textAlign: TextAlign.center,
            style: CrowdTokens.footnote.copyWith(color: t.textMuted),
          ),
        ),
      ],
    );
  }
}

/// One package: its name on a 40 dp row, and when open its licence text in
/// footnote type — the notices are there to be available, not to be read.
class _LicenceRow extends StatelessWidget {
  const _LicenceRow({
    required this.name,
    required this.text,
    required this.open,
    required this.onTap,
  });

  final String name;
  final String text;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          expanded: open,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: CrowdTokens.minTarget),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: CrowdTokens.tileMeta.copyWith(color: t.text),
                      ),
                    ),
                    AnimatedRotation(
                      turns: open ? 0.25 : 0,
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
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.only(bottom: CrowdTokens.s8),
            child: Text(
              text,
              style: CrowdTokens.footnote.copyWith(color: t.textMuted),
            ),
          ),
      ],
    );
  }
}

/// One sentence per calibration refusal cause, each naming the single thing
/// to change. The generic "measurement failed" line is the last resort, not
/// the default: the native side refuses for a named reason before it plays
/// anything. Used by the Audio calibration page.
String latencyCalFailureText(AppLocalizations l10n, String code) =>
    switch (latencyCalFailureOf(code)) {
      LatencyCalFailure.headset => l10n.latencyCalFailHeadset,
      LatencyCalFailure.musicPlaying => l10n.latencyCalFailMusic,
      LatencyCalFailure.volumeLocked => l10n.latencyCalFailVolume,
      LatencyCalFailure.roomLoud => l10n.latencyCalFailNoise,
      LatencyCalFailure.noSignal => l10n.latencyCalFailNoSignal,
      LatencyCalFailure.micBusy => l10n.latencyCalFailMic,
      LatencyCalFailure.showRunning => l10n.latencyCalFailShow,
      LatencyCalFailure.unknown => l10n.latencyCalFailed,
    };

/// Everything audio, on one screen: a compact status summary, the one
/// measurement a user can run, and the reset at the end.
class AudioPage extends StatefulWidget {
  const AudioPage({
    super.key,
    this.showDevTools = kDebugMode,
    this.supportsCalibration,
  });

  /// The §17.1 sweep button. Defaults to [kDebugMode] so it never renders in a
  /// release or profile build; injectable only so a test can assert that.
  final bool showDevTools;

  /// Whether speaker-latency calibration is supported on this platform.
  /// Defaults to `Platform.isAndroid` (`calibrateLatency` is Android-only).
  final bool? supportsCalibration;

  @override
  State<AudioPage> createState() => _AudioPageState();
}

/// One row of [_AudioFacts]: icon, label, verdict, and optional guidance hint.
typedef AudioFact = ({IconData icon, String label, String value, String? hint});

/// Everything a user needs to know about this phone's audio, as plain-word
/// rows. Numbers (milliseconds, the 0-100 score, config keys) live under
/// "Advanced": a store user asks "is it working, and what do I do if not",
/// not "what is the spread in ms".
class _AudioFacts extends StatelessWidget {
  const _AudioFacts(this.rows, {super.key});

  /// Rows, in reading order.
  final List<AudioFact> rows;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        color: t.cardFill,
        borderRadius: BorderRadius.circular(CrowdTokens.r12),
        border: Border.all(color: t.hairline),
      ),
      child: Column(
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                indent: CrowdTokens.s16,
                endIndent: CrowdTokens.s16,
                color: t.text.withValues(alpha: 0.07),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: CrowdTokens.s16,
                vertical: CrowdTokens.s12,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(
                    row.icon,
                    size: 25,
                    color: t.text,
                  ),
                  const SizedBox(width: CrowdTokens.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (MediaQuery.textScalerOf(context).scale(1) >= 1.35)
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                row.label,
                                style: CrowdTokens.body.copyWith(
                                  color: t.text,
                                  fontSize: 14,
                                  height: 19 / 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: CrowdTokens.s4),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: t.isDark
                                      ? t.bg.withValues(alpha: 0.6)
                                      : t.text.withValues(alpha: 0.06),
                                  borderRadius: BorderRadius.circular(
                                    CrowdTokens.r8,
                                  ),
                                ),
                                child: Text(
                                  row.value,
                                  style: CrowdTokens.footnote.copyWith(
                                    color: t.text,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          )
                        else
                          LayoutBuilder(
                            builder: (context, constraints) => Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    row.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: CrowdTokens.body.copyWith(
                                      color: t.text,
                                      fontSize: 14,
                                      height: 19 / 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: CrowdTokens.s8),
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: constraints.maxWidth * 0.55,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: t.isDark
                                          ? t.bg.withValues(alpha: 0.6)
                                          : t.text.withValues(alpha: 0.06),
                                      borderRadius: BorderRadius.circular(
                                        CrowdTokens.r8,
                                      ),
                                    ),
                                    child: Text(
                                      row.value,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.right,
                                      style: CrowdTokens.footnote.copyWith(
                                        color: t.text,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (row.hint != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            row.hint!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: CrowdTokens.footnote.copyWith(
                              color: t.textMuted,
                              height: 16 / 12,
                            ),
                          ),
                        ],
                      ],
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
  /// is chosen by [latencyCalFailureText] so every cause gets its own fix.
  String? _calError;

  /// Raw detail behind the refusal, shown in debug builds only.
  String? _calErrorDetail;

  /// The last §17.1 sweep report, shown under "Advanced". It used to be stuffed
  /// into [_calError], where the new per-cause mapping turned a whole report
  /// into the generic "measurement failed" sentence.
  String? _sweepReport;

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

  /// Opens a confirmation and live-progress sheet for the multi-minute §17.1
  /// audio diagnostic (debug builds only).
  Future<void> _openSweepSheet() async {
    final report = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: CrowdTokens.maxSheetWidth),
      backgroundColor: CrowdTokens.of(context).surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(CrowdTokens.r16),
        ),
      ),
      builder: (_) => const _AudioSweepSheet(),
    );
    if (!mounted || report == null) return;
    setState(() => _sweepReport = report);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);
    final supportsCalibration = widget.supportsCalibration ?? Platform.isAndroid;
    final expanded =
        CrowdTokens.sizeClassOf(context) == CrowdSizeClass.expanded;
    final compact = CrowdTokens.sizeClassOf(context) == CrowdSizeClass.compact;
    final resetButton = SubpageButton(
      label: l10n.audioLearningResetCta,
      filled: false,
      tone: t.error,
      busy: _resetting,
      onTap: _resetting ? null : _confirmReset,
    );
    final factsWidget = _AudioFacts(_facts(l10n), key: const Key('audio-summary'));
    final advancedWidget = SubpageExpandable(
      label: l10n.audioAdvanced,
      body: [if (supportsCalibration) l10n.audioWhatMeasure],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _advancedBody(l10n),
      ),
    );
    return CrowdSubpage(
      title: l10n.homeTileAudio,
      intro: l10n.audioIntro,
      maxWidth:
          expanded ? CrowdTokens.maxExpandedWidth : CrowdTokens.maxPageWidth,
      contentGap: CrowdTokens.s12,
      bottomAction: supportsCalibration ? null : resetButton,
      bottomActions: supportsCalibration
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ?_statusLine(l10n),
                Row(
                  children: [
                    Expanded(child: resetButton),
                    SizedBox(
                      width: compact ? CrowdTokens.s8 : CrowdTokens.s12,
                    ),
                    Expanded(
                      child: SubpageButton(
                        label: l10n.latencyCalCta,
                        icon: Icons.graphic_eq_rounded,
                        busy: _calRunning,
                        onTap: _runCalibration,
                      ),
                    ),
                  ],
                ),
              ],
            )
          : null,
      children: [
        if (expanded)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 6, child: factsWidget),
              const SizedBox(width: CrowdTokens.s24),
              Expanded(flex: 5, child: advancedWidget),
            ],
          )
        else ...[
          factsWidget,
          const SizedBox(height: CrowdTokens.s12),
          const SubpageDivider(),
          const SizedBox(height: CrowdTokens.s4),
          advancedWidget,
        ],
      ],
    );
  }

  /// The summary, in the order a user asks: did the lights follow the music,
  /// do they land on the beat, and is the app adapting to this phone. Every
  /// row is always there, saying in words when there is nothing yet — an empty
  /// or half-height table reads as a page that failed to load. Numbers are in
  /// "Advanced" ([_detailBody]).
  List<AudioFact> _facts(AppLocalizations l10n) {
    final saved = _calSaved;
    final score = _lockScore;
    final supportsCalibration = widget.supportsCalibration ?? Platform.isAndroid;
    return [
      (
        icon: Icons.flare_rounded,
        label: l10n.audioFactLock,
        // No invented "0" before a show was scored: that would read as a
        // verdict on this phone rather than "nothing measured yet".
        value: score < 0
            ? l10n.audioLockNone
            : score >= 75
            ? l10n.audioLockGood
            : score >= 50
            ? l10n.audioLockFair
            : l10n.audioLockWeak,
        hint: score >= 0 && score < 50
            ? l10n.audioLockHintWeak
            : l10n.audioLockHintNone,
      ),
      if (supportsCalibration)
        (
          icon: Icons.graphic_eq_rounded,
          label: l10n.latencyCalTitle,
          value: saved == null ? l10n.audioTimingNone : l10n.audioTimingDone,
          hint: saved == null
              ? l10n.audioTimingHintNone
              : l10n.audioTimingHintDone,
        ),
      (
        icon: Icons.tune_rounded,
        label: l10n.audioLearningTitle,
        value: _hasLearned
            ? l10n.audioStatusLearned(_learnedSessions)
            : l10n.audioStatusNone,
        hint: l10n.audioLearningHint,
      ),
    ];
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
      text = l10n.latencyCalRunning;
      colour = t.textMuted;
    } else if (_calError != null) {
      icon = Icons.error_outline_rounded;
      // In a debug build the raw code and the measured room level ride along:
      // the sentence says what to change, the suffix says why it was chosen.
      text = widget.showDevTools
          ? [
              latencyCalFailureText(l10n, _calError!),
              _calError,
              _calErrorDetail,
            ].whereType<String>().join(' · ')
          : latencyCalFailureText(l10n, _calError!);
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
      colour = s.spreadOnlyFailure ? t.textMuted : t.statusOk;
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
      if (saved != null)
        (
          l10n.audioDetailCorrection,
          saved.spreadMs < 0
              ? l10n.audioTimingMs(saved.offsetMs.round())
              : '${l10n.audioTimingMs(saved.offsetMs.round())} '
                    '${l10n.audioFactAccuracyMs(saved.spreadMs.round())}',
        ),
      if (_lockScore >= 0)
        (l10n.audioDetailScore, '${_lockScore.round()}/100'),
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
      Padding(
        padding: const EdgeInsets.only(top: CrowdTokens.s8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.audioFactsDetail.toUpperCase(),
              style: label.copyWith(
                letterSpacing: 0.8,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: CrowdTokens.s4),
            for (final (k, v) in rows)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        k,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: label,
                      ),
                    ),
                    const SizedBox(width: CrowdTokens.s8),
                    Flexible(
                      child: Text(
                        v,
                        textAlign: TextAlign.end,
                        style: value,
                      ),
                    ),
                  ],
                ),
              ),
            if (widget.showDevTools && s != null)
              Padding(
                padding: const EdgeInsets.only(top: CrowdTokens.s4),
                child: Text(s.debug, style: label),
              ),
          ],
        ),
      ),
      const SizedBox(height: CrowdTokens.s8),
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
      Padding(
        padding: const EdgeInsets.only(top: CrowdTokens.s8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.audioFactTweaksN(_learnedTweaks.length).toUpperCase(),
              style: label.copyWith(
                letterSpacing: 0.8,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: CrowdTokens.s4),
            for (final k in keys)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        k,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: label,
                      ),
                    ),
                    const SizedBox(width: CrowdTokens.s8),
                    Flexible(
                      child: Text(
                        _fmt(_learnedTweaks[k]!),
                        textAlign: TextAlign.end,
                        style: value,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: CrowdTokens.s8),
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
            SizedBox(
              height: 38,
              child: OutlinedButton.icon(
                onPressed: _calRunning ? null : _openSweepSheet,
                icon: Icon(Icons.science_outlined, size: 16, color: t.text),
                label: Text(
                  'Run full audio check',
                  style: CrowdTokens.footnote.copyWith(
                    color: t.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: CrowdTokens.s12,
                  ),
                  side: BorderSide(color: t.text.withValues(alpha: 0.25)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(CrowdTokens.r8),
                  ),
                ),
              ),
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

/// Bottom sheet for the §17.1 full audio check (debug builds only).
///
/// Matches the visual language of [CrowdConfirm]: explains in plain language
/// what the check does before starting, and displays live step-by-step progress
/// inside the sheet once started.
class _AudioSweepSheet extends StatefulWidget {
  const _AudioSweepSheet();

  @override
  State<_AudioSweepSheet> createState() => _AudioSweepSheetState();
}

class _AudioSweepSheetState extends State<_AudioSweepSheet> {
  bool _running = false;
  int _stepCount = 0;
  String _rawStep = '';
  String? _report;

  static const int _totalSteps = 27;

  Future<void> _start() async {
    final micOk = await PermissionsService.ensureMic(
      context: mounted ? context : null,
    );
    if (!micOk || !mounted) return;
    setState(() {
      _running = true;
      _stepCount = 0;
      _rawStep = 'starting';
      _report = null;
    });
    try {
      final report = await LatencySweep.run(
        onProgress: (s) {
          if (!mounted) return;
          setState(() {
            _stepCount++;
            _rawStep = s;
          });
        },
      );
      AppLogger.i('LatencySweep', '\n$report');
      if (!mounted) return;
      setState(() => _report = report);
    } catch (e) {
      if (!mounted) return;
      setState(() => _report = 'sweep failed: $e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  (String, String) _phaseDescription(bool isSl) {
    if (_rawStep.startsWith('A0')) {
      return isSl
          ? (
              '1. del od 3 · Osnovni zamik',
              'Telefon predvaja kratke tone in meri osnovni zamik med zvočnikom in mikrofonom.',
            )
          : (
              'Phase 1 of 3 · Baseline delay',
              'Playing test tones to measure baseline delay between speaker and microphone.',
            );
    }
    if (_rawStep.startsWith('S0')) {
      return isSl
          ? (
              '2. del od 3 · Natančnost zaznavanja',
              'Preverjanje, ali mikrofon natančno zazna umetno dodane zamike.',
            )
          : (
              'Phase 2 of 3 · Tracking accuracy',
              'Verifying that synthetic delay shifts are measured accurately.',
            );
    }
    if (_rawStep.startsWith('S1')) {
      return isSl
          ? (
              '3. del od 3 · Zvočni medpomnilniki',
              'Preizkušanje različnih velikosti medpomnilnikov in oblik zapisa zvoka.',
            )
          : (
              'Phase 3 of 3 · Audio buffers',
              'Testing different buffer sizes and audio sample formats.',
            );
    }
    return isSl
        ? ('Priprava preizkusa…', 'Preverjanje mikrofona in zvočnika.')
        : ('Preparing check…', 'Checking microphone and speaker.');
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final isSl = Localizations.localeOf(context).languageCode == 'sl';

    final String title;
    if (_report != null) {
      title = isSl ? 'Preizkus zvoka končan' : 'Audio check complete';
    } else if (_running) {
      title = isSl ? 'Preizkus zvoka poteka…' : 'Running audio check…';
    } else {
      title = isSl ? 'Celoten preizkus zvoka' : 'Full audio check';
    }

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(CrowdTokens.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: CrowdTokens.tileTitle.copyWith(color: t.text)),
            const SizedBox(height: CrowdTokens.s12),
            if (!_running && _report == null) ...[
              Text(
                isSl
                    ? 'Telefon bo predvajal več zaporedij testnih tonov in preveril celotno zvočno pot:'
                    : 'Your phone will play several sequences of test tones to verify the entire audio path:',
                style: CrowdTokens.body.copyWith(
                  color: t.textMuted,
                  fontSize: 14,
                  height: 20 / 14,
                ),
              ),
              const SizedBox(height: CrowdTokens.s12),
              Container(
                padding: const EdgeInsets.all(CrowdTokens.s12),
                decoration: BoxDecoration(
                  color: t.cardFill,
                  borderRadius: BorderRadius.circular(CrowdTokens.r12),
                  border: Border.all(color: t.text.withValues(alpha: 0.08)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (i, line) in (isSl
                            ? [
                                '1. Osnovni zamik zvočnika in mikrofona',
                                '2. Natančnost zaznavanja zamika',
                                '3. Stabilnost zvočnih medpomnilnikov',
                              ]
                            : [
                                '1. Baseline speaker and microphone delay',
                                '2. Delay detection accuracy',
                                '3. Audio buffer stability',
                              ])
                        .indexed)
                      Padding(
                        padding: EdgeInsets.only(
                          top: i == 0 ? 0 : CrowdTokens.s8,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.check_circle_outline_rounded,
                              size: 18,
                              color: t.text,
                            ),
                            const SizedBox(width: CrowdTokens.s8),
                            Expanded(
                              child: Text(
                                line,
                                style: CrowdTokens.tileMeta.copyWith(
                                  color: t.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: CrowdTokens.s12),
              Text(
                isSl
                    ? 'Med preizkusom naj bo telefon v tihem prostoru (traja približno 6 minut).'
                    : 'Keep the phone in a quiet room during the check (takes about 6 minutes).',
                style: CrowdTokens.footnote.copyWith(color: t.textMuted),
              ),
              const SizedBox(height: CrowdTokens.s24),
              Row(
                children: [
                  Expanded(
                    child: SubpageButton(
                      label: l10n.actionCancel,
                      filled: false,
                      onTap: () => Navigator.pop(context),
                    ),
                  ),
                  const SizedBox(width: CrowdTokens.s12),
                  Expanded(
                    child: SubpageButton(
                      label: isSl ? 'Začni' : 'Start',
                      fillColor: t.accentStart,
                      onFillColor: t.onAccentStart,
                      onTap: _start,
                    ),
                  ),
                ],
              ),
            ] else if (_running) ...[
              Builder(
                builder: (_) {
                  final (phaseTitle, phaseBody) = _phaseDescription(isSl);
                  final progress = (_stepCount / _totalSteps).clamp(0.04, 1.0);
                  return Container(
                    padding: const EdgeInsets.all(CrowdTokens.s16),
                    decoration: BoxDecoration(
                      color: t.cardFill,
                      borderRadius: BorderRadius.circular(CrowdTokens.r12),
                      border: Border.all(color: t.text.withValues(alpha: 0.08)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: t.accentStart,
                              ),
                            ),
                            const SizedBox(width: CrowdTokens.s12),
                            Expanded(
                              child: Text(
                                phaseTitle,
                                style: CrowdTokens.body.copyWith(
                                  color: t.text,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(
                              '$_stepCount / $_totalSteps',
                              style: CrowdTokens.footnote.copyWith(
                                color: t.textMuted,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: CrowdTokens.s8),
                        Text(
                          phaseBody,
                          style: CrowdTokens.tileMeta.copyWith(
                            color: t.textMuted,
                          ),
                        ),
                        const SizedBox(height: CrowdTokens.s12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 6,
                            backgroundColor: t.bg.withValues(alpha: 0.6),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              t.accentStart,
                            ),
                          ),
                        ),
                        const SizedBox(height: CrowdTokens.s8),
                        Text(
                          _rawStep,
                          style: CrowdTokens.footnote.copyWith(
                            color: t.textMuted,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: CrowdTokens.s24),
              SubpageButton(
                label: l10n.actionCancel,
                filled: false,
                onTap: () => Navigator.pop(context),
              ),
            ] else if (_report != null) ...[
              Container(
                constraints: const BoxConstraints(maxHeight: 240),
                padding: const EdgeInsets.all(CrowdTokens.s12),
                decoration: BoxDecoration(
                  color: t.cardFill,
                  borderRadius: BorderRadius.circular(CrowdTokens.r12),
                  border: Border.all(color: t.text.withValues(alpha: 0.08)),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    _report!,
                    style: CrowdTokens.footnote.copyWith(color: t.text),
                  ),
                ),
              ),
              const SizedBox(height: CrowdTokens.s24),
              SubpageButton(
                label: l10n.actionDone,
                fillColor: t.accentStart,
                onFillColor: t.onAccentStart,
                onTap: () => Navigator.pop(context, _report),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
