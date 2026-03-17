import 'package:flutter/material.dart';
import '../../common/app_colors.dart';
import '../../common/models.dart';
import '../../common/responsive.dart';

class GroupCard extends StatelessWidget {
  final Group group;
  final VoidCallback onTap;
  final bool isRecent;
  final bool isOrganized;

  const GroupCard({
    super.key,
    required this.group,
    required this.onTap,
    this.isRecent = false,
    this.isOrganized = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isOrganized
                ? colorScheme.primary.withValues(alpha: 0.7)
                : AppColors.border,
            width: isOrganized ? 1.5 : 1.0,
          ),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.dp(16),
            vertical: context.dp(12),
          ),
          child: Row(
            children: [
              // Icon
              Container(
                height: context.dp(42),
                width: context.dp(42),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(
                    alpha: isOrganized ? 0.15 : 0.08,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isOrganized
                      ? Icons.confirmation_number_rounded
                      : Icons.groups_rounded,
                  color: colorScheme.primary,
                  size: context.dp(22),
                ),
              ),
              SizedBox(width: context.dp(12)),

              // Name + status row
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      group.name,
                      style: TextStyle(
                        fontSize: context.sp(15),
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Row(
                      children: [
                        // LIVE indicator
                        if (group.isActive) ...[
                          Container(
                            width: context.dp(7),
                            height: context.dp(7),
                            decoration: const BoxDecoration(
                              color: Color(0xFF22C55E),
                              shape: BoxShape.circle,
                            ),
                          ),
                          SizedBox(width: context.dp(4)),
                          Text(
                            'LIVE',
                            style: TextStyle(
                              fontSize: context.sp(10),
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.5,
                              color: const Color(0xFF16A34A),
                            ),
                          ),
                          SizedBox(width: context.dp(10)),
                        ],
                        // Member count
                        if (group.memberCount > 0) ...[
                          Icon(
                            Icons.people_rounded,
                            size: context.dp(12),
                            color: AppColors.textHint,
                          ),
                          SizedBox(width: context.dp(4)),
                          Text(
                            '${group.memberCount}',
                            style: TextStyle(
                              fontSize: context.sp(12),
                              color: AppColors.textHint,
                            ),
                          ),
                          SizedBox(width: context.dp(8)),
                        ],
                        // Lock icon — right of member count
                        if (group.isLocked)
                          Icon(
                            Icons.lock_rounded,
                            size: context.dp(12),
                            color: AppColors.textHint,
                          ),
                        // Recent label (no live data)
                        if (isRecent && !group.isActive)
                          Text(
                            'RECENT',
                            style: TextStyle(
                              fontSize: context.sp(10),
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.5,
                              color: AppColors.textHint,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              // Arrow
              Icon(
                Icons.arrow_forward_ios_rounded,
                size: context.dp(13),
                color: AppColors.textHint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
