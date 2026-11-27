import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../audio/latency_calibration.dart';
import '../../common/crowd_tokens.dart';
import '../../core/permissions_service.dart';
import '../home/widgets/home_pages.dart';

/// First-launch presentation.
///
/// Plain words, no motion (owner, 2026-10-02 — recordings go here later):
/// what the app does, how phones join each other, the mic ask, and on Android
/// one optional sound step. The photosensitivity acknowledgement sits on the
/// mic slide as an inline checkbox (Apple / Google policy requires an explicit
/// safety ack before the mic prompt), and that slide's button asks for the
/// mic itself.
///
/// The sound step is the speaker-timing measurement the Audio page runs: a few
/// clicks, measured. It is skippable and Android-only (`calibrateLatency`
/// exists only in the Android plugin), and it needs the mic, so a denied mic
/// skips it.
///
/// Drawn in [CrowdTokens], like every other surface since the 2026-09 redesign:
/// the sand canvas, the wordmark where Startup and Home pin it, Geist, and the
/// terracotta Start button as the one call to action.
///
/// The route cannot be popped. A back gesture steps to the previous slide and
/// does nothing on the first: leaving any other way skipped the safety ack and
/// went straight to the mic prompt.
class OnboardingSheet extends StatefulWidget {
  const OnboardingSheet({super.key, this.soundStep, this.askMic});

  /// Whether the sound step is offered. Null means "on Android"; a test sets
  /// it so the flow does not depend on the host OS.
  final bool? soundStep;

  /// The mic request. Null means [PermissionsService.ensureMic]; a test
  /// answers it without a platform.
  final Future<bool> Function(BuildContext context)? askMic;

  /// Completes when the user has passed the last slide — the only way out.
  static Future<void> show(
    BuildContext context, {
    bool? soundStep,
    Future<bool> Function(BuildContext context)? askMic,
  }) {
    return Navigator.of(context).push(
      PageRouteBuilder(
        opaque: true,
        pageBuilder: (_, _, _) =>
            OnboardingSheet(soundStep: soundStep, askMic: askMic),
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

  late final bool _soundStep = widget.soundStep ?? Platform.isAndroid;

  static const int _micPage = 2;
  static const int _soundPage = 3;
  int get _pageCount => _soundStep ? 4 : 3;

  bool get _onMic => _page == _micPage;
  bool get _onSound => _page == _soundPage;
  bool get _canAdvance => !_onMic || _photoAck;

  // The sound step's run.
  bool _calRunning = false;
  bool _calDone = false;
  String? _calFailure;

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
      final granted = await ask(context);
      if (!mounted) return;
      // The sound step listens, so without the mic there is nothing to offer.
      if (granted && _soundStep) {
        _goTo(_soundPage);
      } else {
        _finish();
      }
    } else if (_onSound) {
      if (_calDone) {
        _finish();
      } else {
        await _measure();
      }
    } else {
      _goTo(_page + 1);
    }
  }

  Future<void> _measure() async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _calRunning = true;
      _calFailure = null;
    });
    String? failure;
    try {
      final s = await LatencyCalibrator.run();
      // Kept the way the Audio page keeps it: a usable median is worth saving
      // even when the clicks disagreed a little.
      if (s.ok || s.spreadOnlyFailure) await LatencyCalibrationStore.save(s);
      if (!s.ok) {
        failure = s.spreadOnlyFailure
            ? l10n.latencyCalNoisy
            : l10n.latencyCalFailNoSignal;
      }
    } on PlatformException catch (e) {
      failure = latencyCalFailureText(l10n, e.message ?? e.code);
    } catch (_) {
      failure = l10n.latencyCalFailed;
    }
    if (!mounted) return;
    setState(() {
      _calRunning = false;
      _calDone = failure == null;
      _calFailure = failure;
    });
  }

  void _back() {
    if (_page == 0 || _calRunning) return;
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
              // The wordmark on the inset Startup and Home pin it at, so the
              // splash, this page and Home read as one surface.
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
                  // Swiping only between the two plain slides: past them the
                  // buttons do something (ask for the mic, measure), and a
                  // swipe must not skip that.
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
                    if (_soundStep)
                      _Slide(
                        title: l10n.onboardingSoundTitle,
                        tagline: l10n.onboardingSoundTagline,
                        footer: _CalStatus(
                          running: _calRunning,
                          done: _calDone,
                          failure: _calFailure,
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
                    // The same terracotta as Home's Start card and Setup's
                    // Start button: the one way forward on each screen.
                    SubpageButton(
                      label: _onMic
                          ? l10n.onboardingGrantMic
                          : _onSound && !_calDone
                          ? l10n.latencyCalCta
                          : l10n.actionContinue,
                      fillColor: t.accentStart,
                      onFillColor: t.onAccentStart,
                      busy: _calRunning,
                      onTap: _canAdvance && !_calRunning ? _next : null,
                    ),
                    // The way past the sound step, there until it is done: it
                    // is an offer, not a gate.
                    if (_onSound && !_calDone)
                      TextButton(
                        onPressed: _calRunning ? null : _finish,
                        child: Text(
                          l10n.actionSkip,
                          style: CrowdTokens.body.copyWith(
                            color: t.textMuted,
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

/// The sound step's one line: listening, saved, or what to change.
class _CalStatus extends StatelessWidget {
  const _CalStatus({
    required this.running,
    required this.done,
    required this.failure,
  });

  final bool running;
  final bool done;
  final String? failure;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final String? text;
    final Color colour;
    if (running) {
      (text, colour) = (l10n.latencyCalRunning, t.textMuted);
    } else if (done) {
      (text, colour) = (l10n.latencyCalGood, t.accentJoin);
    } else {
      (text, colour) = (failure, t.error);
    }
    if (text == null) return const SizedBox.shrink();
    return Text(text, style: CrowdTokens.body.copyWith(color: colour));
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
