import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../../common/crowd_button.dart';
import '../../common/crowd_tokens.dart';
import '../../core/permissions_service.dart';
import 'visualizer_overlay_theme.dart';

/// Minimal overlay shown inside Visualizer when microphone permission is missing.
class MicrophonePermissionView extends StatelessWidget {
  final VoidCallback? onRetry;
  final VoidCallback? onExit;

  const MicrophonePermissionView({super.key, this.onRetry, this.onExit});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final pad = MediaQuery.paddingOf(context);
    final viewPad = MediaQuery.viewPaddingOf(context);
    return Container(
      color: VisualizerOverlayTheme.canvas,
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
              child: Container(
                padding: const EdgeInsets.all(CrowdTokens.s24),
                decoration: BoxDecoration(
                  color: VisualizerOverlayTheme.cardFill,
                  borderRadius: BorderRadius.circular(
                    VisualizerOverlayTheme.cardRadius,
                  ),
                  border: Border.all(color: VisualizerOverlayTheme.hairline),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.mic_off_rounded,
                      size: 48,
                      color: VisualizerOverlayTheme.statusWarn,
                    ),
                    const SizedBox(height: CrowdTokens.s16),
                    Text(
                      l10n.micAccessNeeded,
                      textAlign: TextAlign.center,
                      style: CrowdTokens.tileLabel.copyWith(
                        color: VisualizerOverlayTheme.text,
                      ),
                    ),
                    const SizedBox(height: CrowdTokens.s24),
                    CrowdButton(
                      label: l10n.micAllow,
                      variant: CrowdButtonVariant.primary,
                      onTap: () async {
                        if (await PermissionsService.ensureMic(context: context)) {
                          onRetry?.call();
                        }
                      },
                    ),
                    const SizedBox(height: CrowdTokens.s12),
                    TextButton(
                      onPressed: onExit ?? () => Navigator.of(context).pop(),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(
                          CrowdTokens.minTarget,
                          CrowdTokens.minTarget,
                        ),
                      ),
                      child: Text(
                        l10n.actionGoBack,
                        style: CrowdTokens.body.copyWith(
                          color: VisualizerOverlayTheme.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
