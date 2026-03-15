import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../common/app_router.dart';
import '../../common/models.dart';
import '../../common/responsive.dart';
import '../settings/settings_screen.dart';
import '../settings/group_settings_screen.dart';

class VisualizerMenuModal extends StatelessWidget {
  final VoidCallback? onExit;
  final VisualizerRole role;

  const VisualizerMenuModal({
    super.key,
    this.onExit,
    this.role = VisualizerRole.solo,
  });

  static void show(
    BuildContext context, {
    VoidCallback? onExit,
    VisualizerRole role = VisualizerRole.solo,
  }) {
    HapticFeedback.mediumImpact();
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: false,
      backgroundColor: const Color(0xFFF7F4EE),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => VisualizerMenuModal(onExit: onExit, role: role),
    );
  }

  String get _title {
    switch (role) {
      case VisualizerRole.host:
        return 'Host Controls';
      case VisualizerRole.client:
        return 'Group Session';
      case VisualizerRole.solo:
        return 'Visualizer';
    }
  }

  @override
  Widget build(BuildContext context) {
    const titleColor = Color(0xFF121717);
    final colorScheme = Theme.of(context).colorScheme;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Container(
      padding: EdgeInsets.only(bottom: bottomPadding),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle bar
          Container(
            margin: const EdgeInsets.only(top: 12),
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.black26,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          // Title row with optional role badge
          Padding(
            padding: EdgeInsets.fromLTRB(context.dp(20), context.dp(20), context.dp(20), context.dp(20)),
            child: Row(
              children: [
                Text(
                  _title,
                  style: TextStyle(
                    color: titleColor,
                    fontSize: context.sp(20),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (role != VisualizerRole.solo) ...[
                  SizedBox(width: context.dp(10)),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: context.dp(10), vertical: context.dp(4)),
                    decoration: BoxDecoration(
                      color: colorScheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      role == VisualizerRole.host ? 'HOST' : 'JOINED',
                      style: TextStyle(
                        fontSize: context.sp(11),
                        fontWeight: FontWeight.w700,
                        color: colorScheme.primary,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          // Menu options
          Padding(
            padding: EdgeInsets.symmetric(horizontal: context.dp(20)),
            child: Column(
              children: [
                // Settings — primary action (FilledButton)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      Navigator.pop(context);
                      Navigator.push(context, appRoute(const SettingsScreen(returnToVisualizer: true)));
                    },
                    style: FilledButton.styleFrom(
                      minimumSize: Size(0, context.dp(54)),
                    ),
                    child: Text(
                      'Settings',
                      style: TextStyle(
                        fontSize: context.sp(16),
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ),
                // Group Setup — only for host (OutlinedButton)
                if (role == VisualizerRole.host) ...[
                  SizedBox(height: context.dp(10)),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.pop(context);
                        Navigator.push(context, appRoute(const GroupSettingsScreen(returnToVisualizer: true)));
                      },
                      style: OutlinedButton.styleFrom(
                        minimumSize: Size(0, context.dp(54)),
                        side: BorderSide(
                          color: colorScheme.primary,
                          width: 1.5,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      child: Text(
                        'Group Setup',
                        style: TextStyle(
                          color: colorScheme.primary,
                          fontSize: context.sp(16),
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ),
                ],
                SizedBox(height: context.dp(16)),
                // Exit — tertiary (TextButton)
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: () {
                      Navigator.pop(context);
                      onExit?.call();
                    },
                    style: TextButton.styleFrom(
                      minimumSize: Size(0, context.dp(50)),
                      foregroundColor: const Color(0xFF8a8a8a),
                    ),
                    child: Text(
                      'Exit',
                      style: TextStyle(
                        fontSize: context.sp(15),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                SizedBox(height: context.dp(8)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
