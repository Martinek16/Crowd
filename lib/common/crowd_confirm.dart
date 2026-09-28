import 'package:flutter/material.dart';

import 'crowd_tokens.dart';

/// The app's one confirmation surface.
///
/// Every "are you sure" in Crowd used a bare [AlertDialog], which Material 3
/// renders as a small lavender-white box in Roboto — the one shape in the app
/// that belongs to no screen. Confirmations are bottom sheets instead, for two
/// reasons: the rest of the app already asks for decisions in sheets
/// (`NearbySheet`, the privacy and battery prompts), and a sheet's buttons sit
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
    required String cancelLabel,

    /// Paints the confirm button in [CrowdTokens.error]. For actions that
    /// delete or switch something off — never for a plain "continue".
    bool destructive = false,
  }) async {
    final t = CrowdTokens.of(context);
    final answer = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: t.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(CrowdTokens.r24),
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
  final String cancelLabel;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final confirmFill = destructive ? t.error : t.accentStart;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(CrowdTokens.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: CrowdTokens.tileTitle.copyWith(color: t.text)),
            const SizedBox(height: CrowdTokens.s12),
            Text(body, style: CrowdTokens.body.copyWith(color: t.textMuted)),
            const SizedBox(height: CrowdTokens.s24),
            // One row: cancel left on a third of it, confirm right on the
            // other two. The sheet is dismissible by swipe and barrier tap, so
            // the escape does not need the wider half.
            Row(
              children: [
                Expanded(
                  child: _Button(
                    label: cancelLabel,
                    fill: t.optionCard,
                    foreground: t.text,
                    onPressed: () => Navigator.pop(context, false),
                  ),
                ),
                const SizedBox(width: CrowdTokens.s8),
                Expanded(
                  flex: 2,
                  child: _Button(
                    label: confirmLabel,
                    fill: confirmFill,
                    foreground: t.onAccentStart,
                    onPressed: () => Navigator.pop(context, true),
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

class _Button extends StatelessWidget {
  const _Button({
    required this.label,
    required this.fill,
    required this.foreground,
    required this.onPressed,
  });

  final String label;
  final Color fill;
  final Color foreground;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: fill,
      borderRadius: BorderRadius.circular(CrowdTokens.r20),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(CrowdTokens.r20),
        child: Container(
          height: 56,
          alignment: Alignment.center,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: CrowdTokens.tileLabel.copyWith(color: foreground),
          ),
        ),
      ),
    );
  }
}
