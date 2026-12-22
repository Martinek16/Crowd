import 'package:flutter/material.dart';
import 'crowd_tokens.dart';

/// Semantic styles for Crowd's single unified primary/secondary action button.
enum CrowdButtonVariant {
  /// Terracotta CTA (`accentStart`), cream text (`onAccentStart`).
  primary,

  /// Deep Teal CTA (`accentJoin`), cream text (`onAccentJoin`).
  connect,

  /// Page-ink CTA by default, or quiet surface fill when [fillColor] is set.
  quiet,

  /// The quiet second button next to a primary one: one step lighter than the
  /// sheet or page it sits on (`surface2Top`), ink text. Never the same colour
  /// as its ground, so it cannot vanish on a sheet.
  soft,

  /// Outlined red destructive action (`statusError` ink & border).
  destructive,
}

/// The single 52 dp rounded action button shared across subpages, sheets,
/// join flows, and overlays (retiring separate SubpageButton / JoinButton /
/// CrowdConfirm._Button / raw FilledButton duplicates).
class CrowdButton extends StatelessWidget {
  const CrowdButton({
    super.key,
    required this.label,
    required this.onTap,
    this.variant = CrowdButtonVariant.quiet,
    this.icon,
    this.tone,
    this.fillColor,
    this.onFillColor,
    this.filled,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onTap;
  final CrowdButtonVariant variant;
  final IconData? icon;
  final Color? tone;
  final Color? fillColor;
  final Color? onFillColor;

  /// Optional explicit override: `true` renders filled, `false` renders outlined.
  final bool? filled;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final isFilled = filled ?? (variant != CrowdButtonVariant.destructive);

    final Color resolvedTone;
    final Color? defaultFill;
    final Color? defaultOnFill;
    switch (variant) {
      case CrowdButtonVariant.primary:
        resolvedTone = tone ?? t.accentStart;
        defaultFill = t.accentStart;
        defaultOnFill = t.onAccentStart;
      case CrowdButtonVariant.connect:
        resolvedTone = tone ?? t.accentJoin;
        defaultFill = t.accentJoin;
        defaultOnFill = t.onAccentJoin;
      case CrowdButtonVariant.soft:
        resolvedTone = tone ?? t.text;
        defaultFill = t.surface2Top;
        defaultOnFill = t.text;
      case CrowdButtonVariant.destructive:
        resolvedTone = tone ?? t.statusError;
        defaultFill = null;
        defaultOnFill = null;
      case CrowdButtonVariant.quiet:
        resolvedTone = tone ?? t.text;
        defaultFill = null;
        defaultOnFill = null;
    }

    final fill = fillColor ?? defaultFill ?? resolvedTone;
    final foreground =
        onFillColor ??
        defaultOnFill ??
        (fillColor != null ? t.text : (tone == null ? t.bg : t.onAccentStart));
    final disabled = busy || onTap == null;
    final baseLabelColor = isFilled ? foreground : resolvedTone;
    // Busy is working, not unavailable: it keeps its colour, only the tap goes.
    final dimmed = onTap == null && !busy;
    final labelColor = dimmed
        ? baseLabelColor.withValues(alpha: 0.4)
        : baseLabelColor;
    final borderColor = dimmed
        ? fill.withValues(alpha: 0.35)
        : fill.withValues(alpha: 0.85);

    final child = busy
        ? SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: labelColor),
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: labelColor),
                const SizedBox(width: CrowdTokens.s8),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: CrowdTokens.tileLabel.copyWith(
                    color: labelColor,
                    fontSize: 15,
                    height: 20 / 15,
                  ),
                ),
              ),
            ],
          );

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(CrowdTokens.r12),
    );
    const buttonPadding = EdgeInsets.symmetric(
      horizontal: CrowdTokens.s12,
      // Small, so a two-line label fits a fixed-height bar at large text; one
      // line is held at 52 dp by the minimum height.
      vertical: CrowdTokens.s4,
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: double.infinity,
        minHeight: 52,
      ),
      child: isFilled
          ? FilledButton(
              onPressed: disabled ? null : onTap,
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 52),
                backgroundColor: fill,
                disabledBackgroundColor: busy
                    ? fill
                    : fill.withValues(alpha: 0.4),
                disabledForegroundColor: busy
                    ? foreground
                    : foreground.withValues(alpha: 0.4),
                padding: buttonPadding,
                shape: shape,
                elevation: 0,
              ),
              child: child,
            )
          : OutlinedButton(
              onPressed: disabled ? null : onTap,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 52),
                side: BorderSide(color: borderColor),
                foregroundColor: resolvedTone,
                disabledForegroundColor: resolvedTone.withValues(alpha: 0.4),
                padding: buttonPadding,
                shape: shape,
              ),
              child: child,
            ),
    );
  }
}
