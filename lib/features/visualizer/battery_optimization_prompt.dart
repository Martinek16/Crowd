import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../common/crowd_tokens.dart';
import '../home/widgets/home_pages.dart';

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
///   - Shown at most once per install, however it is closed — the button, a
///     swipe or a barrier tap. Only "Not now" and "Allow" used to count, so a
///     swipe brought the sheet back at the start of every show.
///
/// Drawn in [CrowdTokens] with the copy in the ARBs (2026-09-30); it was the
/// old brand's white sheet with English hardcoded into it.
class BatteryOptimizationPrompt {
  static const _dismissedKey = 'battery_opt_prompt_dismissed';

  /// Show the prompt if appropriate. Safe to call on every session start —
  /// guards short-circuit it after the first showing.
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
    await prefs.setBool(_dismissedKey, true);

    if (!context.mounted) return false;
    final t = CrowdTokens.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: CrowdTokens.maxSheetWidth),
      backgroundColor: t.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(CrowdTokens.r16),
        ),
      ),
      builder: (_) => const _BatteryOptimizationSheet(),
    );
    return true;
  }
}

class _BatteryOptimizationSheet extends StatelessWidget {
  const _BatteryOptimizationSheet();

  Future<void> _allow(BuildContext context) async {
    await Permission.ignoreBatteryOptimizations.request();
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(CrowdTokens.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.battery_charging_full_rounded,
                  color: t.text,
                  size: 24,
                ),
                const SizedBox(width: CrowdTokens.s12),
                Expanded(
                  child: Text(
                    l10n.batteryTitle,
                    style: CrowdTokens.tileTitle.copyWith(color: t.text),
                  ),
                ),
              ],
            ),
            const SizedBox(height: CrowdTokens.s12),
            Text(
              l10n.batteryBody,
              style: CrowdTokens.body.copyWith(color: t.textMuted),
            ),
            const SizedBox(height: CrowdTokens.s24),
            Row(
              children: [
                Expanded(
                  child: SubpageButton(
                    label: l10n.betaSkip,
                    fillColor: t.optionCard,
                    onFillColor: t.text,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ),
                const SizedBox(width: CrowdTokens.s8),
                Expanded(
                  flex: 2,
                  child: SubpageButton(
                    label: l10n.batteryAllow,
                    fillColor: t.accentStart,
                    onFillColor: t.onAccentStart,
                    onTap: () => _allow(context),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
