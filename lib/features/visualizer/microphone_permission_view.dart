import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../../common/responsive.dart';
import '../../core/permissions_service.dart';

/// Minimal view shown when microphone permission is missing.
class MicrophonePermissionView extends StatelessWidget {
  final VoidCallback? onRetry;

  const MicrophonePermissionView({super.key, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      color: Colors.black,
      child: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.mic_off_rounded, size: context.dp(48), color: Colors.white38),
            SizedBox(height: context.dp(20)),
            Text(
              l10n.micAccessNeeded,
              style: TextStyle(
                color: Colors.white,
                fontSize: context.sp(18),
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: context.dp(32)),
            FilledButton(
              onPressed: () async {
                if (await PermissionsService.ensureMic(context: context)) {
                  onRetry?.call();
                }
              },
              style: FilledButton.styleFrom(
                padding: EdgeInsets.symmetric(
                  horizontal: context.dp(32),
                  vertical: context.dp(14),
                ),
              ),
              child: Text(l10n.micAllow),
            ),
            SizedBox(height: context.dp(16)),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                l10n.actionGoBack,
                style: const TextStyle(color: Colors.white38),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
