import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../common/crowd_button.dart';
import '../../common/crowd_tokens.dart';
import '../../core/permissions_service.dart';

/// First-launch presentation (2 slides):
///   1. Value proposition — turn every phone in the room into one light show.
///   2. Mandatory photosensitivity acknowledgement + optional Microphone request
///      (can be deferred until starting a show once the safety box is ticked).
///
/// Drawn in [CrowdTokens]: the canvas, pinned wordmark, Geist, and the
/// terracotta Start/Grant [CrowdButton]. The route cannot be popped via back
/// from the first slide (back on slide 2 steps back to slide 1).
class OnboardingSheet extends StatefulWidget {
  const OnboardingSheet({super.key, this.askMic});

  /// The mic request. Null means [PermissionsService.ensureMic]; a test
  /// answers it without a platform channel.
  final Future<bool> Function(BuildContext context)? askMic;

  /// Completes when the user finishes slide 2 — the only way out.
  static Future<void> show(
    BuildContext context, {
    Future<bool> Function(BuildContext context)? askMic,
  }) {
    return Navigator.of(context).push(
      PageRouteBuilder(
        opaque: true,
        pageBuilder: (_, _, _) => OnboardingSheet(askMic: askMic),
        transitionsBuilder: (ctx, animation, _, child) {
          if (MediaQuery.disableAnimationsOf(ctx)) return child;
          return FadeTransition(opacity: animation, child: child);
        },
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

  static const int _pageCount = 2;
  static const int _micPage = 1;

  bool get _onMic => _page == _micPage;
  bool get _canAdvance => !_onMic || _photoAck;

  void _finish() => Navigator.pop(context);

  void _goTo(int page) => _controller.animateToPage(
    page,
    duration: CrowdTokens.medium,
    curve: CrowdTokens.standard,
  );

  Future<void> _next() async {
    if (!_canAdvance) return;
    unawaited(HapticFeedback.selectionClick());
    if (_onMic) {
      final ask =
          widget.askMic ?? (c) => PermissionsService.ensureMic(context: c);
      await ask(context);
      if (!mounted) return;
      _finish();
    } else {
      _goTo(_page + 1);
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
    final media = MediaQuery.of(context);
    final bottom = media.padding.bottom;
    final l10n = AppLocalizations.of(context);

    return MediaQuery(
      data: media.copyWith(
        textScaler: media.textScaler.clamp(
          maxScaleFactor: CrowdTokens.maxTextScale,
        ),
      ),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Scaffold(
          backgroundColor: t.bg,
          body: SafeArea(
            bottom: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: CrowdTokens.maxPageWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        CrowdTokens.gutter,
                        CrowdTokens.s8,
                        CrowdTokens.gutter,
                        0,
                      ),
                      child: Text.rich(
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
                    ),
                    Expanded(
                      child: PageView(
                        controller: _controller,
                        // Swipe only before the mic slide; once on the mic
                        // slide, the acknowledgement gates exit.
                        physics: _page < _micPage
                            ? const PageScrollPhysics()
                            : const NeverScrollableScrollPhysics(),
                        onPageChanged: (i) => setState(() => _page = i),
                        children: [
                          _Slide(
                            title: l10n.onboardingSlide1Title,
                            tagline: l10n.onboardingSlide1Tagline,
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
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CrowdButton(
                            label: _onMic
                                ? l10n.onboardingGrantMic
                                : l10n.actionContinue,
                            variant: CrowdButtonVariant.primary,
                            onTap: _canAdvance ? _next : null,
                          ),
                          if (_onMic)
                            TextButton(
                              onPressed: _canAdvance ? _finish : null,
                              child: Text(
                                l10n.actionSkip,
                                style: CrowdTokens.body.copyWith(
                                  color: _canAdvance
                                      ? t.textMuted
                                      : t.textMuted.withValues(alpha: 0.4),
                                  fontWeight: FontWeight.w600,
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
        ),
      ),
    );
  }
}

/// One slide: a display title, a line under it, and an optional footer.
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
