import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../common/app_colors.dart';
import '../../../common/responsive.dart';

class StartButton extends StatefulWidget {
  final VoidCallback onTap;

  const StartButton({
    super.key,
    required this.onTap,
  });

  @override
  State<StartButton> createState() => _StartButtonState();
}

class _StartButtonState extends State<StartButton> {
  double _scale = 1.0;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Start Light Show',
      child: GestureDetector(
      onTap: widget.onTap,
      onTapDown: (_) => setState(() => _scale = 0.97),
      onTapUp: (_) => setState(() => _scale = 1.0),
      onTapCancel: () => setState(() => _scale = 1.0),
      child: AnimatedScale(
        scale: _scale,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.brand,
            borderRadius: BorderRadius.circular(context.dp(16)),
            boxShadow: [
              BoxShadow(
                color: AppColors.brand.withValues(alpha: 0.2),
                blurRadius: context.dp(24),
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(context.dp(16)),
                ),
                child: const AspectRatio(
                  aspectRatio: 16 / 7,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          AppColors.brandDeep,
                          AppColors.brandMid,
                          AppColors.brandLight,
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: context.dp(18),
                  vertical: context.dp(18),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Start Light Show',
                          style: GoogleFonts.roboto(
                            color: Colors.white,
                            fontSize: context.sp(20),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: context.dp(6)),
                        Text(
                          'Turn music into color',
                          style: GoogleFonts.roboto(
                            color: Colors.white,
                            fontSize: context.sp(13),
                          ),
                        ),
                      ],
                    ),
                    Container(
                      height: context.dp(46),
                      width: context.dp(46),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: context.dp(28),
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
    );
  }
}
