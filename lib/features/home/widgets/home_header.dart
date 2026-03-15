import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/di.dart';
import '../../../common/responsive.dart';

class HomeHeader extends ConsumerWidget {
  const HomeHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final showBeta = ref.watch(analyticsOptInProvider);
    const titleColor = Color(0xFF121717);

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          height: context.dp(60),
          width: context.dp(60),
          decoration: BoxDecoration(
            color: colorScheme.primary,
            borderRadius: BorderRadius.circular(context.dp(16)),
            boxShadow: [
              BoxShadow(
                color: colorScheme.primary.withValues(alpha: 0.22),
                blurRadius: context.dp(24),
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Center(
            child: Image.asset(
              'assets/icons/transparent/android_launcher_48x48.png',
              width: context.dp(55),
              height: context.dp(55),
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) {
                return Icon(
                  Icons.music_note,
                  size: context.dp(40),
                  color: Colors.white,
                );
              },
            ),
          ),
        ),
        SizedBox(width: context.dp(12)),
        Stack(
          clipBehavior: Clip.none,
          children: [
            Text(
              'Crowd',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: context.sp(42),
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: titleColor,
              ),
            ),
            if (showBeta)
              Positioned(
                right: -context.dp(2),
                top: -context.dp(8),
                child: Transform.rotate(
                  angle: 0.22,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.dp(5),
                      vertical: context.dp(2),
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1FA2AD),
                      borderRadius: BorderRadius.circular(context.dp(3)),
                    ),
                    child: Text(
                      'BETA',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: context.sp(8),
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
