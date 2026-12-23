import 'package:flutter/material.dart';

import 'crowd_button.dart';
import 'crowd_sheet.dart';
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
    final answer = await showCrowdSheet<bool>(
      context: context,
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
            _actions(context, confirmFill, confirmInk),
          ],
        ),
      ),
    );
  }

  /// Side by side; stacked at large text, where half a row cuts long words
  /// ("Delete permanently").
  Widget _actions(BuildContext context, Color fill, Color ink) {
    final confirm = CrowdButton(
      label: confirmLabel,
      variant: CrowdButtonVariant.primary,
      fillColor: fill,
      onFillColor: ink,
      onTap: () => Navigator.pop(context, true),
    );
    final label = cancelLabel;
    if (label == null) return confirm;
    final cancel = CrowdButton(
      label: label,
      variant: CrowdButtonVariant.soft,
      onTap: () => Navigator.pop(context, false),
    );
    if (MediaQuery.textScalerOf(context).scale(10) > 11.5) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [confirm, const SizedBox(height: CrowdTokens.s12), cancel],
      );
    }
    return Row(
      children: [
        Expanded(child: cancel),
        const SizedBox(width: CrowdTokens.s12),
        Expanded(child: confirm),
      ],
    );
  }
}
