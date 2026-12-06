import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../common/crowd_button.dart';
import '../../common/crowd_tokens.dart';

/// First-launch presentation (3 slides, 100% JIT permissions):
///   1. Core value — beat-reactive synchronized light show.
///   2. Offline Crowd sync — connect nearby without internet or login.
///   3. Privacy & safety — mic listens locally without storing audio, plus
///      non-blocking flashing-lights notice before getting started.
///
/// Drawn in [CrowdTokens] with bidirectional swipe on all slides, a top-right
/// Skip affordance on slides 1-2, reduced-motion support, and zero blocking OS
/// permission prompts.
class OnboardingSheet extends StatefulWidget {
  const OnboardingSheet({super.key});

  /// Completes when the user skips or finishes slide 3.
  static Future<void> show(BuildContext context) {
    return Navigator.of(context).push(
      PageRouteBuilder(
        opaque: true,
        pageBuilder: (_, _, _) => const OnboardingSheet(),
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

  static const int _pageCount = 3;
  static const int _lastPage = _pageCount - 1;

  bool get _onLast => _page == _lastPage;

  void _finish() {
    unawaited(HapticFeedback.selectionClick());
    if (mounted) Navigator.pop(context);
  }

  void _goTo(int page) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpToPage(page);
      return;
    }
    _controller.animateToPage(
      page,
      duration: CrowdTokens.medium,
      curve: CrowdTokens.standard,
    );
  }

  void _next() {
    if (_onLast) {
      _finish();
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    _goTo(_page + 1);
  }

  void _back() {
    if (_page == 0) return;
    _goTo(_page - 1);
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
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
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
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text.rich(
                                TextSpan(
                                  style: CrowdTokens.wordmark.copyWith(
                                    color: t.text,
                                  ),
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
                          ),
                        ),
                        const SizedBox(width: CrowdTokens.s12),
                        IgnorePointer(
                          ignoring: _onLast,
                          child: AnimatedOpacity(
                            opacity: _onLast ? 0.0 : 1.0,
                            duration: disableAnimations
                                ? Duration.zero
                                : CrowdTokens.fast,
                            child: Semantics(
                              hidden: _onLast,
                              child: TextButton(
                                onPressed: _onLast ? null : _finish,
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(
                                    CrowdTokens.minTarget,
                                    CrowdTokens.minTarget,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: CrowdTokens.s12,
                                  ),
                                ),
                                child: Text(
                                  l10n.actionSkip,
                                  style: CrowdTokens.body.copyWith(
                                    color: t.textMuted,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: PageView(
                      controller: _controller,
                      physics: const PageScrollPhysics(),
                      onPageChanged: (i) => setState(() => _page = i),
                      children: [
                        _Slide(
                          visualBuilder: (h) => _BeatRingsVisual(height: h),
                          title: l10n.onboardingSlide1Title,
                          tagline: l10n.onboardingSlide1Tagline,
                        ),
                        _Slide(
                          visualBuilder: (h) => _CrowdSyncVisual(height: h),
                          title: l10n.onboardingSlide2Title,
                          tagline: l10n.onboardingSlide2Tagline,
                        ),
                        _Slide(
                          visualBuilder: (h) => _PrivacyBadgeVisual(height: h),
                          title: l10n.onboardingSlide3Title,
                          tagline: l10n.onboardingSlide3Tagline,
                          footer: _SafetyNoticeCard(
                            label: l10n.onboardingPhotoAck,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _Dots(
                    count: _pageCount,
                    active: _page,
                    disableAnimations: disableAnimations,
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      CrowdTokens.gutter,
                      CrowdTokens.s16,
                      CrowdTokens.gutter,
                      CrowdTokens.s16 + bottom,
                    ),
                    child: CrowdButton(
                      label: _onLast
                          ? l10n.onboardingGetStarted
                          : l10n.actionContinue,
                      variant: CrowdButtonVariant.primary,
                      onTap: _next,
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

/// One slide: an adaptive matte visual, display title, copy, and optional footer.
class _Slide extends StatelessWidget {
  const _Slide({
    required this.title,
    required this.tagline,
    this.visualBuilder,
    this.footer,
  });

  final String title;
  final String tagline;
  final Widget Function(double height)? visualBuilder;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final isCompact = CrowdTokens.sizeClassOf(context) == CrowdSizeClass.compact;
    final headlineStyle = (isCompact && textScale >= 1.5
            ? CrowdTokens.pageTitle
            : CrowdTokens.display)
        .copyWith(color: t.text);

    return LayoutBuilder(
      builder: (context, constraints) {
        final showVisual =
            visualBuilder != null && constraints.maxHeight >= 340;
        final visualHeight = (constraints.maxHeight * 0.24).clamp(64.0, 140.0);

        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: CrowdTokens.gutter,
            vertical: CrowdTokens.s12,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0.0, constraints.maxHeight - CrowdTokens.s24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (showVisual) ...[
                  SizedBox(
                    height: visualHeight,
                    width: double.infinity,
                    child: visualBuilder!(visualHeight),
                  ),
                  const SizedBox(height: CrowdTokens.s24),
                ],
                Text(title, style: headlineStyle),
                const SizedBox(height: CrowdTokens.s12),
                Text(
                  tagline,
                  style: CrowdTokens.tileLabel.copyWith(
                    color: t.textMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (footer != null) ...[
                  const SizedBox(height: CrowdTokens.s24),
                  footer!,
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Non-blocking flashing-lights notice displayed above the final CTA.
class _SafetyNoticeCard extends StatelessWidget {
  const _SafetyNoticeCard({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(CrowdTokens.s12),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(CrowdTokens.r12),
        border: Border.all(color: t.hairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              Icons.warning_amber_rounded,
              size: 20,
              color: t.statusWarn,
            ),
          ),
          const SizedBox(width: CrowdTokens.s12),
          Expanded(
            child: Text(
              label,
              style: CrowdTokens.body.copyWith(
                color: t.text,
                fontSize: 13.5,
                height: 19 / 13.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Slide 1 visual: concentric matte Warm Signal beat rings radiating outward.
class _BeatRingsVisual extends StatelessWidget {
  const _BeatRingsVisual({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return ExcludeSemantics(
      child: Align(
        alignment: Alignment.centerLeft,
        child: CustomPaint(
          size: Size(height * 1.45, height),
          painter: _BeatRingsPainter(t),
        ),
      ),
    );
  }
}

class _BeatRingsPainter extends CustomPainter {
  const _BeatRingsPainter(this.t);

  final CrowdTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.height * 0.5, size.height * 0.5);
    final maxR = size.height * 0.48;

    final outerFill = Paint()..color = t.accentQr.withValues(alpha: 0.14);
    final midFill = Paint()..color = t.brandTeal.withValues(alpha: 0.22);
    final coreFill = Paint()..color = t.accentStart;
    final ringStroke = Paint()
      ..color = t.hairline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    canvas.drawCircle(center, maxR, outerFill);
    canvas.drawCircle(center, maxR, ringStroke);
    canvas.drawCircle(center, maxR * 0.68, midFill);
    canvas.drawCircle(center, maxR * 0.38, coreFill);

    // Three equalizer pillars next to the pulse circle.
    final barLeft = center.dx + maxR + CrowdTokens.s16;
    final barWidth = (size.height * 0.08).clamp(6.0, 10.0);
    final gap = barWidth * 0.7;
    final barHeights = [0.46, 0.78, 0.58];
    final barColors = [t.brandTeal, t.accentStart, t.accentQr];
    for (var i = 0; i < barHeights.length; i++) {
      final bh = size.height * barHeights[i];
      final x = barLeft + i * (barWidth + gap);
      final top = (size.height - bh) / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, top, barWidth, bh),
          Radius.circular(barWidth / 2),
        ),
        Paint()..color = barColors[i],
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BeatRingsPainter oldDelegate) =>
      oldDelegate.t != t;
}

/// Slide 2 visual: three hardware-matte phone outlines linked in one pulse.
class _CrowdSyncVisual extends StatelessWidget {
  const _CrowdSyncVisual({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return ExcludeSemantics(
      child: Align(
        alignment: Alignment.centerLeft,
        child: CustomPaint(
          size: Size(height * 1.75, height),
          painter: _CrowdSyncPainter(t),
        ),
      ),
    );
  }
}

class _CrowdSyncPainter extends CustomPainter {
  const _CrowdSyncPainter(this.t);

  final CrowdTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    final phoneH = size.height * 0.84;
    final phoneW = phoneH * 0.56;
    final gap = phoneW * 0.28;
    final top = (size.height - phoneH) / 2;
    final fills = [t.brandTeal, t.accentStart, t.accentQr];
    final border = Paint()
      ..color = t.hairline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    for (var i = 0; i < 3; i++) {
      final left = i * (phoneW + gap);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, phoneW, phoneH),
        const Radius.circular(CrowdTokens.r12),
      );
      canvas.drawRRect(rect, Paint()..color = t.surface);
      canvas.drawRRect(rect, border);

      final inner = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          left + 5,
          top + 5,
          phoneW - 10,
          phoneH - 10,
        ),
        const Radius.circular(CrowdTokens.r8),
      );
      canvas.drawRRect(inner, Paint()..color = fills[i]);

      // Small signal notch at the top of each lit phone.
      final dotCenter = Offset(left + phoneW / 2, top + 13);
      canvas.drawCircle(
        dotCenter,
        2.5,
        Paint()..color = t.onAccentStart.withValues(alpha: 0.9),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CrowdSyncPainter oldDelegate) =>
      oldDelegate.t != t;
}

/// Slide 3 visual: matte hardware badge pairing mic input with local privacy.
class _PrivacyBadgeVisual extends StatelessWidget {
  const _PrivacyBadgeVisual({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final boxSize = (height * 0.72).clamp(56.0, 92.0);
    return ExcludeSemantics(
      child: Align(
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: boxSize,
              height: boxSize,
              decoration: BoxDecoration(
                color: t.brandTeal,
                borderRadius: BorderRadius.circular(CrowdTokens.r16),
              ),
              child: Icon(
                Icons.mic_rounded,
                size: boxSize * 0.48,
                color: t.onAccentJoin,
              ),
            ),
            const SizedBox(width: CrowdTokens.s12),
            Container(
              width: boxSize,
              height: boxSize,
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(CrowdTokens.r16),
                border: Border.all(color: t.hairline),
              ),
              child: Icon(
                Icons.shield_rounded,
                size: boxSize * 0.44,
                color: t.statusOk,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({
    required this.count,
    required this.active,
    required this.disableAnimations,
  });

  final int count;
  final int active;
  final bool disableAnimations;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: disableAnimations ? Duration.zero : CrowdTokens.medium,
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
