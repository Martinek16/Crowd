import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../app/di.dart';
import '../../../common/app_colors.dart';
import '../../../common/responsive.dart';
import '../../../core/analytics.dart';
import '../../../core/app_info.dart';
import '../../../core/beta_telemetry_service.dart';
import '../../../core/device_param_store.dart';
import '../../../core/supabase_service.dart';
import 'feedback_sheet.dart';

class PrivacySheet extends ConsumerStatefulWidget {
  const PrivacySheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => const PrivacySheet(),
    );
  }

  @override
  ConsumerState<PrivacySheet> createState() => _PrivacySheetState();
}

class _PrivacySheetState extends ConsumerState<PrivacySheet> {
  late final TapGestureRecognizer _settingsRecognizer;
  late final TapGestureRecognizer _websiteRecognizer;

  @override
  void initState() {
    super.initState();
    _settingsRecognizer = TapGestureRecognizer()..onTap = openAppSettings;
    _websiteRecognizer = TapGestureRecognizer()
      ..onTap = () => launchUrl(
            Uri.parse('https://crowdapp.live'),
            mode: LaunchMode.externalApplication,
          );
  }

  @override
  void dispose() {
    _settingsRecognizer.dispose();
    _websiteRecognizer.dispose();
    super.dispose();
  }

  Future<void> _resetAudioLearning() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset audio learning?'),
        content: const Text(
          'The app learns your phone\'s microphone and venue acoustics after '
          'each session. Resetting returns beat detection to factory defaults '
          'and the learner will start over from the next session.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await DeviceParamStore.reset();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Audio learning reset to defaults.')),
    );
  }

  void _openFeedback() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => FeedbackSheet(
        appVersion: AppInfo.version,
        sessionId: Analytics.currentSessionId.isNotEmpty
            ? Analytics.currentSessionId
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final optIn = ref.watch(analyticsOptInProvider);
    const titleColor = AppColors.textPrimary;
    const subtitleColor = Color(0xFF5E6B73);
    final screenHeight = MediaQuery.of(context).size.height;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: screenHeight * 0.9),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle bar
          Container(
            margin: EdgeInsets.only(top: context.dp(12)),
            width: context.dp(36),
            height: context.dp(4),
            decoration: BoxDecoration(
              color: Colors.black26,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          // Scrollable content
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                  context.dp(20), context.dp(16), context.dp(20), 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Text(
                      'Privacy Policy',
                      style: TextStyle(
                        color: titleColor,
                        fontSize: context.sp(20),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  SizedBox(height: context.dp(16)),

                  _buildSectionHeader(context, 'Permissions & Hardware Use'),
                  SizedBox(height: context.dp(4)),

                  _buildSection(context, 'Microphone',
                    'Analyses music in real time to drive the light show. '
                    'Everything stays on your device — audio is never recorded, '
                    'saved, or sent anywhere.',
                  ),
                  SizedBox(height: context.dp(10)),
                  _buildSection(context, 'Camera',
                    'Only used to scan QR codes when joining a group. '
                    'No photos or video are stored or transmitted.',
                  ),
                  SizedBox(height: context.dp(10)),
                  _buildSection(context, 'Photo Library',
                    'Accessed only when you choose to set an event image from '
                    'your gallery. The selected photo is stored locally — '
                    'never uploaded to any server.',
                  ),
                  SizedBox(height: context.dp(10)),
                  _buildSection(context, 'Flashlight',
                    'Activated for visual flash effects while a show is running. '
                    'No data is accessed.',
                  ),
                  SizedBox(height: context.dp(10)),
                  _buildSection(context, 'Nearby Devices & Location',
                    'Used to discover and connect directly to nearby phones in '
                    'Group Mode via Wi-Fi Aware and Bluetooth — no internet or '
                    'router required. On some Android versions, location '
                    'permission is required for Bluetooth/Wi-Fi scanning. '
                    'Your actual location is never accessed or stored.',
                  ),
                  SizedBox(height: context.dp(10)),
                  _buildSection(context, 'Local Network',
                    'Group Mode sends beat-sync packets (tempo, frequency data) '
                    'directly between phones on the local network. '
                    'No personal data is included. Traffic never reaches the internet.',
                  ),

                  SizedBox(height: context.dp(20)),
                  _buildSectionHeader(context, 'Data & Analytics'),
                  SizedBox(height: context.dp(4)),

                  _buildSection(context, 'Local Storage',
                    'Only your app preferences (palette, effect style) are saved '
                    'on your device. Nothing is uploaded to a server.',
                  ),
                  SizedBox(height: context.dp(10)),
                  _buildSection(context, 'Anonymous Analytics (optional)',
                    'If you opt in below, anonymous crash reports and usage events '
                    'are sent to help improve the app. No personal data, audio, or '
                    'device identifiers are included. Processed by PostHog '
                    '(GDPR-compliant). Opt out any time.',
                  ),
                  SizedBox(height: context.dp(10)),
                  _buildSection(context, 'No Ads, No Data Selling',
                    'Crowd contains no ads and never sells or shares data '
                    'with third parties.',
                  ),

                  SizedBox(height: context.dp(20)),
                  _buildSectionHeader(context, 'Your Rights'),
                  SizedBox(height: context.dp(4)),

                  _buildSection(context, "Children's Privacy",
                    'No personal data is collected from any user, making the '
                    'app safe for all ages. We do not knowingly target children under 13.',
                  ),
                  SizedBox(height: context.dp(10)),
                  _buildSection(context, 'Data Deletion',
                    'Uninstalling the app removes all local preferences. '
                    'If you opted into analytics, email us to request deletion '
                    'of any associated records.',
                  ),

                  SizedBox(height: context.dp(14)),
                  // Your choices
                  Text(
                    'Your choices',
                    style: TextStyle(
                      fontSize: context.sp(14),
                      fontWeight: FontWeight.w600,
                      color: titleColor,
                    ),
                  ),
                  SizedBox(height: context.dp(1)),
                  RichText(
                    text: TextSpan(
                      style: TextStyle(
                        fontSize: context.sp(12),
                        height: 1.4,
                        color: subtitleColor,
                      ),
                      children: [
                        const TextSpan(
                          text: 'You can revoke any permission at any time in your ',
                        ),
                        TextSpan(
                          text: 'device settings',
                          style: const TextStyle(
                            color: AppColors.brand,
                            fontWeight: FontWeight.bold,
                            decoration: TextDecoration.underline,
                            decorationColor: AppColors.brand,
                            decorationThickness: 1.5,
                          ),
                          recognizer: _settingsRecognizer,
                        ),
                        const TextSpan(
                          text: '. The app works in solo mode without microphone access.',
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: context.dp(12)),
                  _buildSection(context, 'Contact',
                    'Questions about this policy? Use the feedback button below or visit crowdapp.live.',
                  ),
                  SizedBox(height: context.dp(14)),
                  Center(
                    child: RichText(
                      text: TextSpan(
                        style: TextStyle(
                          fontSize: context.sp(12),
                          color: subtitleColor,
                        ),
                        children: [
                          const TextSpan(text: 'More at '),
                          TextSpan(
                            text: 'crowdapp.live',
                            style: const TextStyle(
                              color: AppColors.brand,
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.underline,
                              decorationColor: AppColors.brand,
                            ),
                            recognizer: _websiteRecognizer,
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: context.dp(20)),
                  // Beta improvement toggle
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(context.dp(14)),
                      border: Border.all(color: const Color(0xFFE5E0D8)),
                    ),
                    padding: EdgeInsets.symmetric(
                      horizontal: context.dp(16),
                      vertical: context.dp(14),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Text(
                                    'Help improve Crowd',
                                    style: TextStyle(
                                      fontSize: context.sp(13),
                                      fontWeight: FontWeight.w600,
                                      color: titleColor,
                                    ),
                                  ),
                                  SizedBox(width: context.dp(7)),
                                  Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: context.dp(5),
                                      vertical: context.dp(2),
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.brand
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      'BETA',
                                      style: TextStyle(
                                        fontSize: context.sp(9),
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.8,
                                        color: AppColors.brand,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: context.dp(4)),
                              Text(
                                'Help improve beat detection and app stability '
                                'with anonymous crash reports — no personal data, ever.',
                                style: TextStyle(
                                  fontSize: context.sp(11),
                                  height: 1.4,
                                  color: subtitleColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: context.dp(8)),
                        Switch.adaptive(
                            value: optIn,
                            activeTrackColor: AppColors.brand,
                            onChanged: (v) {
                              unawaited(ref
                                  .read(sharedPreferencesProvider)
                                  .setBool('analytics_opt_in', v));
                              ref.read(analyticsOptInProvider.notifier).state =
                                  v;
                              Analytics.setOptIn(v);
                              BetaTelemetryService.setOptIn(v);
                              if (v) {
                                unawaited(SupabaseService.upsertBetaTester(
                                  appVersion: AppInfo.version,
                                ));
                              }
                            },
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: context.dp(10)),
                  // Feedback button — under beta section
                  Semantics(
                    button: true,
                    label: 'Report a bug or send feedback',
                    child: InkWell(
                    onTap: _openFeedback,
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: context.dp(16),
                        vertical: context.dp(13),
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius:
                            BorderRadius.circular(context.dp(14)),
                        border:
                            Border.all(color: const Color(0xFFE5E0D8)),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.flag_outlined,
                            size: context.dp(18),
                            color: const Color(0xFF5E6B73),
                          ),
                          SizedBox(width: context.dp(12)),
                          Expanded(
                            child: Text(
                              'Report a bug or send feedback',
                              style: TextStyle(
                                fontSize: context.sp(13),
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF5E6B73),
                              ),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: context.dp(18),
                            color: const Color(0xFF9EABB2),
                          ),
                        ],
                      ),
                    ),
                  ),
                  ),
                  SizedBox(height: context.dp(10)),
                  // Reset audio learning — clears per-device DSP overrides
                  // persisted by [DspLearner]. Useful if the learner drifted
                  // in a bad direction or the user switched phones.
                  Semantics(
                    button: true,
                    label: 'Reset learned audio settings',
                    child: InkWell(
                      onTap: _resetAudioLearning,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: context.dp(16),
                          vertical: context.dp(13),
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius:
                              BorderRadius.circular(context.dp(14)),
                          border:
                              Border.all(color: const Color(0xFFE5E0D8)),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.restore_rounded,
                              size: context.dp(18),
                              color: const Color(0xFF5E6B73),
                            ),
                            SizedBox(width: context.dp(12)),
                            Expanded(
                              child: Text(
                                'Reset audio learning',
                                style: TextStyle(
                                  fontSize: context.sp(13),
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF5E6B73),
                                ),
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: context.dp(18),
                              color: const Color(0xFF9EABB2),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: context.dp(8)),
                  // App version footer
                  Center(
                    child: Text(
                      'Crowd v${AppInfo.version}',
                      style: TextStyle(
                        fontSize: context.sp(11),
                        color: const Color(0xFF9EABB2),
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
                  SizedBox(height: context.dp(12)),
                ],
              ),
            ),
          ),
          // Fixed bottom button
          Padding(
            padding: EdgeInsets.fromLTRB(
                context.dp(20), context.dp(8), context.dp(20), context.dp(20)),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Got it'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title) {
    return Text(
      title.toUpperCase(),
      style: TextStyle(
        fontSize: context.sp(10),
        fontWeight: FontWeight.w800,
        letterSpacing: 1.2,
        color: AppColors.brand,
      ),
    );
  }

  Widget _buildSection(BuildContext context, String title, String content) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: context.sp(14),
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        SizedBox(height: context.dp(1)),
        Text(
          content,
          style: TextStyle(
            fontSize: context.sp(12),
            height: 1.4,
            color: const Color(0xFF5E6B73),
          ),
        ),
      ],
    );
  }
}
