import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:crowd/l10n/app_localizations.dart';

import 'crowd_button.dart';
import 'crowd_tokens.dart';

/// Calm matte Warm Signal error surface rendered by [ErrorWidget.builder].
///
/// Safe to build even above [MaterialApp] without ancestor [Theme],
/// [Directionality], or [AppLocalizations]. Raw exception details are hidden
/// in release builds unless explicitly overridden via [showDebugDetails].
class CrowdErrorSurface extends StatelessWidget {
  const CrowdErrorSurface({
    super.key,
    this.details,
    this.showDebugDetails,
  });

  final FlutterErrorDetails? details;
  final bool? showDebugDetails;

  static CrowdTokens _resolveTokens(BuildContext context) {
    final theme = Theme.of(context);
    final ext = theme.extension<CrowdTokens>();
    if (ext != null) return ext;
    final brightness = theme.brightness == Brightness.dark
        ? Brightness.dark
        : (MediaQuery.maybePlatformBrightnessOf(context) ?? theme.brightness);
    return brightness == Brightness.dark
        ? CrowdTokens.dark
        : CrowdTokens.light;
  }

  static String _compactSummary(FlutterErrorDetails details) {
    final raw = details.exceptionAsString().trim();
    if (raw.isEmpty) return details.exception.runtimeType.toString();
    final firstLine = raw.split('\n').first.trim();
    return firstLine.length > 160 ? '${firstLine.substring(0, 160)}...' : firstLine;
  }

  @override
  Widget build(BuildContext context) {
    final t = _resolveTokens(context);
    final l10n = Localizations.of<AppLocalizations>(context, AppLocalizations);
    final title = l10n?.errorSurfaceTitle ?? 'Something stopped';
    final body =
        l10n?.errorSurfaceBody ?? 'Return or reopen Crowd to continue.';
    final includeDebug = (showDebugDetails ?? kDebugMode) && details != null;
    final canPop = Navigator.maybeOf(context)?.canPop() ?? false;

    Widget content = ColoredBox(
      color: t.bg,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(CrowdTokens.s24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Container(
                padding: const EdgeInsets.all(CrowdTokens.s24),
                decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius: BorderRadius.circular(CrowdTokens.r16),
                  border: Border.all(color: t.hairline, width: 1),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      color: t.error,
                      size: 28,
                    ),
                    const SizedBox(height: CrowdTokens.s12),
                    Text(
                      title,
                      style: CrowdTokens.tileLabel.copyWith(
                        color: t.text,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    const SizedBox(height: CrowdTokens.s8),
                    Text(
                      body,
                      style: CrowdTokens.body.copyWith(
                        color: t.textMuted,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    if (includeDebug) ...[
                      const SizedBox(height: CrowdTokens.s16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(CrowdTokens.s12),
                        decoration: BoxDecoration(
                          color: t.bg,
                          borderRadius: BorderRadius.circular(CrowdTokens.r8),
                          border: Border.all(color: t.hairline, width: 1),
                        ),
                        child: Text(
                          _compactSummary(details!),
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: CrowdTokens.footnote.copyWith(
                            fontFamily: CrowdTokens.monoFamily,
                            color: t.textMuted,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    ],
                    if (canPop) ...[
                      const SizedBox(height: CrowdTokens.s16),
                      CrowdButton(
                        label: Localizations.of<MaterialLocalizations>(
                              context,
                              MaterialLocalizations,
                            )?.backButtonTooltip ??
                            'Back',
                        variant: CrowdButtonVariant.quiet,
                        fillColor: t.optionCard,
                        onFillColor: t.text,
                        icon: Icons.arrow_back_rounded,
                        onTap: () => Navigator.maybeOf(context)?.maybePop(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (Directionality.maybeOf(context) == null) {
      content = Directionality(
        textDirection: TextDirection.ltr,
        child: content,
      );
    }
    return content;
  }
}
