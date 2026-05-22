import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../app/di.dart';
import '../../../common/app_colors.dart';
import '../../../common/responsive.dart';

class HomeHeader extends ConsumerWidget {
  const HomeHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showBeta = ref.watch(analyticsOptInProvider);
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.brandDeep, AppColors.brand, AppColors.brandMid],
            stops: [0.0, 0.5, 1.0],
          ).createShader(bounds),
          blendMode: BlendMode.srcIn,
          child: Text(
            'Crowd',
            textAlign: TextAlign.center,
            style: GoogleFonts.oswald(
              fontSize: context.sp(90),
              fontWeight: FontWeight.w800,
              letterSpacing: -1.0,
              color: Colors.white,
            ),
          ),
        ),
        if (showBeta)
          Positioned(
            right: -context.dp(4),
            bottom: context.dp(14),
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: context.dp(10),
                vertical: context.dp(4),
              ),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.brandDeep, AppColors.brandLight],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(context.dp(20)),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.brand.withValues(alpha: 0.55),
                    blurRadius: 12,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: Text(
                'BETA',
                style: GoogleFonts.oswald(
                  color: Colors.white,
                  fontSize: context.sp(11),
                  fontWeight: FontWeight.w600,
                  letterSpacing: 2.5,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
