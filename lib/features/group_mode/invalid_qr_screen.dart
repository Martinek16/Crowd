import 'package:flutter/material.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../common/crowd_tokens.dart';
import 'join_shell.dart';

/// Shown when a scanned QR code is not a valid Crowd event code.
///
/// The join flow's own shell, with one sentence and one way out. There is
/// nothing to decide here, so there is nothing else on the page.
class InvalidQrScreen extends StatelessWidget {
  const InvalidQrScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);

    return JoinScaffold(
      title: l10n.invalidQrTitle,
      scrollable: true,
      action: JoinButton(
        label: l10n.actionGoBack,
        onTap: () => Navigator.pop(context),
      ),
      child: Text(
        l10n.invalidQrBody,
        style: CrowdTokens.body.copyWith(color: t.textMuted),
      ),
    );
  }
}
