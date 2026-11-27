import 'package:flutter/material.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../common/crowd_button.dart';
import '../../common/crowd_tokens.dart';
import '../home/widgets/home_pages.dart';

/// Shown when a scanned QR code is not a valid Crowd event code.
///
/// Built on [CrowdSubpage] with one sentence and one primary back CTA.
class InvalidQrScreen extends StatelessWidget {
  const InvalidQrScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);

    return CrowdSubpage(
      title: l10n.invalidQrTitle,
      bottomAction: CrowdButton(
        label: l10n.actionGoBack,
        variant: CrowdButtonVariant.primary,
        onTap: () => Navigator.pop(context),
      ),
      children: [
        Text(
          l10n.invalidQrBody,
          style: CrowdTokens.body.copyWith(color: t.textMuted),
        ),
      ],
    );
  }
}
