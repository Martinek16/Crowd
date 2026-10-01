import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../common/crowd_tokens.dart';
import '../home/widgets/home_pages.dart';

/// First-launch presentation.
///
/// Three slides — what the app does, then the mic ask. The photosensitivity
/// acknowledgement is folded into the final slide as an inline checkbox (Apple
/// / Google policy requires an explicit safety ack before the mic prompt).
///
/// Drawn in [CrowdTokens], like every other surface since the 2026-09 redesign:
/// the sand canvas, the wordmark where Startup and Home pin it, Geist, and the
/// terracotta Start button as the one call to action. It used to be the old
/// purple brand gradient on a fixed white page — the one screen that ignored
/// dark mode, and the very first one a new user sees.
///
/// The route cannot be popped. A back gesture steps to the previous slide and
/// does nothing on the first: leaving any other way skipped the safety ack and
/// went straight to the mic prompt.
class OnboardingSheet extends StatefulWidget {
  const OnboardingSheet({super.key});

  /// Completes when the user has passed the last slide — the only way out.
  static Future<void> show(BuildContext context) {
    return Navigator.of(context).push(
      PageRouteBuilder(
        opaque: true,
        pageBuilder: (_, _, _) => const OnboardingSheet(),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
        transitionDuration: CrowdTokens.fast,
      ),
    );
  }

  @override
  State<OnboardingSheet> createState() => _OnboardingSheetState();
}

class _OnboardingSheetState extends State<OnboardingSheet> {
  final _controller = PageController();
  int _page = 0;
  bool _photoAck = false;

  static const int _pageCount = 3;
  static const int _lastPageIndex = 2;

  bool get _isLastPage => _page == _lastPageIndex;
  bool get _canAdvance => !_isLastPage || _photoAck;

  void _next() {
    if (!_canAdvance) return;
    HapticFeedback.selectionClick();
    if (_page < _pageCount - 1) {
      _controller.nextPage(
        duration: CrowdTokens.medium,
        curve: CrowdTokens.standard,
      );
    } else {
      Navigator.pop(context);
    }
  }

  void _back() {
    if (_page == 0) return;
    _controller.previousPage(
      duration: CrowdTokens.medium,
      curve: CrowdTokens.standard,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final l10n = AppLocalizations.of(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: t.bg,
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The wordmark on the inset Startup and Home pin it at, so the
              // splash, this page and Home read as one surface.
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  CrowdTokens.gutter,
                  CrowdTokens.s8,
                  CrowdTokens.gutter,
                  0,
                ),
                child: Text(
                  'Crowd.',
                  style: CrowdTokens.wordmark.copyWith(color: t.text),
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _controller,
                  physics: _canAdvance
                      ? const PageScrollPhysics()
                      : const NeverScrollableScrollPhysics(),
                  onPageChanged: (i) => setState(() => _page = i),
                  children: [
                    _Slide(
                      title: l10n.onboardingSlide1Title,
                      tagline: l10n.onboardingSlide1Tagline,
                    ),
                    _Slide(
                      title: l10n.onboardingSlide2Title,
                      tagline: l10n.onboardingSlide2Tagline,
                    ),
                    _Slide(
                      title: l10n.onboardingSlide3Title,
                      tagline: l10n.onboardingSlide3Tagline,
                      footer: _PhotoAck(
                        label: l10n.onboardingPhotoAck,
                        acknowledged: _photoAck,
                        onChanged: (v) => setState(() => _photoAck = v),
                      ),
                    ),
                  ],
                ),
              ),
              _Dots(count: _pageCount, active: _page),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  CrowdTokens.gutter,
                  CrowdTokens.s16,
                  CrowdTokens.gutter,
                  CrowdTokens.s16 + bottom,
                ),
                // The same terracotta as Home's Start card and Setup's Start
                // button: the three are the one way forward on their screens.
                child: SubpageButton(
                  label: _isLastPage
                      ? l10n.onboardingGrantMic
                      : l10n.actionContinue,
                  fillColor: t.accentStart,
                  onFillColor: t.onAccentStart,
                  onTap: _canAdvance ? _next : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One slide: a display title, a line under it, and — on the last — the ack.
///
/// Scrolls rather than overflows: the title is two lines at 52 and the page
/// allows a 1.6 text scale, which on a small phone is taller than the slide.
class _Slide extends StatelessWidget {
  const _Slide({required this.title, required this.tagline, this.footer});

  final String title;
  final String tagline;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: CrowdTokens.gutter),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(title, style: CrowdTokens.display.copyWith(color: t.text)),
              const SizedBox(height: CrowdTokens.s16),
              Text(
                tagline,
                style: CrowdTokens.tileLabel.copyWith(
                  color: t.textMuted,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (footer != null) ...[
                const SizedBox(height: CrowdTokens.s32),
                footer!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The photosensitivity ack. The whole row is the target, not the box.
class _PhotoAck extends StatelessWidget {
  const _PhotoAck({
    required this.label,
    required this.acknowledged,
    required this.onChanged,
  });

  final String label;
  final bool acknowledged;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Semantics(
      checked: acknowledged,
      label: label,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onChanged(!acknowledged);
        },
        borderRadius: BorderRadius.circular(CrowdTokens.r8),
        child: Container(
          constraints: const BoxConstraints(minHeight: CrowdTokens.minTarget),
          padding: const EdgeInsets.all(CrowdTokens.s12),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(CrowdTokens.r8),
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: CrowdTokens.fast,
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: acknowledged ? t.text : Colors.transparent,
                  border: Border.all(color: t.text, width: 1.5),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: acknowledged
                    ? Icon(Icons.check_rounded, size: 18, color: t.bg)
                    : null,
              ),
              const SizedBox(width: CrowdTokens.s12),
              Expanded(
                child: Text(
                  label,
                  style: CrowdTokens.body.copyWith(color: t.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.active});

  final int count;
  final int active;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: CrowdTokens.medium,
            curve: CrowdTokens.standard,
            margin: const EdgeInsets.symmetric(horizontal: CrowdTokens.s4),
            width: i == active ? 22 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: i == active ? t.text : t.text.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
    );
  }
}
