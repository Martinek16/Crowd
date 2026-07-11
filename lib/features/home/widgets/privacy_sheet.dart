import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../../common/app_colors.dart';
import '../../../common/responsive.dart';

/// Legal privacy text, embedded inside [SettingsSheet] as a sub-page.
class PrivacyContent extends StatefulWidget {
  const PrivacyContent({super.key});

  @override
  State<PrivacyContent> createState() => _PrivacyContentState();
}

class _PrivacyContentState extends State<PrivacyContent> {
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    const titleColor = AppColors.textPrimary;
    const subtitleColor = Color(0xFF5E6B73);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          context.dp(20), context.dp(4), context.dp(20), context.dp(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(context, l10n.privacyHardwareHeader),
          SizedBox(height: context.dp(4)),

          _buildSection(context, l10n.privacyMicTitle, l10n.privacyMicBody),
          SizedBox(height: context.dp(10)),
          _buildSection(context, l10n.privacyCameraTitle, l10n.privacyCameraBody),
          SizedBox(height: context.dp(10)),
          _buildSection(context, l10n.privacyFlashTitle, l10n.privacyFlashBody),
          SizedBox(height: context.dp(10)),
          _buildSection(context, l10n.privacyNearbyTitle, l10n.privacyNearbyBody),
          SizedBox(height: context.dp(10)),
          _buildSection(
              context, l10n.privacyLocalNetTitle, l10n.privacyLocalNetBody),

          SizedBox(height: context.dp(20)),
          _buildSectionHeader(context, l10n.privacyBetaHeader),
          SizedBox(height: context.dp(4)),
          _buildSection(
              context, l10n.privacyBetaTitle, l10n.privacyBetaBody),

          SizedBox(height: context.dp(20)),
          _buildSectionHeader(context, l10n.privacyDataHeader),
          SizedBox(height: context.dp(4)),

          _buildSection(
              context, l10n.privacyStorageTitle, l10n.privacyStorageBody),
          SizedBox(height: context.dp(10)),
          _buildSection(
              context, l10n.privacyAnalyticsTitle, l10n.privacyAnalyticsBody),
          SizedBox(height: context.dp(10)),
          _buildSection(context, l10n.privacyNoAdsTitle, l10n.privacyNoAdsBody),

          SizedBox(height: context.dp(20)),
          _buildSectionHeader(context, l10n.privacyRightsHeader),
          SizedBox(height: context.dp(4)),

          _buildSection(
              context, l10n.privacyChildrenTitle, l10n.privacyChildrenBody),
          SizedBox(height: context.dp(10)),
          _buildSection(
              context, l10n.privacyDeletionTitle, l10n.privacyDeletionBody),

          SizedBox(height: context.dp(14)),
          // Your choices
          Text(
            l10n.privacyChoicesTitle,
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
                TextSpan(text: l10n.privacyChoicesPart1),
                TextSpan(
                  text: l10n.privacyChoicesLink,
                  style: const TextStyle(
                    color: AppColors.brand,
                    fontWeight: FontWeight.bold,
                    decoration: TextDecoration.underline,
                    decorationColor: AppColors.brand,
                    decorationThickness: 1.5,
                  ),
                  recognizer: _settingsRecognizer,
                ),
                TextSpan(text: l10n.privacyChoicesPart2),
              ],
            ),
          ),
          SizedBox(height: context.dp(12)),
          _buildSection(
              context, l10n.privacyContactTitle, l10n.privacyContactBody),
          SizedBox(height: context.dp(14)),
          Center(
            child: RichText(
              text: TextSpan(
                style: TextStyle(
                  fontSize: context.sp(12),
                  color: subtitleColor,
                ),
                children: [
                  TextSpan(text: l10n.privacyMoreAt),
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
