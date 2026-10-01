import 'package:flutter/material.dart';
import '../../common/app_colors.dart';
import '../../common/responsive.dart';

/// Minimalist onboarding shown only on the very first launch.
///
/// Two typography-first panels. No icons, no pill buttons — sharp edges,
/// lots of whitespace, the brand colour used as a single accent. The CTA
/// pops the route, returning control to StartupScreen which immediately
/// triggers the microphone permission prompt — so the system prompt lands
/// in the exact context the second panel just set up.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _controller = PageController();
  int _index = 0;

  static const List<_Panel> _panels = [
    _Panel(
      eyebrow: '01',
      title: 'Sound,\nseen.',
      body: 'Crowd turns whatever you\u2019re listening to\ninto a live, reactive visual.',
    ),
    _Panel(
      eyebrow: '02',
      title: 'One\npermission.',
      body: 'We listen through the mic. Audio never leaves\nyour device. Tap below to grant access.',
    ),
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _finish() {
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  void _next() {
    if (_index >= _panels.length - 1) {
      _finish();
      return;
    }
    _controller.nextPage(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _index == _panels.length - 1;
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Column(
          children: [
            // Top bar — page counter on the left, Skip on the right
            Padding(
              padding: EdgeInsets.fromLTRB(
                context.dp(28),
                context.dp(20),
                context.dp(20),
                0,
              ),
              child: Row(
                children: [
                  Text(
                    '${_index + 1} / ${_panels.length}',
                    style: TextStyle(
                      fontSize: context.sp(12),
                      letterSpacing: 1.5,
                      color: AppColors.textSubtle,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Spacer(),
                  AnimatedOpacity(
                    opacity: isLast ? 0.0 : 1.0,
                    duration: const Duration(milliseconds: 160),
                    child: TextButton(
                      onPressed: isLast ? null : _finish,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.symmetric(
                          horizontal: context.dp(12),
                          vertical: context.dp(8),
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        'Skip',
                        style: TextStyle(
                          fontSize: context.sp(13),
                          letterSpacing: 1.2,
                          color: AppColors.textBody,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _panels.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (_, i) => _PanelView(panel: _panels[i]),
              ),
            ),
            // CTA — sharp-edged, full-width, no rounding
            Padding(
              padding: EdgeInsets.fromLTRB(
                context.dp(28),
                context.dp(8),
                context.dp(28),
                context.dp(28),
              ),
              child: _BottomBar(
                isLast: isLast,
                onTap: _next,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Panel {
  final String eyebrow;
  final String title;
  final String body;
  const _Panel({
    required this.eyebrow,
    required this.title,
    required this.body,
  });
}

class _PanelView extends StatelessWidget {
  final _Panel panel;
  const _PanelView({required this.panel});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.dp(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Single accent bar — replaces the icon
          Container(
            width: context.dp(48),
            height: 2,
            color: AppColors.accent,
          ),
          SizedBox(height: context.dp(24)),
          Text(
            panel.title,
            style: TextStyle(
              fontSize: context.sp(40),
              height: 1.05,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              color: AppColors.textBody,
            ),
          ),
          SizedBox(height: context.dp(20)),
          Text(
            panel.body,
            style: TextStyle(
              fontSize: context.sp(15),
              height: 1.5,
              color: AppColors.textSubtle,
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final bool isLast;
  final VoidCallback onTap;
  const _BottomBar({required this.isLast, required this.onTap});

  @override
  Widget build(BuildContext context) {
    // Sharp-edged button: black fill, no rounding, uppercase wide-tracked label.
    // On the final panel the CTA flips to brand accent to signal commitment.
    final fill = isLast ? AppColors.accent : AppColors.textBody;
    return Material(
      color: fill,
      borderRadius: BorderRadius.zero,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: context.dp(56),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                isLast ? 'GRANT MIC ACCESS' : 'NEXT',
                style: TextStyle(
                  fontSize: context.sp(13),
                  fontWeight: FontWeight.w600,
                  letterSpacing: 2.5,
                  color: AppColors.surface,
                ),
              ),
              SizedBox(width: context.dp(10)),
              Icon(
                Icons.arrow_forward,
                size: context.sp(16),
                color: AppColors.surface,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
