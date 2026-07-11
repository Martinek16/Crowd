import 'package:flutter/material.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../common/app_colors.dart';

/// First-launch presentation.
///
/// Three slides — what the app does, then the mic ask. Minimal copy, single
/// brand colour, no amber. The photosensitivity acknowledgement is folded
/// into the final slide as a small inline checkbox (Apple / Google policy
/// still requires an explicit safety ack before the mic prompt).
class OnboardingSheet extends StatefulWidget {
  const OnboardingSheet({super.key});

  static Future<void> show(BuildContext context) {
    return Navigator.of(context).push(
      PageRouteBuilder(
        opaque: true,
        pageBuilder: (_, _, _) => const OnboardingSheet(),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
        transitionDuration: const Duration(milliseconds: 220),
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
    if (_page < _pageCount - 1) {
      _controller.nextPage(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    } else {
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const SizedBox(height: 12),

            Expanded(
              child: PageView(
                controller: _controller,
                physics: _canAdvance
                    ? const PageScrollPhysics()
                    : const NeverScrollableScrollPhysics(),
                onPageChanged: (i) => setState(() => _page = i),
                children: [
                  _SlideSoundSeen(
                    title: l10n.onboardingSlide1Title,
                    tagline: l10n.onboardingSlide1Tagline,
                  ),
                  _SlideBeat(
                    title: l10n.onboardingSlide2Title,
                    tagline: l10n.onboardingSlide2Tagline,
                  ),
                  _SlideReady(
                    title: l10n.onboardingSlide3Title,
                    tagline: l10n.onboardingSlide3Tagline,
                    ackLabel: l10n.onboardingPhotoAck,
                    acknowledged: _photoAck,
                    onChanged: (v) => setState(() => _photoAck = v),
                  ),
                ],
              ),
            ),

            // Dots
            Padding(
              padding: const EdgeInsets.only(bottom: 18, top: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(_pageCount, (i) {
                  final active = i == _page;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: active ? 22 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: active
                          ? AppColors.brand
                          : AppColors.brand.withValues(alpha: 0.20),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  );
                }),
              ),
            ),

            Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, 20 + bottom),
              child: _CtaButton(
                label: _isLastPage ? l10n.onboardingGrantMic : l10n.actionContinue,
                enabled: _canAdvance,
                accent: _isLastPage,
                onTap: _next,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── On-brand CTA — gradient on final step, scale-on-tap ─────────────────────

class _CtaButton extends StatefulWidget {
  final String label;
  final bool enabled;
  final bool accent;
  final VoidCallback onTap;
  const _CtaButton({
    required this.label,
    required this.enabled,
    required this.accent,
    required this.onTap,
  });

  @override
  State<_CtaButton> createState() => _CtaButtonState();
}

class _CtaButtonState extends State<_CtaButton> {
  double _scale = 1.0;

  @override
  Widget build(BuildContext context) {
    final disabled = !widget.enabled;
    final useGradient = widget.accent && !disabled;
    final flat = disabled
        ? AppColors.brand.withValues(alpha: 0.30)
        : AppColors.brand;

    return GestureDetector(
      onTap: disabled ? null : widget.onTap,
      onTapDown:
          disabled ? null : (_) => setState(() => _scale = 0.97),
      onTapUp: disabled ? null : (_) => setState(() => _scale = 1.0),
      onTapCancel:
          disabled ? null : () => setState(() => _scale = 1.0),
      child: AnimatedScale(
        scale: _scale,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: Container(
          height: 58,
          decoration: BoxDecoration(
            gradient: useGradient
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      AppColors.brandDeep,
                      AppColors.brand,
                      AppColors.brandMid,
                    ],
                    stops: [0.0, 0.5, 1.0],
                  )
                : null,
            color: useGradient ? null : flat,
            borderRadius: BorderRadius.circular(16),
            boxShadow: disabled
                ? null
                : [
                    BoxShadow(
                      color: AppColors.brand.withValues(alpha: 0.22),
                      blurRadius: 24,
                      offset: const Offset(0, 12),
                    ),
                  ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                widget.label,
                style: const TextStyle(fontFamily: 'Roboto',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 10),
              const Icon(Icons.arrow_forward_rounded,
                  size: 20, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Shared display title (Oswald + brand gradient ShaderMask) ───────────────

class _DisplayTitle extends StatelessWidget {
  final String text;
  const _DisplayTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          AppColors.brandDeep,
          AppColors.brand,
          AppColors.brandMid,
        ],
        stops: [0.0, 0.5, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.srcIn,
      child: Text(
        text,
        style: const TextStyle(fontFamily: 'Oswald',
          fontSize: 64,
          height: 1.0,
          fontWeight: FontWeight.w700,
          letterSpacing: -1.2,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _Tagline extends StatelessWidget {
  final String text;
  const _Tagline(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(fontFamily: 'Roboto',
        fontSize: 17,
        height: 1.3,
        fontWeight: FontWeight.w400,
        color: AppColors.textSecondary,
      ),
    );
  }
}

class _AccentBar extends StatelessWidget {
  const _AccentBar();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56,
      height: 4,
      decoration: BoxDecoration(
        color: AppColors.brand,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}

// ── Slide 1 ─────────────────────────────────────────────────────────────────

class _SlideSoundSeen extends StatelessWidget {
  final String title;
  final String tagline;
  const _SlideSoundSeen({required this.title, required this.tagline});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const _AccentBar(),
          const SizedBox(height: 26),
          _DisplayTitle(title),
          const SizedBox(height: 18),
          _Tagline(tagline),
        ],
      ),
    );
  }
}

// ── Slide 2 ─────────────────────────────────────────────────────────────────

class _SlideBeat extends StatelessWidget {
  final String title;
  final String tagline;
  const _SlideBeat({required this.title, required this.tagline});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const _AccentBar(),
          const SizedBox(height: 26),
          _DisplayTitle(title),
          const SizedBox(height: 18),
          _Tagline(tagline),
        ],
      ),
    );
  }
}

// ── Slide 3: Ready — mic ask + inline safety checkbox ───────────────────────

class _SlideReady extends StatelessWidget {
  final String title;
  final String tagline;
  final String ackLabel;
  final bool acknowledged;
  final ValueChanged<bool> onChanged;
  const _SlideReady({
    required this.title,
    required this.tagline,
    required this.ackLabel,
    required this.acknowledged,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const _AccentBar(),
          const SizedBox(height: 26),
          _DisplayTitle(title),
          const SizedBox(height: 18),
          _Tagline(tagline),
          const SizedBox(height: 32),
          InkWell(
            onTap: () => onChanged(!acknowledged),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: acknowledged
                          ? AppColors.brand
                          : Colors.transparent,
                      border: Border.all(
                        color: acknowledged
                            ? AppColors.brand
                            : AppColors.textSecondary
                                .withValues(alpha: 0.6),
                        width: 1.5,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: acknowledged
                        ? const Icon(Icons.check_rounded,
                            size: 18, color: Colors.white)
                        : null,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      ackLabel,
                      style: const TextStyle(fontFamily: 'Roboto',
                        fontSize: 14,
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
