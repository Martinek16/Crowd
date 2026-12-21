import 'package:flutter/material.dart';

import 'crowd_button.dart';
import 'crowd_tokens.dart';

/// The app's one confirmation surface.
///
/// Every "are you sure" in Crowd used a bare [AlertDialog], which Material 3
/// renders as a small lavender-white box in Roboto — the one shape in the app
/// that belongs to no screen. Confirmations are bottom sheets instead, for two
/// reasons: the rest of the app already asks for decisions in sheets
/// (the battery prompt), and a sheet's buttons sit
/// under the thumb rather than in the top third of the screen.
///
/// Returns `true` only on the confirm button; a barrier tap, a swipe down and
/// the cancel button all return `false`, so a caller never has to treat `null`
/// as a third answer.
abstract final class CrowdConfirm {
  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String body,
    required String confirmLabel,

    /// Null shows the confirm button alone: a notice with one way out.
    required String? cancelLabel,

    /// Paints the confirm button in [CrowdTokens.error]. For actions that
    /// delete or switch something off — never for a plain "continue".
    bool destructive = false,
  }) async {
    final t = CrowdTokens.of(context);
    final answer = await showModalBottomSheet<bool>(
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
      builder: (_) => _ConfirmSheet(
        title: title,
        body: body,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        destructive: destructive,
      ),
    );
    return answer ?? false;
  }
}

class _ConfirmSheet extends StatelessWidget {
  const _ConfirmSheet({
    required this.title,
    required this.body,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.destructive,
  });

  final String title;
  final String body;
  final String confirmLabel;
  final String? cancelLabel;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final confirmFill = destructive ? t.error : t.accentStart;
    final confirmInk = destructive && t.isDark ? t.bg : t.onAccentStart;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(CrowdTokens.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: CrowdTokens.pageTitle.copyWith(color: t.text)),
            const SizedBox(height: CrowdTokens.s12),
            Text(body, style: CrowdTokens.intro.copyWith(color: t.textMuted)),
            const SizedBox(height: CrowdTokens.s24),
            // Equal-width buttons (1:1) with matching 52 dp height and r12
            // corners via unified CrowdButton.
            Row(
              children: [
                if (cancelLabel case final cancel?) ...[
                  Expanded(
                    child: CrowdButton(
                      label: cancel,
                      fillColor: t.optionCard,
                      onFillColor: t.text,
                      onTap: () => Navigator.pop(context, false),
                    ),
                  ),
                  const SizedBox(width: CrowdTokens.s12),
                ],
                Expanded(
                  child: CrowdButton(
                    label: confirmLabel,
                    variant: CrowdButtonVariant.primary,
                    fillColor: confirmFill,
                    onFillColor: confirmInk,
                    onTap: () => Navigator.pop(context, true),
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
