import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../../common/crowd_tokens.dart';
import 'home_pages.dart';

/// The legal privacy text: four group headings, a flat item per subject.
///
/// No cards and no accent ink — the page is one column of text on the canvas,
/// and the only thing that separates two subjects is the hairline [SubpageItem]
/// draws. Links are the body ink underlined, so the page carries two colours
/// in total.
///
/// Carries no scroll view of its own: [PrivacyPage] is the scroll, and a second
/// one nested inside it would have no height to work with.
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
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final body = SubpageItem.bodyStyle(t.textMuted);
    final link = SubpageItem.bodyStyle(t.text).copyWith(
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
      decorationColor: t.text.withValues(alpha: 0.4),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SubpageSection(l10n.privacyHardwareHeader),
        SubpageItem(title: l10n.privacyMicTitle, body: [l10n.privacyMicBody]),
        SubpageItem(
          title: l10n.privacyCameraTitle,
          body: [l10n.privacyCameraBody],
        ),
        SubpageItem(
          title: l10n.privacyFlashTitle,
          body: [l10n.privacyFlashBody],
        ),
        SubpageItem(
          title: l10n.privacyNearbyTitle,
          body: [l10n.privacyNearbyBody],
        ),
        SubpageItem(
          title: l10n.privacyLocalNetTitle,
          body: [l10n.privacyLocalNetBody],
        ),
        SubpageSection(l10n.privacyBetaHeader),
        SubpageItem(title: l10n.privacyBetaTitle, body: [l10n.privacyBetaBody]),
        SubpageSection(l10n.privacyDataHeader),
        SubpageItem(
          title: l10n.privacyStorageTitle,
          body: [l10n.privacyStorageBody],
        ),
        SubpageItem(
          title: l10n.privacyAnalyticsTitle,
          body: [l10n.privacyAnalyticsBody],
        ),
        SubpageItem(
          title: l10n.privacyNoAdsTitle,
          body: [l10n.privacyNoAdsBody],
        ),
        SubpageSection(l10n.privacyRightsHeader),
        SubpageItem(
          title: l10n.privacyChildrenTitle,
          body: [l10n.privacyChildrenBody],
        ),
        SubpageItem(
          title: l10n.privacyDeletionTitle,
          body: [l10n.privacyDeletionBody],
        ),
        SubpageItem(
          title: l10n.privacyChoicesTitle,
          // The device-settings link is inline in the sentence it belongs to,
          // so it carries the paragraph's line height rather than a 48 px
          // target. The standalone link below is the tappable one.
          child: RichText(
            text: TextSpan(
              style: body,
              children: [
                TextSpan(text: l10n.privacyChoicesPart1),
                TextSpan(
                  text: l10n.privacyChoicesLink,
                  style: link,
                  recognizer: _settingsRecognizer,
                ),
                TextSpan(text: l10n.privacyChoicesPart2),
              ],
            ),
          ),
        ),
        SubpageItem(
          title: l10n.privacyContactTitle,
          child: Text.rich(
            _websiteText(text: l10n.privacyContactBody, body: body, link: link),
          ),
        ),
        // The revision month is the page's colophon: centred, with enough air
        // to stay separate from the policy but no duplicate website row above
        // it. Month and year only — a "Last updated" label said nothing the
        // date did not.
        const SizedBox(height: CrowdTokens.s24),
        SizedBox(
          width: double.infinity,
          child: Text(
            l10n.privacyLastUpdated,
            textAlign: TextAlign.center,
            style: CrowdTokens.footnote.copyWith(color: t.textMuted),
          ),
        ),
      ],
    );
  }

  TextSpan _websiteText({
    required String text,
    required TextStyle body,
    required TextStyle link,
  }) {
    const website = 'crowdapp.live';
    final start = text.indexOf(website);
    if (start < 0) return TextSpan(text: text, style: body);

    return TextSpan(
      style: body,
      children: [
        TextSpan(text: text.substring(0, start)),
        TextSpan(text: website, style: link, recognizer: _websiteRecognizer),
        TextSpan(text: text.substring(start + website.length)),
      ],
    );
  }
}
