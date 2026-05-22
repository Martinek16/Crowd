import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../common/app_colors.dart';

/// One-time prompt asking the user to exempt Crowd from Android battery
/// optimization (Doze mode). Without the exemption the OS aggressively
/// throttles the foreground service after ~30 minutes, killing the
/// microphone stream mid-session.
///
/// No-op on iOS (Apple manages background audio differently and the
/// permission concept does not exist).
///
/// Behaviour:
///   - Skipped if already granted
///   - Skipped if user previously tapped "Not now" (persisted flag)
///   - Shown at most once per install; user can re-enable from Settings
class BatteryOptimizationPrompt {
  static const _dismissedKey = 'battery_opt_prompt_dismissed';

  /// Show the prompt if appropriate. Safe to call on every session start —
  /// guards short-circuit it after the first acknowledgement.
  ///
  /// Returns true if the prompt was shown (regardless of outcome), false
  /// if it was skipped.
  static Future<bool> maybeShow(BuildContext context) async {
    if (!Platform.isAndroid) return false;

    // Fast path: already granted → nothing to do.
    final status = await Permission.ignoreBatteryOptimizations.status;
    if (status.isGranted) return false;

    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_dismissedKey) ?? false) return false;

    if (!context.mounted) return false;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const _BatteryOptimizationSheet(),
    );
    return true;
  }
}

class _BatteryOptimizationSheet extends StatelessWidget {
  const _BatteryOptimizationSheet();

  Future<void> _allow(BuildContext context) async {
    // Persist dismissal first so we don't re-prompt if the user accepts.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(BatteryOptimizationPrompt._dismissedKey, true);
    await Permission.ignoreBatteryOptimizations.request();
    if (context.mounted) Navigator.of(context).pop();
  }

  Future<void> _skip(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(BatteryOptimizationPrompt._dismissedKey, true);
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 20, 24, 20 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Pill handle
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 18),
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.brand.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.battery_charging_full_rounded,
                  color: AppColors.brand,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Text(
                  'Keep the show running',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'Android may pause Crowd in the background to save battery, '
            'cutting the light show short. Allow background activity so '
            'the visualiser keeps running for the full event.',
            style: TextStyle(
              fontSize: 14,
              color: AppColors.textSecondary,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 22),
          FilledButton(
            onPressed: () => _allow(context),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            child: const Text(
              'Allow background activity',
              style:
                  TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => _skip(context),
            style: TextButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
            ),
            child: const Text(
              'Not now',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
