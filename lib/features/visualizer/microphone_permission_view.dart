import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../../common/crowd_tokens.dart';
import '../../common/responsive.dart';
import '../../core/permissions_service.dart';

/// Minimal view shown when microphone permission is missing.
class MicrophonePermissionView extends StatelessWidget {
  final VoidCallback? onRetry;

  const MicrophonePermissionView({super.key, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final pad = MediaQuery.paddingOf(context);
    final viewPad = MediaQuery.viewPaddingOf(context);
    return Container(
      color: Colors.black,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          math.max(pad.left, viewPad.left),
          math.max(pad.top, viewPad.top),
          math.max(pad.right, viewPad.right),
          math.max(pad.bottom, viewPad.bottom),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: CrowdTokens.gutter,
              vertical: CrowdTokens.s16,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: CrowdTokens.maxPageWidth,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.mic_off_rounded,
                    size: context.dp(48),
                    color: Colors.white38,
                  ),
                  SizedBox(height: context.dp(20)),
                  Text(
                    l10n.micAccessNeeded,
                    textAlign: TextAlign.center,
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
          ),
        ),
      ),
    );
  }
}
