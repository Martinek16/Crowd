import 'package:flutter/material.dart';
import '../../common/app_colors.dart';
import '../../common/models.dart';
import '../../common/responsive.dart';

class GroupCard extends StatelessWidget {
  final Group group;
  final VoidCallback onTap;
  final bool isRecent;

  const GroupCard({
    super.key,
    required this.group,
    required this.onTap,
    this.isRecent = false,
  });

  String get _displayCode {
    final id = group.id;
    return id.startsWith('room_') ? id.substring(5) : id;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.dp(16),
            vertical: context.dp(10),
          ),
          child: Row(
            children: [
              Container(
                height: context.dp(40),
                width: context.dp(40),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.groups_rounded,
                  color: colorScheme.primary,
                  size: context.dp(22),
                ),
              ),
              SizedBox(width: context.dp(12)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        if (group.isLocked) ...[
                          Icon(
                            Icons.lock_rounded,
                            size: context.dp(13),
                            color: AppColors.textSecondary,
                          ),
                          SizedBox(width: context.dp(5)),
                        ],
                        Expanded(
                          child: Text(
                            group.name,
                            style: TextStyle(
                              fontSize: context.sp(15),
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: context.dp(2)),
                    Text(
                      _displayCode,
                      style: TextStyle(
                        fontSize: context.sp(11),
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.5,
                        color: AppColors.textHint,
                      ),
                    ),
                  ],
                ),
              ),
              if (isRecent)
                Container(
                  margin: EdgeInsets.only(left: context.dp(8)),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'RECENT',
                    style: TextStyle(
                      fontSize: context.sp(9),
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: colorScheme.primary,
                    ),
                  ),
                )
              else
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
