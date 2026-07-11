import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
            style: TextStyle(fontFamily: 'Oswald',
              fontSize: context.sp(90),
              fontWeight: FontWeight.w800,
              letterSpacing: -1.0,
              height: 1.0,
              color: Colors.white,
            ),
          ),
        ),
        if (showBeta)
          Positioned(
            right: context.dp(22),
            top: context.dp(17),
            child: Text(
              'BETA',
              style: TextStyle(fontFamily: 'Oswald',
                color: AppColors.brand,
                fontSize: context.sp(11),
                fontWeight: FontWeight.w800,
                letterSpacing: 2.5,
              ),
            ),
          ),
      ],
    );
  }
}
