import 'package:flutter/material.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../common/app_colors.dart';
import '../../common/models.dart';
import '../../common/responsive.dart';

class GroupCard extends StatelessWidget {
  final Group group;
  final VoidCallback onTap;
  final bool isRecent;
  final bool isOrganized;
  final bool isPrivate;
  final Color? accentColor;

  const GroupCard({
    super.key,
    required this.group,
    required this.onTap,
    this.isRecent = false,
    this.isOrganized = false,
    this.isPrivate = false,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final accent = accentColor ?? colorScheme.primary;
    final isLive = group.isActive;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: (isOrganized || isPrivate)
                ? accent.withValues(alpha: 0.7)
                : AppColors.border,
            width: (isOrganized || isPrivate) ? 1.5 : 1.0,
          ),
          boxShadow: [
            const BoxShadow(
                color: AppColors.shadowAmbient, blurRadius: 2, offset: Offset(0, 1)),
            // A live room lifts higher than a dormant one — same ink, more travel.
            isLive
                ? const BoxShadow(
                    color: AppColors.shadowKey, blurRadius: 18, offset: Offset(0, 6))
                : const BoxShadow(
                    color: AppColors.shadowKey, blurRadius: 12, offset: Offset(0, 4)),
          ],
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.dp(14),
            vertical: context.dp(11),
          ),
          child: Row(
            children: [
              // Icon container
              Container(
                height: context.dp(44),
                width: context.dp(44),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isPrivate
                      ? Icons.lock_rounded
                      : isOrganized
                          ? Icons.confirmation_number_rounded
                          : Icons.groups_rounded,
                  color: accent,
                  size: context.dp(22),
                ),
              ),
              SizedBox(width: context.dp(12)),

              // Name + meta row
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      group.name,
                      style: TextStyle(
                        fontSize: context.sp(14),
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    SizedBox(height: context.dp(3)),
                    Row(
                      children: [
                        // PRIVATE pill badge — signals a join-by-code room that
                        // only surfaced because the guest typed its exact code.
                        if (isPrivate) ...[
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: context.dp(6),
                              vertical: context.dp(2),
                            ),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.lock_rounded,
                                  size: context.dp(9),
                                  color: accent,
                                ),
                                SizedBox(width: context.dp(3)),
                                Text(
                                  l10n.groupCardPrivate,
                                  style: TextStyle(
                                    fontSize: context.sp(9),
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.5,
                                    color: accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: context.dp(8)),
                        ],
                        // LIVE pill badge
                        if (isLive) ...[
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: context.dp(6),
                              vertical: context.dp(2),
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.success.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: context.dp(5),
                                  height: context.dp(5),
                                  decoration: const BoxDecoration(
                                    color: AppColors.success,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                SizedBox(width: context.dp(3)),
                                Text(
                                  l10n.commonLive,
                                  style: TextStyle(
                                    fontSize: context.sp(9),
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.5,
                                    color: AppColors.successDark,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: context.dp(8)),
                        ],
                        // Member count
                        if (group.memberCount > 0) ...[
                          Icon(
                            Icons.people_rounded,
                            size: context.dp(12),
                            color: AppColors.textHint,
                          ),
                          SizedBox(width: context.dp(3)),
                          Text(
                            '${group.memberCount}',
                            style: TextStyle(
                              fontSize: context.sp(12),
                              color: AppColors.textHint,
                            ),
                          ),
                          SizedBox(width: context.dp(8)),
                        ],
                        // Lock
                        if (group.isLocked)
                          Icon(
                            Icons.lock_rounded,
                            size: context.dp(11),
                            color: AppColors.textHint,
                          ),
                        // Recent label
                        if (isRecent && !isLive)
                          Text(
                            l10n.groupCardRecent,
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

              // Chevron
              Icon(
                Icons.chevron_right_rounded,
                size: context.dp(20),
                color: AppColors.textHint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
